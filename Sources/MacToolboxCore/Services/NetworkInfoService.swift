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

    public func dnsQuery(_ target: String, type: String) async -> DNSQueryResult {
        let value = target.trimmingCharacters(in: .whitespacesAndNewlines)
        let recordType = type.uppercased()
        guard InputValidator.isValidDiagnosticTarget(value), InputValidator.isValidDNSType(recordType) else {
            return DNSQueryResult(target: target, recordType: type, records: [], durationMs: 0, message: "目标或记录类型不合法")
        }
        let started = Date()
        do {
            let result = try await executor.run(.dig, ["+short", "+time=2", "+tries=1", value, recordType], timeout: 8)
            let duration = Date().timeIntervalSince(started) * 1000
            if result.timedOut {
                return DNSQueryResult(target: value, recordType: recordType, records: [], durationMs: duration, message: "DNS 查询超时")
            }
            let records = result.stdout.split(whereSeparator: \.isNewline).map { String($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            let message: String? = records.isEmpty ? (result.exitCode == 0 ? "无解析结果" : "DNS 查询失败（退出码 \(result.exitCode)）") : nil
            return DNSQueryResult(target: value, recordType: recordType, records: records, durationMs: duration, message: message)
        } catch {
            return DNSQueryResult(target: value, recordType: recordType, records: [], durationMs: Date().timeIntervalSince(started) * 1000, message: error.localizedDescription)
        }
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
}

/// 公网出口 IP 查询：仅用户主动触发，失败降级不编造。
public enum PublicIPService {
    public static let endpointString = "https://api.ipify.org?format=json"

    /// `fetcher` 仅用于测试注入（不发真实网络请求）。
    public static func query(timeout: TimeInterval = 6, fetcher: DiagnosticHTTP.Fetcher? = nil) async -> PublicIPState {
        guard let url = URL(string: endpointString) else {
            return .unavailable(reason: "查询地址无效")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = timeout
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("SysBox/1.0 (manual public IP query)", forHTTPHeaderField: "User-Agent")
        do {
            let (data, response) = try await (fetcher ?? DiagnosticHTTP.defaultFetcher)(request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                return .unavailable(reason: "公网 IP 查询服务返回异常状态")
            }
            guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let ip = object["ip"] as? String, InputValidator.isValidIPAddress(ip) else {
                return .unavailable(reason: "公网 IP 查询响应无法解析")
            }
            return .success(ip: ip, provider: "api.ipify.org", queriedAt: Date())
        } catch {
            return .unavailable(reason: "公网 IP 查询失败：\(InputValidator.sanitizeForLog(error.localizedDescription, maxLength: 120))")
        }
    }
}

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

    public func testPublicDNS() async -> ConnectivityResult {
        let target = "223.5.5.5"
        let started = Date()
        let result = await network.dnsQuery("apple.com", type: "A")
        let latency = Date().timeIntervalSince(started) * 1000
        guard result.succeeded else {
            return ConnectivityResult(kind: .publicDNS, target: target, success: false, latencyMs: nil, message: result.message ?? "DNS 解析失败")
        }
        // 同时测试公共 DNS 连通性：无法直接指定服务器（保持零额外命令），用解析成功代表 DNS 可用。
        return ConnectivityResult(kind: .publicDNS, target: "apple.com（DNS A 记录）", success: true, latencyMs: latency, message: nil)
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
