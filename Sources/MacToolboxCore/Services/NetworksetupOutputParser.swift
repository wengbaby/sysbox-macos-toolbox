import Foundation

/// 解析 networksetup 输出（纯逻辑，可单测）。
public enum NetworksetupOutputParser {

    public static func parseServicesList(_ output: String) -> [NetworkService] {
        var services: [NetworkService] = []
        for rawLine in output.split(whereSeparator: \.isNewline) {
            let line = String(rawLine).trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            if line.localizedCaseInsensitiveContains("denotes that a network service is disabled") { continue }
            if line.localizedCaseInsensitiveContains("asterisk") { continue }
            if line.hasPrefix("*") {
                let name = String(line.dropFirst()).trimmingCharacters(in: .whitespaces)
                if !name.isEmpty { services.append(NetworkService(name: name, isEnabled: false)) }
            } else {
                services.append(NetworkService(name: line, isEnabled: true))
            }
        }
        return services
    }

    public static func parseProxyEndpoint(_ output: String) -> ProxyEndpoint {
        var enabled = false
        var host = ""
        var port = 0
        for rawLine in output.split(whereSeparator: \.isNewline) {
            let line = String(rawLine).trimmingCharacters(in: .whitespaces)
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            switch key {
            case "enabled":
                enabled = value.lowercased() == "yes" || value == "1" || value.lowercased() == "on"
            case "server":
                host = value == "(null)" ? "" : value
            case "port":
                port = Int(value) ?? 0
            default:
                break
            }
        }
        if !enabled {
            return ProxyEndpoint(enabled: false, host: host, port: port)
        }
        return ProxyEndpoint(enabled: true, host: host, port: port)
    }

    /// 解析 `-getautoproxyurl`：`URL: ...` / `Enabled: Yes|No`。
    public static func parseAutoProxy(_ output: String) -> (enabled: Bool, url: String) {
        var enabled = false
        var url = ""
        for rawLine in output.split(whereSeparator: \.isNewline) {
            let line = String(rawLine).trimmingCharacters(in: .whitespaces)
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            switch key {
            case "url":
                url = (value == "(null)" || value.isEmpty) ? "" : value
            case "enabled":
                enabled = value.lowercased() == "yes" || value == "1" || value.lowercased() == "on"
            default:
                break
            }
        }
        return (enabled, url)
    }

    /// 解析 `-getproxyautodiscovery`（`Auto Proxy Discovery: On/Off`）或 `Enabled: ...`。
    public static func parseAutoDiscovery(_ output: String) -> Bool {
        for rawLine in output.split(whereSeparator: \.isNewline) {
            let line = String(rawLine).trimmingCharacters(in: .whitespaces)
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces).lowercased()
            if key == "auto proxy discovery" || key == "enabled" {
                return value == "on" || value == "yes" || value == "1" || value == "true"
            }
        }
        return false
    }

    public static func parseBypassDomains(_ output: String) -> [String] {
        InputValidator.parseBypassDomains(output)
    }

    /// 判断输出是否为错误信息。
    public static func isErrorOutput(_ output: String) -> Bool {
        output.contains("** Error") || output.localizedCaseInsensitiveContains("requires admin")
    }
}
