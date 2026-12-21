import XCTest
@testable import MacToolboxCore

// MARK: - NR-05：提权白名单正反（PRD NR-01 参数形状）

final class PrivilegedWhitelistMatrixTests: XCTestCase {

    private func assertAllowed(_ tool: SystemTool, _ arguments: [String],
                               file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertNoThrow(try SafeProcessRunner.validatePrivileged(PrivilegedCommand(tool: tool, arguments: arguments)),
                         "\(tool) \(arguments) 应放行", file: file, line: line)
    }

    private func assertRejected(_ tool: SystemTool, _ arguments: [String],
                                file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try SafeProcessRunner.validatePrivileged(PrivilegedCommand(tool: tool, arguments: arguments)),
                             "\(tool) \(arguments) 应拦截", file: file, line: line) { error in
            guard case CommandError.invalidArgument = error else {
                return XCTFail("\(tool) \(arguments)：应为 invalidArgument，实际 \(error)", file: file, line: line)
            }
        }
    }

    func testAllowedShapesMatchPRD() {
        assertAllowed(.ipconfig, ["set", "en0", "DHCP"])
        assertAllowed(.ipconfig, ["set", "en99", "DHCP"])
        for cidr in ["0.0.0.0/1", "128.0.0.0/1", "198.18.0.0/15", "198.18.0.0/16"] {
            assertAllowed(.route, ["-n", "delete", "-net", cidr, "-interface", "utun3"])
        }
        assertAllowed(.route, ["-n", "delete", "default", "-interface", "utun0"])
        assertAllowed(.killall, ["-HUP", "mDNSResponder"])
        assertAllowed(.killall, ["-TERM", "mDNSResponder"])
        assertAllowed(.killall, ["-TERM", "configd"])
        assertAllowed(.dscacheutil, ["-flushcache"])
        assertAllowed(.networksetup, ["-setnetworkserviceenabled", "Wi-Fi", "off"])
        assertAllowed(.networksetup, ["-setnetworkserviceenabled", "USB 10/100/1000 LAN", "on"])
        assertAllowed(.networksetup, ["-setdnsservers", "Wi-Fi", "Empty"])
        assertAllowed(.launchctl, ["bootout", "system/com.foo.plist"])
    }

    func testRejectedShapesMatchPRD() {
        // ipconfig：只允许 set enX DHCP。
        assertRejected(.ipconfig, ["set", "utun0", "DHCP"])
        assertRejected(.ipconfig, ["set", "en0", "BOOTP"])
        assertRejected(.ipconfig, ["set", "en123", "DHCP"])
        assertRejected(.ipconfig, ["get", "en0"])
        // route：只允许 utun + 白名单 CIDR/default。
        assertRejected(.route, ["-n", "delete", "default", "-interface", "en0"])
        assertRejected(.route, ["-n", "delete", "-net", "10.0.0.0/8", "-interface", "utun0"])
        assertRejected(.route, ["-n", "delete", "-net", "0.0.0.0/1", "-interface", "en0"])
        assertRejected(.route, ["-n", "add", "-net", "0.0.0.0/1", "-interface", "utun0"])
        assertRejected(.route, ["-n", "flush"])
        // killall：三组封闭参数之外的进程/信号一律拦截。
        assertRejected(.killall, ["-TERM", "Finder"])
        assertRejected(.killall, ["-9", "configd"])
        assertRejected(.killall, ["-KILL", "mDNSResponder"])
        assertRejected(.killall, ["-HUP", "configd"])
        // dscacheutil：只允许 -flushcache（ND-02.6 不得放宽）。
        assertRejected(.dscacheutil, ["-q", "host", "-a", "name", "apple.com"])
        // networksetup：服务启停只接受 on/off 与合法服务名。
        assertRejected(.networksetup, ["-setnetworkserviceenabled", "Wi-Fi", "yes"])
        assertRejected(.networksetup, ["-setnetworkserviceenabled", "-Wi-Fi", "on"])
        assertRejected(.networksetup, ["-setairportpower", "en0", "off"])
    }

    /// 只读工具（ping6/find/du/hdiutil 等）不得进提权白名单；提权工具空参数一律拒绝。
    func testReadonlyToolsAreNotPrivileged() {
        for tool in [SystemTool.ping, .ping6, .find, .du, .hdiutil, .ps, .netstat, .scutil, .pmset, .dig] {
            XCTAssertFalse(SystemTool.privilegedAllowed.contains(tool), "\(tool) 必须只读")
        }
        for tool in SystemTool.privilegedAllowed {
            XCTAssertThrowsError(try SafeProcessRunner.validatePrivileged(PrivilegedCommand(tool: tool, arguments: [])),
                                 "\(tool) 空参数必须拒绝（白名单只放行精确形状）")
        }
    }
}

