import Foundation

// MARK: - 网络服务

public struct NetworkService: Identifiable, Codable, Sendable, Equatable, Hashable {
    public var id: String { name }
    public let name: String
    public var isEnabled: Bool

    public init(name: String, isEnabled: Bool) {
        self.name = name
        self.isEnabled = isEnabled
    }
}

// MARK: - 代理协议

public enum ProxyProtocolKind: String, Codable, Sendable, CaseIterable {
    case http, https, socks

    public var displayName: String {
        switch self {
        case .http: return "HTTP"
        case .https: return "HTTPS"
        case .socks: return "SOCKS"
        }
    }
}

// MARK: - 代理配置

public struct ProxyEndpoint: Codable, Sendable, Equatable, Hashable {
    public var enabled: Bool
    public var host: String
    public var port: Int

    public init(enabled: Bool = false, host: String = "", port: Int = 0) {
        self.enabled = enabled
        self.host = host
        self.port = port
    }

    public var isValidWhenEnabled: Bool {
        guard enabled else { return true }
        return InputValidator.isValidHost(host) && InputValidator.isValidPort(port)
    }

    public var displayAddress: String {
        guard enabled else { return "未启用" }
        return "\(host):\(port)"
    }
}

public enum ProxyValidationError: Error, LocalizedError, Equatable, Sendable {
    case invalidHost(protocolName: String, host: String)
    case invalidPort(protocolName: String, port: Int)
    case invalidPACURL(String)
    case invalidBypassDomain(String)
    case tooManyBypassDomains(Int)
    case invalidServiceName(String)
    case emptyServices

    public var errorDescription: String? {
        switch self {
        case .invalidHost(let p, let host): return "\(p) 代理主机不合法：\(InputValidator.sanitizeForLog(host))"
        case .invalidPort(let p, let port): return "\(p) 代理端口不合法：\(port)（需 1–65535）"
        case .invalidPACURL(let url): return "PAC URL 不合法：\(InputValidator.sanitizeForLog(url))（仅支持 http/https/file）"
        case .invalidBypassDomain(let entry): return "忽略列表条目不合法：\(InputValidator.sanitizeForLog(entry))"
        case .tooManyBypassDomains(let count): return "忽略列表条目过多（\(count)，上限 64）"
        case .invalidServiceName(let name): return "网络服务名不合法：\(InputValidator.sanitizeForLog(name))"
        case .emptyServices: return "未选择任何网络服务"
        }
    }
}

public struct ProxyConfiguration: Codable, Sendable, Equatable, Hashable {
    public var http: ProxyEndpoint
    public var https: ProxyEndpoint
    public var socks: ProxyEndpoint
    public var pacEnabled: Bool
    public var pacURL: String
    public var autoDiscoveryEnabled: Bool
    public var bypassDomains: [String]

    public init(
        http: ProxyEndpoint = ProxyEndpoint(),
        https: ProxyEndpoint = ProxyEndpoint(),
        socks: ProxyEndpoint = ProxyEndpoint(),
        pacEnabled: Bool = false,
        pacURL: String = "",
        autoDiscoveryEnabled: Bool = false,
        bypassDomains: [String] = []
    ) {
        self.http = http
        self.https = https
        self.socks = socks
        self.pacEnabled = pacEnabled
        self.pacURL = pacURL
        self.autoDiscoveryEnabled = autoDiscoveryEnabled
        self.bypassDomains = bypassDomains
    }

    /// 直连：所有代理关闭。
    public static let direct = ProxyConfiguration()

    public var isDirect: Bool {
        !http.enabled && !https.enabled && !socks.enabled && !pacEnabled && !autoDiscoveryEnabled
    }

    public var activeProtocolNames: [String] {
        var names: [String] = []
        if http.enabled { names.append("HTTP") }
        if https.enabled { names.append("HTTPS") }
        if socks.enabled { names.append("SOCKS") }
        if pacEnabled { names.append("PAC") }
        if autoDiscoveryEnabled { names.append("WPAD") }
        return names
    }

    public var summary: String {
        isDirect ? "直连（未启用代理）" : activeProtocolNames.joined(separator: " / ")
    }

