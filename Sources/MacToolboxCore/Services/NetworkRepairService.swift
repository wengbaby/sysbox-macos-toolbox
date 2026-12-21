// NetworkRepairService.swift — 网络修复（NR-02「TUN 退出后断网」一键修复 / NR-03 L1–L4 阶梯修复）
//
// 固定流程：只读检测 → 预确认（命令逐条公示）→ **一次**管理员授权批处理 → 收敛等待（可注入时钟）→ 6 层复测对比 → 审计（审计在 Store）。
//   * 检测阶段不写任何系统配置；命令只从 NR-01 白名单形状拼装（networksetup / ipconfig / route / dscacheutil / killall）。
//   * 用户取消授权 → 零变更、不留可回滚快照；批次失败 → 按写前快照回滚代理与 DNS，并如实报告回滚结果。
//   * 复测复用 ND-01 的同一套 6 层体检（`NetworkDiagnosticsService`），输出「修复前 vs 修复后」逐层对比。

import Foundation

// MARK: - 等级与动作

/// 修复风险等级：决定风险徽章文案、确认强度（L4 需输入确认词）与执行后的收敛等待时长。
public enum NetworkRepairLevel: String, Sendable, Codable, CaseIterable {
    case l1, l2, l3, l4

    public var displayName: String {
        switch self {
        case .l1: return "L1 轻量"
        case .l2: return "L2 专项"
        case .l3: return "L3 接口"
        case .l4: return "L4 服务"
        }
    }

    /// 断网影响（UI 风险徽章原文，分级不得串味）。
    public var riskText: String {
        switch self {
        case .l1: return "无中断"
        case .l2: return "极短（<1s）"
        case .l3: return "短断网 2–5s"
        case .l4: return "全网中断 3–10s"
        }
    }

    /// 执行后等待网络栈收敛的秒数（Batch2 验收：L1 0.5 / L2 0.8 / L3 2 / L4 3，全部可注入）。
    public var settleSeconds: TimeInterval {
        switch self {
        case .l1: return 0.5
        case .l2: return 0.8
        case .l3: return 2
        case .l4: return 3
        }
    }

    /// L4 需要醒目警告态确认面板（destructive + 输入确认词）。
    public var requiresCriticalWarning: Bool { self == .l4 }
}

/// 具体修复动作（4 级 6 个动作，对应 PRD NR-03 清单；L3 有两个入口：续租 DHCP 与网卡关→开）。
public enum NetworkRepairAction: String, Sendable, Codable, CaseIterable, Identifiable {
    case clearDeadProxy
    case flushDNSCache
    case tunnelExit
    case renewDHCP
    case restartNetworkService
    case restartNetworkStack

    public var id: String { rawValue }

    public var level: NetworkRepairLevel {
        switch self {
        case .clearDeadProxy, .flushDNSCache: return .l1
        case .tunnelExit: return .l2
        case .renewDHCP, .restartNetworkService: return .l3
        case .restartNetworkStack: return .l4
        }
    }

    /// 断网影响（卡片风险徽章原文）。
    public var riskText: String { level.riskText }

    public var title: String {
        switch self {
        case .clearDeadProxy: return "清理失效系统代理"
        case .flushDNSCache: return "刷新 DNS 缓存"
        case .tunnelExit: return "TUN 退出后断网一键修复"
        case .renewDHCP: return "续租 DHCP / 重置活跃网卡"
        case .restartNetworkService: return "重置网络服务（关闭 → 启用）"
        case .restartNetworkStack: return "重启系统网络服务"
        }
    }

    /// 适用场景（卡片副标题）。
    public var detail: String {
        switch self {
        case .clearDeadProxy: return "代理软件退出后浏览器报「连接被拒绝」，系统代理仍指向已关闭的本地端口。"
        case .flushDNSCache: return "域名解析陈旧、Fake-IP 缓存未过期。"
        case .tunnelExit: return "关闭 TUN / VPN 后彻底无法联网：残留系统代理 + Fake-IP DNS + 指向 utun 的分裂路由一起清理。"
        case .renewDHCP: return "拿到 169.254.x.x、Wi-Fi 连上但无网关 / ARP 僵死。"
        case .restartNetworkService: return "服务层重启：该服务的 DHCP 租约、路由与 DNS 绑定一起重建，比续租更彻底。"
        case .restartNetworkStack: return "休眠唤醒或 TUN 异常销毁后 SCDynamicStore 僵死，L1–L3 仍无法恢复。"
        }
    }

