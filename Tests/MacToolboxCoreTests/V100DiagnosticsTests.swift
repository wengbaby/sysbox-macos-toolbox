import XCTest
@testable import MacToolboxCore

// MARK: - 可编排的命令执行器（记录参数 + 可控延迟）

final class DiagnosticsScriptedExecutor: SystemCommandExecuting, @unchecked Sendable {
    struct Call: Equatable {
        let tool: SystemTool
        let arguments: [String]
    }

    private let lock = NSLock()
    private var recorded: [Call] = []
    private let delayNanoseconds: UInt64
    private let handler: @Sendable (SystemTool, [String]) -> CommandResult

    init(delayNanoseconds: UInt64 = 0, handler: @escaping @Sendable (SystemTool, [String]) -> CommandResult = DiagnosticsScriptedExecutor.emptyReply) {
        self.delayNanoseconds = delayNanoseconds
        self.handler = handler
    }

    static let emptyReply: @Sendable (SystemTool, [String]) -> CommandResult = { tool, arguments in
        CommandResult(executable: tool.rawValue, arguments: arguments, exitCode: 0, stdout: "", stderr: "")
    }

    var calls: [Call] { lock.withLock { recorded } }

    func calls(of tool: SystemTool) -> [[String]] {
        calls.filter { $0.tool == tool }.map(\.arguments)
    }

    func run(_ tool: SystemTool, arguments: [String], timeout: TimeInterval) async throws -> CommandResult {
        lock.withLock { recorded.append(Call(tool: tool, arguments: arguments)) }
        if delayNanoseconds > 0 { try? await Task.sleep(nanoseconds: delayNanoseconds) }
        return handler(tool, arguments)
    }

    func runPrivileged(_ tool: SystemTool, arguments: [String], timeout: TimeInterval) async throws -> CommandResult {
        CommandResult(executable: tool.rawValue, arguments: arguments, exitCode: 0, stdout: "", stderr: "")
    }

    func runPrivilegedBatch(_ commands: [PrivilegedCommand], timeout: TimeInterval) async throws -> CommandResult {
        CommandResult(executable: "fake(privileged)", arguments: [], exitCode: 0, stdout: "", stderr: "")
    }
}

// MARK: - 5 类故障矩阵（纯函数评估，无 I/O）

final class NetworkHealthMatrixTests: XCTestCase {

    private func interface(_ name: String, up: Bool = true, running: Bool = true, v4: [String] = []) -> NetworkInterfaceInfo {
        NetworkInterfaceInfo(
            name: name,
            isUp: up,
            isRunning: running,
            isLoopback: name.hasPrefix("lo"),
            isVirtual: name.hasPrefix("utun") || name.hasPrefix("awdl"),
            ipv4Addresses: v4.map { IPv4AddressInfo(address: $0, netmask: "255.255.255.0") },
            typeDescription: NetworkInterfaceInfo.typeDescription(for: name),
            isDefaultRouteInterface: name == "en0"
        )
    }

    private func route(_ destination: String, _ gateway: String, _ netif: String) -> RouteEntry {
        RouteEntry(
            destination: destination,
            gateway: gateway,
            flags: "UGSc",
            interfaceName: netif,
            isDefault: destination == "default",
            isIPv6: false,
            isVPNTunnel: netif.hasPrefix("utun")
        )
    }

    private func ping(_ target: String, received: Int) -> PingResult {
        PingResult(
            target: target,
            transmitted: max(received, 1),
            received: received,
            packetLossPercent: received > 0 ? 0 : 100,
            minMs: received > 0 ? 1.2 : nil,
            avgMs: received > 0 ? 1.4 : nil,
            maxMs: received > 0 ? 1.7 : nil,
            stddevMs: received > 0 ? 0.2 : nil,
            rawSummary: ""
        )
    }

    private func okResolution(_ domain: String, _ address: String = "17.253.144.10") -> ResolutionProbe {
        ResolutionProbe(label: "系统解析（mDNSResponder）", domain: domain, addresses: [address])
    }

    private var baseFacts: NetworkDiagnosticsFacts {
        NetworkDiagnosticsFacts(
            interfaces: [interface("en0", v4: ["192.168.1.20"]), interface("utun3")],
            defaultRoute: DefaultRouteInfo(gateway: "192.168.1.1", interfaceName: "en0"),
            routes: [route("default", "192.168.1.1", "en0"), route("10.8.0/24", "utun4", "utun4")],
            localProxyProbes: [],
            systemProxyEnabled: false,
            dnsResolvers: [DNSResolverInfo(index: 0, servers: ["192.168.1.1"])],
            systemResolution: okResolution("apple.com"),
            directDNSProbes: [
                ResolutionProbe(label: "223.5.5.5", domain: "apple.com", addresses: ["17.253.144.10"]),
                ResolutionProbe(label: "1.1.1.1", domain: "apple.com", addresses: ["17.253.144.10"])
            ],
            gatewayPing: ping("192.168.1.1", received: 1),
            publicIPPing: ping("223.5.5.5", received: 1),
            directHTTPS: HTTPSProbe(label: "直连", url: NetworkDiagnosticsService.httpsTarget, success: true, latencyMs: 120),
            proxiedHTTPS: HTTPSProbe(label: "当前通道", url: NetworkDiagnosticsService.httpsTarget, success: true, latencyMs: 130),
            proxyCoreProcesses: []
        )
    }

    /// ① 正常上网。
    func testScenarioHealthy() {
        let report = NetworkHealthEvaluator.evaluate(baseFacts)
        XCTAssertEqual(report.overall, .healthy, report.summary)
        XCTAssertEqual(report.rootCauses, [.healthy])
        XCTAssertTrue(report.recommendations.isEmpty)
        XCTAssertEqual(report.layers.count, 6)
        XCTAssertEqual(report.layers.map(\.layer), NetworkDiagnosticsLayer.allCases)
        XCTAssertEqual(report.layer(.interfaceAndAddress)?.status, .ok)
        XCTAssertEqual(report.layer(.routeAndTunnel)?.status, .ok)
        XCTAssertEqual(report.layer(.proxyChain)?.status, .ok)
        XCTAssertEqual(report.layer(.dns)?.status, .ok)
        XCTAssertEqual(report.layer(.gatewayAndHTTPS)?.status, .ok)
        XCTAssertTrue(report.summary.contains("未发现异常"), report.summary)
        XCTAssertTrue(report.recommendedRepair.isEmpty, "矩阵 ①：无推荐修复（空数组 = nil）")
    }

