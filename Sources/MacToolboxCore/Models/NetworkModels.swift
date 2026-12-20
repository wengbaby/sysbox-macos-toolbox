import Foundation

// MARK: - 接口

public struct IPv4AddressInfo: Codable, Sendable, Equatable, Hashable {
    public let address: String
    public let netmask: String

    public init(address: String, netmask: String) {
        self.address = address
        self.netmask = netmask
    }
}

public struct IPv6AddressInfo: Codable, Sendable, Equatable, Hashable {
    public let address: String
    public let prefixLength: Int?

    public init(address: String, prefixLength: Int? = nil) {
        self.address = address
        self.prefixLength = prefixLength
    }
}

public struct NetworkInterfaceInfo: Identifiable, Codable, Sendable, Equatable {
    public var id: String { name }
    public let name: String
    public var isUp: Bool
    public var isRunning: Bool
    public var isLoopback: Bool
    public var isVirtual: Bool
    public var macAddress: String?
    public var ipv4Addresses: [IPv4AddressInfo]
    public var ipv6Addresses: [IPv6AddressInfo]
    public var mtu: Int?
    public var typeDescription: String
    public var isDefaultRouteInterface: Bool

    public init(name: String, isUp: Bool, isRunning: Bool, isLoopback: Bool, isVirtual: Bool, macAddress: String? = nil, ipv4Addresses: [IPv4AddressInfo] = [], ipv6Addresses: [IPv6AddressInfo] = [], mtu: Int? = nil, typeDescription: String = "", isDefaultRouteInterface: Bool = false) {
        self.name = name
        self.isUp = isUp
        self.isRunning = isRunning
        self.isLoopback = isLoopback
        self.isVirtual = isVirtual
        self.macAddress = macAddress
        self.ipv4Addresses = ipv4Addresses
        self.ipv6Addresses = ipv6Addresses
        self.mtu = mtu
        self.typeDescription = typeDescription
        self.isDefaultRouteInterface = isDefaultRouteInterface
    }

    public var primaryIPv4: String? { ipv4Addresses.first?.address }

    public var displayAddress: String {
        if let v4 = ipv4Addresses.first { return v4.address }
        if let v6 = ipv6Addresses.first { return v6.address }
        return isUp ? "无 IP 地址" : "未启用"
    }

    /// 纯系统内部接口（默认折叠）。
    public var isInternal: Bool {
        let prefixes = ["lo", "awdl", "llw", "anpi", "gif", "stf"]
        return isLoopback || prefixes.contains(where: { name == $0 || name.hasPrefix($0) })
    }

    public static func typeDescription(for name: String) -> String {
        if name.hasPrefix("lo") { return "回环" }
        if name.hasPrefix("en") { return "以太网 / Wi-Fi" }
        if name.hasPrefix("utun") { return "VPN 隧道" }
        if name.hasPrefix("awdl") || name.hasPrefix("llw") { return "Apple 无线直连" }
        if name.hasPrefix("bridge") { return "网桥" }
        if name.hasPrefix("anpi") { return "Apple 网络 PCI" }
        if name.hasPrefix("ppp") { return "PPP" }
        if name.hasPrefix("ap") { return "热点接口" }
        if name.hasPrefix("vmenet") || name.hasPrefix("feth") { return "虚拟网卡" }
        return "其他接口"
    }
}

// MARK: - 路由

public struct DefaultRouteInfo: Codable, Sendable, Equatable {
    public let gateway: String
    public let interfaceName: String
    public let isIPv6: Bool
    public let rawSummary: String?

    public init(gateway: String, interfaceName: String, isIPv6: Bool = false, rawSummary: String? = nil) {
        self.gateway = gateway
        self.interfaceName = interfaceName
        self.isIPv6 = isIPv6
        self.rawSummary = rawSummary
    }
}

public struct RouteEntry: Identifiable, Codable, Sendable, Equatable {
    public var id: String { "\(destination)|\(gateway)|\(interfaceName)" }
    public let destination: String
    public let gateway: String
    public let flags: String
    public let interfaceName: String
    public let isDefault: Bool
    public let isIPv6: Bool
    public let isVPNTunnel: Bool
}

// MARK: - DNS

public struct DNSResolverInfo: Identifiable, Codable, Sendable, Equatable {
    public let id: String
    public let index: Int
    public let servers: [String]
    public let domain: String?
    public let searchDomains: [String]
    public let isScoped: Bool
    public let flagsDescription: String?

    public init(index: Int, servers: [String], domain: String? = nil, searchDomains: [String] = [], isScoped: Bool = false, flagsDescription: String? = nil) {
        self.id = "resolver-\(index)-\(domain ?? "default")"
        self.index = index
        self.servers = servers
        self.domain = domain
        self.searchDomains = searchDomains
        self.isScoped = isScoped
        self.flagsDescription = flagsDescription
    }
}

// MARK: - 连通性诊断

public enum ConnectivityKind: String, Codable, Sendable, CaseIterable {
    case gateway
    case publicDNS
    case https

    public var displayName: String {
        switch self {
        case .gateway: return "网关"
        case .publicDNS: return "公网 DNS"
        case .https: return "HTTPS"
        }
    }
}

public struct ConnectivityResult: Identifiable, Codable, Sendable, Equatable {
    public let id: UUID
    public let kind: ConnectivityKind
    public let target: String
    public let success: Bool
    public let latencyMs: Double?
    public let message: String?
    public let executedAt: Date

    public init(id: UUID = UUID(), kind: ConnectivityKind, target: String, success: Bool, latencyMs: Double? = nil, message: String? = nil, executedAt: Date = Date()) {
        self.id = id
        self.kind = kind
        self.target = target
        self.success = success
        self.latencyMs = latencyMs
        self.message = message
        self.executedAt = executedAt
    }
}

public enum PublicIPState: Sendable, Equatable {
    case idle
    case loading
    case success(ip: String, provider: String, queriedAt: Date)
    case unavailable(reason: String)

    public var ipAddress: String? {
        if case .success(let ip, _, _) = self { return ip }
        return nil
    }
}

public struct PingResult: Sendable, Equatable {
    public let target: String
    public let transmitted: Int
    public let received: Int
    public let packetLossPercent: Double
    public let minMs: Double?
    public let avgMs: Double?
    public let maxMs: Double?
    public let stddevMs: Double?
    public let rawSummary: String

    public var succeeded: Bool { received > 0 }
}

public struct DNSQueryResult: Sendable, Equatable {
    public let target: String
    public let recordType: String
    public let records: [String]
    public let durationMs: Double
    public let message: String?
    /// 来源标记（ND-02.7）：系统解析 / 指定 server / 系统默认，UI 据此区分「公共 DNS」与「本机解析」。
    public var source: String = "系统默认（resolver）"

    public var succeeded: Bool { !records.isEmpty }
}
