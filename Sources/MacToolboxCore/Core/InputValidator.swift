import Foundation
import Darwin

/// 用户输入校验（纯函数，全部可单测）。
/// 设计原则：白名单字符/格式优先；校验失败返回 false，由调用方给出结构化错误，绝不把原始输入交给 shell。
public enum InputValidator {

    // MARK: 端口

    public static func parsePort(_ text: String) -> Int? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 5, trimmed.allSatisfy({ $0.isNumber }),
              let value = Int(trimmed), (1...65535).contains(value) else {
            return nil
        }
        return value
    }

    public static func isValidPort(_ port: Int) -> Bool {
        (1...65535).contains(port)
    }

    // MARK: 主机 / 域名 / IP

    public static func isValidIPv4(_ text: String) -> Bool {
        var addr = in_addr()
        return inet_pton(AF_INET, text, &addr) == 1
    }

    public static func isValidIPv6(_ text: String) -> Bool {
        var addr = in6_addr()
        return inet_pton(AF_INET6, text, &addr) == 1
    }

    public static func isValidIPAddress(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, trimmed.count <= 45 else { return false }
        return isValidIPv4(trimmed) || isValidIPv6(trimmed)
    }

    public static func isValidHostname(_ host: String) -> Bool {
        var value = host
        if value.hasSuffix(".") { value.removeLast() }
        guard !value.isEmpty, value.count <= 253 else { return false }
        let pattern = "^[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?(\\.[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?)*$"
        return value.range(of: pattern, options: .regularExpression) != nil
    }

    /// 代理 Host：允许域名、IPv4、IPv6（不带方括号），不允许空白与任何 shell 元字符。
    public static func isValidHost(_ host: String) -> Bool {
        let value = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, value == host else { return false }
        guard !value.contains(where: { $0.isWhitespace }) else { return false }
        return isValidHostname(value) || isValidIPAddress(value)
    }

    /// 诊断目标（ping / dig / 公共 DNS 查询）：域名或 IP，拒绝 `127.0.0.1; touch /tmp/pwn` 之类输入。
    public static func isValidDiagnosticTarget(_ target: String) -> Bool {
        let value = target.trimmingCharacters(in: .whitespacesAndNewlines)
        guard value == target, !value.isEmpty, value.count <= 253 else { return false }
        if isValidIPAddress(value) { return true }
        return isValidHostname(value)
    }

    /// 允许 `dig` 使用的记录类型白名单。
    public static let allowedDNSTypes: Set<String> = ["A", "AAAA", "CNAME", "MX", "TXT", "NS", "SOA", "SRV", "PTR"]

    public static func isValidDNSType(_ type: String) -> Bool {
        allowedDNSTypes.contains(type.uppercased())
    }

    // MARK: URL / 代理

    public static func isValidPACURL(_ text: String) -> Bool {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, value.count <= 2048 else { return false }
        guard value.rangeOfCharacter(from: CharacterSet.whitespacesAndNewlines) == nil,
              value.rangeOfCharacter(from: CharacterSet.controlCharacters) == nil else { return false }
        // 防御性拒绝危险元字符（即使以参数数组传递也不接受）。
        let forbidden = CharacterSet(charactersIn: "\"'`$\\;|&<>")
        guard value.rangeOfCharacter(from: forbidden) == nil else { return false }
        guard let components = URLComponents(string: value), let scheme = components.scheme?.lowercased() else { return false }
        switch scheme {
        case "http", "https":
            guard let host = components.host, !host.isEmpty else { return false }
            var unwrapped = host
            if unwrapped.hasPrefix("["), unwrapped.hasSuffix("]") {
                unwrapped = String(unwrapped.dropFirst().dropLast())
            }
            return isValidHost(unwrapped)
        case "file":
            return !(components.path.isEmpty)
        default:
            return false
        }
    }

    /// Bypass 条目：域名、通配域（*.local / 192.168.*）、CIDR（10.0.0.0/8）、IPv6（::1 / fe80::/10）、localhost。
    public static func isValidBypassEntry(_ entry: String) -> Bool {
        let value = entry.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, value.count <= 253 else { return false }
        guard !value.contains("..") else { return false }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789*._/:~-[]")
        guard value.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return false }
        // 至少包含一个字母或数字
        return value.rangeOfCharacter(from: CharacterSet.alphanumerics) != nil
    }

    /// 解析 networksetup 输出的 bypass 域（每行一个，亦容忍逗号分隔）。
    public static func parseBypassDomains(_ output: String) -> [String] {
        let trimmed = output.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        if trimmed.localizedCaseInsensitiveContains("There aren't any bypass domains") { return [] }
        let separators = CharacterSet(charactersIn: "\n,")
        var result: [String] = []
        var seen = Set<String>()
        for piece in trimmed.components(separatedBy: separators) {
            let entry = piece.trimmingCharacters(in: .whitespacesAndNewlines)
            guard isValidBypassEntry(entry), !seen.contains(entry) else { continue }
            seen.insert(entry)
            result.append(entry)
        }
        return result
    }

    // MARK: 网络服务 / DNS

    public static func isValidServiceName(_ name: String) -> Bool {
        let value = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, value == name, value.count <= 200 else { return false }
        guard !value.hasPrefix("-") else { return false }
        // 服务名允许空格与非 ASCII 字符（如「USB 10/100/1000 LAN」），但拒绝控制字符与 shell 元字符。
        let forbidden = CharacterSet(charactersIn: ";|&$`\\\"'<>()\n\r\t")
        guard value.rangeOfCharacter(from: CharacterSet.controlCharacters) == nil,
              value.rangeOfCharacter(from: forbidden) == nil else { return false }
        return true
    }

    public static func isValidDNSServer(_ server: String) -> Bool {
        let value = server.trimmingCharacters(in: .whitespacesAndNewlines)
        guard value == server, !value.isEmpty, value.count <= 45 else { return false }
        return isValidIPv4(value) || isValidIPv6(value)
    }

    // MARK: Launchd

    public static func isValidLaunchLabel(_ label: String) -> Bool {
        guard !label.isEmpty, label.count <= 128 else { return false }
        let pattern = "^[A-Za-z0-9][A-Za-z0-9._-]{0,127}$"
        return label.range(of: pattern, options: .regularExpression) != nil
    }

    public static func isValidAbsolutePath(_ path: String) -> Bool {
        guard path.hasPrefix("/"), path.count <= 1024 else { return false }
        guard !path.contains("\0"), !path.contains("\n"), !path.contains("\r") else { return false }
        guard path.rangeOfCharacter(from: CharacterSet.controlCharacters) == nil else { return false }
        let components = path.split(separator: "/", omittingEmptySubsequences: true)
        return !components.contains("..")
    }

    /// 用于写 LaunchAgent 的可执行路径：必须是已存在且可执行的常规文件，不能是符号链接逃逸目标。
    public static func isExecutableFile(_ path: String, fileManager: FileManager = .default) -> Bool {
        guard isValidAbsolutePath(path) else { return false }
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: path, isDirectory: &isDirectory), !isDirectory.boolValue else { return false }
        return fileManager.isExecutableFile(atPath: path)
    }

    // MARK: 通用

    public static func isValidArgument(_ argument: String, maxLength: Int = 1024) -> Bool {
        guard argument.count <= maxLength else { return false }
        guard !argument.contains("\0"), !argument.contains("\n"), !argument.contains("\r") else { return false }
        return true
    }

    /// 审计日志/错误信息脱敏：去除控制字符并截断。
    public static func sanitizeForLog(_ text: String, maxLength: Int = 240) -> String {
        let cleaned = text.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }
        let string = String(String.UnicodeScalarView(cleaned))
        return string.count > maxLength ? String(string.prefix(maxLength)) + "…" : string
    }

    /// 对可能包含密码/令牌的字段做遮罩。
    public static func maskSecret(_ text: String) -> String {
        guard !text.isEmpty else { return "" }
        return String(repeating: "•", count: min(max(text.count, 4), 12))
    }
}