    /// ② 死代理阻断：代理开着 127.0.0.1:7890 但端口无监听，直连 HTTPS 通。
    func testScenarioDeadProxy() {
        var facts = baseFacts
        facts.localProxyProbes = [LocalPortProbe(service: "Wi-Fi", host: "127.0.0.1", port: 7890, reachable: false)]
        facts.systemProxyEnabled = true
        facts.proxiedHTTPS = HTTPSProbe(label: "当前通道", url: NetworkDiagnosticsService.httpsTarget, success: false, message: "HTTPS 请求失败：Could not connect to the server.")

        let report = NetworkHealthEvaluator.evaluate(facts)
        XCTAssertEqual(report.overall, .degraded)
        XCTAssertTrue(report.rootCauses.contains(.deadProxy), "\(report.rootCauses)")
        XCTAssertEqual(report.layer(.proxyChain)?.status, .critical)
        XCTAssertTrue(report.layer(.proxyChain)?.summary.contains("死代理阻断") ?? false)
        XCTAssertEqual(report.recommendedRepair, [.clearDeadProxy])
        XCTAssertEqual(report.layer(.gatewayAndHTTPS)?.status, .critical, "直连通、代理不通必须被判为代理通道故障")
        XCTAssertTrue(report.layer(.gatewayAndHTTPS)?.summary.contains("系统代理配置故障") ?? false, report.layer(.gatewayAndHTTPS)?.summary ?? "")
        XCTAssertEqual(report.layer(.dns)?.status, .ok, "矩阵 ②：DNS 必须 normal")
    }

    /// ③ TUN 退出后 Fake-IP DNS 残留：DNS=198.18.0.2 + 系统解析失败 + dig @223.5.5.5 成功。
    func testScenarioFakeIPDNSResidue() {
        var facts = baseFacts
        facts.dnsResolvers = [DNSResolverInfo(index: 0, servers: ["198.18.0.2"])]
        facts.systemResolution = ResolutionProbe(
            label: "系统解析（mDNSResponder）",
            domain: "apple.com",
            addresses: [],
            message: "系统无解析结果"
        )

        let report = NetworkHealthEvaluator.evaluate(facts)
        XCTAssertEqual(report.overall, .degraded)
        XCTAssertTrue(report.rootCauses.contains(.fakeIPDNSResidue), "\(report.rootCauses)")
        XCTAssertEqual(report.layer(.dns)?.status, .critical)
        XCTAssertTrue(report.layer(.dns)?.summary.contains("本机 DNS 配置/缓存污染（非外网断连）") ?? false, report.layer(.dns)?.summary ?? "")
        XCTAssertEqual(report.layer(.routeAndTunnel)?.status, .ok, "矩阵 ③：L2 必须 normal")
        XCTAssertEqual(report.layer(.proxyChain)?.status, .ok, "矩阵 ③：L3 必须 normal")
        XCTAssertEqual(report.recommendedRepair, [.restoreDHCPDNS, .flushDNSCache])
        XCTAssertEqual(report.layers[3].level, .critical, "level 是 status 的验收别名")
    }

    /// ③b 系统解析返回 Fake-IP 段地址（解析「成功」但被污染）。
    func testScenarioSystemResolutionPollutedByFakeIP() {
        var facts = baseFacts
        facts.systemResolution = okResolution("apple.com", "198.18.0.7")

        let report = NetworkHealthEvaluator.evaluate(facts)
        XCTAssertTrue(report.rootCauses.contains(.fakeIPDNSResidue), "\(report.rootCauses)")
        XCTAssertEqual(report.layer(.dns)?.status, .critical)
        XCTAssertTrue(report.layer(.dns)?.summary.contains("Fake-IP") ?? false, report.layer(.dns)?.summary ?? "")
    }

    /// ④ TUN 退出后 0/1 & 128.0/1 指向 utun 的残留路由，且无代理进程在跑。
    func testScenarioOrphanTunnelRoute() {
        var facts = baseFacts
        facts.interfaces = [interface("en0", v4: ["192.168.1.20"]), interface("utun3", running: false)]
        facts.routes = [
            route("default", "192.168.1.1", "en0"),
            route("0/1", "198.18.0.1", "utun3"),
            route("128.0/1", "198.18.0.1", "utun3")
        ]

        let report = NetworkHealthEvaluator.evaluate(facts)
        XCTAssertEqual(report.overall, .degraded)
        XCTAssertTrue(report.rootCauses.contains(.orphanTunnelRoute), "\(report.rootCauses)")
        XCTAssertEqual(report.layer(.routeAndTunnel)?.status, .critical)
        XCTAssertTrue(report.layer(.routeAndTunnel)?.summary.contains("疑似 TUN 退出残留路由") ?? false, report.layer(.routeAndTunnel)?.summary ?? "")
        XCTAssertTrue(report.layer(.routeAndTunnel)?.details.contains { $0.contains("0/1") && $0.contains("utun3") } ?? false, "命中集合必须列在 details")
        XCTAssertEqual(report.recommendedRepair, [.tunExitRepair])
        XCTAssertEqual(report.layer(.interfaceAndAddress)?.status, .ok)
        XCTAssertTrue(report.layer(.interfaceAndAddress)?.details.contains { $0.contains("utun3") && $0.contains("无数据通道") } ?? false, "L1 必须列出 utun3 状态")
    }

