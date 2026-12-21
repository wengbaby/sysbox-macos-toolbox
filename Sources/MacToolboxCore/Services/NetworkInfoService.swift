import Foundation
import Darwin

public enum NetworkServiceError: Error, LocalizedError, Equatable {
    case invalidTarget(String)
    case invalidDNSServer(String)
    case emptyServices
    case preReadFailed(String)
    case verificationFailed(services: [String], rolledBack: Bool)
    case commandFailed(String)
    case timedOut
    case applyTimedOut(rolledBack: Bool)

    public var errorDescription: String? {
        switch self {
        case .invalidTarget(let target): return "目标不合法：\(InputValidator.sanitizeForLog(target))（仅允许合法域名或 IP）"
        case .invalidDNSServer(let server): return "DNS 服务器不合法：\(InputValidator.sanitizeForLog(server))"
        case .emptyServices: return "未选择任何网络服务"
        case .preReadFailed(let reason): return "读取修改前 DNS 配置失败，已中止写入（未改动任何系统设置）：\(reason)"
        case .verificationFailed(let services, let rolledBack):
            let names = services.joined(separator: "、")
            return rolledBack ? "DNS 回读校验不一致（\(names)），已恢复修改前配置" : "DNS 回读校验不一致（\(names)），且自动恢复失败，请手动检查"
        case .commandFailed(let message): return "系统命令失败：\(message)"
        case .timedOut: return "系统命令执行超时"
        case .applyTimedOut(let rolledBack):
            return rolledBack
                ? "DNS 写入超时，已恢复修改前配置"
                : "DNS 写入超时，自动恢复失败，请手动检查 DNS 配置"
        }
    }
}

/// 网络状态读取（接口、路由、DNS）与受控写入（DNS 设置、刷新缓存）、诊断（Ping / DNS 查询）。
public final class NetworkInfoService: @unchecked Sendable {
    private let executor: any SystemCommandExecuting

    public init(executor: any SystemCommandExecuting = SafeProcessRunner.shared) {
        self.executor = executor
    }

    // MARK: 接口与路由

    public func readInterfaces() -> [NetworkInterfaceInfo] {
        InterfaceInfoReader.read()
    }

    public func defaultRoute() async -> DefaultRouteInfo? {
        guard let result = try? await executor.run(.route, ["-n", "get", "default"], timeout: 5), result.succeeded else {
            return nil
        }
        return RouteOutputParser.parseDefaultRoute(result.stdout)
    }

    public func routes() async -> [RouteEntry] {
        async let v4 = try? executor.run(.netstat, ["-rn", "-f", "inet"], timeout: 8)
        async let v6 = try? executor.run(.netstat, ["-rn", "-f", "inet6"], timeout: 8)
        let v4Entries = RouteOutputParser.parseRoutes((await v4)?.stdout ?? "", isIPv6: false)
        let v6Entries = RouteOutputParser.parseRoutes((await v6)?.stdout ?? "", isIPv6: true)
        return v4Entries + v6Entries
    }

    // MARK: DNS

    public func dnsResolvers() async -> [DNSResolverInfo] {
        guard let result = try? await executor.run(.scutil, ["--dns"], timeout: 8), result.succeeded else {
            return []
        }
        return SCUtilDNSParser.parse(result.stdout)
    }

    /// 读取单个服务的 DNS。失败抛错 —— 空数组表示「恢复 DHCP」，绝不能用读取失败冒充。
    public func readDNSServers(for service: String) async throws -> [String] {
        guard InputValidator.isValidServiceName(service) else {
            throw NetworkServiceError.commandFailed("网络服务名不合法：\(InputValidator.sanitizeForLog(service))")
        }
        let result = try await executor.run(.networksetup, ["-getdnsservers", service], timeout: 8)
        if result.timedOut { throw NetworkServiceError.timedOut }
        let text = result.combinedOutput
        if result.exitCode != 0 || NetworksetupOutputParser.isErrorOutput(text) {
            throw NetworkServiceError.commandFailed(InputValidator.sanitizeForLog(text, maxLength: 160))
        }
        return SCUtilDNSParser.parseServiceDNSServers(result.stdout)
    }