    /// 副作用（L3/L4 的确认面板必须逐条列出；L1 不得出现断网措辞）。
    public var sideEffects: [String] {
        switch self {
        case .clearDeadProxy, .flushDNSCache, .tunnelExit:
            return []
        case .renewDHCP:
            return ["续租期间当前网卡短暂断开（约 2–5 秒）", "下载、视频会议可能中断，结束后自动恢复"]
        case .restartNetworkService:
            return ["服务关闭/启用期间该网卡短暂断开（2–5 s）"]
        case .restartNetworkStack:
            return [
                "全部网络连接中断约 3–10 秒（含 SSH、下载、视频会议、VPN）",
                "configd 与 mDNSResponder 由 launchd 在 1–3 秒内自动拉起，无需手动操作",
                "结束后自动复测；若仍异常，建议排查物理路由器与系统设置"
            ]
        }
    }

    /// L4 的预确认需要用户输入确认词（`SBConfirmRequest.confirmCheckTitle`），其余动作返回 nil。
    public var confirmCheckTitle: String? {
        self == .restartNetworkStack ? "重启网络服务" : nil
    }

    /// 审计「动作」列文案。
    public var auditName: String {
        switch self {
        case .clearDeadProxy: return "清理失效系统代理"
        case .flushDNSCache: return "刷新 DNS 缓存"
        case .tunnelExit: return "TUN 退出后一键修复"
        case .renewDHCP: return "续租 DHCP"
        case .restartNetworkService: return "重置网络服务（关闭→启用）"
        case .restartNetworkStack: return "重启网络服务（configd / mDNSResponder）"
        }
    }

    /// 只有改代理的动作需要写前代理快照与回滚。
    public var needsProxySnapshot: Bool {
        self == .clearDeadProxy || self == .tunnelExit
    }

    /// 所有动作都是写操作，必须走管理员授权。
    public var requiresAdmin: Bool { true }
}

// MARK: - 依赖协议（只读检测 / 复测）

/// 代理读取（`ProxyService` 天然满足；测试注入假实现）。
public protocol NetworkRepairProxyReading: Sendable {
    func listServices() async throws -> [NetworkService]
    func readConfigurations(for services: [String]) async throws -> [String: ProxyConfiguration]
}

/// 网络状态读取（`NetworkInfoService` 天然满足）。
public protocol NetworkRepairNetworkReading: Sendable {
    func readDNSServers(for services: [String]) async throws -> [String: [String]]
    func routes() async -> [RouteEntry]
    func readInterfaces() -> [NetworkInterfaceInfo]
}

/// 修复前/后复测：复用 ND-01 的同一套 6 层体检（不做第二套判定）。
public protocol NetworkRepairDiagnosing: Sendable {
    func diagnose() async throws -> NetworkHealthReport
}

extension ProxyService: NetworkRepairProxyReading {}
extension NetworkInfoService: NetworkRepairNetworkReading {}

extension NetworkDiagnosticsService: NetworkRepairDiagnosing {
    public func diagnose() async throws -> NetworkHealthReport {
        try await run()
    }
}

// MARK: - 复测对比

/// 单层「修复前 → 修复后」变化。
public struct NetworkRepairLayerChange: Sendable, Equatable, Identifiable {
    public let layer: NetworkDiagnosticsLayer
    public let before: NetworkLayerStatus?
    public let after: NetworkLayerStatus?

    public var id: Int { layer.rawValue }
    public var changed: Bool { before != after }

    public init(layer: NetworkDiagnosticsLayer, before: NetworkLayerStatus?, after: NetworkLayerStatus?) {
        self.layer = layer
        self.before = before
        self.after = after
    }
}

/// 「修复前 vs 修复后」逐层对比（复测失败时 `failure` 非空，仍然可展示）。
public struct NetworkRepairComparison: Sendable, Equatable {
    public let rows: [NetworkRepairLayerChange]
    public let beforeOverall: NetworkHealthOverall?
    public let afterOverall: NetworkHealthOverall?
    public let beforeSummary: String?
    public let afterSummary: String?
    /// 复测失败原因（不是修复失败原因）。
    public let failure: String?

    public init(rows: [NetworkRepairLayerChange], beforeOverall: NetworkHealthOverall?, afterOverall: NetworkHealthOverall?,
                beforeSummary: String?, afterSummary: String?, failure: String?) {
        self.rows = rows
        self.beforeOverall = beforeOverall
        self.afterOverall = afterOverall
        self.beforeSummary = beforeSummary
        self.afterSummary = afterSummary
        self.failure = failure
    }

    public var healthyAfter: Bool? { afterOverall.map { $0 == .healthy } }
    public var changedLayers: [NetworkRepairLayerChange] { rows.filter(\.changed) }
}

/// 失败回滚结果（仅在批次非零退出 / 超时时出现）。
public struct NetworkRepairRollback: Sendable, Equatable {
    public let attempted: Bool
    public let succeeded: Bool
    public let detail: String

    public init(attempted: Bool, succeeded: Bool, detail: String) {
        self.attempted = attempted
        self.succeeded = succeeded
        self.detail = detail
    }
}

// MARK: - 方案与结果