    /// ④b 同样的路由但代理进程还在跑 → 只是告警（TUN 生效中），不判残留。
    func testTunnelRoutesWithLiveProxyProcessIsNotOrphan() {
        var facts = baseFacts
        facts.routes = [route("default", "192.168.1.1", "en0"), route("0/1", "198.18.0.1", "utun3")]
        facts.proxyCoreProcesses = ["mihomo"]

        let report = NetworkHealthEvaluator.evaluate(facts)
        XCTAssertFalse(report.rootCauses.contains(.orphanTunnelRoute), "\(report.rootCauses)")
        XCTAssertEqual(report.layer(.routeAndTunnel)?.status, .ok, "N1：信息级，不是告警/异常")
        XCTAssertTrue(report.layer(.routeAndTunnel)?.summary.contains("TUN 路由生效中（代理进程在运行）") ?? false, report.layer(.routeAndTunnel)?.summary ?? "")
        XCTAssertFalse(report.recommendedRepair.contains(.tunExitRepair))
    }

    /// ⑤ 物理断网：无默认路由 + 169.254 自指派地址 + 外网全不可达。
    func testScenarioPhysicalOffline() {
        var facts = baseFacts
        facts.interfaces = [interface("en0", running: false, v4: ["169.254.10.20"])]
        facts.defaultRoute = nil
        facts.routes = []
        facts.dnsResolvers = []
        facts.systemResolution = ResolutionProbe(label: "系统解析（mDNSResponder）", domain: "apple.com", addresses: [], message: "系统无解析结果")
        facts.directDNSProbes = [
            ResolutionProbe(label: "223.5.5.5", domain: "apple.com", addresses: [], message: "DNS 查询超时"),
            ResolutionProbe(label: "1.1.1.1", domain: "apple.com", addresses: [], message: "DNS 查询超时")
        ]
        facts.gatewayPing = nil
        facts.publicIPPing = ping("223.5.5.5", received: 0)
        facts.directHTTPS = HTTPSProbe(label: "直连", url: NetworkDiagnosticsService.httpsTarget, success: false, message: "HTTPS 请求失败")
        facts.proxiedHTTPS = HTTPSProbe(label: "当前通道", url: NetworkDiagnosticsService.httpsTarget, success: false, message: "HTTPS 请求失败")

        let report = NetworkHealthEvaluator.evaluate(facts)
        XCTAssertEqual(report.overall, .offline)
        XCTAssertTrue(report.rootCauses.contains(.physicalOffline), "\(report.rootCauses)")
        XCTAssertEqual(report.layer(.interfaceAndAddress)?.status, .critical, "矩阵 ⑤：L1 = error")
        XCTAssertEqual(report.layer(.routeAndTunnel)?.status, .critical, "矩阵 ⑤：L2 = error（无默认路由）")
        XCTAssertEqual(report.layer(.dns)?.status, .critical, "矩阵 ⑤：L4 = error")
        XCTAssertTrue(report.layer(.dns)?.summary.contains("外网不可达") ?? false, report.layer(.dns)?.summary ?? "")
        XCTAssertEqual(report.layer(.gatewayAndHTTPS)?.status, .critical)
        XCTAssertTrue(report.layer(.gatewayAndHTTPS)?.summary.contains("外网不可达") ?? false)
        XCTAssertTrue(report.summary.contains("已断网"))
        XCTAssertEqual(report.recommendedRepair, [.renewDHCP, .resetActiveInterface], "只推荐 L3，不得推荐 L4 重启 configd")
        XCTAssertFalse(report.rootCauses.contains(.deadProxy), "物理断网不得归因代理")
    }

    /// ND-01.8：DNS 指向本机回环但 53 无监听 → **warning**「DNS 配置异常」，且文案不得与外网不可达混淆。
    func testLoopbackDNSWithoutListenerIsConfigAnomaly() {
        var facts = baseFacts
        facts.dnsResolvers = [DNSResolverInfo(index: 0, servers: ["127.0.0.1"])]
        facts.systemProxyEnabled = true
        facts.localProxyProbes = []

        let report = NetworkHealthEvaluator.evaluate(facts)
        XCTAssertEqual(report.layer(.dns)?.status, .warning)
        XCTAssertTrue(report.layer(.dns)?.summary.contains("DNS 配置异常") ?? false, report.layer(.dns)?.summary ?? "")
        XCTAssertFalse(report.layer(.dns)?.summary.contains("外网不可达") ?? true, "两种结论不得混用")
        XCTAssertFalse(report.rootCauses.contains(.deadProxy))
    }

    /// N2：系统代理指向非本机 → 不探活、不判死代理，结论写「未检查（非本机代理）」。
    func testNonLocalProxyIsNotProbed() {
        var facts = baseFacts
        facts.systemProxyEnabled = true
        facts.localProxyProbes = []
        facts.proxiedHTTPS = HTTPSProbe(label: "当前通道", url: NetworkDiagnosticsService.httpsTarget, success: true, latencyMs: 90)

        let report = NetworkHealthEvaluator.evaluate(facts)
        XCTAssertEqual(report.layer(.proxyChain)?.status, .ok)
        XCTAssertEqual(report.layer(.proxyChain)?.summary, "未检查（非本机代理）")
        XCTAssertFalse(report.rootCauses.contains(.deadProxy), "\(report.rootCauses)")
        XCTAssertTrue(report.recommendedRepair.isEmpty)
    }

    /// N3：DNS 配置是 Fake-IP 但系统解析成功 → 只报 warning「可疑」，不得报解析失败/已断网。
    func testFakeIPConfigWithWorkingResolutionIsOnlyWarning() {
        var facts = baseFacts
        facts.dnsResolvers = [DNSResolverInfo(index: 0, servers: ["198.18.0.2"])]

        let report = NetworkHealthEvaluator.evaluate(facts)
        XCTAssertEqual(report.layer(.dns)?.status, .warning)
        XCTAssertTrue(report.layer(.dns)?.summary.contains("DNS 配置指向 Fake-IP 段（可疑）") ?? false, report.layer(.dns)?.summary ?? "")
        XCTAssertNotEqual(report.overall, .offline)
        XCTAssertFalse(report.layer(.dns)?.summary.contains("解析失败") ?? true)
    }

    /// ND-01.2：接口在运行但没有任何有效 IPv4 → error。
    func testActiveInterfaceWithoutIPv4IsCritical() {
        var facts = baseFacts
        facts.interfaces = [interface("en0", v4: [])]

        let report = NetworkHealthEvaluator.evaluate(facts)
        XCTAssertEqual(report.layer(.interfaceAndAddress)?.status, .critical)
        XCTAssertTrue(report.layer(.interfaceAndAddress)?.summary.contains("有效 IPv4") ?? false)
    }
}

