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

/// 系统物理内存口径：used = active + wired + compressor（与「活动监视器 → 已用内存」一致），
/// 不使用进程 RSS 求和（RSS 会重复计算共享页、且统计不到内核占用）。
public struct SystemMemorySample: Sendable, Equatable {
    public let usedBytes: Int64
    public let totalBytes: Int64
    public let activeBytes: Int64
    public let wiredBytes: Int64
    public let compressedBytes: Int64
    public let freeBytes: Int64
    public let inactiveBytes: Int64
    public let swapUsedBytes: Int64?
    public let pageSize: Int64
    public let sampledAt: Date

    public init(usedBytes: Int64, totalBytes: Int64, activeBytes: Int64, wiredBytes: Int64, compressedBytes: Int64, freeBytes: Int64, inactiveBytes: Int64, swapUsedBytes: Int64? = nil, pageSize: Int64, sampledAt: Date) {
        self.usedBytes = usedBytes
        self.totalBytes = totalBytes
        self.activeBytes = activeBytes
        self.wiredBytes = wiredBytes
        self.compressedBytes = compressedBytes
        self.freeBytes = freeBytes
        self.inactiveBytes = inactiveBytes
        self.swapUsedBytes = swapUsedBytes
        self.pageSize = pageSize
        self.sampledAt = sampledAt
    }

    public var usedFraction: Double {
        guard totalBytes > 0 else { return 0 }
        return min(1, max(0, Double(usedBytes) / Double(totalBytes)))
    }
}