// MARK: - ND-01：5 类故障场景走真实服务（命令全 fake，零真实网络）

private struct ReachableOnlyProbe: LocalPortProbing {
    let reachable: Bool
    func isReachable(host: String, port: Int, timeoutMs: Int) async -> Bool { reachable }
}

private struct DiagnosticsScript {
    var defaultRoute = "gateway: 192.168.1.1\ninterface: en0\n"
    var routeTable = "Destination        Gateway            Flags        Netif Expire\ndefault            192.168.1.1        UGScg          en0\n"
    var proxyEnabled = false
    var proxyHost = "127.0.0.1"
    var dnsServers: [String] = ["192.168.1.1"]
    var systemResolution = "name: apple.com\nip_address: 17.253.144.10\n"
    var digAddress: String? = "17.253.144.10"
    var pingAnswered = true
    var proxyProcesses = "/sbin/launchd\n/usr/libexec/logd\n"
}

private func diagnosticsExecutor(_ script: DiagnosticsScript) -> DiagnosticsScriptedExecutor {
    DiagnosticsScriptedExecutor { tool, arguments in
        var stdout = ""
        var exitCode: Int32 = 0
        switch tool {
        case .route:
            stdout = script.defaultRoute
        case .netstat:
            stdout = script.routeTable
        case .dscacheutil:
            stdout = script.systemResolution
        case .dig:
            if let address = script.digAddress {
                stdout = address + "\n"
            } else {
                exitCode = 9
            }
        case .ps:
            stdout = script.proxyProcesses
        case .ping, .ping6:
            stdout = script.pingAnswered
                ? "1 packets transmitted, 1 packets received, 0.0% packet loss\nround-trip min/avg/max/stddev = 1.0/1.0/1.0/0.0 ms\n"
                : "1 packets transmitted, 0 packets received, 100.0% packet loss\n"
        case .scutil:
            let primary = script.dnsServers.first ?? ""
            stdout = "DNS configuration\n\nresolver #1\n  nameserver[0] : " + primary + "\n"
        case .networksetup:
            if arguments.first == "-listallnetworkservices" {
                stdout = "Wi-Fi\n"
            } else if arguments.first == "-getwebproxy" {
                stdout = script.proxyEnabled
                    ? "Enabled: Yes\nServer: " + script.proxyHost + "\nPort: 7890\nAuthenticated Proxy Enabled: 0\n"
                    : "Enabled: No\nServer: \nPort: 0\nAuthenticated Proxy Enabled: 0\n"
            } else if arguments.first == "-getsecurewebproxy" {
                stdout = script.proxyEnabled
                    ? "Enabled: Yes\nServer: " + script.proxyHost + "\nPort: 7890\nAuthenticated Proxy Enabled: 0\n"
                    : "Enabled: No\nServer: \nPort: 0\nAuthenticated Proxy Enabled: 0\n"
            } else if arguments.first == "-getdnsservers" {
                stdout = script.dnsServers.joined(separator: "\n") + "\n"
            }
        default:
            break
        }
        return CommandResult(executable: tool.rawValue, arguments: arguments, exitCode: exitCode, stdout: stdout, stderr: "")
    }
}

private func diagnosticsFetcher(succeeds: Bool) -> DiagnosticHTTP.Fetcher {
    let response = HTTPURLResponse(url: URL(string: NetworkDiagnosticsService.httpsTarget)!, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil)!
    return { _ in
        if succeeds { return (Data(), response) }
        struct Blocked: Error {}
        throw Blocked()
    }
}