    /// 校验配置。抛出的错误可直接展示给用户。
    public func validate() throws {
        if http.enabled {
            guard InputValidator.isValidHost(http.host) else { throw ProxyValidationError.invalidHost(protocolName: "HTTP", host: http.host) }
            guard InputValidator.isValidPort(http.port) else { throw ProxyValidationError.invalidPort(protocolName: "HTTP", port: http.port) }
        }
        if https.enabled {
            guard InputValidator.isValidHost(https.host) else { throw ProxyValidationError.invalidHost(protocolName: "HTTPS", host: https.host) }
            guard InputValidator.isValidPort(https.port) else { throw ProxyValidationError.invalidPort(protocolName: "HTTPS", port: https.port) }
        }
        if socks.enabled {
            guard InputValidator.isValidHost(socks.host) else { throw ProxyValidationError.invalidHost(protocolName: "SOCKS", host: socks.host) }
            guard InputValidator.isValidPort(socks.port) else { throw ProxyValidationError.invalidPort(protocolName: "SOCKS", port: socks.port) }
        }
        if pacEnabled || !pacURL.isEmpty {
            guard InputValidator.isValidPACURL(pacURL) else { throw ProxyValidationError.invalidPACURL(pacURL) }
        }
        guard bypassDomains.count <= 64 else { throw ProxyValidationError.tooManyBypassDomains(bypassDomains.count) }
        for entry in bypassDomains where !InputValidator.isValidBypassEntry(entry) {
            throw ProxyValidationError.invalidBypassDomain(entry)
        }
    }

    /// 比较两个配置在「持久化字段」上的差异（用于外部篡改差异展示）。
    public func differences(from other: ProxyConfiguration) -> [String] {
        var diff: [String] = []
        if http != other.http { diff.append("HTTP：\(other.http.displayAddress) → \(http.displayAddress)") }
        if https != other.https { diff.append("HTTPS：\(other.https.displayAddress) → \(https.displayAddress)") }
        if socks != other.socks { diff.append("SOCKS：\(other.socks.displayAddress) → \(socks.displayAddress)") }
        if pacEnabled != other.pacEnabled || pacURL != other.pacURL {
            diff.append("PAC：\(other.pacEnabled ? other.pacURL : "关") → \(pacEnabled ? pacURL : "关")")
        }
        if autoDiscoveryEnabled != other.autoDiscoveryEnabled {
            diff.append("自动代理发现：\(other.autoDiscoveryEnabled ? "开" : "关") → \(autoDiscoveryEnabled ? "开" : "关")")
        }
        if bypassDomains != other.bypassDomains {
            diff.append("忽略列表：\(other.bypassDomains.count) 项 → \(bypassDomains.count) 项")
        }
        return diff
    }

    /// 归一化后再比较（回读校验用）。
    public func normalizedEquals(_ other: ProxyConfiguration) -> Bool {
        func normEndpoint(_ e: ProxyEndpoint) -> ProxyEndpoint {
            e.enabled ? e : ProxyEndpoint(enabled: false, host: "", port: 0)
        }
        return normEndpoint(http) == normEndpoint(other.http)
            && normEndpoint(https) == normEndpoint(other.https)
            && normEndpoint(socks) == normEndpoint(other.socks)
            && pacEnabled == other.pacEnabled
            && (pacEnabled ? pacURL == other.pacURL : true)
            && autoDiscoveryEnabled == other.autoDiscoveryEnabled
            && bypassDomains == other.bypassDomains
    }
}

// MARK: - 快照与方案

public struct ProxySnapshot: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public let createdAt: Date
    public let reason: String
    public let services: [String]
    public let configurations: [String: ProxyConfiguration]

    public init(id: UUID = UUID(), createdAt: Date = Date(), reason: String, services: [String], configurations: [String: ProxyConfiguration]) {
        self.id = id
        self.createdAt = createdAt
        self.reason = reason
        self.services = services
        self.configurations = configurations
    }

    public var summary: String {
        let enabledCount = services.filter { name in
            guard let config = configurations[name] else { return false }
            return !config.isDirect
        }.count
        return "\(services.count) 个服务 · \(enabledCount) 个启用代理"
    }
}

public struct ProxyProfile: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public var name: String
    public var configuration: ProxyConfiguration
    public var services: [String]?
    public let createdAt: Date

    public init(id: UUID = UUID(), name: String, configuration: ProxyConfiguration, services: [String]? = nil, createdAt: Date = Date()) {
        self.id = id
        self.name = name
        self.configuration = configuration
        self.services = services
        self.createdAt = createdAt
    }
}

/// 检测到的外部代理变更（第三方工具 / MDM 改写）。
public struct ExternalProxyChange: Identifiable, Sendable, Equatable {
    public let id: UUID
    public let detectedAt: Date
    public let differences: [String]
    public let configurations: [String: ProxyConfiguration]

    public init(id: UUID = UUID(), detectedAt: Date = Date(), differences: [String], configurations: [String: ProxyConfiguration]) {
        self.id = id
        self.detectedAt = detectedAt
        self.differences = differences
        self.configurations = configurations
    }
}

public struct ProxyApplyVerification: Sendable, Equatable {
    public let service: String
    public let expected: ProxyConfiguration
    public let actual: ProxyConfiguration
    public var matches: Bool { expected.normalizedEquals(actual) }
}