// MARK: - ND-01 服务层：命令形状、并发、取消、零请求

final class NetworkDiagnosticsServiceTests: XCTestCase {

    private func makeExecutor(delayNanoseconds: UInt64 = 0) -> DiagnosticsScriptedExecutor {
        DiagnosticsScriptedExecutor(delayNanoseconds: delayNanoseconds) { tool, arguments in
            let stdout: String
            switch tool {
            case .route:
                stdout = "gateway: 192.168.1.1\ninterface: en0\n"
            case .netstat:
                stdout = "Destination        Gateway            Flags        Netif Expire\ndefault            192.168.1.1        UGScg          en0\n"
            case .dig:
                stdout = "17.253.144.10\n"
            case .dscacheutil:
                stdout = "name: apple.com\nip_address: 17.253.144.10\n\nname: apple.com\nipv6_address: 2620:149:af0::10\n"
            case .ps:
                stdout = "/sbin/launchd\n/opt/homebrew/bin/mihomo\n"
            case .ping, .ping6:
                stdout = "1 packets transmitted, 1 packets received, 0.0% packet loss\nround-trip min/avg/max/stddev = 1.0/1.0/1.0/0.0 ms\n"
            default:
                stdout = ""
            }
            return CommandResult(executable: tool.rawValue, arguments: arguments, exitCode: 0, stdout: stdout, stderr: "")
        }
    }

    private func okFetcher() -> DiagnosticHTTP.Fetcher {
        let response = HTTPURLResponse(url: URL(string: NetworkDiagnosticsService.httpsTarget)!, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil)!
        return { _ in (Data(), response) }
    }

    private final class ReachableProbe: LocalPortProbing, @unchecked Sendable {
        let reachable: Bool
        private let lock = NSLock()
        private var recorded: [(host: String, port: Int, timeoutMs: Int)] = []

        init(reachable: Bool) { self.reachable = reachable }

        var calls: [(host: String, port: Int, timeoutMs: Int)] { lock.withLock { recorded } }

        func isReachable(host: String, port: Int, timeoutMs: Int) async -> Bool {
            lock.withLock { recorded.append((host, port, timeoutMs)) }
            return reachable
        }
    }

    private func makeService(_ executor: DiagnosticsScriptedExecutor, reachable: Bool = true) -> NetworkDiagnosticsService {
        NetworkDiagnosticsService(
            executor: executor,
            fetcher: okFetcher(),
            directFetcher: okFetcher(),
            portProbe: ReachableProbe(reachable: reachable)
        )
    }