/// 一次修复方案：只读检测产物。确认面板逐条公示 `preview`，执行时才用 `commands`。
public struct NetworkRepairPlan: Sendable, Equatable, Identifiable {
    public let id: UUID
    public let action: NetworkRepairAction
    public let commands: [PrivilegedCommand]
    public let preview: [String]
    public let notes: [String]
    public let affectedServices: [String]
    public let affectedInterfaces: [String]
    /// 仍在运行的代理 / VPN 客户端（提示用户先退出，否则修复后配置可能被立即重写）。
    public let conflictProcesses: [String]
    /// 写前代理快照（内存中；只在真正执行且授权通过后落盘，取消不留快照）。
    public let snapshot: ProxySnapshot?
    /// 被改写 DNS 的服务及其修复前 DNS（失败回滚用）。
    public let previousDNS: [String: [String]]
    /// 修复前 6 层体检（L2 一键修复会自动补采；其余动作由调用方传入）。
    public let beforeReport: NetworkHealthReport?
    /// 非空表示检测不充分、**禁止执行**（如读取系统代理配置失败）。
    public let blockedReason: String?

    public init(action: NetworkRepairAction,
                commands: [PrivilegedCommand],
                preview: [String],
                notes: [String] = [],
                affectedServices: [String] = [],
                affectedInterfaces: [String] = [],
                conflictProcesses: [String] = [],
                snapshot: ProxySnapshot? = nil,
                previousDNS: [String: [String]] = [:],
                beforeReport: NetworkHealthReport? = nil,
                blockedReason: String? = nil,
                id: UUID = UUID()) {
        self.id = id
        self.action = action
        self.commands = commands
        self.preview = preview
        self.notes = notes
        self.affectedServices = affectedServices
        self.affectedInterfaces = affectedInterfaces
        self.conflictProcesses = conflictProcesses
        self.snapshot = snapshot
        self.previousDNS = previousDNS
        self.beforeReport = beforeReport
        self.blockedReason = blockedReason
    }

    public var level: NetworkRepairLevel { action.level }
    public var riskText: String { action.level.riskText }
    public var sideEffects: [String] { action.sideEffects }
    public var isEmpty: Bool { commands.isEmpty }
    public var isBlocked: Bool { blockedReason != nil }

    /// 冲突提醒（无冲突时为 nil，UI 不显示该段）。
    public var conflictWarning: String? {
        guard !conflictProcesses.isEmpty else { return nil }
        return "检测到仍在运行的代理 / VPN 客户端（\(conflictProcesses.joined(separator: "、"))）：请先退出对应客户端，否则修复后的配置可能被立即重写。"
    }
}

/// 一次修复执行结果（审计与 UI 都从这里取值，服务本身不写审计）。
public struct NetworkRepairResult: Sendable, Equatable {
    public let action: NetworkRepairAction
    /// 修复命令是否执行成功（不代表网络已恢复，恢复看 `comparison`）。
    public let success: Bool
    /// 用户在系统授权框点了取消：未执行任何命令、未留快照。
    public let cancelled: Bool
    /// 因上一个修复仍在执行而被忽略（幂等）。
    public let busy: Bool
    public let executedCommands: [String]
    public let snapshotID: UUID?
    public let comparison: NetworkRepairComparison?
    public let rollback: NetworkRepairRollback?
    public let message: String
    public let detail: String?

    public init(action: NetworkRepairAction, success: Bool, cancelled: Bool, busy: Bool = false,
                executedCommands: [String] = [], snapshotID: UUID? = nil,
                comparison: NetworkRepairComparison? = nil, rollback: NetworkRepairRollback? = nil,
                message: String, detail: String? = nil) {
        self.action = action
        self.success = success
        self.cancelled = cancelled
        self.busy = busy
        self.executedCommands = executedCommands
        self.snapshotID = snapshotID
        self.comparison = comparison
        self.rollback = rollback
        self.message = message
        self.detail = detail
    }

    /// 网络是否已恢复（复测未完成时为 nil）。
    public var recovered: Bool? { comparison?.healthyAfter }

    /// 审计 detail：快照 ID + 命令明细（命令形状，不含凭据）+ 复测结论 + 回滚结果。
    public var auditDetail: String {
        var parts: [String] = []
        if let snapshotID { parts.append("写前快照 \(snapshotID.uuidString)") }
        if !executedCommands.isEmpty { parts.append("命令：\(executedCommands.joined(separator: " ; "))") }
        if let comparison {
            if let failure = comparison.failure {
                parts.append("复测失败：\(failure)")
            } else {
                let before = comparison.beforeOverall?.displayName ?? "未体检"
                let after = comparison.afterOverall?.displayName ?? "未体检"
                let changed = comparison.changedLayers.map { change -> String in
                    let from = change.before?.displayName ?? "—"
                    let to = change.after?.displayName ?? "—"
                    return "L\(change.layer.rawValue) \(from)→\(to)"
                }
                let separator = "、"
                let changeSuffix = changed.isEmpty ? "" : "（变化：\(changed.joined(separator: separator))）"
                parts.append("复测：\(before) → \(after)" + changeSuffix)
            }
        }
        if let rollback { parts.append("回滚：\(rollback.detail)") }
        if let detail { parts.append(detail) }
        return parts.joined(separator: " · ")
    }
}

