import Foundation

// MARK: - 进程采样

public struct ProcessSample: Identifiable, Codable, Sendable, Equatable, Hashable {
    public let id: Int32
    public var pid: Int32
    public var parentPID: Int32
    public var name: String
    public var commandPath: String
    public var user: String
    public var uid: UInt32
    /// 单核口径 CPU 百分比（100 = 占满 1 个核心；可超过 100）。
    public var cpuPercent: Double
    /// 常驻内存 RSS（字节）。来自 libproc 或 ps（KB 换算）。
    public var memoryBytes: UInt64
    /// Physical Footprint（字节），仅在 libproc 可读且非零时提供。
    public var footprintBytes: UInt64?
    /// 线程数；无权限读取的进程为 nil（不伪造 0）。
    public var threadCount: Int?
    public var startTime: Date?
    public var isOwnedByCurrentUser: Bool
    /// 关键进程护栏：不可终止/挂起。
    public var isProtected: Bool
    public var protectionReason: String?

    public init(
        pid: Int32,
        parentPID: Int32 = 0,
        name: String,
        commandPath: String = "",
        user: String = "",
        uid: UInt32 = 0,
        cpuPercent: Double = 0,
        memoryBytes: UInt64 = 0,
        footprintBytes: UInt64? = nil,
        threadCount: Int? = nil,
        startTime: Date? = nil,
        isOwnedByCurrentUser: Bool = false,
        isProtected: Bool = false,
        protectionReason: String? = nil
    ) {
        self.id = pid
        self.pid = pid
        self.parentPID = parentPID
        self.name = name
        self.commandPath = commandPath
        self.user = user
        self.uid = uid
        self.cpuPercent = cpuPercent
        self.memoryBytes = memoryBytes
        self.footprintBytes = footprintBytes
        self.threadCount = threadCount
        self.startTime = startTime
        self.isOwnedByCurrentUser = isOwnedByCurrentUser
        self.isProtected = isProtected
        self.protectionReason = protectionReason
    }
}

// MARK: - 排序与筛选

public enum ProcessSortKey: String, Sendable, CaseIterable, Codable {
    case cpu
    case memory
    case name
    case pid
    case user

    public var displayName: String {
        switch self {
        case .cpu: return "CPU"
        case .memory: return "内存"
        case .name: return "名称"
        case .pid: return "PID"
        case .user: return "用户"
        }
    }
}

public struct ProcessFilter: Sendable, Equatable {
    public var searchText: String
    public var sortKey: ProcessSortKey
    public var ascending: Bool
    public var user: String?
    public var onlyOwnedByCurrentUser: Bool

    public init(searchText: String = "", sortKey: ProcessSortKey = .cpu, ascending: Bool = false, user: String? = nil, onlyOwnedByCurrentUser: Bool = false) {
        self.searchText = searchText
        self.sortKey = sortKey
        self.ascending = ascending
        self.user = user
        self.onlyOwnedByCurrentUser = onlyOwnedByCurrentUser
    }

    /// 纯函数：过滤 + 排序（排序稳定：主键相同按 PID 升序）。
    public func apply(to samples: [ProcessSample]) -> [ProcessSample] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var filtered = samples.filter { sample in
            if let user, sample.user != user { return false }
            if onlyOwnedByCurrentUser && !sample.isOwnedByCurrentUser { return false }
            if query.isEmpty { return true }
            if sample.name.lowercased().contains(query) { return true }
            if String(sample.pid).contains(query) { return true }
            if sample.user.lowercased().contains(query) { return true }
            if sample.commandPath.lowercased().contains(query) { return true }
            return false
        }
        filtered.sort { lhs, rhs in
            let primary: ComparisonResult
            switch sortKey {
            case .cpu:
                if lhs.cpuPercent == rhs.cpuPercent { primary = .orderedSame }
                else { primary = lhs.cpuPercent > rhs.cpuPercent ? .orderedDescending : .orderedAscending }
            case .memory:
                if lhs.memoryBytes == rhs.memoryBytes { primary = .orderedSame }
                else { primary = lhs.memoryBytes > rhs.memoryBytes ? .orderedDescending : .orderedAscending }
            case .name:
                primary = lhs.name.localizedCaseInsensitiveCompare(rhs.name)
            case .pid:
                primary = lhs.pid == rhs.pid ? .orderedSame : (lhs.pid < rhs.pid ? .orderedAscending : .orderedDescending)
            case .user:
                primary = lhs.user.localizedCaseInsensitiveCompare(rhs.user)
            }
            if primary == .orderedSame {
                return lhs.pid < rhs.pid
            }
            return ascending ? primary == .orderedAscending : primary == .orderedDescending
        }
        return filtered
    }
}

// MARK: - 进程控制

public enum ProcessSignalKind: String, Sendable {
    case terminate = "TERM"
    case forceKill = "KILL"
    case stop = "STOP"
    case resume = "CONT"
}

public enum ProcessControlOutcome: Sendable, Equatable {
    case success(String)
    case requiresAdminAuthorization(String)
    case blocked(String)
    case notFound
    case failed(String)

    public var isSuccess: Bool {
        if case .success = self { return true }
        return false
    }

    public var message: String {
        switch self {
        case .success(let m), .requiresAdminAuthorization(let m), .blocked(let m), .failed(let m): return m
        case .notFound: return "进程不存在或已退出"
        }
    }
}

// MARK: - 每进程网络吞吐

public struct NettopProcessCounters: Sendable, Equatable {
    public let pid: Int32
    public let name: String
    public let bytesIn: UInt64
    public let bytesOut: UInt64

    public init(pid: Int32, name: String, bytesIn: UInt64, bytesOut: UInt64) {
        self.pid = pid
        self.name = name
        self.bytesIn = bytesIn
        self.bytesOut = bytesOut
    }
}

public struct ProcessNetworkRate: Identifiable, Sendable, Equatable {
    public let id: Int32
    public let pid: Int32
    public let name: String
    public let bytesInPerSecond: Double
    public let bytesOutPerSecond: Double

    public init(pid: Int32, name: String, bytesInPerSecond: Double, bytesOutPerSecond: Double) {
        self.id = pid
        self.pid = pid
        self.name = name
        self.bytesInPerSecond = bytesInPerSecond
        self.bytesOutPerSecond = bytesOutPerSecond
    }

    public var totalBytesPerSecond: Double { bytesInPerSecond + bytesOutPerSecond }
}

/// 每进程网络吞吐状态：不可用时给出明确原因，绝不编造数值。
public enum PerProcessNetworkState: Sendable, Equatable {
    case unavailable(reason: String)
    case available(samples: [ProcessNetworkRate], sampledAt: Date)

    public var samples: [ProcessNetworkRate] {
        if case .available(let samples, _) = self { return samples }
        return []
    }

    public var unavailableReason: String? {
        if case .unavailable(let reason) = self { return reason }
        return nil
    }

    public var isAvailable: Bool {
        if case .available = self { return true }
        return false
    }
}
