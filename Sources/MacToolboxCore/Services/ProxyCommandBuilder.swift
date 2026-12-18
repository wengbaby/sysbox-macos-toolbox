import Foundation

/// 构造 networksetup 参数数组（纯函数，可单测）。每个返回元素都是完整的 `networksetup` 参数列表（不含可执行文件路径）。
public enum ProxyCommandBuilder {

    public static func commands(for configuration: ProxyConfiguration, service: String) throws -> [[String]] {
        guard InputValidator.isValidServiceName(service) else {
            throw ProxyValidationError.invalidServiceName(service)
        }
        try configuration.validate()
        var result: [[String]] = []

        // HTTP
        if configuration.http.enabled {
            result.append(["-setwebproxy", service, configuration.http.host, String(configuration.http.port)])
        }
        result.append(["-setwebproxystate", service, configuration.http.enabled ? "on" : "off"])

        // HTTPS
        if configuration.https.enabled {
            result.append(["-setsecurewebproxy", service, configuration.https.host, String(configuration.https.port)])
        }
        result.append(["-setsecurewebproxystate", service, configuration.https.enabled ? "on" : "off"])

        // SOCKS
        if configuration.socks.enabled {
            result.append(["-setsocksfirewallproxy", service, configuration.socks.host, String(configuration.socks.port)])
        }
        result.append(["-setsocksfirewallproxystate", service, configuration.socks.enabled ? "on" : "off"])

        // PAC
        if configuration.pacEnabled {
            result.append(["-setautoproxyurl", service, configuration.pacURL])
            result.append(["-setautoproxystate", service, "on"])
        } else {
            result.append(["-setautoproxystate", service, "off"])
        }

        // WPAD 自动发现
        result.append(["-setproxyautodiscovery", service, configuration.autoDiscoveryEnabled ? "on" : "off"])

        // Bypass 忽略列表
        result.append(["-setproxybypassdomains", service] + bypassArguments(configuration.bypassDomains))
        return result
    }

    /// 清空代理并切回直连。
    public static func clearAll(service: String) throws -> [[String]] {
        try commands(for: .direct, service: service)
    }

    /// 仅切换某协议开关。
    public static func setStateCommand(_ enabled: Bool, protocolKind: ProxyProtocolKind, service: String) throws -> [String] {
        guard InputValidator.isValidServiceName(service) else {
            throw ProxyValidationError.invalidServiceName(service)
        }
        let flag: String
        switch protocolKind {
        case .http: flag = "-setwebproxystate"
        case .https: flag = "-setsecurewebproxystate"
        case .socks: flag = "-setsocksfirewallproxystate"
        }
        return [flag, service, enabled ? "on" : "off"]
    }

    /// bypass 参数：为空时传 `Empty` 以清空列表。
    public static func bypassArguments(_ domains: [String]) -> [String] {
        guard !domains.isEmpty else { return ["Empty"] }
        return domains
    }

    /// 修改 DNS：`-setdnsservers <service> <server...>`；空列表表示恢复 DHCP（`Empty`）。
    public static func dnsArguments(servers: [String], service: String) throws -> [String] {
        guard InputValidator.isValidServiceName(service) else {
            throw ProxyValidationError.invalidServiceName(service)
        }
        guard servers.count <= 8 else {
            throw ProxyValidationError.invalidHost(protocolName: "DNS", host: "服务器数量超过 8 个")
        }
        for server in servers where !InputValidator.isValidDNSServer(server) {
            throw ProxyValidationError.invalidHost(protocolName: "DNS", host: server)
        }
        if servers.isEmpty {
            return ["-setdnsservers", service, "Empty"]
        }
        return ["-setdnsservers", service] + servers
    }
}