private func runDiagnostics(_ script: DiagnosticsScript,
                            probeReachable: Bool = true,
                            directHTTPS: Bool = true,
                            proxiedHTTPS: Bool = true) async throws -> NetworkHealthReport {
    let service = NetworkDiagnosticsService(
        executor: diagnosticsExecutor(script),
        fetcher: diagnosticsFetcher(succeeds: proxiedHTTPS),
        directFetcher: diagnosticsFetcher(succeeds: directHTTPS),
        portProbe: ReachableOnlyProbe(reachable: probeReachable)
    )
    return try await service.run()
}

final class ND01ScenarioThroughServiceTests: XCTestCase {

    /// ① 正常：命令驱动的 L2–L5 全 normal，根因只有 healthy。
    func testHealthyScenario() async throws {
        let report = try await runDiagnostics(DiagnosticsScript())
        XCTAssertEqual(report.layers.count, 6)
        for layer in [NetworkDiagnosticsLayer.routeAndTunnel, .proxyChain, .dns, .gatewayAndHTTPS] {
            XCTAssertEqual(report.layer(layer)?.status, .ok, "\(layer.displayName)：\(report.layer(layer)?.summary ?? "")")
        }
        XCTAssertEqual(report.rootCauses, [.healthy])
        XCTAssertTrue(report.recommendedRepair.isEmpty)
        XCTAssertTrue(report.summary.contains("未发现异常") || report.overall == .healthy)
    }

    /// ② 死代理：代理开 127.0.0.1:7890 + 端口无监听 + 直连通 → L3/L5 critical，DNS normal。
    func testDeadProxyScenario() async throws {
        var script = DiagnosticsScript()
        script.proxyEnabled = true
        let report = try await runDiagnostics(script, probeReachable: false, directHTTPS: true, proxiedHTTPS: false)

        XCTAssertEqual(report.overall, .degraded)
        XCTAssertTrue(report.rootCauses.contains(.deadProxy), "\(report.rootCauses)")
        XCTAssertEqual(report.layer(.proxyChain)?.status, .critical)
        XCTAssertEqual(report.layer(.gatewayAndHTTPS)?.status, .critical)
        XCTAssertEqual(report.layer(.dns)?.status, .ok)
        XCTAssertTrue(report.recommendedRepair.contains(.clearDeadProxy))
    }

    /// ③ Fake-IP DNS 残留：系统解析空 + 配置 198.18.0.2 + 直连 dig 成功 → L4 critical。
    func testFakeIPDNSResidueScenario() async throws {
        var script = DiagnosticsScript()
        script.systemResolution = ""
        script.dnsServers = ["198.18.0.2"]
        let report = try await runDiagnostics(script)

        XCTAssertTrue(report.rootCauses.contains(.fakeIPDNSResidue), "\(report.rootCauses)")
        XCTAssertEqual(report.layer(.dns)?.status, .critical)
        XCTAssertTrue(report.layer(.dns)?.summary.contains("本机 DNS 配置/缓存污染") ?? false, report.layer(.dns)?.summary ?? "")
        XCTAssertEqual(report.layer(.routeAndTunnel)?.status, .ok)
        XCTAssertEqual(report.layer(.proxyChain)?.status, .ok)
        XCTAssertTrue(report.recommendedRepair.contains(.restoreDHCPDNS))
    }

    /// ④ TUN 退出残留路由：0/1 与 128.0/1 → utun3，进程表无代理 → L2 critical。
    func testOrphanTunnelRouteScenario() async throws {
        var script = DiagnosticsScript()
        script.routeTable = """
        Destination        Gateway            Flags        Netif Expire
        default            192.168.1.1        UGScg          en0
        0/1                198.18.0.1         UGSc           utun3
        128.0/1            198.18.0.1         UGSc           utun3
        """
        let report = try await runDiagnostics(script)

        XCTAssertTrue(report.rootCauses.contains(.orphanTunnelRoute), "\(report.rootCauses)")
        XCTAssertEqual(report.layer(.routeAndTunnel)?.status, .critical)
        XCTAssertTrue(report.layer(.routeAndTunnel)?.summary.contains("疑似 TUN 退出残留路由") ?? false)
        XCTAssertEqual(report.recommendedRepair, [.tunExitRepair])
    }

