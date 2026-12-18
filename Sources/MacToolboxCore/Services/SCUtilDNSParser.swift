import Foundation

/// 解析 `scutil --dns` 输出的 resolver 列表（纯逻辑）。
public enum SCUtilDNSParser {
    public static func parse(_ output: String) -> [DNSResolverInfo] {
        var resolvers: [DNSResolverInfo] = []
        var currentIndex: Int?
        var servers: [String] = []
        var domain: String?
        var searchDomains: [String] = []
        var flags: String?
        var isScoped = false

        func flush() {
            guard let index = currentIndex else { return }
            if servers.isEmpty && domain == nil && searchDomains.isEmpty && flags == nil { return }
            resolvers.append(DNSResolverInfo(
                index: index,
                servers: servers,
                domain: domain,
                searchDomains: searchDomains,
                isScoped: isScoped,
                flagsDescription: flags
            ))
        }

        for rawLine in output.split(whereSeparator: \.isNewline) {
            let line = String(rawLine).trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            if line.hasPrefix("resolver #") {
                flush()
                let suffix = line.replacingOccurrences(of: "resolver #", with: "")
                currentIndex = Int(suffix)
                servers = []
                domain = nil
                searchDomains = []
                flags = nil
                isScoped = false
                continue
            }
            guard currentIndex != nil, let colon = line.firstIndex(of: ":") else { continue }
            let rawKey = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            if rawKey.hasPrefix("nameserver") {
                if !value.isEmpty, value != "(null)" { servers.append(value) }
                continue
            }
            if rawKey.hasPrefix("search domain") {
                if !value.isEmpty { searchDomains.append(value) }
                continue
            }
            switch rawKey {
            case "domain":
                domain = value
            case "search domain":
                if !value.isEmpty { searchDomains.append(value) }
            case "flags":
                flags = value
                isScoped = value.contains("Scoped")
            default:
                break
            }
        }
        flush()
        // 去重 nameserver（上面的 key 处理可能命中两次）
        return resolvers.map { resolver in
            var unique: [String] = []
            var seen = Set<String>()
            for server in resolver.servers where !seen.contains(server) {
                seen.insert(server)
                unique.append(server)
            }
            return DNSResolverInfo(index: resolver.index, servers: unique, domain: resolver.domain, searchDomains: resolver.searchDomains, isScoped: resolver.isScoped, flagsDescription: resolver.flagsDescription)
        }
    }

    /// 解析 `networksetup -getdnsservers <service>` 输出。
    public static func parseServiceDNSServers(_ output: String) -> [String] {
        let trimmed = output.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        if trimmed.localizedCaseInsensitiveContains("There aren't any DNS Servers") { return [] }
        guard !trimmed.hasPrefix("** Error") else { return [] }
        var servers: [String] = []
        for line in trimmed.split(whereSeparator: \.isNewline) {
            let value = String(line).trimmingCharacters(in: .whitespaces)
            guard InputValidator.isValidDNSServer(value), !servers.contains(value) else { continue }
            servers.append(value)
        }
        return servers
    }
}