// MARK: - 服务

public final class NetworkRepairService: @unchecked Sendable {
    private let executor: any SystemCommandExecuting
    private let proxy: any NetworkRepairProxyReading
    private let network: any NetworkRepairNetworkReading
    private let repository: ProxyRepository
    private let probe: any LocalPortProbing
    private let diagnoser: any NetworkRepairDiagnosing
    /// 收敛等待（生产为 Task.sleep；测试注入假时钟，零真实等待）。
    private let settle: @Sendable (TimeInterval) async -> Void
    /// 幂等闸门：修复进行中重复调用直接忽略。
    private let stateLock = NSLock()
    private var executing = false

    public init(executor: any SystemCommandExecuting = SafeProcessRunner.shared,
                repository: ProxyRepository = ProxyRepository(),
                proxy: (any NetworkRepairProxyReading)? = nil,
                network: (any NetworkRepairNetworkReading)? = nil,
                probe: any LocalPortProbing = LoopbackPortProbe(),
                diagnoser: (any NetworkRepairDiagnosing)? = nil,
                settle: (@Sendable (TimeInterval) async -> Void)? = nil) {
        let networkReader = network ?? NetworkInfoService(executor: executor)
        self.executor = executor
        self.repository = repository
        self.proxy = proxy ?? ProxyService(executor: executor, repository: repository)
        self.network = networkReader
        self.probe = probe
        self.diagnoser = diagnoser ?? NetworkDiagnosticsService(executor: executor)
        self.settle = settle ?? { seconds in
            guard seconds > 0 else { return }
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
        }
    }

    /// 仍在运行、会与修复打架的代理 / VPN 客户端进程名（与 ND-01 的 L2 判定同一份名单，避免两处漂移）。
    private static var conflictMarkers: [String] { NetworkDiagnosticsService.proxyCoreProcessNames }

    // MARK: 只读检测