    /// ④负例 N1：同样路由但代理进程在跑 → 不报残留。
    func testTunnelRoutesWithProxyProcessAreNotOrphan() async throws {
        var script = DiagnosticsScript()
        script.proxyProcesses = "/opt/homebrew/bin/mihomo\n"
        script.routeTable = "default 192.168.1.1 UGScg en0\n0/1 198.18.0.1 UGSc utun3\n"
        let report = try await runDiagnostics(script)

        XCTAssertFalse(report.rootCauses.contains(.orphanTunnelRoute), "\(report.rootCauses)")
        XCTAssertEqual(report.layer(.routeAndTunnel)?.status, .ok)
        XCTAssertTrue(report.layer(.routeAndTunnel)?.summary.contains("代理进程在运行") ?? false)
    }

    /// ⑤ 物理断网：无默认路由 + DNS 空 + dig 全失败 + 两个通道 HTTPS 都失败 → offline。
    func testPhysicalOfflineScenario() async throws {
        var script = DiagnosticsScript()
        script.defaultRoute = ""
        script.routeTable = "Destination        Gateway            Flags        Netif Expire\n"
        script.dnsServers = []
        script.systemResolution = ""
        script.digAddress = nil
        script.pingAnswered = false
        let report = try await runDiagnostics(script, directHTTPS: false, proxiedHTTPS: false)

        XCTAssertEqual(report.overall, .offline)
        XCTAssertTrue(report.rootCauses.contains(.physicalOffline), "\(report.rootCauses)")
        XCTAssertEqual(report.layer(.routeAndTunnel)?.status, .critical)
        XCTAssertEqual(report.layer(.dns)?.status, .critical)
        XCTAssertEqual(report.layer(.gatewayAndHTTPS)?.status, .critical)
        XCTAssertEqual(report.recommendedRepair, [.renewDHCP, .resetActiveInterface])
        XCTAssertFalse(report.rootCauses.contains(.deadProxy))
    }

    /// N2：代理指向非本机 → 不探活、不判死代理。
    func testNonLocalProxyIsNotJudgedDead() async throws {
        var script = DiagnosticsScript()
        script.proxyEnabled = true
        script.proxyHost = "192.168.1.5"
        script.routeTable = "default 192.168.1.1 UGScg en0\n"
        let report = try await runDiagnostics(script)

        XCTAssertEqual(report.layer(.proxyChain)?.summary, "未检查（非本机代理）")
        XCTAssertFalse(report.rootCauses.contains(.deadProxy), "\(report.rootCauses)")
    }
}

// MARK: - NR-02：单批 / 取消零变更 / 写前快照

final class NR02BatchAcceptanceTests: XCTestCase {

    private let wifi = "Wi-Fi"

    private func tempRepo() -> ProxyRepository {
        ProxyRepository(directory: FileManager.default.temporaryDirectory
            .appendingPathComponent("sysbox-nr05-\(UUID().uuidString)", isDirectory: true))
    }

    private func deadProxyConfig() -> ProxyConfiguration {
        var config = ProxyConfiguration()
        config.http = ProxyEndpoint(enabled: true, host: "127.0.0.1", port: 7897)
        config.https = ProxyEndpoint(enabled: true, host: "127.0.0.1", port: 7897)
        return config
    }

    private func utunRoute(_ destination: String, interface: String = "utun3", isDefault: Bool = false) -> RouteEntry {
        RouteEntry(destination: destination, gateway: interface, flags: "USc", interfaceName: interface,
                   isDefault: isDefault, isIPv6: false, isVPNTunnel: true)
    }

    private func healthyReport() -> NetworkHealthReport {
        let layers = NetworkDiagnosticsLayer.allCases.map { layer in
            NetworkLayerResult(layer: layer, status: .ok, summary: "\(layer.displayName) 正常")
        }
        return NetworkHealthReport(overall: .healthy, layers: layers, rootCauses: [.healthy], summary: "网络正常", recommendations: [])
    }