    /// 批量读取；任一服务失败即抛错（这条读路径是写入前快照的来源）。
    public func readDNSServers(for services: [String]) async throws -> [String: [String]] {
        guard !services.isEmpty else { return [:] }
        return try await withThrowingTaskGroup(of: (String, [String]).self) { group in
            for service in services {
                group.addTask { [self] in (service, try await readDNSServers(for: service)) }
            }
            var result: [String: [String]] = [:]
            for try await (service, servers) in group {
                result[service] = servers
            }
            return result
        }
    }

    /// 设置指定网络服务的 DNS 服务器；空数组 = 恢复 DHCP 自动获取。写入后回读校验，不一致自动恢复。
    public func setDNSServers(_ servers: [String], for services: [String]) async throws {
        var seen = Set<String>()
        let unique = services.filter { seen.insert($0).inserted }
        guard !unique.isEmpty else { throw NetworkServiceError.emptyServices }
        // 保序去重：networksetup 读回会去重，输入若有重复项会被误判为回读不一致从而触发回滚。
        var seenServer = Set<String>()
        let uniqueServers = servers.filter { seenServer.insert($0).inserted }
        for server in uniqueServers where !InputValidator.isValidDNSServer(server) {
            throw NetworkServiceError.invalidDNSServer(server)
        }
        var commands: [PrivilegedCommand] = []
        for service in unique {
            do {
                let args = try ProxyCommandBuilder.dnsArguments(servers: uniqueServers, service: service)
                commands.append(PrivilegedCommand(tool: .networksetup, arguments: args))
            } catch let error as ProxyValidationError {
                throw NetworkServiceError.commandFailed(error.localizedDescription)
            }
        }
        // 预读失败即中止：绝不把「读不到」当成 DHCP 空配置写回。
        let pre: [String: [String]]
        do {
            pre = try await readDNSServers(for: unique)
        } catch {
            throw NetworkServiceError.preReadFailed(InputValidator.sanitizeForLog(error.localizedDescription, maxLength: 200))
        }
        do {
            let result = try await executor.runPrivilegedBatch(commands, timeout: 60)
            if result.timedOut {
                // 超时前可能已写入部分服务：先按预读快照恢复，再把恢复结果带进错误。
                let rolled = await restoreDNS(pre, services: unique)
                throw NetworkServiceError.applyTimedOut(rolledBack: rolled)
            }
            if result.exitCode != 0 || NetworksetupOutputParser.isErrorOutput(result.combinedOutput) {
                let rolled = await restoreDNS(pre, services: unique)
                throw NetworkServiceError.verificationFailed(services: unique, rolledBack: rolled)
            }
        } catch let error as CommandError {
            switch error {
            case .authorizationCancelled:
                throw error
            default:
                let rolled = await restoreDNS(pre, services: unique)
                throw NetworkServiceError.commandFailed("\(error.localizedDescription)（\(rolled ? "已恢复原配置" : "恢复失败，请手动检查")）")
            }
        }
        // 回读
        let post = try await readDNSServers(for: unique)
        var mismatched: [String] = []
        for service in unique {
            guard let actual = post[service] else {
                mismatched.append(service)
                continue
            }
            if actual != uniqueServers { mismatched.append(service) }
        }
        if !mismatched.isEmpty {
            let rolled = await restoreDNS(pre, services: unique)
            throw NetworkServiceError.verificationFailed(services: mismatched, rolledBack: rolled)
        }
    }

    public func resetDNSToDHCP(for services: [String]) async throws {
        try await setDNSServers([], for: services)
    }

    private func restoreDNS(_ configs: [String: [String]], services: [String]) async -> Bool {
        do {
            var commands: [PrivilegedCommand] = []
            for service in services {
                // 没有修改前配置就不恢复：宁可报告失败，也不把服务写成 DHCP。
                guard let original = configs[service] else { return false }
                let args = try ProxyCommandBuilder.dnsArguments(servers: original, service: service)
                commands.append(PrivilegedCommand(tool: .networksetup, arguments: args))
            }
            let result = try await executor.runPrivilegedBatch(commands, timeout: 60)
            if result.timedOut || result.exitCode != 0 { return false }
            let post = try await readDNSServers(for: services)
            for service in services {
                guard let expected = configs[service], let actual = post[service], expected == actual else { return false }
            }
            return true
        } catch {
            return false
        }
    }

