import Foundation

// MARK: - 进程采样

/// 进程实际运行的 CPU 架构（不是可执行文件里包含的全部切片）。
public enum ProcessArchitecture: String, Codable, Sendable, CaseIterable, Hashable {
    case arm64
    case x86_64
    case unknown

    public var displayName: String {
        switch self {
        case .arm64: return "arm64"
        case .x86_64: return "x86_64"
        case .unknown: return "—"
        }
    }

    /// 排序分组：Apple Silicon → Intel → 未知。
    public var sortRank: Int {
        switch self {
        case .arm64: return 0
        case .x86_64: return 1
        case .unknown: return 2
        }
    }
}

/// CPU 百分比口径：
/// - `perCore`：单核基准（100 = 占满 1 个核心，可 > 100）；
/// - `systemNormalized`：整机归一化（0–100，除以逻辑核数）。
public enum CPUBasis: String, Codable, Sendable, CaseIterable {
    case perCore
    case systemNormalized

    public var displayName: String {
        switch self {
        case .perCore: return "单核基准"
        case .systemNormalized: return "整机归一化"
        }
    }
}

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
    /// `startTime` 是否来自内核 `PROC_PIDTBSDINFO`（微秒精度）。
    /// 为 false 时说明只是 `ps` 秒级 `etime` 推算，PID 复用校验必须用更宽的容差。
    public var startTimeIsPrecise: Bool
    public var isOwnedByCurrentUser: Bool
    /// 关键进程护栏：不可终止/挂起。
    public var isProtected: Bool
    public var protectionReason: String?
    /// 进程实际运行架构（由 `proc_pidinfo(PROC_PIDARCHINFO)` / `sysctl KERN_PROC_PID` / Mach-O 头回退读取）。
    public var architecture: ProcessArchitecture
    /// 是否在 Apple Silicon 上以 Rosetta 2 翻译运行（x86_64 切片 + 宿主 arm64）。
    public var isTranslated: Bool
    /// 归属 GUI 应用显示名（从 `commandPath` 的 `.app/` 包名提取）。非 .app 进程为 nil。
    public var appName: String?
    /// 归属 `.app` 包路径（如 `/Applications/Google Chrome.app`）。
    public var appBundlePath: String?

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
        startTimeIsPrecise: Bool = false,
        isOwnedByCurrentUser: Bool = false,
        isProtected: Bool = false,
        protectionReason: String? = nil,
        architecture: ProcessArchitecture = .unknown,
        isTranslated: Bool = false,
        appName: String? = nil,
        appBundlePath: String? = nil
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
        self.startTimeIsPrecise = startTimeIsPrecise
        self.isOwnedByCurrentUser = isOwnedByCurrentUser
        self.isProtected = isProtected
        self.protectionReason = protectionReason
        self.architecture = architecture
        self.isTranslated = isTranslated
        self.appName = appName
        self.appBundlePath = appBundlePath
    }

    /// 架构展示文案：x86_64 + Rosetta 时明确标注。
    public var architectureSummary: String {
        switch architecture {
        case .arm64: return "arm64"
        case .x86_64: return isTranslated ? "x86_64 (Rosetta 2)" : "x86_64"
        case .unknown: return "—"
        }
    }

    /// 按指定 CPU 口径返回百分比。
    public func cpuPercent(basis: CPUBasis, logicalCPUCount: Int) -> Double {
        switch basis {
        case .perCore:
            return cpuPercent
        case .systemNormalized:
            guard logicalCPUCount > 0 else { return 0 }
            return cpuPercent / Double(logicalCPUCount)
        }
    }

    /// 进程表的「应用」列取值：App 名优先，回退可执行名。
    public var appDisplayName: String { appName ?? name }
}

// MARK: - 应用归属解析

