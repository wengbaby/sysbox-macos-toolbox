import Foundation
import Darwin

/// 用户输入校验（纯函数，全部可单测）。
/// 设计原则：白名单字符/格式优先；校验失败返回 false，由调用方给出结构化错误，绝不把原始输入交给 shell。
public enum InputValidator {

    // MARK: 端口

    public static func parsePort(_ text: String) -> Int? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // 仅接受 ASCII 数字：Unicode `isNumber` 会放过全角/阿拉伯-印度数字等字符，
        // 它们经 Int() 解析失败或与系统工具口径不一致，必须在入口处拒绝。
        guard !trimmed.isEmpty, trimmed.count <= 5,
              trimmed.allSatisfy({ $0.isASCII && $0.isNumber }),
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
        // AU2-01.8：按验收拒绝 scoped 字面量（fe80::1%en0）；不做接口名分支。
        guard !text.contains("%") else { return false }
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
        // 用 `\A...\z` 显式锚定整串：不依赖 ICU 对 `$` 的具体语义（不同引擎的 `$` 对末尾换行处理不一致），
        // 也让「只匹配整串、不做子串匹配」的意图直接可读。
        let pattern = "\\A[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?(\\.[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?)*\\z"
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
        let value = text
        // 不做静默 trim：写回 networksetup 的必须是用户看到的同一串字符。
        guard !value.isEmpty, value.count <= 2048 else { return false }
        guard value.rangeOfCharacter(from: CharacterSet.whitespacesAndNewlines) == nil,
              value.rangeOfCharacter(from: CharacterSet.controlCharacters) == nil else { return false }
        // 防御性拒绝危险元字符（即使以参数数组传递也不接受）。
        let forbidden = CharacterSet(charactersIn: "\"'`$\\;|&<>")
        guard value.rangeOfCharacter(from: forbidden) == nil else { return false }
        guard let components = URLComponents(string: value), let scheme = components.scheme?.lowercased() else { return false }
        // 拒绝内嵌凭据（user:pass@host）：PAC URL 会进入快照 JSON、导出与错误日志。
        guard components.user == nil, components.password == nil else { return false }
        switch scheme {
        case "http", "https":
            guard let host = components.host, !host.isEmpty else { return false }
            var unwrapped = host
            if unwrapped.hasPrefix("["), unwrapped.hasSuffix("]") {
                unwrapped = String(unwrapped.dropFirst().dropLast())
            }
            return isValidHost(unwrapped)
        case "file":
            // 仅允许本机文件：host 必须为空或 localhost，且路径不得含 `..`。
            let fileHost = components.host?.lowercased() ?? ""
            guard fileHost.isEmpty || fileHost == "localhost" else { return false }
            let path = components.percentEncodedPath
            guard !path.isEmpty else { return false }
            return !path.split(separator: "/", omittingEmptySubsequences: false).contains("..")
        default:
            return false
        }
    }

    /// Bypass 条目：域名、通配域（*.local / 192.168.*）、CIDR（10.0.0.0/8）、IPv6（::1 / fe80::/10）、localhost。
    public static func isValidBypassEntry(_ entry: String) -> Bool {
        let value = entry
        // 不做静默 trim：`" localhost"` 与 `"localhost"` 在 networksetup 里是两个不同条目。
        guard value == entry else { return false }
        guard !value.isEmpty, value.count <= 253 else { return false }
        // 前导 `-` 会被 networksetup 当成选项（口号注入），一律拒绝。
        guard !value.hasPrefix("-") else { return false }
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

    // MARK: 网络修复白名单（NR-01）

    /// 续租 DHCP 的物理网卡名：只允许 `en0`–`en99`。
    public static func isValidBSDDevice(_ device: String) -> Bool {
        device.range(of: "\\Aen[0-9]{1,2}\\z", options: .regularExpression) != nil
    }

    /// TUN 隧道接口名：只允许 `utun0`–`utun99`。
    public static func isValidTunnelInterface(_ name: String) -> Bool {
        name.range(of: "\\Autun[0-9]{1,2}\\z", options: .regularExpression) != nil
    }

    /// `route delete` 允许删除的残留路由目标（封闭白名单）：TUN 分裂路由与 Fake-IP 段。
    public static let repairRouteCIDRs: Set<String> = [
        "0.0.0.0/1", "128.0.0.0/1", "198.18.0.0/15", "198.18.0.0/16"
    ]

    public static func isRepairRouteCIDR(_ destination: String) -> Bool {
        repairRouteCIDRs.contains(destination)
    }

    // MARK: 网络诊断（ND-01）

    /// `198.18.0.0/15` Fake-IP 段：TUN 代理常把 DNS 结果伪造成该段地址。
    public static func isFakeIPAddress(_ address: String) -> Bool {
        guard let octets = ipv4Octets(address) else { return false }
        return octets.0 == 198 && (octets.1 == 18 || octets.1 == 19)
    }

    /// `169.254.0.0/16` 自指派无效地址（没有拿到 DHCP 租约）。
    public static func isLinkLocalIPv4(_ address: String) -> Bool {
        guard let octets = ipv4Octets(address) else { return false }
        return octets.0 == 169 && octets.1 == 254
    }

    /// 代理端点是否指向本机：`127.0.0.1` / `localhost` / `::1`。
    public static func isLoopbackHost(_ host: String) -> Bool {
        let value = host.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return value == "127.0.0.1" || value == "localhost" || value == "::1"
    }

    private static func ipv4Octets(_ address: String) -> (UInt8, UInt8)? {
        var addr = in_addr()
        guard inet_pton(AF_INET, address, &addr) == 1 else { return nil }
        let value = UInt32(bigEndian: addr.s_addr)
        return (UInt8((value >> 24) & 0xFF), UInt8((value >> 16) & 0xFF))
    }

    // MARK: Launchd

    public static func isValidLaunchLabel(_ label: String) -> Bool {
        guard !label.isEmpty, label.count <= 128 else { return false }
        // 同上：显式 `\A...\z` 锚定整串，避免标签里夹带任何多余字符进入 launchctl 参数。
        let pattern = "\\A[A-Za-z0-9][A-Za-z0-9._-]{0,127}\\z"
        return label.range(of: pattern, options: .regularExpression) != nil
    }

    public static func isValidAbsolutePath(_ path: String) -> Bool {
        guard path.hasPrefix("/"), path.count <= 1024 else { return false }
        guard !path.contains("\0"), !path.contains("\n"), !path.contains("\r") else { return false }
        guard path.rangeOfCharacter(from: CharacterSet.controlCharacters) == nil else { return false }
        let components = path.split(separator: "/", omittingEmptySubsequences: true)
        return !components.contains("..")
    }

    /// 用于写 LaunchAgent 的可执行路径：解析后必须是已存在且可执行的**常规文件**。
    ///
    /// `lstat` 先判定原始节点类型：FIFO / 设备 / 套接字 / 目录一律拒绝（防止把 `/dev/fd/3`
    /// 之类特殊文件写成 LaunchAgent 目标）。符号链接允许，但会经 `realpath` 解析到最终目标后
    /// 再判定类型与执行位 —— 这样既不会把 FIFO、环状链接或指向目录的链接当成可执行文件，
    /// 也能保留 Homebrew（`/opt/homebrew/bin/*` 本身就是软链）等常见合法路径。
    public static func isExecutableFile(_ path: String, fileManager: FileManager = .default) -> Bool {
        guard isValidAbsolutePath(path) else { return false }
        var info = stat()
        guard lstat(path, &info) == 0 else { return false }
        let mode = info.st_mode & S_IFMT
        let resolvedPath: String
        if mode == S_IFLNK {
            guard let resolved = realpathString(path) else { return false }
            var target = stat()
            guard stat(resolved, &target) == 0, (target.st_mode & S_IFMT) == S_IFREG else { return false }
            resolvedPath = resolved
        } else {
            guard mode == S_IFREG else { return false }
            resolvedPath = path
        }
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: resolvedPath, isDirectory: &isDirectory), !isDirectory.boolValue else { return false }
        return fileManager.isExecutableFile(atPath: resolvedPath)
    }

    /// `realpath(3)` 的 Swift 封装：整条链接链一次解析，返回最终绝对路径。
    /// 环状链接、缺失目标都会返回 nil。
    private static func realpathString(_ path: String) -> String? {
        guard let buffer = realpath(path, nil) else { return nil }
        defer { free(buffer) }
        return String(cString: buffer)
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

    /// 日志/错误脱敏：遮蔽 URL 中的内嵌凭据（userinfo）、查询串与片段，其余保留可读。
    /// PAC URL 常带私有令牌（如 `?token=...`），进入错误文案或审计日志前必须先脱敏。
    public static func redactURLsForLog(_ text: String, maxLength: Int = 240) -> String {
        guard !text.isEmpty else { return "" }
        let pattern = #"[A-Za-z][A-Za-z0-9+.\-]*://[^\s"'<>]+"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return sanitizeForLog(text, maxLength: maxLength)
        }
        let mutable = NSMutableString(string: text)
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: mutable.length))
        for match in matches.reversed() {
            let raw = mutable.substring(with: match.range)
            guard let redacted = redactSingleURL(raw), redacted != raw else { continue }
            mutable.replaceCharacters(in: match.range, with: redacted)
        }
        return sanitizeForLog(mutable as String, maxLength: maxLength)
    }

    private static func redactSingleURL(_ raw: String) -> String? {
        guard var components = URLComponents(string: raw) else { return nil }
        var changed = false
        if components.user != nil || components.password != nil {
            components.user = "redacted"
            components.password = nil
            changed = true
        }
        if components.query != nil {
            components.query = "redacted"
            changed = true
        }
        if components.fragment != nil {
            components.fragment = "redacted"
            changed = true
        }
        guard changed else { return nil }
        return components.string ?? "<redacted-url>"
    }
}