    /// 刷新 DNS 缓存（dscacheutil -flushcache + mDNSResponder HUP），需要管理员授权。
    public func flushDNSCache() async throws {
        let commands: [PrivilegedCommand] = [
            PrivilegedCommand(tool: .dscacheutil, arguments: ["-flushcache"]),
            // mDNSResponder 不存在（精简系统/已停用）时 killall 会报错，但缓存已刷新：显式允许忽略。
            PrivilegedCommand(tool: .killall, arguments: ["-HUP", "mDNSResponder"], allowsFailure: true)
        ]
        let result = try await executor.runPrivilegedBatch(commands, timeout: 30)
        if result.timedOut { throw NetworkServiceError.timedOut }
        if result.exitCode != 0 {
            let text = result.combinedOutput
            // 兜底：旧行为（允许忽略被上层忽略）时仍按 `No matching processes` 判定成功。
            if text.localizedCaseInsensitiveContains("No matching processes") {
                return
            }
            throw NetworkServiceError.commandFailed(InputValidator.sanitizeForLog(text, maxLength: 200))
        }
    }

    // MARK: 诊断

    public func ping(_ target: String, count: Int = 3, timeout: TimeInterval = 12) async -> PingResult {
        let value = target.trimmingCharacters(in: .whitespacesAndNewlines)
        guard InputValidator.isValidDiagnosticTarget(value) else {
            return PingResult(target: target, transmitted: 0, received: 0, packetLossPercent: 100, minMs: nil, avgMs: nil, maxMs: nil, stddevMs: nil, rawSummary: "目标不合法")
        }
        let n = max(1, min(count, 10))
        // macOS `ping` 只处理 IPv4：IPv6 目标必须走 `ping6`，且 `ping6` 没有 `-W` 毫秒参数（超时由执行器兜底）。
        let isIPv6 = InputValidator.isValidIPv6(value)
        let tool: SystemTool = isIPv6 ? .ping6 : .ping
        let arguments = isIPv6 ? ["-c", String(n), value] : ["-c", String(n), "-W", "1000", value]
        do {
            let result = try await executor.run(tool, arguments, timeout: timeout)
            if result.timedOut {
                return PingResult(target: value, transmitted: n, received: 0, packetLossPercent: 100, minMs: nil, avgMs: nil, maxMs: nil, stddevMs: nil, rawSummary: "ping 超时")
            }
            return PingOutputParser.parse(output: result.stdout, target: value)
        } catch {
            return PingResult(target: value, transmitted: 0, received: 0, packetLossPercent: 100, minMs: nil, avgMs: nil, maxMs: nil, stddevMs: nil, rawSummary: error.localizedDescription)
        }
    }