/// 从可执行路径反推所属 GUI 应用（纯逻辑，可单测）。
/// 取**最外层** `.app`：`Foo.app/Contents/Frameworks/Bar Helper.app/...` 这类嵌套 helper 仍归属 Foo。
public enum ProcessAppIdentifier {
    public static func extract(from commandPath: String) -> (name: String, bundlePath: String)? {
        guard !commandPath.isEmpty else { return nil }
        if let range = commandPath.range(of: ".app/") {
            let bundlePath = String(commandPath[commandPath.startIndex..<range.lowerBound]) + ".app"
            guard let name = bundleName(bundlePath) else { return nil }
            return (name, bundlePath)
        }
        // 可执行本身就是 .app 包（少见）：`/Applications/Foo.app`
        if commandPath.hasSuffix(".app"), let name = bundleName(commandPath) {
            return (name, commandPath)
        }
        return nil
    }

    private static func bundleName(_ bundlePath: String) -> String? {
        let last = (bundlePath as NSString).lastPathComponent
        guard last.hasSuffix(".app") else { return nil }
        let name = String(last.dropLast(4))
        return name.isEmpty ? nil : name
    }
}

// MARK: - 排序与筛选

public enum ProcessSortKey: String, Sendable, CaseIterable, Codable {
    case cpu
    case memory
    case name
    case app
    case pid
    case user
    case architecture

    public var displayName: String {
        switch self {
        case .cpu: return "CPU"
        case .memory: return "内存"
        case .name: return "名称"
        case .app: return "应用"
        case .pid: return "PID"
        case .user: return "用户"
        case .architecture: return "架构"
        }
    }
}

public struct ProcessFilter: Sendable, Equatable {
    public var searchText: String
    public var sortKey: ProcessSortKey
    public var ascending: Bool
    public var user: String?
    public var onlyOwnedByCurrentUser: Bool
    public var architecture: ProcessArchitecture?

    public init(searchText: String = "", sortKey: ProcessSortKey = .cpu, ascending: Bool = false, user: String? = nil, onlyOwnedByCurrentUser: Bool = false, architecture: ProcessArchitecture? = nil) {
        self.searchText = searchText
        self.sortKey = sortKey
        self.ascending = ascending
        self.user = user
        self.onlyOwnedByCurrentUser = onlyOwnedByCurrentUser
        self.architecture = architecture
    }

    /// 纯函数：过滤 + 排序（排序稳定：主键相同按 PID 升序）。
    public func apply(to samples: [ProcessSample]) -> [ProcessSample] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var filtered = samples.filter { sample in
            if let user, sample.user != user { return false }
            if onlyOwnedByCurrentUser && !sample.isOwnedByCurrentUser { return false }
            if let architecture, sample.architecture != architecture { return false }
            if query.isEmpty { return true }
            if sample.name.lowercased().contains(query) { return true }
            if let appName = sample.appName, appName.lowercased().contains(query) { return true }
            if String(sample.pid).contains(query) { return true }
            if sample.user.lowercased().contains(query) { return true }
            if sample.commandPath.lowercased().contains(query) { return true }
            if sample.architectureSummary.lowercased().contains(query) { return true }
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
            case .app:
                primary = lhs.appDisplayName.localizedCaseInsensitiveCompare(rhs.appDisplayName)
            case .pid:
                primary = lhs.pid == rhs.pid ? .orderedSame : (lhs.pid < rhs.pid ? .orderedAscending : .orderedDescending)
            case .user:
                primary = lhs.user.localizedCaseInsensitiveCompare(rhs.user)
            case .architecture:
                if lhs.architecture.sortRank == rhs.architecture.sortRank { primary = .orderedSame }
                else { primary = lhs.architecture.sortRank < rhs.architecture.sortRank ? .orderedAscending : .orderedDescending }
            }
            if primary == .orderedSame {
                return lhs.pid < rhs.pid
            }
            return ascending ? primary == .orderedAscending : primary == .orderedDescending
        }
        return filtered
    }
}

// MARK: - 轻量摘要（避免全量进程发布触发 SwiftUI 布局风暴）