    /// 生成修复方案（不写任何系统配置）。`blockedReason` 非空表示检测失败、禁止执行。
    /// - Parameter before: 修复前 6 层体检报告；`.tunnelExit` 未传时会自动补采一次（供「修复前 vs 修复后」对比）。
    public func inspect(_ action: NetworkRepairAction, before: NetworkHealthReport? = nil) async -> NetworkRepairPlan {
        var commands: [PrivilegedCommand] = []
        var preview: [String] = []
        var notes: [String] = []
        var servicesAffected: [String] = []
        var interfaces: [String] = []
        var conflicts: [String] = []
        var snapshot: ProxySnapshot?
        var previousDNS: [String: [String]] = [:]

        // 只有需要服务名的动作才读服务列表（代理类动作 + 网卡关→开）；代理配置仅代理类动作需要。
        let needsProxyWork = action.needsProxySnapshot
        let needsServices = needsProxyWork || action == .restartNetworkService
        var services: [String] = []
        var configurations: [String: ProxyConfiguration] = [:]
        if needsServices {
            do {
                services = try await proxy.listServices().filter(\.isEnabled).map(\.name)
            } catch {
                return NetworkRepairPlan(action: action, commands: [], preview: [],
                                         notes: ["读取网络服务列表失败"],
                                         blockedReason: "读取网络服务列表失败：\(InputValidator.sanitizeForLog(error.localizedDescription, maxLength: 120))")
            }
        }
        if needsProxyWork, !services.isEmpty {
            // 预读代理配置：失败即中止（与 ProxyService 预读失败口径一致），零写入。
            do {
                configurations = try await proxy.readConfigurations(for: services)
            } catch {
                return NetworkRepairPlan(action: action, commands: [], preview: [],
                                         notes: ["读取系统代理配置失败，已中止（未做任何修改）"],
                                         blockedReason: "读取系统代理配置失败，已中止（未做任何修改）：\(InputValidator.sanitizeForLog(error.localizedDescription, maxLength: 140))")
            }
        }

        switch action {
        case .flushDNSCache:
            appendDNSFlush(into: &commands, preview: &preview)

        case .clearDeadProxy:
            conflicts = await runningConflictClients()
            let dead = await servicesWithDeadProxy(services: services, configurations: configurations)
            servicesAffected = dead
            for service in dead {
                let addresses = deadAddresses(configurations[service] ?? .direct)
                notes.append("\(service)：系统代理指向不可达端点 \(addresses.joined(separator: "、"))")
                appendProxyClear(service: service, into: &commands, preview: &preview)
            }
            if dead.isEmpty { notes.append("未检测到指向不可达端点的系统代理，无需清理。") }

        case .tunnelExit:
            conflicts = await runningConflictClients()
            // 1) 失效系统代理 → 清空受影响服务（只含命中的服务，未命中的不出现）
            let deadProxies = await servicesWithDeadProxy(services: services, configurations: configurations)
            for service in deadProxies {
                notes.append("\(service)：系统代理指向不可达端点 \(deadAddresses(configurations[service] ?? .direct).joined(separator: "、"))")
                appendProxyClear(service: service, into: &commands, preview: &preview)
            }
            // 2) Fake-IP / 回环 DNS → 恢复 DHCP 自动 DNS（记录修复前值供回滚）
            let brokenDNS = services.isEmpty ? [] : await brokenDNSServices(services)
            for service in brokenDNS {
                let servers = (try? await network.readDNSServers(for: [service]))?[service] ?? []
                previousDNS[service] = servers
                notes.append("\(service)：DNS 为 \(servers.joined(separator: "、"))（Fake-IP / 本地回环），恢复为 DHCP 自动 DNS")
                if let args = try? ProxyCommandBuilder.dnsArguments(servers: [], service: service) {
                    commands.append(PrivilegedCommand(tool: .networksetup, arguments: args))
                    preview.append(Self.render(tool: .networksetup, arguments: args))
                }
            }
            // 3) 指向 utun 的残留分裂 / 默认路由 → 按白名单删除（允许失败：路由可能已被内核回收）
            for route in await residualTunnelRoutes() {
                let args = routeArguments(route)
                guard !args.isEmpty else { continue }
                notes.append("残留路由：\(route.destination) → \(route.interfaceName)")
                commands.append(PrivilegedCommand(tool: .route, arguments: args, allowsFailure: true))
                preview.append(Self.render(tool: .route, arguments: args) + "（允许失败）")
            }
            servicesAffected = Array(Set(deadProxies + brokenDNS)).sorted()
            if commands.isEmpty {
                notes.append("未检测到残留代理 / Fake-IP DNS / utun 路由；仅执行 DNS 缓存刷新。")
            }
            // 4) 固定收尾：刷 DNS 缓存（NR-02 批次最后两步）
            appendDNSFlush(into: &commands, preview: &preview)

        case .restartNetworkService:
            // 服务层重置：每个启用服务「关 → 开」成对下发，同属一个批次（一条 `networksetup` 命令一条 PrivilegedCommand）。
            for service in services {
                let off = ["-setnetworkserviceenabled", service, "off"]
                let on = ["-setnetworkserviceenabled", service, "on"]
                commands.append(PrivilegedCommand(tool: .networksetup, arguments: off))
                commands.append(PrivilegedCommand(tool: .networksetup, arguments: on))
                preview.append(Self.render(tool: .networksetup, arguments: off))
                preview.append(Self.render(tool: .networksetup, arguments: on))
            }
            servicesAffected = services
            if services.isEmpty { notes.append("没有启用的网络服务，无可重置项。") }

        case .renewDHCP:
            interfaces = activePhysicalInterfaces()
            for interface in interfaces {
                let args = ["set", interface, "DHCP"]
                commands.append(PrivilegedCommand(tool: .ipconfig, arguments: args))
                preview.append(Self.render(tool: .ipconfig, arguments: args))
            }
            if interfaces.isEmpty { notes.append("未找到活跃的物理网卡（en0–en99），无可续租接口。") }

        case .restartNetworkStack:
            // 严格三命令且顺序固定：configd → mDNSResponder → flushcache。
            // configd 必须存在，失败要暴露（allowsFailure = false）；mDNSResponder 在精简系统可能缺失。
            let configd = ["-TERM", "configd"]
            let mdns = ["-TERM", "mDNSResponder"]
            commands.append(PrivilegedCommand(tool: .killall, arguments: configd))
            commands.append(PrivilegedCommand(tool: .killall, arguments: mdns, allowsFailure: true))
            commands.append(PrivilegedCommand(tool: .dscacheutil, arguments: ["-flushcache"]))
            preview.append(Self.render(tool: .killall, arguments: configd))
            preview.append(Self.render(tool: .killall, arguments: mdns) + "（允许失败）")
            preview.append(Self.render(tool: .dscacheutil, arguments: ["-flushcache"]))
            notes.append("configd / mDNSResponder 由 launchd 在 1–3 秒内自动拉起，无需手动操作。")
        }

        // 写前代理快照（内存）：只在真要改代理且读到配置时准备，落盘留到「授权通过」之后。
        if needsProxyWork, !servicesAffected.isEmpty, !configurations.isEmpty {
            let beforeConfigs = configurations.filter { servicesAffected.contains($0.key) }
            if !beforeConfigs.isEmpty {
                snapshot = ProxySnapshot(
                    reason: "网络修复前快照（\(action.title)）",
                    services: beforeConfigs.keys.sorted(),
                    configurations: beforeConfigs
                )
            }
        }

        // 修复前体检：L2 一键修复必须有「修复前」可比（B4）。其余动作由调用方传入，避免每次开卡片都跑 6 层。
        var baseline = before
        if baseline == nil, action == .tunnelExit {
            baseline = try? await diagnoser.diagnose()
        }

        return NetworkRepairPlan(
            action: action,
            commands: commands,
            preview: preview,
            notes: notes,
            affectedServices: servicesAffected,
            affectedInterfaces: interfaces,
            conflictProcesses: conflicts,
            snapshot: snapshot,
            previousDNS: previousDNS,
            beforeReport: baseline,
            blockedReason: nil
        )
    }

