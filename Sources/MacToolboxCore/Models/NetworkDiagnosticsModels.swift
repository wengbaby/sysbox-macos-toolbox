import Foundation

// MARK: - ND-01：6 层网络体检模型

/// 三层健康判定：一层一个结论。
public enum NetworkLayerStatus: String, Codable, Sendable, CaseIterable {
    case ok
    case warning
    case critical
    case skipped

    public var displayName: String {
        switch self {
        case .ok: return "正常"
        case .warning: return "告警"
        case .critical: return "异常"
        case .skipped: return "未执行"
        }
    }
}

/// 6 层体检维度（PRD ND-01），`rawValue` 即层号。
public enum NetworkDiagnosticsLayer: Int, Codable, Sendable, CaseIterable {
    case interfaceAndAddress = 1
    case routeAndTunnel = 2
    case proxyChain = 3
    case dns = 4
    case gatewayAndHTTPS = 5
    case rootCause = 6

    public var displayName: String {
        switch self {
        case .interfaceAndAddress: return "L1 接口与 IP"
        case .routeAndTunnel: return "L2 路由与 TUN 残留"
        case .proxyChain: return "L3 系统代理链"
        case .dns: return "L4 DNS 双通道"
        case .gatewayAndHTTPS: return "L5 网关与 HTTPS"
        case .rootCause: return "L6 根因汇总"
        }
    }
}

public enum NetworkHealthOverall: String, Codable, Sendable, CaseIterable {
    case healthy
    case degraded
    case offline

    public var displayName: String {
        switch self {
        case .healthy: return "正常"
        case .degraded: return "部分异常"
        case .offline: return "已断网"
        }
    }
}

/// 已确诊的根因（按置信度从高到低排列）。
public enum NetworkRootCause: String, Codable, Sendable, CaseIterable {
    case deadProxy
    case fakeIPDNSResidue
    case orphanTunnelRoute
    case physicalOffline
    case httpsBlocked
    case healthy

    public var displayName: String {
        switch self {
        case .deadProxy: return "死代理阻断"
        case .fakeIPDNSResidue: return "TUN 退出后 Fake-IP DNS 残留"
        case .orphanTunnelRoute: return "TUN 退出后残留路由"
        case .physicalOffline: return "物理/外网断连"
        case .httpsBlocked: return "HTTPS 通道异常"
        case .healthy: return "网络正常"
        }
    }
}

/// 推荐修复动作（对应 PRD NR-03 的分层修复按钮）。
public enum NetworkRepairSuggestion: String, Codable, Sendable, CaseIterable {
    case clearDeadProxy
    case restoreDHCPDNS
    case flushDNSCache
    case tunExitRepair
    case renewDHCP
    case resetActiveInterface
    case restartNetworkServices

    public var displayName: String {
        switch self {
        case .clearDeadProxy: return "清理失效系统代理"
        case .restoreDHCPDNS: return "恢复 DHCP 自动 DNS"
        case .flushDNSCache: return "刷新 DNS 缓存"
        case .tunExitRepair: return "一键修复 TUN 退出后断网"
        case .renewDHCP: return "续租 DHCP"
        case .resetActiveInterface: return "重置活跃网卡"
        case .restartNetworkServices: return "重启网络服务"
        }
    }
}

/// 单层结论。
public struct NetworkLayerResult: Identifiable, Codable, Sendable, Equatable {
    public let layer: NetworkDiagnosticsLayer
    public let status: NetworkLayerStatus
    public let summary: String
    public let details: [String]
    public let durationMs: Double

    public var id: Int { layer.rawValue }

    /// 验收矩阵把层级结论称为 `level`，与 `status` 同义。
    public var level: NetworkLayerStatus { status }

    public init(layer: NetworkDiagnosticsLayer, status: NetworkLayerStatus, summary: String, details: [String] = [], durationMs: Double = 0) {
        self.layer = layer
        self.status = status
        self.summary = summary
        self.details = details
        self.durationMs = durationMs
    }
}

/// 6 层体检报告：UI 直接绑定，报告导出（ND-04）直接取字段。
public struct NetworkHealthReport: Sendable, Equatable {
    public let generatedAt: Date
    public let overall: NetworkHealthOverall
    public let layers: [NetworkLayerResult]
    public let rootCauses: [NetworkRootCause]
    public let summary: String
    public let recommendations: [NetworkRepairSuggestion]
    public let durationMs: Double