    /// DNS 查询。`server == nil` 表示走系统默认解析器（不带 `@server`）；指定服务器时以 `@server` 作为首个参数。
    public func dnsQuery(_ target: String, type: String, server: String? = nil) async -> DNSQueryResult {
        let value = target.trimmingCharacters(in: .whitespacesAndNewlines)
        let recordType = type.uppercased()
        guard InputValidator.isValidDiagnosticTarget(value), InputValidator.isValidDNSType(recordType) else {
            return DNSQueryResult(target: target, recordType: type, records: [], durationMs: 0, message: "目标或记录类型不合法")
        }
        if let server, !InputValidator.isValidDNSServer(server) {
            return DNSQueryResult(target: value, recordType: recordType, records: [], durationMs: 0, message: "DNS 服务器不合法")
        }
        let started = Date()
        do {
            var arguments = ["+short", "+time=2", "+tries=1", value, recordType]
            if let server { arguments.insert("@\(server)", at: 0) }
            let result = try await executor.run(.dig, arguments, timeout: 8)
            let duration = Date().timeIntervalSince(started) * 1000
            if result.timedOut {
                return DNSQueryResult(target: value, recordType: recordType, records: [], durationMs: duration, message: "DNS 查询超时")
            }
            let records = result.stdout.split(whereSeparator: \.isNewline).map { String($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            let message: String? = records.isEmpty ? (result.exitCode == 0 ? "无解析结果" : "DNS 查询失败（退出码 \(result.exitCode)）") : nil
            var outcome = DNSQueryResult(target: value, recordType: recordType, records: records, durationMs: duration, message: message)
            outcome.source = server.map { "指定 @\($0)" } ?? "系统默认（resolver）"
            return outcome
        } catch {
            return DNSQueryResult(target: value, recordType: recordType, records: [], durationMs: Date().timeIntervalSince(started) * 1000, message: error.localizedDescription)
        }
    }

    /// macOS 系统真实解析（`dscacheutil` → mDNSResponder + scoped resolver + `/etc/hosts`）。
    /// `recordType` 固定为 `SYSTEM`；`records` 是解析出的地址，便于与指定上游 DNS 结果对照。
    public func systemResolve(_ domain: String) async -> DNSQueryResult {
        let value = domain.trimmingCharacters(in: .whitespacesAndNewlines)
        guard InputValidator.isValidDiagnosticTarget(value) else {
            return DNSQueryResult(target: domain, recordType: "SYSTEM", records: [], durationMs: 0, message: "目标不合法")
        }
        let started = Date()
        do {
            let result = try await executor.run(.dscacheutil, ["-q", "host", "-a", "name", value], timeout: 5)
            let duration = Date().timeIntervalSince(started) * 1000
            if result.timedOut {
                return DNSQueryResult(target: value, recordType: "SYSTEM", records: [], durationMs: duration, message: "系统解析超时")
            }
            let records = Self.parseDSCacheHost(result.stdout)
            let message: String? = records.isEmpty
                ? (result.exitCode == 0 ? "系统无解析结果" : "系统解析失败（退出码 \(result.exitCode)）")
                : nil
            var outcome = DNSQueryResult(target: value, recordType: "SYSTEM", records: records, durationMs: duration, message: message)
            outcome.source = "系统解析（dscacheutil）"
            return outcome
        } catch {
            return DNSQueryResult(target: value, recordType: "SYSTEM", records: [], durationMs: Date().timeIntervalSince(started) * 1000, message: error.localizedDescription)
        }
    }

    /// 解析 `dscacheutil -q host -a name <domain>` 输出（`ip_address:` / `ipv6_address:` 两行式）。
    static func parseDSCacheHost(_ output: String) -> [String] {
        var addresses: [String] = []
        for rawLine in output.split(whereSeparator: \.isNewline) {
            let line = String(rawLine).trimmingCharacters(in: .whitespaces)
            for prefix in ["ip_address:", "ipv6_address:"] where line.hasPrefix(prefix) {
                let value = line.dropFirst(prefix.count).trimmingCharacters(in: .whitespaces)
                if InputValidator.isValidIPAddress(value), !addresses.contains(value) { addresses.append(value) }
            }
        }
        return addresses
    }

    /// 一次 DNS 对照查询的两行结果（ND-02.8）。
    public struct DNSComparison: Sendable, Equatable {
        /// 指定上游（或系统默认解析器）的 `dig` 结果。
        public let query: DNSQueryResult
        /// 系统真实解析（`dscacheutil` → mDNSResponder）结果。
        public let system: DNSQueryResult

        public init(query: DNSQueryResult, system: DNSQueryResult) {
            self.query = query
            self.system = system
        }
    }

    /// 并发跑「指定上游/默认 dig」与「系统真实解析」两行：`dig` 超时只让 query 行写超时，system 行照常展示；
    /// 两项并发 → 总耗时 ≈ 较慢的一项（验收 ND-02.8：≤ 单项 × 1.5）。
    public func dnsComparison(_ domain: String, type: String = "A", server: String? = nil) async -> DNSComparison {
        async let query = dnsQuery(domain, type: type, server: server)
        async let system = systemResolve(domain)
        return DNSComparison(query: await query, system: await system)
    }
}

/// 诊断用的共享 ephemeral 会话（AU-13）：原先每次诊断都新建 `URLSession` 且从不 `invalidate`，
/// 连续诊断会堆积会话与连接池。改为单一复用会话，逐次超时用 `URLRequest.timeoutInterval` 表达。
public enum DiagnosticHTTP {
    public typealias Fetcher = @Sendable (URLRequest) async throws -> (Data, URLResponse)

    public static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 6
        configuration.timeoutIntervalForResource = 8
        configuration.waitsForConnectivity = false
        return URLSession(configuration: configuration)
    }()

    public static let defaultFetcher: Fetcher = { try await session.data(for: $0) }

    /// 显式禁用系统代理的会话：`connectionProxyDictionary = [:]` 表示「不使用任何代理」，
    /// 用来区分「直连出口 IP」与「当前通道出口 IP」（ND-03）。
    public static let directSession: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 6
        configuration.timeoutIntervalForResource = 8
        configuration.waitsForConnectivity = false
        configuration.connectionProxyDictionary = [:]
        return URLSession(configuration: configuration)
    }()