public struct ProcessSummaryEntry: Identifiable, Codable, Sendable, Equatable, Hashable {
    public let id: Int32
    public let pid: Int32
    public let name: String
    public let cpuPercent: Double
    public let memoryBytes: UInt64
    public let architectureSummary: String

    public init(sample: ProcessSample) {
        self.id = sample.pid
        self.pid = sample.pid
        self.name = sample.name
        self.cpuPercent = sample.cpuPercent
        self.memoryBytes = sample.memoryBytes
        self.architectureSummary = sample.architectureSummary
    }
}

/// 进程采样摘要：仅含标量与 Top N，供状态栏/菜单栏/总览页使用。
/// 进程页不可见时可停止发布 `processes` 全量数组，只更新摘要。
public struct ProcessSummary: Codable, Sendable, Equatable {
    public let totalCount: Int
    public let currentUserCount: Int
    public let protectedCount: Int
    public let totalCPUPercent: Double
    /// 内存合计口径：优先 Physical Footprint，缺该值时用 RSS 兜底求和。
    /// 注意：这是「进程视角」合计，不是系统已用内存（共享页会重复计入）——
    /// 总览/菜单栏必须用 `ToolboxStore.systemMemoryUsedBytes`。
    public let totalMemoryBytes: UInt64
    public let totalFootprintBytes: UInt64
    public let architectureCounts: [String: Int]
    public let topCPU: [ProcessSummaryEntry]
    public let topMemory: [ProcessSummaryEntry]
    public let sampledAt: Date

    public static let empty = ProcessSummary(samples: [], sampledAt: Date(timeIntervalSince1970: 0))

    public init(samples: [ProcessSample], topLimit: Int = 5, sampledAt: Date = Date()) {
        self.totalCount = samples.count
        self.currentUserCount = samples.filter { $0.isOwnedByCurrentUser }.count
        self.protectedCount = samples.filter { $0.isProtected }.count
        self.totalCPUPercent = samples.reduce(0) { $0 + $1.cpuPercent }
        self.totalMemoryBytes = samples.reduce(0) { $0 &+ ($1.footprintBytes ?? $1.memoryBytes) }
        self.totalFootprintBytes = samples.reduce(0) { $0 &+ ($1.footprintBytes ?? 0) }
        var counts: [String: Int] = [:]
        for sample in samples {
            counts[sample.architecture.rawValue, default: 0] += 1
        }
        self.architectureCounts = counts
        let limit = max(0, topLimit)
        self.topCPU = samples
            .sorted { $0.cpuPercent == $1.cpuPercent ? $0.pid < $1.pid : $0.cpuPercent > $1.cpuPercent }
            .prefix(limit)
            .map(ProcessSummaryEntry.init(sample:))
        self.topMemory = samples
            .sorted { $0.memoryBytes == $1.memoryBytes ? $0.pid < $1.pid : $0.memoryBytes > $1.memoryBytes }
            .prefix(limit)
            .map(ProcessSummaryEntry.init(sample:))
        self.sampledAt = sampledAt
    }
}

// MARK: - 采样模式（遮挡/最小化/暂停降频）

public enum SamplingMode: String, Codable, Sendable, CaseIterable {
    /// 窗口可见：按设置间隔采样（0.5–30 s）。
    case foreground
    /// 窗口遮挡/最小化：10–30 s 降频。
    case background
    /// 暂停采样（屏幕熄灭/用户暂停/低电量策略）。
    case paused

    public var displayName: String {
        switch self {
        case .foreground: return "采样中"
        case .background: return "后台降频"
        case .paused: return "已暂停"
        }
    }

    public var isSampling: Bool { self != .paused }

    /// 实际采样间隔；`paused` 返回 nil。
    public func interval(foregroundInterval: TimeInterval) -> TimeInterval? {
        switch self {
        case .foreground:
            return min(max(foregroundInterval, 0.5), 30)
        case .background:
            return min(30, max(10, foregroundInterval * 5))
        case .paused:
            return nil
        }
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