    // MARK: 执行

    /// 执行方案：一次管理员授权批处理 → 收敛等待 → 6 层复测 → 对比。失败时按写前快照回滚代理与 DNS。
    public func execute(_ plan: NetworkRepairPlan) async -> NetworkRepairResult {
        if let blockedReason = plan.blockedReason {
            return NetworkRepairResult(action: plan.action, success: false, cancelled: false,
                                       message: "修复条件不满足，已中止", detail: blockedReason)
        }
        guard !plan.commands.isEmpty else {
            return NetworkRepairResult(action: plan.action, success: true, cancelled: false,
                                       message: "没有需要执行的修复步骤", detail: plan.notes.joined(separator: " · "))
        }
        guard beginExecution() else {
            return NetworkRepairResult(action: plan.action, success: false, cancelled: false, busy: true,
                                       message: "上一次修复仍在进行，已忽略重复点击")
        }
        defer { endExecution() }

        // 1) 单次提权批处理
        var batchFailure: String?
        do {
            let batch = try await executor.runPrivilegedBatch(plan.commands, timeout: 60)
            if batch.timedOut {
                batchFailure = "系统命令执行超时（可能已部分生效）"
            } else if batch.exitCode != 0 || NetworksetupOutputParser.isErrorOutput(batch.combinedOutput) {
                batchFailure = "修复命令执行失败（退出码 \(batch.exitCode)）：\(InputValidator.sanitizeForLog(batch.combinedOutput, maxLength: 160))"
            }
        } catch let error as CommandError {
            if case .authorizationCancelled = error {
                // 取消：零变更，且**不落快照**（口径：取消后 loadSnapshots 数量不变）。
                return NetworkRepairResult(action: plan.action, success: false, cancelled: true,
                                           message: "已取消管理员授权，未修改任何系统设置",
                                           detail: "未执行任何命令。")
            }
            batchFailure = "修复失败：\(error.localizedDescription)"
        } catch {
            batchFailure = "修复失败：\(InputValidator.sanitizeForLog(error.localizedDescription, maxLength: 160))"
        }

        // 2) 授权已通过（无论成败）：写前快照落盘，保证可回滚。
        var snapshotID: UUID?
        if let snapshot = plan.snapshot {
            if repository.appendSnapshot(snapshot) {
                snapshotID = snapshot.id
            }
        }

        // 3) 失败回滚：代理回写修复前配置 + DNS 回写修复前值（同一批次）。
        var rollback: NetworkRepairRollback?
        if let batchFailure {
            rollback = await rollbackIfNeeded(plan)
            // 失败也复测（B4：不得因为修复失败就跳过复测）。
            let comparison = await recheck(before: plan.beforeReport)
            var message = batchFailure
            if let rollback {
                message += rollback.succeeded ? "；已按写前快照回滚到修复前配置" : "；回滚未完成，请手动检查代理与 DNS 设置"
            }
            // 失败也要给下一步（NR-03.10：不得静默停在「失败」）。
            message += "；网络未恢复，建议排查物理路由器 / 系统设置，或改用更重的修复等级"
            if plan.action != .restartNetworkStack {
                message += "（可先试「重启系统网络服务」）"
            }
            return NetworkRepairResult(action: plan.action, success: false, cancelled: false,
                                       executedCommands: plan.preview, snapshotID: snapshotID,
                                       comparison: comparison, rollback: rollback,
                                       message: message,
                                       detail: comparison.failure ?? comparison.afterSummary)
        }

        // 4) 收敛等待（可注入时钟）+ 复测
        await settle(plan.action.level.settleSeconds)
        let comparison = await recheck(before: plan.beforeReport)
        let recovered = comparison.healthyAfter ?? false
        let message: String
        if recovered {
            message = "已恢复上网"
        } else if let failure = comparison.failure {
            message = "修复命令已执行，但复测未能完成：\(failure)"
        } else {
            message = plan.action.level == .l1
                ? "修复命令已执行，但仍未恢复，建议继续上一级修复"
                : "仍异常，建议排查物理路由器 / 系统设置"
        }
        return NetworkRepairResult(action: plan.action, success: true, cancelled: false,
                                   executedCommands: plan.preview, snapshotID: snapshotID,
                                   comparison: comparison, rollback: nil,
                                   message: message, detail: comparison.afterSummary)
    }

