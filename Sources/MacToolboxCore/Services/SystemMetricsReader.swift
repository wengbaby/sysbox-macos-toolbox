import Foundation
import Darwin

/// 整机 CPU 使用率：`host_statistics(HOST_CPU_LOAD_INFO)` 的两次 tick 差分。
///
/// 口径：busy = user + system + nice，分母是同一窗口内的全部 tick（含 idle）。
/// 不使用进程 `%CPU` 求和——那会漏掉内核线程、且各进程采样窗口彼此不同。
/// 首次采样只建立基线并返回 nil（「自开机累计」不是瞬时占用，不能冒充）。
public final class SystemCPUReader: @unchecked Sendable {
    /// 内核 CPU tick 在 Apple Silicon 上约 1 s 才刷新一次：窗口更短时差分可能为 0，
    /// 因此低于该窗口直接返回 nil（沿用上一次读数），而不是发布一个假的 0%。
    public static let minimumInterval: TimeInterval = 0.5

    /// 上一次基线。`monotonic` 用 `systemUptime`，避免系统时钟调整把窗口算成负数。
    private var previous: (ticks: CPUTicks, monotonic: TimeInterval)?
    private let lock = NSLock()

    public init() {}

    public func sample(now: Date = Date()) -> SystemCPUSample? {
        guard let current = Self.readTicks() else { return nil }
        let monotonic = ProcessInfo.processInfo.systemUptime
        let last = lock.withLock { previous }
        guard let last else {
            lock.withLock { previous = (current, monotonic) }
            return nil
        }
        let interval = monotonic - last.monotonic
        // 窗口太短、时钟回拨、或窗口内 tick 未推进：保留旧基线，等下一个周期用更长的窗口再算。
        guard interval >= Self.minimumInterval,
              let sample = Self.sample(previous: last.ticks, current: current, interval: interval, sampledAt: now) else {
            return nil
        }
        lock.withLock { previous = (current, monotonic) }
        return sample
    }

    /// 纯函数差分：tick 计数按 UInt32 环绕相减（跨回绕仍正确）；窗口内无 tick 时返回 nil。
    public static func sample(previous: CPUTicks, current: CPUTicks, interval: TimeInterval, sampledAt: Date) -> SystemCPUSample? {
        let user = delta(previous.user, current.user)
        let system = delta(previous.system, current.system)
        let nice = delta(previous.nice, current.nice)
        let idle = delta(previous.idle, current.idle)
        let busy = user + system + nice
        let total = busy + idle
        guard total > 0 else { return nil }
        let all = Double(total)
        return SystemCPUSample(
            busyPercent: min(100, max(0, Double(busy) / all * 100)),
            userPercent: Double(user) / all * 100,
            systemPercent: Double(system) / all * 100,
            interval: interval,
            sampledAt: sampledAt
        )
    }

    /// 读取当前累计 tick；失败返回 nil（不伪造 0）。
    public static func readTicks() -> CPUTicks? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { rebound in
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, rebound, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let ticks: [UInt32] = withUnsafeBytes(of: info.cpu_ticks) { raw in
            Array(raw.bindMemory(to: UInt32.self).prefix(Int(CPU_STATE_MAX)))
        }
        guard ticks.count == Int(CPU_STATE_MAX) else { return nil }
        return CPUTicks(
            user: ticks[Int(CPU_STATE_USER)],
            system: ticks[Int(CPU_STATE_SYSTEM)],
            nice: ticks[Int(CPU_STATE_NICE)],
            idle: ticks[Int(CPU_STATE_IDLE)]
        )
    }

    private static func delta(_ previous: UInt32, _ current: UInt32) -> UInt64 {
        UInt64(current &- previous)
    }
}

/// 系统内存：`host_statistics64(HOST_VM_INFO64)` → used = App + Wired + Compressed
/// （App = `internal − purgeable`，与「活动监视器」同口径）。
public final class SystemMemoryReader: @unchecked Sendable {
    public init() {}

    public func sample(now: Date = Date()) -> SystemMemorySample? {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &stats) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { rebound in
                host_statistics64(mach_host_self(), HOST_VM_INFO64, rebound, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        var pageSize: vm_size_t = 0
        guard host_page_size(mach_host_self(), &pageSize) == KERN_SUCCESS, pageSize > 0 else { return nil }
        let total = Int64(SysctlReader.int64("hw.memsize") ?? 0)
        return Self.sample(
            from: stats,
            pageSize: Int64(pageSize),
            totalBytes: total,
            swapUsedBytes: SysctlReader.swapUsage()?.used,
            sampledAt: now
        )
    }

    /// 纯函数：按 pageSize 换算各页计数，口径与总览/菜单栏展示保持一致。
    /// 页大小必须由调用方传入 `host_page_size` 的实测值（Apple Silicon 为 16384；写死 4 KiB 会差 4 倍）。
    public static func sample(from stats: vm_statistics64, pageSize: Int64, totalBytes: Int64, swapUsedBytes: Int64? = nil, sampledAt: Date) -> SystemMemorySample {
        // 先升到 Int64 再乘，避免 natural_t(UInt32) 页数 × 页大小溢出。
        func bytes(_ pages: Int64) -> Int64 { pages * pageSize }
        // 防下溢：purgeable 理论上是 internal 的子集，但两个字段非原子读取时可能瞬时反超。
        let appPages = max(0, Int64(stats.internal_page_count) - Int64(stats.purgeable_count))
        return SystemMemorySample(
            totalBytes: totalBytes,
            appBytes: bytes(appPages),
            wiredBytes: bytes(Int64(stats.wire_count)),
            compressedBytes: bytes(Int64(stats.compressor_page_count)),
            cachedFilesBytes: bytes(Int64(stats.external_page_count) + Int64(stats.purgeable_count)),
            freeBytes: bytes(Int64(stats.free_count)),
            activeBytes: bytes(Int64(stats.active_count)),
            inactiveBytes: bytes(Int64(stats.inactive_count)),
            swapUsedBytes: swapUsedBytes,
            pageSize: pageSize,
            sampledAt: sampledAt
        )
    }
}
