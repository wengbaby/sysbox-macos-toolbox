import Foundation

// MARK: - 系统级 CPU（host_statistics HOST_CPU_LOAD_INFO）

/// 内核 CPU tick 计数。每个逻辑核都累加进同一组计数；64 位系统上仍是 32 位宽，会回绕。
public struct CPUTicks: Sendable, Equatable {
    public let user: UInt32
    public let system: UInt32
    public let nice: UInt32
    public let idle: UInt32

    public init(user: UInt32, system: UInt32, nice: UInt32, idle: UInt32) {
        self.user = user
        self.system = system
        self.nice = nice
        self.idle = idle
    }

    public var busyTicks: UInt64 { UInt64(user) + UInt64(system) + UInt64(nice) }
    public var totalTicks: UInt64 { busyTicks + UInt64(idle) }
}

/// 整机 CPU 采样：两次内核 tick 的差分，而不是「把所有进程的 %CPU 加总」。
public struct SystemCPUSample: Sendable, Equatable {
    /// 整机占用率（0–100）= (user + system + nice) / 全部 tick。
    public let busyPercent: Double
    public let userPercent: Double
    public let systemPercent: Double
    /// 本次差分的时间窗口（秒）。窗口过短时调用方应丢弃，避免抖动。
    public let interval: TimeInterval
    public let sampledAt: Date

    public init(busyPercent: Double, userPercent: Double, systemPercent: Double, interval: TimeInterval, sampledAt: Date) {
        self.busyPercent = busyPercent
        self.userPercent = userPercent
        self.systemPercent = systemPercent
        self.interval = interval
        self.sampledAt = sampledAt
    }
}

// MARK: - 系统级内存（host_statistics64 HOST_VM_INFO64）

/// 系统物理内存口径：used = App + Wired + Compressed（对齐「活动监视器 → 已使用内存」）。
///
/// 旧口径 `active + wired + compressor` 混用了 LRU 队列活跃度与内存归属：既把最近读过的文件缓存页
/// 算进已使用，又漏掉沉到 inactive 队列但仍被进程占用的匿名页。`active_count` 是活跃度参考值，
/// 不再参与主值计算。
/// 不使用进程 RSS 求和（RSS 会重复计算共享页、且统计不到内核占用）。
public struct SystemMemorySample: Sendable, Equatable {
    public let totalBytes: Int64
    /// 匿名常驻（App）内存：`max(0, internal − purgeable) × pageSize`。
    public let appBytes: Int64
    /// 联动（Wired）内存：`wire_count × pageSize`。
    public let wiredBytes: Int64
    /// 被压缩：`compressor_page_count × pageSize`（物理占用，不是解压后大小）。
    public let compressedBytes: Int64
    /// 已缓存文件 + 可清除页：`(external + purgeable) × pageSize`。只作详情参考，不计入已使用。
    public let cachedFilesBytes: Int64
    public let freeBytes: Int64
    /// 兼容保留：LRU 活跃队列（旧口径的组成项，仅作参考，不再是主值依据）。
    public let activeBytes: Int64
    public let inactiveBytes: Int64
    public let swapUsedBytes: Int64?
    public let pageSize: Int64
    public let sampledAt: Date

    public init(totalBytes: Int64, appBytes: Int64, wiredBytes: Int64, compressedBytes: Int64, cachedFilesBytes: Int64, freeBytes: Int64, activeBytes: Int64, inactiveBytes: Int64, swapUsedBytes: Int64? = nil, pageSize: Int64, sampledAt: Date) {
        self.totalBytes = totalBytes
        self.appBytes = appBytes
        self.wiredBytes = wiredBytes
        self.compressedBytes = compressedBytes
        self.cachedFilesBytes = cachedFilesBytes
        self.freeBytes = freeBytes
        self.activeBytes = activeBytes
        self.inactiveBytes = inactiveBytes
        self.swapUsedBytes = swapUsedBytes
        self.pageSize = pageSize
        self.sampledAt = sampledAt
    }

    /// 已使用内存主值。计算属性而非入参：任何构造路径都不可能填出与三项不一致的 used。
    public var usedBytes: Int64 { appBytes + wiredBytes + compressedBytes }

    public var usedFraction: Double {
        guard totalBytes > 0 else { return 0 }
        return min(1, max(0, Double(usedBytes) / Double(totalBytes)))
    }
}

/// 内存采样健康状态（验收 I.8）：采样失败时保留上一帧，连续 3 次失败进入降级态供 UI 显示错误胶囊。
public struct MemorySampleHealth: Equatable, Sendable {
    public static let degradedThreshold = 3
    public private(set) var consecutiveFailures: Int

    public init(consecutiveFailures: Int = 0) {
        self.consecutiveFailures = consecutiveFailures
    }

    public var isDegraded: Bool { consecutiveFailures >= Self.degradedThreshold }
    public var statusText: String? { isDegraded ? "采样异常，正在重试" : nil }

    public mutating func recordFailure() { consecutiveFailures += 1 }
    public mutating func reset() { consecutiveFailures = 0 }
}
