import Foundation

/// 解析 `lsof -iTCP -sTCP:LISTEN -nP` 输出（纯逻辑）。
public enum LsofParser {
    public static func parseListenOutput(_ output: String) -> [PortBinding] {
        var bindings: [PortBinding] = []
        var seen = Set<String>()
        for rawLine in output.split(whereSeparator: \.isNewline) {
            let line = String(rawLine)
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }
            if trimmed.hasPrefix("COMMAND") { continue }
            let tokens = trimmed.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
            guard tokens.count >= 9 else { continue }
            let command = tokens[0]
            guard let pid = Int32(tokens[1]) else { continue }
            let user = tokens[2]
            // 常见列：COMMAND PID USER FD TYPE DEVICE SIZE/OFF NODE NAME...
            // TYPE 可能为 IPv4/IPv6；NODE 为 TCP/UDP；NAME 为地址。
            guard let tcpIndex = tokens.firstIndex(where: { $0 == "TCP" || $0 == "UDP" }), tcpIndex + 1 < tokens.count else { continue }
            let protocolName = tokens[tcpIndex]
            var nameTokens = Array(tokens[(tcpIndex + 1)...])
            var listening = false
            if let last = nameTokens.last, last.contains("(LISTEN)") {
                listening = true
                nameTokens[nameTokens.count - 1] = last.replacingOccurrences(of: "(LISTEN)", with: "").trimmingCharacters(in: .whitespaces)
            }
            let name = nameTokens.joined(separator: " ").trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty else { continue }
            // NAME 形如 `*:7000`、`127.0.0.1:8080`、`[::1]:9000`；可能存在 `127.0.0.1:5000->127.0.0.1:6000`（已连接，非监听）
            if name.contains("->") && !listening { continue }
            let endpoint = name.components(separatedBy: "->").first ?? name
            guard let colon = endpoint.lastIndex(of: ":") else { continue }
            var host = String(endpoint[..<colon])
            if host.hasPrefix("["), host.hasSuffix("]") {
                host = String(host.dropFirst().dropLast())
            }
            guard let port = Int(endpoint[endpoint.index(after: colon)...]) else { continue }
            let binding = PortBinding(command: command, pid: pid, user: user, protocolName: protocolName, address: host, port: port, isListening: listening || protocolName == "TCP")
            if seen.insert(binding.id).inserted {
                bindings.append(binding)
            }
        }
        return bindings.sorted { lhs, rhs in
            if lhs.port != rhs.port { return lhs.port < rhs.port }
            return lhs.pid < rhs.pid
        }
    }
}