    public static let directFetcher: Fetcher = { try await directSession.data(for: $0) }
}

/// 公网出口 IP 查询：仅用户主动触发，失败降级不编造。
public enum PublicIPService {
    /// 单个公网 IP 源。主源返回 JSON（`{"ip":"..."}`），备用源返回纯文本。
    public struct Source: Sendable, Equatable {
        public enum Payload: String, Sendable {
            case jsonIP
            case plainText
        }

        public let name: String
        public let url: String
        public let payload: Payload

        public init(name: String, url: String, payload: Payload) {
            self.name = name
            self.url = url
            self.payload = payload
        }
    }

    /// 主备源（ND-03）：按顺序降级，任一成功即返回。
    public static let sources: [Source] = [
        Source(name: "api.ipify.org", url: "https://api.ipify.org?format=json", payload: .jsonIP),
        Source(name: "icanhazip.com", url: "https://icanhazip.com", payload: .plainText),
        Source(name: "ip.sb", url: "https://ip.sb", payload: .plainText)
    ]

    public static var endpointString: String { sources[0].url }

    /// `fetcher` 仅用于测试注入（不发真实网络请求）。
    public static func query(timeout: TimeInterval = 6, fetcher: DiagnosticHTTP.Fetcher? = nil) async -> PublicIPState {
        await query(sources: sources, timeout: timeout, fetcher: fetcher ?? DiagnosticHTTP.defaultFetcher)
    }

    /// 直连出口 vs 当前通道出口双栏查询（ND-03）。只在用户主动点击时调用，构造/闲置期零网络请求。
    public static func queryChannels(
        timeout: TimeInterval = 6,
        directFetcher: DiagnosticHTTP.Fetcher? = nil,
        proxiedFetcher: DiagnosticHTTP.Fetcher? = nil
    ) async -> DualChannelPublicIP {
        async let direct = query(sources: sources, timeout: timeout, fetcher: directFetcher ?? DiagnosticHTTP.directFetcher)
        async let proxied = query(sources: sources, timeout: timeout, fetcher: proxiedFetcher ?? DiagnosticHTTP.defaultFetcher)
        return DualChannelPublicIP(direct: await direct, proxied: await proxied, queriedAt: Date())
    }

    /// 依次尝试主备源；全部失败时把每个源的原因拼进降级文案（不编造 IP）。
    static func query(sources: [Source], timeout: TimeInterval, fetcher: @escaping DiagnosticHTTP.Fetcher) async -> PublicIPState {
        var failures: [String] = []
        for source in sources {
            guard let url = URL(string: source.url) else {
                failures.append("\(source.name) 地址无效")
                continue
            }
            var request = URLRequest(url: url)
            request.httpMethod = "GET"
            request.timeoutInterval = timeout
            request.setValue(source.payload == .jsonIP ? "application/json" : "text/plain", forHTTPHeaderField: "Accept")
            request.setValue("SysBox/1.0 (manual public IP query)", forHTTPHeaderField: "User-Agent")
            do {
                let (data, response) = try await fetcher(request)
                guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                    failures.append("\(source.name) 响应异常状态")
                    continue
                }
                guard let ip = parseIP(data: data, payload: source.payload), InputValidator.isValidIPAddress(ip) else {
                    failures.append("\(source.name) 响应无法解析")
                    continue
                }
                return .success(ip: ip, provider: source.name, queriedAt: Date())
            } catch {
                failures.append("\(source.name) 查询失败：\(InputValidator.sanitizeForLog(error.localizedDescription, maxLength: 80))")
            }
        }
        return .unavailable(reason: "公网 IP 查询失败（主备源均不可用）：" + failures.joined(separator: "；"))
    }

    private static func parseIP(data: Data, payload: Source.Payload) -> String? {
        switch payload {
        case .jsonIP:
            guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let ip = object["ip"] as? String else { return nil }
            return ip.trimmingCharacters(in: .whitespacesAndNewlines)
        case .plainText:
            let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? nil : text
        }
    }
}