    private func makeService(_ executor: RepairFakeExecutor,
                             _ proxy: RepairFakeProxy,
                             _ network: RepairFakeNetwork,
                             _ repo: ProxyRepository) -> NetworkRepairService {
        let diagnoser = RepairFakeDiagnoser()
        diagnoser.afterReport = healthyReport()
        return NetworkRepairService(executor: executor, repository: repo, proxy: proxy, network: network,
                                    probe: RepairFakeProbe(reachable: []), diagnoser: diagnoser,
                                    settle: { _ in })
    }

    /// NR-02.3 / .4 / .11：TUN 一键修复只发 **1** 个批次，命令顺序固定。
    func testTunnelExitUsesSingleBatchInFixedOrder() async {
        let executor = RepairFakeExecutor()
        let proxy = RepairFakeProxy(services: [wifi], configurations: [wifi: deadProxyConfig()])
        let network = RepairFakeNetwork()
        network.dns = [wifi: ["198.18.0.2"]]
        network.routes = [utunRoute("0.0.0.0/1"), utunRoute("default", isDefault: true)]
        let service = makeService(executor, proxy, network, tempRepo())

        let plan = await service.inspect(.tunnelExit)
        let result = await service.execute(plan)

        XCTAssertTrue(result.success)
        XCTAssertEqual(executor.batches.count, 1, "单次授权：runPrivilegedBatch 只能 1 次")
        XCTAssertEqual(executor.singlePrivilegedCount, 0, "不得退化为逐条 runPrivileged")

        let arguments = executor.batches[0].map(\.arguments)
        XCTAssertTrue(arguments.contains(["-setdnsservers", wifi, "Empty"]), "\(arguments)")
        XCTAssertTrue(arguments.contains(["-n", "delete", "-net", "0.0.0.0/1", "-interface", "utun3"]), "\(arguments)")
        XCTAssertTrue(arguments.contains(["-n", "delete", "default", "-interface", "utun3"]), "\(arguments)")
        XCTAssertTrue(arguments.contains(["-flushcache"]), "\(arguments)")
        XCTAssertTrue(arguments.contains(["-HUP", "mDNSResponder"]), "\(arguments)")
        XCTAssertEqual(arguments.last, ["-HUP", "mDNSResponder"], "刷新 DNS 缓存必须收尾")
    }

    /// NR-02.6：用户取消 → 零变更、无快照、无批次重试。
    func testCancelledAuthorizationLeavesZeroChangeAndNoSnapshot() async {
        let repo = tempRepo()
        let executor = RepairFakeExecutor(behaviors: [.authorizationCancelled])
        let proxy = RepairFakeProxy(services: [wifi], configurations: [wifi: deadProxyConfig()])
        let network = RepairFakeNetwork()
        network.dns = [wifi: ["198.18.0.2"]]
        network.routes = [utunRoute("0.0.0.0/1")]
        let service = makeService(executor, proxy, network, repo)

        let plan = await service.inspect(.tunnelExit)
        let result = await service.execute(plan)

        XCTAssertTrue(result.cancelled)
        XCTAssertFalse(result.success)
        XCTAssertNil(result.snapshotID, "取消不得产生快照")
        XCTAssertTrue(repo.loadSnapshots().isEmpty, "取消后快照栈必须为空")
        XCTAssertEqual(executor.batches.count, 1, "取消后不得重试批次")
    }

    /// NR-02.2 / .7：写前快照持久化，重建 repository 仍能读回（可回滚）。
    func testSnapshotIsPersistedForRollback() async {
        let repo = tempRepo()
        let executor = RepairFakeExecutor()
        let proxy = RepairFakeProxy(services: [wifi], configurations: [wifi: deadProxyConfig()])
        let network = RepairFakeNetwork()
        network.dns = [wifi: ["198.18.0.2"]]
        let service = makeService(executor, proxy, network, repo)

        let plan = await service.inspect(.tunnelExit)
        let result = await service.execute(plan)
        XCTAssertTrue(result.success)
        XCTAssertNotNil(result.snapshotID)

        let reloaded = ProxyRepository(directory: repo.directory).loadSnapshots()
        XCTAssertEqual(reloaded.count, 1, "快照必须落盘")
        XCTAssertEqual(reloaded.first?.services, [wifi])
        XCTAssertEqual(reloaded.first?.configurations[wifi]?.http.port, 7897, "快照保存的是修复前配置")
    }
}

