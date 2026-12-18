import Foundation

/// 解析 `route -n get default` 与 `netstat -rn` 输出（纯逻辑）。
public enum RouteOutputParser {
    /// `route -n get default`：提取 `gateway:` 与 `interface:`。
    public static func parseDefaultRoute(_ output: String) -> DefaultRouteInfo? {
        var gateway: String?
        var interfaceName: String?
        for rawLine in output.split(whereSeparator: \.isNewline) {
            let line = String(rawLine).trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("gateway:") {
                gateway = line.replacingOccurrences(of: "gateway:", with: "").trimmingCharacters(in: .whitespaces)
            } else if line.hasPrefix("interface:") {
                interfaceName = line.replacingOccurrences(of: "interface:", with: "").trimmingCharacters(in: .whitespaces)
            }
        }
        guard let gateway, !gateway.isEmpty, let interfaceName, !interfaceName.isEmpty else { return nil }
        return DefaultRouteInfo(gateway: gateway, interfaceName: interfaceName, isIPv6: gateway.contains(":"), rawSummary: "default via \(gateway) dev \(interfaceName)")
    }

    /// `netstat -rn`（inet 或 inet6）输出。跳过表头与空行。
    /// 列：Destination Gateway Flags Netif [Expire]
    public static func parseRoutes(_ output: String, isIPv6: Bool) -> [RouteEntry] {
        var entries: [RouteEntry] = []
        for rawLine in output.split(whereSeparator: \.isNewline) {
            let line = String(rawLine).trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            if line.hasPrefix("Routing tables") || line.hasPrefix("Internet") || line.hasPrefix("Destination") { continue }
            let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
            guard parts.count >= 4 else { continue }
            let destination = parts[0]
            let gateway = parts[1]
            let flags = parts[2]
            let netif = parts[3]
            // 排除明显非路由行（如列头或 "%" 说明）。
            guard flags.rangeOfCharacter(from: CharacterSet(charactersIn: "UGC")) != nil else { continue }
            let isDefault = destination == "default" || destination == "0.0.0.0/0" || destination == "::/0"
            let vpn = netif.hasPrefix("utun") || netif.hasPrefix("ppp") || netif.hasPrefix("ipsec")
            entries.append(RouteEntry(
                destination: destination,
                gateway: gateway,
                flags: flags,
                interfaceName: netif,
                isDefault: isDefault,
                isIPv6: isIPv6,
                isVPNTunnel: vpn
            ))
        }
        return entries
    }
}