/// ND-03 双通道结果：`direct` 显式禁用系统代理，`proxied` 跟随系统代理。
public struct DualChannelPublicIP: Sendable, Equatable {
    public let direct: PublicIPState
    public let proxied: PublicIPState
    public let queriedAt: Date

    public init(direct: PublicIPState, proxied: PublicIPState, queriedAt: Date = Date()) {
        self.direct = direct
        self.proxied = proxied
        self.queriedAt = queriedAt
    }

    public var directIP: String? { direct.ipAddress }
    public var proxiedIP: String? { proxied.ipAddress }

    /// 两个通道都成功且出口 IP 不同 → 说明当前确实走了代理/VPN。
    public var isExitDifferent: Bool {
        guard let directIP, let proxiedIP else { return false }
        return directIP != proxiedIP
    }
}

/// 契约名（ND-03 / F2）：Store 侧暴露的双通道出口状态。
public typealias PublicIPChannels = DualChannelPublicIP

/// 连通性测试：网关 Ping、公网 DNS 解析耗时、HTTPS 延迟。仅在用户点击「开始检测」时执行。
public final class ConnectivityService: @unchecked Sendable {
    private let network: NetworkInfoService
    private let fetcher: DiagnosticHTTP.Fetcher

    /// `fetcher` 仅用于测试注入（不发真实网络请求）。
    public init(networkInfoService: NetworkInfoService = NetworkInfoService(), fetcher: DiagnosticHTTP.Fetcher? = nil) {
        self.network = networkInfoService
        self.fetcher = fetcher ?? DiagnosticHTTP.defaultFetcher
    }

    public func testGateway(_ gateway: String?) async -> ConnectivityResult {
        guard let gateway, InputValidator.isValidDiagnosticTarget(gateway) else {
            return ConnectivityResult(kind: .gateway, target: gateway ?? "默认网关", success: false, latencyMs: nil, message: "未找到默认网关")
        }
        let ping = await network.ping(gateway, count: 1, timeout: 6)
        return ConnectivityResult(
            kind: .gateway,
            target: gateway,
            success: ping.received > 0,
            latencyMs: ping.received > 0 ? ping.avgMs : nil,
            message: ping.received > 0 ? nil : "网关无响应（可能禁 Ping 或不可达）"
        )
    }

    /// 真实并发执行 `dig @223.5.5.5` 与 `@1.1.1.1`（ND-01 修正旧版「假装指定服务器」）。
    public func testPublicDNS() async -> ConnectivityResult {
        let started = Date()
        async let primaryProbe = network.dnsQuery("apple.com", type: "A", server: "223.5.5.5")
        async let backupProbe = network.dnsQuery("apple.com", type: "A", server: "1.1.1.1")
        let primary = await primaryProbe
        let backup = await backupProbe
        if primary.succeeded {
            return ConnectivityResult(kind: .publicDNS, target: "apple.com @223.5.5.5", success: true, latencyMs: Date().timeIntervalSince(started) * 1000, message: nil)
        }
        if backup.succeeded {
            return ConnectivityResult(
                kind: .publicDNS,
                target: "apple.com @1.1.1.1",
                success: true,
                latencyMs: Date().timeIntervalSince(started) * 1000,
                message: "223.5.5.5 不可用，已切换到 1.1.1.1"
            )
        }
        let reason = primary.message ?? backup.message ?? "公共 DNS 解析失败"
        return ConnectivityResult(kind: .publicDNS, target: "apple.com @223.5.5.5 / @1.1.1.1", success: false, latencyMs: nil, message: reason)
    }

    public func testHTTPS() async -> ConnectivityResult {
        guard let url = URL(string: "https://www.apple.com/library/test/success.html") else {
            return ConnectivityResult(kind: .https, target: "apple.com", success: false, message: "测试地址无效")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 6
        let started = Date()
        do {
            let (_, response) = try await fetcher(request)
            let elapsed = Date().timeIntervalSince(started) * 1000
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            let ok = (200..<400).contains(code)
            return ConnectivityResult(kind: .https, target: "apple.com", success: ok, latencyMs: elapsed, message: ok ? nil : "HTTPS 返回状态码 \(code)")
        } catch {
            return ConnectivityResult(kind: .https, target: "apple.com", success: false, latencyMs: nil, message: "HTTPS 请求失败：\(InputValidator.sanitizeForLog(error.localizedDescription, maxLength: 100))")
        }
    }
}