    // MARK: 幂等闸门

    private func beginExecution() -> Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        if executing { return false }
        executing = true
        return true
    }

    private func endExecution() {
        stateLock.lock()
        executing = false
        stateLock.unlock()
    }

    // MARK: 回滚与复测

    /// 批次失败后的回滚：代理写回修复前配置 + 被改写的 DNS 写回修复前值 + 刷缓存。返回可展示结论。
    private func rollbackIfNeeded(_ plan: NetworkRepairPlan) async -> NetworkRepairRollback? {
        var commands: [PrivilegedCommand] = []
        // 网卡关→开失败：必须把服务重新启用，否则会留下「网卡被关闭」的断网状态（幂等，允许失败）。
        if plan.action == .restartNetworkService {
            for service in plan.affectedServices {
                commands.append(PrivilegedCommand(tool: .networksetup,
                                                  arguments: ["-setnetworkserviceenabled", service, "on"],
                                                  allowsFailure: true))
            }
        }
        if let snapshot = plan.snapshot {
            for service in snapshot.services {
                guard let config = snapshot.configurations[service],
                      let argsList = try? ProxyCommandBuilder.commands(for: config, service: service) else { continue }
                for args in argsList { commands.append(PrivilegedCommand(tool: .networksetup, arguments: args)) }
            }
        }
        for (service, servers) in plan.previousDNS.sorted(by: { $0.key < $1.key }) {
            guard let args = try? ProxyCommandBuilder.dnsArguments(servers: servers, service: service) else { continue }
            commands.append(PrivilegedCommand(tool: .networksetup, arguments: args))
        }
        guard !commands.isEmpty else { return nil }
        if plan.action != .restartNetworkService {
            commands.append(PrivilegedCommand(tool: .dscacheutil, arguments: ["-flushcache"]))
        }
        // 文案按动作区分：网卡关→开失败时用户看到的是「服务是否已重新启用」，不是代理/DNS。
        let isServiceRestart = plan.action == .restartNetworkService
        let manualHint = isServiceRestart ? "请手动在「系统设置 → 网络」确认该服务已启用" : "请手动检查代理与 DNS 设置"
        let successDetail = isServiceRestart ? "已重新启用 \(plan.affectedServices.count) 个网络服务" : "已回滚 \(commands.count) 条命令"
        do {
            let result = try await executor.runPrivilegedBatch(commands, timeout: 60)
            if result.timedOut {
                return NetworkRepairRollback(attempted: true, succeeded: false, detail: "回滚命令超时，\(manualHint)")
            }
            if result.exitCode != 0 || NetworksetupOutputParser.isErrorOutput(result.combinedOutput) {
                return NetworkRepairRollback(attempted: true, succeeded: false,
                                             detail: "回滚命令失败，\(manualHint)：\(InputValidator.sanitizeForLog(result.combinedOutput, maxLength: 140))")
            }
            return NetworkRepairRollback(attempted: true, succeeded: true, detail: successDetail)
        } catch {
            return NetworkRepairRollback(attempted: true, succeeded: false,
                                         detail: "回滚未执行（\(InputValidator.sanitizeForLog(error.localizedDescription, maxLength: 120))），\(manualHint)")
        }
    }

    private func recheck(before: NetworkHealthReport?) async -> NetworkRepairComparison {
        do {
            let after = try await diagnoser.diagnose()
            return Self.compare(before: before, after: after, failure: nil)
        } catch {
            return Self.compare(before: before, after: nil,
                                failure: InputValidator.sanitizeForLog(error.localizedDescription, maxLength: 160))
        }
    }

    /// 纯函数：把两份 6 层报告拼成逐层对比（任一侧缺层时该侧为 nil）。
    static func compare(before: NetworkHealthReport?, after: NetworkHealthReport?, failure: String?) -> NetworkRepairComparison {
        let rows = NetworkDiagnosticsLayer.allCases.map { layer in
            NetworkRepairLayerChange(layer: layer,
                                     before: before?.layer(layer)?.status,
                                     after: after?.layer(layer)?.status)
        }
        return NetworkRepairComparison(rows: rows,
                                       beforeOverall: before?.overall,
                                       afterOverall: after?.overall,
                                       beforeSummary: before?.summary,
                                       afterSummary: after?.summary,
                                       failure: failure)
    }

    // MARK: 检测细节

    /// 仍在运行的代理 / VPN 客户端（只读 `ps`，只回传命中的进程名）。
    private func runningConflictClients() async -> [String] {
        guard let result = try? await executor.run(.ps, ["-Ao", "comm="], timeout: 5), result.succeeded else { return [] }
        var hits = Set<String>()
        for line in result.stdout.split(whereSeparator: \.isNewline) {
            let path = line.trimmingCharacters(in: .whitespaces)
            let name = path.split(separator: "/").last.map(String.init) ?? path
            guard !name.isEmpty else { continue }
            let lower = name.lowercased()
            if Self.conflictMarkers.contains(where: { lower.contains($0) }) { hits.insert(name) }
        }
        return hits.sorted()
    }

    /// 启用了代理且端点不可达（本地端口已关闭 / 无响应）的服务。
    private func servicesWithDeadProxy(services: [String], configurations: [String: ProxyConfiguration]) async -> [String] {
        var result: [String] = []
        for service in services {
            guard let config = configurations[service], !config.isDirect else { continue }
            var dead = false
            for endpoint in [config.http, config.https, config.socks] where endpoint.enabled {
                guard endpoint.isValidWhenEnabled else { continue }
                if await !probe.isReachable(host: endpoint.host, port: endpoint.port, timeoutMs: 300) { dead = true }
            }
            if dead { result.append(service) }
        }
        return result
    }

    private func deadAddresses(_ config: ProxyConfiguration) -> [String] {
        [config.http, config.https, config.socks]
            .filter { $0.enabled && $0.isValidWhenEnabled }
            .map(\.displayAddress)
    }

    /// Fake-IP（198.18.0.0/15）或本地回环 DNS —— 代理退出后必然解析失败。
    private func brokenDNSServices(_ services: [String]) async -> [String] {
        guard !services.isEmpty, let servers = try? await network.readDNSServers(for: services) else { return [] }
        return services.filter { Self.isFakeOrLoopbackDNS(servers[$0] ?? []) }
    }

    static func isFakeOrLoopbackDNS(_ servers: [String]) -> Bool {
        servers.contains { server in
            server == "127.0.0.1" || server == "::1" || server.hasPrefix("198.18.") || server.hasPrefix("198.19.")
        }
    }

    /// 指向 utun 的残留分裂路由与默认路由（只取 NR-01 白名单允许删除的形状）。
    private func residualTunnelRoutes() async -> [RouteEntry] {
        let routes = await network.routes()
        return routes.filter { route in
            guard InputValidator.isValidTunnelInterface(route.interfaceName) else { return false }
            if route.isDefault { return true }
            return InputValidator.repairRouteCIDRs.contains(route.destination)
        }
    }

    private func routeArguments(_ route: RouteEntry) -> [String] {
        guard InputValidator.isValidTunnelInterface(route.interfaceName) else { return [] }
        if route.isDefault { return ["-n", "delete", "default", "-interface", route.interfaceName] }
        guard InputValidator.repairRouteCIDRs.contains(route.destination) else { return [] }
        return ["-n", "delete", "-net", route.destination, "-interface", route.interfaceName]
    }

    /// 活跃物理网卡（`en0`–`en99`，排除 loopback / 虚拟网卡）。
    private func activePhysicalInterfaces() -> [String] {
        network.readInterfaces()
            .filter { iface in
                !iface.isLoopback && !iface.isVirtual && iface.isUp
                    && InputValidator.isValidBSDDevice(iface.name)
            }
            .map(\.name)
    }

    private func appendProxyClear(service: String, into commands: inout [PrivilegedCommand], preview: inout [String]) {
        guard let argsList = try? ProxyCommandBuilder.commands(for: .direct, service: service) else { return }
        for args in argsList {
            commands.append(PrivilegedCommand(tool: .networksetup, arguments: args))
            preview.append(Self.render(tool: .networksetup, arguments: args))
        }
    }

    /// 固定收尾两步：`dscacheutil -flushcache` + `killall -HUP mDNSResponder`。
    private func appendDNSFlush(into commands: inout [PrivilegedCommand], preview: inout [String]) {
        let flush = ["-flushcache"]
        commands.append(PrivilegedCommand(tool: .dscacheutil, arguments: flush))
        preview.append(Self.render(tool: .dscacheutil, arguments: flush))
        let hup = ["-HUP", "mDNSResponder"]
        commands.append(PrivilegedCommand(tool: .killall, arguments: hup, allowsFailure: true))
        preview.append(Self.render(tool: .killall, arguments: hup) + "（允许失败）")
    }

    /// 命令预览：可读的等价命令行（服务名含空格时加引号）。不含任何凭据。
    static func render(tool: SystemTool, arguments: [String]) -> String {
        let name = tool.rawValue.split(separator: "/").last.map(String.init) ?? tool.rawValue
        let rendered = arguments.map { arg -> String in
            arg.contains(" ") ? "\"\(arg)\"" : arg
        }
        return ([name] + rendered).joined(separator: " ")
    }
}
