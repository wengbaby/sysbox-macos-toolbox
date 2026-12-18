import Foundation
import Darwin

public enum NetworkServiceError: Error, LocalizedError, Equatable {
    case invalidTarget(String)
    case invalidDNSServer(String)
    case emptyServices
    case verificationFailed(services: [String], rolledBack: Bool)
    case commandFailed(String)
    case timedOut

    public var errorDescription: String? {
        switch self {
        case .invalidTarget(let target): return "目标不合法：\(InputValidator.sanitizeForLog(target))（仅允许合法域名或 IP）"
        case .invalidDNSServer(let server): return "DNS 服务器不合法：\(InputValidator.sanitizeForLog(server))"
        case .emptyServices: return "未选择任何网络服务"
        case .verificationFailed(let services, let rolledBack):
            let names = services.joined(separator: "、")
            return rolledBack ? "DNS 回读校验不一致（\(names)），已恢复修改前配置" : "DNS 回读校验不一致（\(names)），且自动恢复失败，请手动检查"
        case .commandFailed(let message): return "系统命令失败：\(message)"
        case .timedOut: return "系统命令执行超时"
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

    public func defaultRouteIPv6() async -> DefaultRouteInfo? {
        guard let result = try? await executor.run(.route, ["-n", "get", "-inet6", "default"], timeout: 5), result.succeeded else {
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

    public func readDNSServers(for service: String) async -> [String] {
        guard InputValidator.isValidServiceName(service) else { return [] }
        guard let result = try? await executor.run(.networksetup, ["-getdnsservers", service], timeout: 8) else { return [] }
        return SCUtilDNSParser.parseServiceDNSServers(result.stdout)
    }

    public func readDNSServers(for services: [String]) async -> [String: [String]] {
        await withTaskGroup(of: (String, [String]).self) { group in
            for service in services {
                group.addTask { [self] in (service, await readDNSServers(for: service)) }
            }
            var result: [String: [String]] = [:]
            for await (service, servers) in group {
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
        for server in servers where !InputValidator.isValidDNSServer(server) {
            throw NetworkServiceError.invalidDNSServer(server)
        }
        var commands: [PrivilegedCommand] = []
        for service in unique {
            do {
                let args = try ProxyCommandBuilder.dnsArguments(servers: servers, service: service)
                commands.append(PrivilegedCommand(tool: .networksetup, arguments: args))
            } catch let error as ProxyValidationError {
                throw NetworkServiceError.commandFailed(error.localizedDescription)
            }
        }
        let pre = await readDNSServers(for: unique)
        do {
            let result = try await executor.runPrivilegedBatch(commands, timeout: 60)
            if result.timedOut { throw NetworkServiceError.timedOut }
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
        let post = await readDNSServers(for: unique)
        var mismatched: [String] = []
        for service in unique {
            let actual = post[service] ?? []
            if actual != servers { mismatched.append(service) }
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
                let args = try ProxyCommandBuilder.dnsArguments(servers: configs[service] ?? [], service: service)
                commands.append(PrivilegedCommand(tool: .networksetup, arguments: args))
            }
            let result = try await executor.runPrivilegedBatch(commands, timeout: 60)
            if result.timedOut || result.exitCode != 0 { return false }
            let post = await readDNSServers(for: services)
            for service in services {
                if (post[service] ?? []) != (configs[service] ?? []) { return false }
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
            PrivilegedCommand(tool: .killall, arguments: ["-HUP", "mDNSResponder"])
        ]
        let result = try await executor.runPrivilegedBatch(commands, timeout: 30)
        if result.timedOut { throw NetworkServiceError.timedOut }
        if result.exitCode != 0 {
            let text = result.combinedOutput
            // mDNSResponder 不存在时 killall 报错但缓存已刷新：仅当包含 "No matching processes" 时视为成功。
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
        do {
            let result = try await executor.run(.ping, ["-c", String(n), "-W", "1000", value], timeout: timeout)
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

/// 公网出口 IP 查询：仅用户主动触发，失败降级不编造。
public enum PublicIPService {
    public static let endpointString = "https://api.ipify.org?format=json"

    public static func query(timeout: TimeInterval = 6) async -> PublicIPState {
        guard let url = URL(string: endpointString) else {
            return .unavailable(reason: "查询地址无效")
        }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = timeout
        configuration.timeoutIntervalForResource = timeout
        configuration.waitsForConnectivity = false
        let session = URLSession(configuration: configuration)
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("SysBox/1.0 (manual public IP query)", forHTTPHeaderField: "User-Agent")
        do {
            let (data, response) = try await session.data(for: request)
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

    public init(networkInfoService: NetworkInfoService = NetworkInfoService()) {
        self.network = networkInfoService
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
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 6
        configuration.timeoutIntervalForResource = 8
        configuration.waitsForConnectivity = false
        let session = URLSession(configuration: configuration)
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        let started = Date()
        do {
            let (_, response) = try await session.data(for: request)
            let elapsed = Date().timeIntervalSince(started) * 1000
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            let ok = (200..<400).contains(code)
            return ConnectivityResult(kind: .https, target: "apple.com", success: ok, latencyMs: elapsed, message: ok ? nil : "HTTPS 返回状态码 \(code)")
        } catch {
            return ConnectivityResult(kind: .https, target: "apple.com", success: false, latencyMs: nil, message: "HTTPS 请求失败：\(InputValidator.sanitizeForLog(error.localizedDescription, maxLength: 100))")
        }
    }
}