    public init(
        generatedAt: Date = Date(),
        overall: NetworkHealthOverall,
        layers: [NetworkLayerResult],
        rootCauses: [NetworkRootCause],
        summary: String,
        recommendations: [NetworkRepairSuggestion],
        durationMs: Double = 0
    ) {
        self.generatedAt = generatedAt
        self.overall = overall
        self.layers = layers
        self.rootCauses = rootCauses
        self.summary = summary
        self.recommendations = recommendations
        self.durationMs = durationMs
    }

    public func layer(_ layer: NetworkDiagnosticsLayer) -> NetworkLayerResult? {
        layers.first { $0.layer == layer }
    }

    /// 验收矩阵的字段名（`ND-01.13`）；空数组即「无需修复」，对应矩阵 ① 的 nil。
    public var recommendedRepair: [NetworkRepairSuggestion] { recommendations }
}

// MARK: - 采集到的事实（纯数据，可手工构造 → 故障矩阵可 mock）

/// 指向本机代理端点的探活结果。
public struct LocalPortProbe: Sendable, Equatable {
    public let service: String
    public let host: String
    public let port: Int
    public let reachable: Bool

    public init(service: String, host: String, port: Int, reachable: Bool) {
        self.service = service
        self.host = host
        self.port = port
        self.reachable = reachable
    }

    public var endpoint: String { "\(host):\(port)" }
}

/// 一次域名解析的结果（系统解析或指定上游 DNS）。
public struct ResolutionProbe: Sendable, Equatable {
    public let label: String
    public let domain: String
    public let addresses: [String]
    public let message: String?
    public let durationMs: Double

    public init(label: String, domain: String, addresses: [String], message: String? = nil, durationMs: Double = 0) {
        self.label = label
        self.domain = domain
        self.addresses = addresses
        self.message = message
        self.durationMs = durationMs
    }

    public var succeeded: Bool { !addresses.isEmpty }
    /// 返回了 Fake-IP 段地址（`198.18.0.0/15`）。
    public var isFakeIP: Bool { addresses.contains { InputValidator.isFakeIPAddress($0) } }
}

/// 一次 HTTPS 探测结果（直连 / 跟随系统代理）。
public struct HTTPSProbe: Sendable, Equatable {
    public let label: String
    public let url: String
    public let success: Bool
    public let latencyMs: Double?
    public let message: String?

    public init(label: String, url: String, success: Bool, latencyMs: Double? = nil, message: String? = nil) {
        self.label = label
        self.url = url
        self.success = success
        self.latencyMs = latencyMs
        self.message = message
    }
}

/// ND-01 的全部输入事实。`NetworkHealthEvaluator` 只读它，因此 5 类故障场景可直接构造。
public struct NetworkDiagnosticsFacts: Sendable, Equatable {
    public var interfaces: [NetworkInterfaceInfo]
    public var defaultRoute: DefaultRouteInfo?
    public var routes: [RouteEntry]
    public var localProxyProbes: [LocalPortProbe]
    /// 是否有网络服务的系统代理处于开启状态（HTTP/HTTPS/SOCKS/PAC/WPAD 任一）。
    public var systemProxyEnabled: Bool
    public var dnsResolvers: [DNSResolverInfo]
    public var systemResolution: ResolutionProbe?
    public var directDNSProbes: [ResolutionProbe]
    public var gatewayPing: PingResult?
    public var publicIPPing: PingResult?
    public var directHTTPS: HTTPSProbe?
    public var proxiedHTTPS: HTTPSProbe?
    public var proxyCoreProcesses: [String]

    public init(
        interfaces: [NetworkInterfaceInfo] = [],
        defaultRoute: DefaultRouteInfo? = nil,
        routes: [RouteEntry] = [],
        localProxyProbes: [LocalPortProbe] = [],
        systemProxyEnabled: Bool = false,
        dnsResolvers: [DNSResolverInfo] = [],
        systemResolution: ResolutionProbe? = nil,
        directDNSProbes: [ResolutionProbe] = [],
        gatewayPing: PingResult? = nil,
        publicIPPing: PingResult? = nil,
        directHTTPS: HTTPSProbe? = nil,
        proxiedHTTPS: HTTPSProbe? = nil,
        proxyCoreProcesses: [String] = []
    ) {
        self.interfaces = interfaces
        self.defaultRoute = defaultRoute
        self.routes = routes
        self.localProxyProbes = localProxyProbes
        self.systemProxyEnabled = systemProxyEnabled
        self.dnsResolvers = dnsResolvers
        self.systemResolution = systemResolution
        self.directDNSProbes = directDNSProbes
        self.gatewayPing = gatewayPing
        self.publicIPPing = publicIPPing
        self.directHTTPS = directHTTPS
        self.proxiedHTTPS = proxiedHTTPS
        self.proxyCoreProcesses = proxyCoreProcesses
    }
}