    /// 初始化本身零请求、零命令（「未点击零请求」的 Core 保证）。
    func testInitIssuesNoRequestsOrCommands() async throws {
        let requests = RequestRecorder()
        let executor = makeExecutor()
        let reply: DiagnosticHTTP.Fetcher = { request in
            requests.record(request.url?.absoluteString ?? "")
            return (Data(), HTTPURLResponse(url: URL(string: "https://x")!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        let service = NetworkDiagnosticsService(
            executor: executor,
            fetcher: reply,
            directFetcher: reply,
            portProbe: ReachableProbe(reachable: true)
        )
        XCTAssertTrue(executor.calls.isEmpty)
        XCTAssertEqual(requests.count, 0)

        _ = try await service.run()
        XCTAssertEqual(requests.count, 2, "ND-01.1：一次体检只命中注入的直连/代理两个 fetcher")
        XCTAssertFalse(executor.calls.isEmpty, "所有命令必须走注入的执行器（真实子进程 0）")
    }

    /// L4 必须真空 `dig @223.5.5.5` / `@1.1.1.1`，L2 必须读 ps，L4 必须走 dscacheutil。
    func testCollectorUsesRealServerArgumentsAndCommands() async throws {
        let executor = makeExecutor()
        let report = try await makeService(executor).run(domain: "apple.com")
        XCTAssertEqual(report.layers.count, 6)

        let digCalls = executor.calls(of: .dig)
        XCTAssertEqual(digCalls.count, 2, "两个直连公共 DNS 各查一次")
        XCTAssertTrue(digCalls.contains { $0.first == "@223.5.5.5" }, "\(digCalls)")
        XCTAssertTrue(digCalls.contains { $0.first == "@1.1.1.1" }, "\(digCalls)")
        XCTAssertTrue(digCalls.allSatisfy { $0.contains("apple.com") && $0.last == "A" })

        XCTAssertEqual(executor.calls(of: .dscacheutil).first, ["-q", "host", "-a", "name", "apple.com"])
        XCTAssertEqual(executor.calls(of: .ps).first, ["-axo", "comm="])
        XCTAssertEqual(executor.calls(of: .route).first, ["-n", "get", "default"])

        // ND-01.9：系统解析 + 两个直连服务器 = 3 条独立记录（不合并成 single bool）。
        let dnsDetails = report.layer(.dns)?.details ?? []
        XCTAssertTrue(dnsDetails.contains { $0.contains("系统解析") }, "\(dnsDetails)")
        XCTAssertTrue(dnsDetails.contains { $0.contains("@223.5.5.5") }, "\(dnsDetails)")
        XCTAssertTrue(dnsDetails.contains { $0.contains("@1.1.1.1") }, "\(dnsDetails)")
    }

    /// 6 层并发：每个命令 300ms，串行需 > 3s，并发必须远低于此。
    func testLayersRunConcurrentlyWithinBudget() async throws {
        let executor = makeExecutor(delayNanoseconds: 300_000_000)
        let started = Date()
        let report = try await makeService(executor).run()
        let elapsed = Date().timeIntervalSince(started)
        XCTAssertLessThanOrEqual(elapsed, 1.5, "ND-01.14：6 层并发且层内并发，墙钟必须 ≤ 1.5s，实测 \(elapsed)s")
        XCTAssertLessThanOrEqual(report.durationMs, 1500)
        XCTAssertEqual(report.layers.count, 6)
    }

    /// 取消：run 前取消立即抛 CancellationError；运行中取消也在下一个检查点抛出，不返回半成品报告。
    func testCancellationThrowsCancellationError() async throws {
        let executor = makeExecutor()
        let service = makeService(executor)
        let preCancelled = Task { () throws -> NetworkHealthReport in
            try await service.run()
        }
        preCancelled.cancel()
        do {
            _ = try await preCancelled.value
            XCTFail("取消后不得返回报告")
        } catch is CancellationError {
            // 预期
        }

        let slow = makeExecutor(delayNanoseconds: 400_000_000)
        let slowService = makeService(slow)
        let running = Task { () throws -> NetworkHealthReport in
            try await slowService.run()
        }
        try? await Task.sleep(nanoseconds: 50_000_000)
        let cancelStarted = Date()
        running.cancel()
        do {
            _ = try await running.value
            XCTFail("运行中取消不得返回报告")
        } catch is CancellationError {
            XCTAssertLessThanOrEqual(Date().timeIntervalSince(cancelStarted), 0.3, "ND-01.14：取消后 ≤ 300ms 返回 cancelled")
        }
    }

    /// 死代理探活走注入的端口探测：不可达时 L3 判 critical。
    func testDeadProxyProbeIsInjected() async throws {
        let executor = DiagnosticsScriptedExecutor { tool, arguments in
            let stdout: String
            switch tool {
            case .route: stdout = "gateway: 192.168.1.1\ninterface: en0\n"
            case .netstat: stdout = "default 192.168.1.1 UGScg en0\n"
            case .dig: stdout = "17.253.144.10\n"
            case .dscacheutil: stdout = "ip_address: 17.253.144.10\n"
            case .networksetup:
                // 让 -listallnetworkservices 有服务，代理读取返回「开启的 HTTP 代理 127.0.0.1:7890」。
                if arguments.first == "-listallnetworkservices" {
                    stdout = "Wi-Fi\n"
                } else if arguments.first == "-getwebproxy" {
                    stdout = "Enabled: Yes\nServer: 127.0.0.1\nPort: 7890\nAuthenticated Proxy Enabled: 0\n"
                } else if arguments.first == "-getdnsservers" {
                    stdout = "192.168.1.1\n"
                } else {
                    stdout = ""
                }
            default: stdout = ""
            }
            return CommandResult(executable: tool.rawValue, arguments: arguments, exitCode: 0, stdout: stdout, stderr: "")
        }
        let probe = ReachableProbe(reachable: false)
        let service = NetworkDiagnosticsService(
            executor: executor,
            fetcher: okFetcher(),
            directFetcher: okFetcher(),
            portProbe: probe
        )
        let report = try await service.run()
        XCTAssertTrue(report.rootCauses.contains(.deadProxy), "\(report.rootCauses)")
        XCTAssertEqual(report.layer(.proxyChain)?.status, .critical)
        // ND-01.6：只对本机端点探活，超时 200ms。
        XCTAssertEqual(probe.calls.count, 1, "同一 host:port 去重后只探一次")
        XCTAssertEqual(probe.calls.first?.host, "127.0.0.1")
        XCTAssertEqual(probe.calls.first?.port, 7890)
        XCTAssertEqual(probe.calls.first?.timeoutMs, 200)
    }
}

// MARK: - ND-02：DNS 指定服务器 + 系统解析对照

final class DNSQueryServerTests: XCTestCase {

    private func executor(reply: String = "17.253.144.10\n") -> DiagnosticsScriptedExecutor {
        DiagnosticsScriptedExecutor { tool, arguments in
            CommandResult(executable: tool.rawValue, arguments: arguments, exitCode: 0, stdout: reply, stderr: "")
        }
    }

    func testDigUsesAtServerPrefixWhenServerProvided() async {
        let fake = executor()
        let service = NetworkInfoService(executor: fake)
        let result = await service.dnsQuery("apple.com", type: "A", server: "223.5.5.5")
        XCTAssertEqual(fake.calls(of: .dig).first, ["@223.5.5.5", "+short", "+time=2", "+tries=1", "apple.com", "A"])
        XCTAssertEqual(result.records, ["17.253.144.10"])
        XCTAssertEqual(result.source, "指定 @223.5.5.5", "ND-02.7：指定服务器必须带来源标记")
    }

    func testDigWithoutServerKeepsSystemResolver() async {
        let fake = executor()
        let service = NetworkInfoService(executor: fake)
        let result = await service.dnsQuery("apple.com", type: "A")
        XCTAssertEqual(fake.calls(of: .dig).first, ["+short", "+time=2", "+tries=1", "apple.com", "A"])
        XCTAssertEqual(result.source, "系统默认（resolver）")
    }

    func testInvalidServerIsRejectedWithoutCommand() async {
        for server in ["1.1.1.1;id", "223.5.5.5/24", "not-an-ip", String(repeating: "1", count: 60), "1.1.1.1 extra", ""] {
            let fake = executor()
            let service = NetworkInfoService(executor: fake)
            let result = await service.dnsQuery("apple.com", type: "A", server: server)
            XCTAssertFalse(result.succeeded, server)
            XCTAssertEqual(result.message, "DNS 服务器不合法", server)
            XCTAssertTrue(fake.calls.isEmpty, "非法服务器不得触发命令：\(server)")
        }
    }

    func testSystemResolveParsesDSCacheHostOutput() async {
        let output = """
        name: apple.com
        ipv6_address: 2620:149:af0::10

        name: apple.com
        ip_address: 17.253.144.10
        """
        let fake = executor(reply: output)
        let service = NetworkInfoService(executor: fake)
        let result = await service.systemResolve("apple.com")
        XCTAssertEqual(fake.calls(of: .dscacheutil).first, ["-q", "host", "-a", "name", "apple.com"])
        XCTAssertEqual(result.recordType, "SYSTEM")
        XCTAssertEqual(result.records, ["2620:149:af0::10", "17.253.144.10"])
        XCTAssertNil(result.message)
        XCTAssertEqual(result.source, "系统解析（dscacheutil）", "ND-02.7：系统解析不得标成公共 DNS")
    }

    func testSystemResolveEmptyOutputReportsMessage() async {
        let fake = executor(reply: "")
        let result = await NetworkInfoService(executor: fake).systemResolve("apple.com")
        XCTAssertFalse(result.succeeded)
        XCTAssertEqual(result.message, "系统无解析结果")
    }

    /// ND-02 的字段解析器也直接单测（不依赖命令）。
    func testDSCacheHostParserIgnoresNoise() {
        let output = "name: x\nip_address: 1.2.3.4\nip_address: not-an-ip\nfoo: bar\nipv6_address: ::1\n"
        XCTAssertEqual(NetworkInfoService.parseDSCacheHost(output), ["1.2.3.4", "::1"])
    }

    /// 旧版 testPublicDNS 假装指定服务器：现在必须真的打 @223.5.5.5，失败再退 @1.1.1.1。
    func testConnectivityPublicDNSReallyUsesPublicServers() async {
        let fake = DiagnosticsScriptedExecutor { tool, arguments in
            guard tool == .dig else {
                return CommandResult(executable: tool.rawValue, arguments: arguments, exitCode: 0, stdout: "", stderr: "")
            }
            if arguments.first == "@223.5.5.5" {
                return CommandResult(executable: tool.rawValue, arguments: arguments, exitCode: 9, stdout: "", stderr: "timed out")
            }
            return CommandResult(executable: tool.rawValue, arguments: arguments, exitCode: 0, stdout: "17.253.144.10\n", stderr: "")
        }
        let result = await ConnectivityService(networkInfoService: NetworkInfoService(executor: fake)).testPublicDNS()
        XCTAssertTrue(result.success)
        XCTAssertTrue(result.target.contains("1.1.1.1"))
        XCTAssertTrue(result.message?.contains("223.5.5.5") ?? false)
        let digCalls = fake.calls(of: .dig)
        XCTAssertEqual(digCalls.count, 2, "两个公共 DNS 各真打一次（并发，顺序不作保证）")
        XCTAssertEqual(Set(digCalls.compactMap { $0.first }), ["@223.5.5.5", "@1.1.1.1"])
    }

    func testConnectivityPublicDNSFailsWhenBothServersFail() async {
        let fake = DiagnosticsScriptedExecutor { tool, arguments in
            CommandResult(executable: tool.rawValue, arguments: arguments, exitCode: 9, stdout: "", stderr: "timed out")
        }
        let result = await ConnectivityService(networkInfoService: NetworkInfoService(executor: fake)).testPublicDNS()
        XCTAssertFalse(result.success)
        XCTAssertTrue(result.target.contains("@223.5.5.5") && result.target.contains("@1.1.1.1"))
    }
}

// MARK: - ND-03：公网 IP 多源降级 + 直连/代理双通道

final class PublicIPMultiSourceTests: XCTestCase {

    private func response(_ status: Int, url: String = "https://api.ipify.org?format=json") -> HTTPURLResponse {
        HTTPURLResponse(url: URL(string: url)!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: nil)!
    }

    func testFallsBackToSecondSource() async {
        let requested = RequestRecorder()
        let state = await PublicIPService.query(fetcher: { request in
            requested.record(request.url?.absoluteString ?? "")
            guard request.url?.absoluteString.contains("ipify") == true else {
                return (Data("198.51.100.9\n".utf8), makeHTTPResponse(request.url!.absoluteString, status: 200))
            }
            throw URLError(.cannotConnectToHost)
        })
        guard case .success(let ip, let provider, _) = state else {
            return XCTFail("主源失败必须降级到备用源：\(state)")
        }
        XCTAssertEqual(ip, "198.51.100.9")
        XCTAssertEqual(provider, "icanhazip.com")
        XCTAssertEqual(requested.count, 2)
        XCTAssertTrue(requested.recorded.first?.contains("ipify") ?? false, "先打主源再降级：\(requested.recorded)")
    }

    func testAllSourcesFailReportsEveryReason() async {
        let state = await PublicIPService.query(fetcher: { _ in (Data("nope".utf8), self.response(200)) })
        guard case .unavailable(let reason) = state else {
            return XCTFail("全部源失败必须降级：\(state)")
        }
        for name in PublicIPService.sources.map(\.name) {
            XCTAssertTrue(reason.contains(name), "降级原因必须点名每个源：\(reason)")
        }
        XCTAssertTrue(reason.contains("无法解析"))
        XCTAssertNil(state.ipAddress)
    }

    func testDualChannelReportsDifferentExitIP() async {
        let direct = await PublicIPService.queryChannels(
            directFetcher: { _ in (Data(#"{"ip":"203.0.113.7"}"#.utf8), self.response(200)) },
            proxiedFetcher: { _ in (Data(#"{"ip":"198.51.100.4"}"#.utf8), self.response(200)) }
        )
        XCTAssertEqual(direct.directIP, "203.0.113.7")
        XCTAssertEqual(direct.proxiedIP, "198.51.100.4")
        XCTAssertTrue(direct.isExitDifferent)
    }

    func testDualChannelSameExitIsNotDifferent() async {
        let channels = await PublicIPService.queryChannels(
            directFetcher: { _ in (Data(#"{"ip":"203.0.113.7"}"#.utf8), self.response(200)) },
            proxiedFetcher: { _ in (Data(#"{"ip":"203.0.113.7"}"#.utf8), self.response(200)) }
        )
        XCTAssertFalse(channels.isExitDifferent)
    }

    /// 未点击时零请求：构造状态对象 / 读取 idle 不触发任何 fetcher。
    func testNoRequestsUntilExplicitlyQueried() async {
        let requests = RequestRecorder()
        let fetcher: DiagnosticHTTP.Fetcher = { request in
            requests.record(request.url?.absoluteString ?? "")
            return (Data(#"{"ip":"203.0.113.7"}"#.utf8), makeHTTPResponse(status: 200))
        }
        _ = PublicIPState.idle
        _ = PublicIPService.sources
        _ = PublicIPService.endpointString
        XCTAssertEqual(requests.count, 0, "只有显式查询才能发请求")

        _ = await PublicIPService.query(fetcher: fetcher)
        XCTAssertEqual(requests.count, 1)
    }

    func testDirectSessionDisablesSystemProxy() {
        XCTAssertNotNil(DiagnosticHTTP.directSession.configuration.connectionProxyDictionary)
        XCTAssertTrue(DiagnosticHTTP.directSession.configuration.connectionProxyDictionary?.isEmpty ?? false,
                      "空字典 = 显式禁用系统代理（直连通道）")
        XCTAssertNil(DiagnosticHTTP.session.configuration.connectionProxyDictionary,
                     "共享会话必须跟随系统代理")
    }
}

// MARK: - 端口探活默认实现（本机回环，真连一次）

final class LoopbackPortProbeTests: XCTestCase {

    func testReachableWhenListening() async throws {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        XCTAssertGreaterThanOrEqual(fd, 0)
        defer { close(fd) }
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = 0
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")
        let bound = withUnsafePointer(to: &addr) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        XCTAssertEqual(bound, 0)
        XCTAssertEqual(listen(fd, 1), 0)
        var actual = sockaddr_in()
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let named = withUnsafeMutablePointer(to: &actual) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                getsockname(fd, $0, &length)
            }
        }
        XCTAssertEqual(named, 0)
        let port = Int(UInt16(bigEndian: actual.sin_port))

        let reachable = await LoopbackPortProbe().isReachable(host: "127.0.0.1", port: port, timeoutMs: 300)
        XCTAssertTrue(reachable, "监听中的端口必须判为可达")
        let closed = await LoopbackPortProbe().isReachable(host: "127.0.0.1", port: 1, timeoutMs: 200)
        XCTAssertFalse(closed, "无人监听的端口必须判为不可达")
    }
}

// MARK: - ND-01 Store 接线（runNetworkHealth / cancelNetworkHealth）

@MainActor
final class NetworkHealthStoreWiringTests: XCTestCase {

    private func healthyExecutor(delayNanoseconds: UInt64 = 0) -> DiagnosticsScriptedExecutor {
        DiagnosticsScriptedExecutor(delayNanoseconds: delayNanoseconds) { tool, arguments in
            let stdout: String
            switch tool {
            case .route:
                stdout = "gateway: 192.168.1.1\ninterface: en0\n"
            case .netstat:
                stdout = "Destination        Gateway            Flags        Netif Expire\ndefault            192.168.1.1        UGScg          en0\n"
            case .dig:
                stdout = "17.253.144.10\n"
            case .dscacheutil:
                stdout = "name: apple.com\nip_address: 17.253.144.10\n"
            case .ps:
                stdout = "/sbin/launchd\n"
            case .ping, .ping6:
                stdout = "1 packets transmitted, 1 packets received, 0.0% packet loss\nround-trip min/avg/max/stddev = 1.0/1.0/1.0/0.0 ms\n"
            default:
                stdout = ""
            }
            return CommandResult(executable: tool.rawValue, arguments: arguments, exitCode: 0, stdout: stdout, stderr: "")
        }
    }

    private func okFetcher() -> DiagnosticHTTP.Fetcher {
        let response = HTTPURLResponse(url: URL(string: NetworkDiagnosticsService.httpsTarget)!, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil)!
        return { _ in (Data(), response) }
    }

    private func makeStore(executor: any SystemCommandExecuting,
                           demo: Bool = false) -> ToolboxStore {
        let name = "sysbox.nd01.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        let settings = SettingsStore(defaults: defaults)
        if demo { settings.update { $0.demoMode = true } }
        let repository = ProxyRepository(directory: FileManager.default.temporaryDirectory
            .appendingPathComponent("sysbox-nd01-\(UUID().uuidString)", isDirectory: true))
        return ToolboxStore(
            settingsStore: settings,
            auditLogger: AuditLogger(fileURL: nil, maxEntries: 20),
            executor: executor,
            proxyRepository: repository,
            connectivityFetcher: okFetcher(),
            diagnosticsDirectFetcher: okFetcher(),
            startProxyMonitor: false
        )
    }

    private func waitUntil(timeout: TimeInterval = 2, _ condition: @MainActor () -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        return condition()
    }

    /// 正常一轮：报告落库、六层齐全、旗标复位、无错误。
    func testRunNetworkHealthPopulatesReportAndResetsState() async {
        let store = makeStore(executor: healthyExecutor())
        XCTAssertNil(store.networkHealth)
        XCTAssertFalse(store.isCheckingNetworkHealth)

        await store.runNetworkHealth()

        XCTAssertNotNil(store.networkHealth)
        XCTAssertEqual(store.networkHealth?.layers.count, 6)
        XCTAssertEqual(store.networkHealth?.layers.map(\.layer), NetworkDiagnosticsLayer.allCases)
        XCTAssertFalse(store.isCheckingNetworkHealth, "完成后必须复位「体检中」")
        XCTAssertNil(store.networkHealthError)
        XCTAssertNil(store.networkHealthTask, "完成后不残留任务句柄")
    }

    /// 取消：立即复位「体检中」，不写入半成品，且保留上一次成功报告。
    func testCancelNetworkHealthResetsStateAndKeepsPreviousReport() async {
        let store = makeStore(executor: healthyExecutor(delayNanoseconds: 400_000_000))
        let previous = DemoDataProvider.networkHealthReport()
        store.networkHealth = previous

        let running = Task { await store.runNetworkHealth() }
        let started = await waitUntil { store.isCheckingNetworkHealth }
        XCTAssertTrue(started, "体检必须进入「进行中」状态")

        store.cancelNetworkHealth()
        XCTAssertFalse(store.isCheckingNetworkHealth, "取消必须立即复位")
        XCTAssertNil(store.networkHealthTask, "取消后不残留任务句柄")

        await running.value
        XCTAssertEqual(store.networkHealth, previous, "取消不得写半成品报告")
        XCTAssertNil(store.networkHealthError, "用户取消不算失败")
        XCTAssertFalse(store.isCheckingNetworkHealth)
    }

    /// 重复触发：旧任务被取消，只有最后一轮能落库（轮次号作废迟到结果）。
    func testSecondRunSupersedesFirst() async {
        let store = makeStore(executor: healthyExecutor(delayNanoseconds: 200_000_000))
        async let first: Void = store.runNetworkHealth()
        _ = await waitUntil { store.isCheckingNetworkHealth }
        await store.runNetworkHealth()
        await first
        XCTAssertEqual(store.networkHealth?.layers.count, 6)
        XCTAssertFalse(store.isCheckingNetworkHealth)
        XCTAssertNil(store.networkHealthError)
    }

    /// 演示模式：返回演示报告且不发任何真实命令/请求。
    func testDemoModeReturnsDemoReportWithoutRealProbes() async {
        let executor = healthyExecutor()
        let store = makeStore(executor: executor, demo: true)
        await store.runNetworkHealth()

        XCTAssertEqual(store.networkHealth?.overall, .healthy)
        XCTAssertEqual(store.networkHealth?.layers.count, 6)
        XCTAssertNil(store.networkHealthError)
        XCTAssertFalse(store.isCheckingNetworkHealth)
        XCTAssertTrue(executor.calls.isEmpty, "演示模式不得执行任何命令")
    }
}

// MARK: - ND-03 Store 双通道出口（queryPublicIPChannels）

/// 线程安全的请求记录器：@Sendable fetcher 里不能捕获可变 var，用锁保护记录 URL。
private final class RequestRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var urls: [String] = []
    var count: Int { lock.withLock { urls.count } }
    var recorded: [String] { lock.withLock { urls } }
    func record(_ url: String) { lock.withLock { urls.append(url) } }
}

private func makeHTTPResponse(_ url: String = "https://api.ipify.org?format=json", status: Int = 200) -> HTTPURLResponse {
    HTTPURLResponse(url: URL(string: url)!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: nil)!
}

@MainActor
final class PublicIPChannelsStoreTests: XCTestCase {

    private func makeStore(fetcher: DiagnosticHTTP.Fetcher?,
                           directFetcher: DiagnosticHTTP.Fetcher?,
                           demo: Bool = false) -> ToolboxStore {
        let name = "sysbox.nd03.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        let settings = SettingsStore(defaults: defaults)
        if demo { settings.update { $0.demoMode = true } }
        let repository = ProxyRepository(directory: FileManager.default.temporaryDirectory
            .appendingPathComponent("sysbox-nd03-\(UUID().uuidString)", isDirectory: true))
        return ToolboxStore(
            settingsStore: settings,
            auditLogger: AuditLogger(fileURL: nil, maxEntries: 20),
            executor: DiagnosticsScriptedExecutor(),
            proxyRepository: repository,
            connectivityFetcher: fetcher,
            diagnosticsDirectFetcher: directFetcher,
            startProxyMonitor: false
        )
    }

    /// ND-03.3 / 03.4：未点击零请求；点击后两条通道各用「自己的」fetcher，出口不同即提示走了代理。
    func testNoRequestsUntilQueriedAndBothChannelsUseOwnFetcher() async {
        let directCounter = RequestRecorder()
        let proxiedCounter = RequestRecorder()
        let store = makeStore(
            fetcher: { request in
                proxiedCounter.record(request.url?.absoluteString ?? "")
                return (Data(#"{"ip":"198.51.100.4"}"#.utf8), makeHTTPResponse())
            },
            directFetcher: { request in
                directCounter.record(request.url?.absoluteString ?? "")
                return (Data(#"{"ip":"203.0.113.7"}"#.utf8), makeHTTPResponse())
            }
        )

        XCTAssertNil(store.publicIPChannels, "未点击时不得有结果")
        XCTAssertEqual(directCounter.count, 0, "未点击时直连通道零请求")
        XCTAssertEqual(proxiedCounter.count, 0, "未点击时当前通道零请求")

        await store.queryPublicIPChannels()

        XCTAssertEqual(directCounter.count, 1)
        XCTAssertEqual(proxiedCounter.count, 1)
        XCTAssertEqual(store.publicIPChannels?.directIP, "203.0.113.7")
        XCTAssertEqual(store.publicIPChannels?.proxiedIP, "198.51.100.4")
        XCTAssertEqual(store.publicIPChannels?.isExitDifferent, true, "两个出口不同 → 当前经代理/VPN")
    }

    /// ND-03.5：一栏失败只影响该栏，另一栏照常展示，失败栏带原因。
    func testPerColumnErrorKeepsSuccessfulColumn() async {
        struct ProxiedDown: Error {}
        let store = makeStore(
            fetcher: { _ in throw ProxiedDown() },
            directFetcher: { _ in (Data(#"{"ip":"203.0.113.7"}"#.utf8), makeHTTPResponse()) }
        )

        await store.queryPublicIPChannels()

        guard let channels = store.publicIPChannels else { return XCTFail("必须落库双栏结果") }
        XCTAssertEqual(channels.direct.ipAddress, "203.0.113.7", "直连栏必须正常")
        XCTAssertNil(channels.proxied.ipAddress, "当前通道栏不得编造 IP")
        guard case .unavailable(let reason) = channels.proxied else {
            return XCTFail("失败栏必须是 unavailable：\(channels.proxied)")
        }
        XCTAssertFalse(reason.isEmpty)
        XCTAssertFalse(channels.isExitDifferent, "任一栏失败时不得声称出口不同")
    }

    /// 演示模式：给出两栏演示值，且零请求。
    func testDemoModeSkipsRealRequests() async {
        let directCounter = RequestRecorder()
        let store = makeStore(
            fetcher: { request in
                directCounter.record(request.url?.absoluteString ?? "")
                return (Data(#"{"ip":"1.2.3.4"}"#.utf8), makeHTTPResponse())
            },
            directFetcher: { request in
                directCounter.record(request.url?.absoluteString ?? "")
                return (Data(#"{"ip":"1.2.3.4"}"#.utf8), makeHTTPResponse())
            },
            demo: true
        )

        await store.queryPublicIPChannels()

        XCTAssertEqual(directCounter.count, 0, "演示模式不得发请求")
        XCTAssertEqual(store.publicIPChannels?.direct.ipAddress, "203.0.113.42")
        XCTAssertEqual(store.publicIPChannels?.proxied.ipAddress, "198.51.100.24")
    }
}