// MARK: - L3 / L4：失败、超时、取消都要留一条审计

@MainActor
final class NetworkRepairAuditTests: XCTestCase {

    private func makeStore(executor: RepairFakeExecutor, audit: AuditLogger) -> ToolboxStore {
        let name = "sysbox.nr05.audit.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        let repository = ProxyRepository(directory: FileManager.default.temporaryDirectory
            .appendingPathComponent("sysbox-nr05-audit-\(UUID().uuidString)", isDirectory: true))
        return ToolboxStore(
            settingsStore: SettingsStore(defaults: defaults),
            auditLogger: audit,
            executor: executor,
            proxyRepository: repository,
            startProxyMonitor: false
        )
    }

    private func plan(_ action: NetworkRepairAction) -> NetworkRepairPlan {
        NetworkRepairPlan(
            action: action,
            commands: [PrivilegedCommand(tool: .dscacheutil, arguments: ["-flushcache"])],
            preview: ["dscacheutil -flushcache"]
        )
    }

    /// L3 超时 → 失败审计（等级写进 detail，不写明文家目录）。
    func testL3TimeoutWritesFailureAudit() async {
        let audit = AuditLogger(fileURL: nil, maxEntries: 20)
        let store = makeStore(executor: RepairFakeExecutor(behaviors: [.timeout]), audit: audit)

        let result = await store.repairNetwork(plan(.renewDHCP))

        XCTAssertFalse(result.success)
        XCTAssertEqual(audit.entries.count, 1)
        XCTAssertEqual(audit.entries.first?.result, .failure)
        XCTAssertTrue(audit.entries.first?.detail?.contains("L3 接口") ?? false, audit.entries.first?.detail ?? "")
        XCTAssertFalse(audit.entries.first?.detail?.contains(NSHomeDirectory()) ?? true)
    }

    /// L4 失败（非零退出）→ 失败审计。
    func testL4FailureWritesFailureAudit() async {
        let audit = AuditLogger(fileURL: nil, maxEntries: 20)
        let store = makeStore(executor: RepairFakeExecutor(behaviors: [.exitCode(1)]), audit: audit)

        let result = await store.repairNetwork(plan(.restartNetworkStack))

        XCTAssertFalse(result.success)
        XCTAssertEqual(audit.entries.count, 1)
        XCTAssertEqual(audit.entries.first?.result, .failure)
        XCTAssertTrue(audit.entries.first?.detail?.contains("L4 服务") ?? false, audit.entries.first?.detail ?? "")
    }

    /// L4 取消 → 1 条 cancelled 审计，authorization = 未执行，零变更。
    func testL4CancellationWritesCancelledAudit() async {
        let audit = AuditLogger(fileURL: nil, maxEntries: 20)
        let executor = RepairFakeExecutor(behaviors: [.authorizationCancelled])
        let store = makeStore(executor: executor, audit: audit)

        let result = await store.repairNetwork(plan(.restartNetworkStack))

        XCTAssertFalse(result.success)
        XCTAssertEqual(audit.entries.count, 1)
        XCTAssertEqual(audit.entries.first?.result, .cancelled)
        XCTAssertEqual(audit.entries.first?.authorizationMethod, .degradedNotExecuted)
        XCTAssertEqual(executor.batches.count, 1, "取消后不得重试")
    }

    /// L1 成功也要留审计（对照组：等级/结果/授权方式）。
    func testL1SuccessWritesSuccessAudit() async {
        let audit = AuditLogger(fileURL: nil, maxEntries: 20)
        let store = makeStore(executor: RepairFakeExecutor(), audit: audit)

        let result = await store.repairNetwork(plan(.flushDNSCache))

        XCTAssertTrue(result.success)
        XCTAssertEqual(audit.entries.count, 1)
        XCTAssertEqual(audit.entries.first?.result, .success)
        XCTAssertTrue(audit.entries.first?.detail?.contains("L1 轻量") ?? false, audit.entries.first?.detail ?? "")
    }
}
