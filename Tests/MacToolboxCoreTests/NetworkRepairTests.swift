import XCTest
@testable import MacToolboxCore

// MARK: - 假件

/// 记录提权批次；按脚本返回结果或抛错。
final class RepairFakeExecutor: SystemCommandExecuting, @unchecked Sendable {
    enum BatchBehavior {
        case ok
        case exitCode(Int32)
        case timeout
        case authorizationCancelled
        case fail(index: Int, code: Int32)      // 第 index 个批次失败
    }

    private let lock = NSLock()
    private var _batches: [[PrivilegedCommand]] = []
    private var _singlePrivileged = 0
    private var _behaviors: [BatchBehavior]
    private let psOutput: String

    init(psOutput: String = "", behaviors: [BatchBehavior] = []) {
        self.psOutput = psOutput
        self._behaviors = behaviors
    }

    var batches: [[PrivilegedCommand]] { lock.withLock { _batches } }
    var singlePrivilegedCount: Int { lock.withLock { _singlePrivileged } }

    func run(_ tool: SystemTool, arguments: [String], timeout: TimeInterval) async throws -> CommandResult {
        CommandResult(executable: tool.rawValue, arguments: arguments, exitCode: 0,
                      stdout: tool == .ps ? psOutput : "", stderr: "")
    }

    func runPrivileged(_ tool: SystemTool, arguments: [String], timeout: TimeInterval) async throws -> CommandResult {
        lock.withLock { _singlePrivileged += 1 }
        return CommandResult(executable: tool.rawValue, arguments: arguments, exitCode: 0, stdout: "", stderr: "")
    }

    func runPrivilegedBatch(_ commands: [PrivilegedCommand], timeout: TimeInterval) async throws -> CommandResult {
        let (index, behavior) = lock.withLock { () -> (Int, BatchBehavior) in
            let current = _batches.count
            _batches.append(commands)
            return (current, current < _behaviors.count ? _behaviors[current] : .ok)
        }
        switch behavior {
        case .ok:
            return CommandResult(executable: "batch", arguments: [], exitCode: 0, stdout: "", stderr: "")
        case .exitCode(let code):
            return CommandResult(executable: "batch", arguments: [], exitCode: code, stdout: "", stderr: "boom")
        case .timeout:
            return CommandResult(executable: "batch", arguments: [], exitCode: -1, stdout: "", stderr: "", timedOut: true)
        case .authorizationCancelled:
            throw CommandError.authorizationCancelled
        case .fail(let target, let code):
            if index == target {
                return CommandResult(executable: "batch", arguments: [], exitCode: code, stdout: "", stderr: "boom")
            }
            return CommandResult(executable: "batch", arguments: [], exitCode: 0, stdout: "", stderr: "")
        }
    }
}

final class RepairFakeProxy: NetworkRepairProxyReading, @unchecked Sendable {
    var services: [NetworkService]
    var configurations: [String: ProxyConfiguration]
    var throwsOnRead = false

    init(services: [String], configurations: [String: ProxyConfiguration]) {
        self.services = services.map { NetworkService(name: $0, isEnabled: true) }
        self.configurations = configurations
    }

    func listServices() async throws -> [NetworkService] { services }

    func readConfigurations(for services: [String]) async throws -> [String: ProxyConfiguration] {
        if throwsOnRead { throw ProxyServiceError.preReadFailed("networksetup 报错") }
        return configurations
    }
}

final class RepairFakeNetwork: NetworkRepairNetworkReading, @unchecked Sendable {
    var dns: [String: [String]] = [:]
    var routes: [RouteEntry] = []
    var interfaces: [NetworkInterfaceInfo] = []

    func readDNSServers(for services: [String]) async throws -> [String: [String]] {
        dns.filter { services.contains($0.key) }
    }
    func routes() async -> [RouteEntry] { routes }
    func readInterfaces() -> [NetworkInterfaceInfo] { interfaces }
}

struct RepairFakeProbe: LocalPortProbing {
    var reachable: Set<String>
    func isReachable(host: String, port: Int, timeoutMs: Int) async -> Bool {
        reachable.contains("\(host):\(port)")
    }
}

final class RepairFakeDiagnoser: NetworkRepairDiagnosing, @unchecked Sendable {
    private let lock = NSLock()
    private var _calls = 0
    var afterReport: NetworkHealthReport?
    var error: Error?

    var calls: Int { lock.withLock { _calls } }

    func diagnose() async throws -> NetworkHealthReport {
        lock.withLock { _calls += 1 }
        if let error { throw error }
        guard let afterReport else { throw CommandError.launchFailed("no report") }
        return afterReport
    }
}

// MARK: - 用例

/// NR-02 / NR-03：单批处理、动态拼装、取消零变更、失败回滚、复测对比、分级收敛时钟。
final class NetworkRepairTests: XCTestCase {

    private let wifi = "Wi-Fi"
    private let ethernet = "USB 10/100/1000 LAN"

    private func tempRepo() -> ProxyRepository {
        ProxyRepository(directory: FileManager.default.temporaryDirectory
            .appendingPathComponent("sysbox-repair-\(UUID().uuidString)", isDirectory: true))
    }

    private func deadProxyConfig() -> ProxyConfiguration {
        var config = ProxyConfiguration()
        config.http = ProxyEndpoint(enabled: true, host: "127.0.0.1", port: 7897)
        config.https = ProxyEndpoint(enabled: true, host: "127.0.0.1", port: 7897)
        config.pacEnabled = true
        config.pacURL = "http://127.0.0.1:9090/proxy.pac"
        return config
    }

    private func utunRoute(_ destination: String, interface: String = "utun3", isDefault: Bool = false) -> RouteEntry {
        RouteEntry(destination: destination, gateway: interface, flags: "USc", interfaceName: interface,
                   isDefault: isDefault, isIPv6: false, isVPNTunnel: true)
    }

    private func makeService(executor: RepairFakeExecutor,
                             proxy: RepairFakeProxy,
                             network: RepairFakeNetwork,
                             probe: RepairFakeProbe = RepairFakeProbe(reachable: []),
                             diagnoser: RepairFakeDiagnoser,
                             repo: ProxyRepository) -> (NetworkRepairService, RepairClock) {
        let clock = RepairClock()
        let service = NetworkRepairService(executor: executor, repository: repo, proxy: proxy, network: network,
                                           probe: probe, diagnoser: diagnoser, settle: { clock.record($0) })
        return (service, clock)
    }

    private func report(overall: NetworkHealthOverall, statuses: [NetworkDiagnosticsLayer: NetworkLayerStatus]) -> NetworkHealthReport {
        let layers = NetworkDiagnosticsLayer.allCases.map { layer in
            NetworkLayerResult(layer: layer, status: statuses[layer] ?? .ok, summary: "\(layer.displayName) \(statuses[layer]?.displayName ?? "正常")")
        }
        return NetworkHealthReport(overall: overall, layers: layers, rootCauses: overall == .healthy ? [.healthy] : [.deadProxy],
                                   summary: overall == .healthy ? "网络正常" : "发现异常", recommendations: [])
    }

    /// NR-02.3 / .4 / .11 / .12：两个受影响服务仍只有 **1** 个批次，命令集合与顺序精确。
    func testTunnelExitRunsOneBatchInFixedOrder() async {
        let executor = RepairFakeExecutor(psOutput: "/Applications/Clash Verge.app/Contents/MacOS/clash-verge\n")
        let proxy = RepairFakeProxy(services: [wifi, ethernet],
                                    configurations: [wifi: deadProxyConfig(), ethernet: .direct])
        let network = RepairFakeNetwork()
        network.dns = [wifi: ["198.18.0.2"], ethernet: ["192.168.50.1"]]
        network.routes = [utunRoute("0.0.0.0/1"), utunRoute("128.0.0.0/1"), utunRoute("default", isDefault: true)]
        let diagnoser = RepairFakeDiagnoser()
        diagnoser.afterReport = report(overall: .healthy, statuses: [:])
        let (service, _) = makeService(executor: executor, proxy: proxy, network: network, diagnoser: diagnoser, repo: tempRepo())

        let plan = await service.inspect(.tunnelExit)
        XCTAssertNil(plan.blockedReason)
        XCTAssertEqual(plan.conflictProcesses, ["clash-verge"], "NR-02.1 前置冲突提醒")
        XCTAssertEqual(plan.affectedServices, [wifi], "NR-02.12 只命中死代理/坏 DNS 的服务")

        let result = await service.execute(plan)
        XCTAssertEqual(executor.batches.count, 1, "NR-02.3 单次授权：runPrivilegedBatch 只能 1 次")
        XCTAssertEqual(executor.singlePrivilegedCount, 0, "NR-02.11 不得走单条 runPrivileged")
        XCTAssertTrue(result.success)

        let batch = executor.batches[0]
        var expected: [[String]] = []
        expected += (try? ProxyCommandBuilder.commands(for: .direct, service: wifi)) ?? []
        expected.append(["-setdnsservers", wifi, "Empty"])
        expected.append(["-n", "delete", "-net", "0.0.0.0/1", "-interface", "utun3"])
        expected.append(["-n", "delete", "-net", "128.0.0.0/1", "-interface", "utun3"])
        expected.append(["-n", "delete", "default", "-interface", "utun3"])
        expected.append(["-flushcache"])
        expected.append(["-HUP", "mDNSResponder"])
        XCTAssertEqual(batch.map(\.arguments), expected, "NR-02.4 顺序：清代理 → DHCP DNS → 删 utun 路 → 刷 DNS 缓存")
        XCTAssertEqual(Array(batch.map(\.tool)).filter { $0 == .route }.count, 3)
        XCTAssertTrue(batch.filter { $0.tool == .route }.allSatisfy { $0.allowsFailure }, "路由删除必须 allowsFailure")
        XCTAssertFalse(batch.contains { $0.arguments.contains(ethernet) }, "未命中的服务不得出现在任何命令里")
    }

    /// NR-02.5：只含需要的步骤（三例各缺一项）。
    func testTunnelExitOmitsStepsThatAreNotNeeded() async {
        // 无死代理
        do {
            let executor = RepairFakeExecutor()
            let proxy = RepairFakeProxy(services: [wifi], configurations: [wifi: .direct])
            let network = RepairFakeNetwork()
            network.dns = [wifi: ["192.168.50.1"]]
            let diagnoser = RepairFakeDiagnoser()
            diagnoser.afterReport = report(overall: .healthy, statuses: [:])
            let (service, _) = makeService(executor: executor, proxy: proxy, network: network, diagnoser: diagnoser, repo: tempRepo())
            let plan = await service.inspect(.tunnelExit)
            XCTAssertFalse(plan.commands.contains { $0.tool == .networksetup }, "无死代理不应有代理命令")
            XCTAssertFalse(plan.commands.contains { $0.arguments.contains("-setdnsservers") }, "DNS 正常不应有 setdnsservers")
            XCTAssertFalse(plan.commands.contains { $0.tool == .route }, "无残留路由不应有 route")
            XCTAssertEqual(plan.commands.map(\.tool), [.dscacheutil, .killall], "只剩固定收尾两步")
        }
        // 有死代理但 DNS 正常、无路由
        do {
            let executor = RepairFakeExecutor()
            let proxy = RepairFakeProxy(services: [wifi], configurations: [wifi: deadProxyConfig()])
            let network = RepairFakeNetwork()
            network.dns = [wifi: ["192.168.50.1"]]
            let diagnoser = RepairFakeDiagnoser()
            diagnoser.afterReport = report(overall: .healthy, statuses: [:])
            let (service, _) = makeService(executor: executor, proxy: proxy, network: network, diagnoser: diagnoser, repo: tempRepo())
            let plan = await service.inspect(.tunnelExit)
            XCTAssertTrue(plan.commands.contains { $0.tool == .networksetup })
            XCTAssertFalse(plan.commands.contains { $0.arguments.contains("-setdnsservers") })
            XCTAssertFalse(plan.commands.contains { $0.tool == .route })
        }
    }

    /// NR-02.2：写前快照持久化（重建 service 后可读回），含 HTTP/HTTPS/SOCKS/PAC。
    func testSnapshotIsPersistedAndReadableAfterReconstruction() async {
        let repo = tempRepo()
        let executor = RepairFakeExecutor()
        let proxy = RepairFakeProxy(services: [wifi], configurations: [wifi: deadProxyConfig()])
        let network = RepairFakeNetwork()
        let diagnoser = RepairFakeDiagnoser()
        diagnoser.afterReport = report(overall: .healthy, statuses: [:])
        let (service, _) = makeService(executor: executor, proxy: proxy, network: network, diagnoser: diagnoser, repo: repo)

        let plan = await service.inspect(.tunnelExit)
        XCTAssertEqual(repo.loadSnapshots().count, 0, "检测阶段不落快照")
        let result = await service.execute(plan)
        XCTAssertNotNil(result.snapshotID)

        // 重建 repository（等价于重建 service），快照仍可读回
        let reloaded = ProxyRepository(directory: repo.directory).loadSnapshots()
        XCTAssertEqual(reloaded.count, 1)
        let snapshot = reloaded.first
        XCTAssertEqual(snapshot?.services, [wifi])
        XCTAssertEqual(snapshot?.configurations[wifi]?.http.enabled, true)
        XCTAssertEqual(snapshot?.configurations[wifi]?.pacEnabled, true)
        XCTAssertEqual(snapshot?.configurations[wifi]?.pacURL, "http://127.0.0.1:9090/proxy.pac")
    }

    /// NR-02.6：授权取消 → 零变更、不留快照、取消语义。
    func testAuthorizationCancelledLeavesZeroChangeAndNoSnapshot() async {
        let repo = tempRepo()
        let executor = RepairFakeExecutor(behaviors: [.authorizationCancelled])
        let proxy = RepairFakeProxy(services: [wifi], configurations: [wifi: deadProxyConfig()])
        let network = RepairFakeNetwork()
        let diagnoser = RepairFakeDiagnoser()
        diagnoser.afterReport = report(overall: .healthy, statuses: [:])
        let (service, _) = makeService(executor: executor, proxy: proxy, network: network, diagnoser: diagnoser, repo: repo)

        let plan = await service.inspect(.tunnelExit)
        let diagnoseCallsAfterInspect = diagnoser.calls   // inspect 为 L2 补采了一次「修复前」体检
        let result = await service.execute(plan)

        XCTAssertTrue(result.cancelled)
        XCTAssertFalse(result.success)
        XCTAssertEqual(result.executedCommands.count, 0, "取消 = 零执行")
        XCTAssertNil(result.snapshotID)
        XCTAssertEqual(repo.loadSnapshots().count, 0, "取消后 loadSnapshots 数量不变")
        XCTAssertEqual(executor.batches.count, 1, "取消也只是一次授权尝试")
        XCTAssertEqual(diagnoser.calls, diagnoseCallsAfterInspect, "取消后不再复测")
        XCTAssertTrue(result.message.contains("未修改"))
    }

    /// NR-02.2 / .14：预读代理配置失败 → 中止、零写入。
    func testProxyReadFailureBlocksWithZeroWrites() async {
        let executor = RepairFakeExecutor()
        let proxy = RepairFakeProxy(services: [wifi], configurations: [:])
        proxy.throwsOnRead = true
        let network = RepairFakeNetwork()
        let diagnoser = RepairFakeDiagnoser()
        let (service, _) = makeService(executor: executor, proxy: proxy, network: network, diagnoser: diagnoser, repo: tempRepo())

        let plan = await service.inspect(.tunnelExit)
        XCTAssertNotNil(plan.blockedReason)
        XCTAssertTrue(plan.commands.isEmpty)
        XCTAssertTrue(plan.isBlocked)

        let result = await service.execute(plan)
        XCTAssertFalse(result.success)
        XCTAssertEqual(executor.batches.count, 0, "读取失败必须零写入")
    }

    /// NR-02.7：批次非零退出 → 代理按快照回滚 + DNS 写回修复前值；文案含回滚结论。
    func testFailureRollsBackProxyAndDNS() async {
        let executor = RepairFakeExecutor(behaviors: [.exitCode(1)])
        let proxy = RepairFakeProxy(services: [wifi], configurations: [wifi: deadProxyConfig()])
        let network = RepairFakeNetwork()
        network.dns = [wifi: ["198.18.0.2"]]
        let diagnoser = RepairFakeDiagnoser()
        diagnoser.afterReport = report(overall: .degraded, statuses: [.dns: .critical])
        let (service, _) = makeService(executor: executor, proxy: proxy, network: network, diagnoser: diagnoser, repo: tempRepo())

        let plan = await service.inspect(.tunnelExit)
        let diagnoseCallsAfterInspect = diagnoser.calls   // inspect 为 L2 补采了一次「修复前」体检
        let result = await service.execute(plan)

        XCTAssertFalse(result.success)
        XCTAssertEqual(executor.batches.count, 2, "失败后追加一个回滚批次")
        let rollbackBatch = executor.batches[1]
        XCTAssertTrue(rollbackBatch.contains { $0.arguments == ["-setwebproxy", wifi, "127.0.0.1", "7897"] },
                      "代理按快照回写修复前配置")
        XCTAssertTrue(rollbackBatch.contains { $0.arguments == ["-setdnsservers", wifi, "198.18.0.2"] },
                      "DNS 写回修复前值")
        XCTAssertEqual(result.rollback?.attempted, true)
        XCTAssertEqual(result.rollback?.succeeded, true)
        XCTAssertTrue(result.message.contains("回滚"))
        XCTAssertNotNil(result.comparison, "失败也要复测（B4）")
        XCTAssertEqual(diagnoser.calls, diagnoseCallsAfterInspect + 1)
    }

    /// NR-02.7：回滚也失败 → 必须明说「请手动检查」。
    func testFailureWithRollbackFailureAsksForManualCheck() async {
        let executor = RepairFakeExecutor(behaviors: [.exitCode(1), .exitCode(2)])
        let proxy = RepairFakeProxy(services: [wifi], configurations: [wifi: deadProxyConfig()])
        let network = RepairFakeNetwork()
        network.dns = [wifi: ["198.18.0.2"]]
        let diagnoser = RepairFakeDiagnoser()
        diagnoser.afterReport = report(overall: .offline, statuses: [:])
        let (service, _) = makeService(executor: executor, proxy: proxy, network: network, diagnoser: diagnoser, repo: tempRepo())

        let plan = await service.inspect(.tunnelExit)
        let result = await service.execute(plan)

        XCTAssertEqual(result.rollback?.succeeded, false)
        XCTAssertTrue(result.message.contains("手动检查"), "回滚失败必须明说手动检查")
    }

    /// NR-02.8：注入时钟断言 0.8s；复测输出逐层对比；复测失败也展示。
    func testRecheckUsesInjectedClockAndComparesLayers() async {
        let executor = RepairFakeExecutor()
        let proxy = RepairFakeProxy(services: [wifi], configurations: [wifi: deadProxyConfig()])
        let network = RepairFakeNetwork()
        let before = report(overall: .degraded, statuses: [.proxyChain: .critical, .dns: .warning])
        let after = report(overall: .healthy, statuses: [:])
        let diagnoser = RepairFakeDiagnoser()
        diagnoser.afterReport = after
        let (service, clock) = makeService(executor: executor, proxy: proxy, network: network, diagnoser: diagnoser, repo: tempRepo())

        let plan = await service.inspect(.tunnelExit, before: before)
        let result = await service.execute(plan)

        XCTAssertEqual(clock.recorded, [0.8], "NR-02.8：L2 一键修复固定等 800ms")
        XCTAssertEqual(diagnoser.calls, 1)
        let comparison = result.comparison
        XCTAssertEqual(comparison?.rows.count, NetworkDiagnosticsLayer.allCases.count, "逐层对比字段齐全")
        XCTAssertEqual(comparison?.beforeOverall, .degraded)
        XCTAssertEqual(comparison?.afterOverall, .healthy)
        XCTAssertTrue(comparison?.changedLayers.contains { $0.layer == .proxyChain } ?? false)
        XCTAssertEqual(result.recovered, true)

        // 复测失败也要展示
        let failing = RepairFakeDiagnoser()
        failing.error = CommandError.launchFailed("体检挂了")
        let (service2, _) = makeService(executor: RepairFakeExecutor(), proxy: proxy, network: network,
                                        diagnoser: failing, repo: tempRepo())
        let plan2 = await service2.inspect(.tunnelExit, before: before)
        let result2 = await service2.execute(plan2)
        XCTAssertEqual(result2.comparison?.failure != nil, true, "复测失败必须写进结论")
        XCTAssertTrue(result2.message.contains("复测未能完成"))
    }

    /// NR-03.1 / .5 / L4 约束：5 个动作各 1 个批次，命令形状精确。
    func testLadderActionsCommandShapes() async {
        func makeInfra(_ behaviors: [RepairFakeExecutor.BatchBehavior] = [.ok]) -> (NetworkRepairService, RepairFakeExecutor, RepairFakeNetwork, RepairFakeProxy, RepairFakeDiagnoser) {
            let executor = RepairFakeExecutor(behaviors: behaviors)
            let proxy = RepairFakeProxy(services: [wifi], configurations: [wifi: deadProxyConfig()])
            let network = RepairFakeNetwork()
            network.interfaces = [
                NetworkInterfaceInfo(name: "en0", isUp: true, isRunning: true, isLoopback: false, isVirtual: false),
                NetworkInterfaceInfo(name: "utun3", isUp: true, isRunning: true, isLoopback: false, isVirtual: true),
                NetworkInterfaceInfo(name: "lo0", isUp: true, isRunning: true, isLoopback: true, isVirtual: false)
            ]
            let diagnoser = RepairFakeDiagnoser()
            diagnoser.afterReport = report(overall: .healthy, statuses: [:])
            let (service, _) = makeService(executor: executor, proxy: proxy, network: network, diagnoser: diagnoser, repo: tempRepo())
            return (service, executor, network, proxy, diagnoser)
        }

        // L1 刷 DNS
        do {
            let (service, executor, _, _, _) = makeInfra()
            let plan = await service.inspect(.flushDNSCache)
            XCTAssertEqual(plan.level, .l1)
            XCTAssertEqual(plan.riskText, "无中断")
            _ = await service.execute(plan)
            XCTAssertEqual(executor.batches.count, 1)
            XCTAssertEqual(executor.batches[0].map(\.arguments), [["-flushcache"], ["-HUP", "mDNSResponder"]])
        }
        // L1 清代理（只命中死代理服务）
        do {
            let (service, executor, _, _, _) = makeInfra()
            let plan = await service.inspect(.clearDeadProxy)
            XCTAssertEqual(plan.level, .l1)
            _ = await service.execute(plan)
            XCTAssertEqual(executor.batches.count, 1)
            XCTAssertEqual(executor.batches[0].map(\.arguments), (try? ProxyCommandBuilder.commands(for: .direct, service: wifi)) ?? [])
        }
        // L3 续租（只含活跃物理网卡）
        do {
            let (service, executor, _, _, _) = makeInfra()
            let plan = await service.inspect(.renewDHCP)
            XCTAssertEqual(plan.level, .l3)
            XCTAssertEqual(plan.affectedInterfaces, ["en0"], "utun/lo0 不参与续租")
            _ = await service.execute(plan)
            XCTAssertEqual(executor.batches.count, 1)
            XCTAssertEqual(executor.batches[0].map(\.arguments), [["set", "en0", "DHCP"]])
        }
        // L4 重启网络服务：严格三命令、顺序固定、configd 不允许失败
        do {
            let (service, executor, _, _, _) = makeInfra()
            let plan = await service.inspect(.restartNetworkStack)
            XCTAssertEqual(plan.level, .l4)
            XCTAssertEqual(plan.riskText, "全网中断 3–10s")
            XCTAssertEqual(plan.action.confirmCheckTitle, "重启网络服务")
            XCTAssertEqual(plan.preview, ["killall -TERM configd", "killall -TERM mDNSResponder（允许失败）", "dscacheutil -flushcache"])
            _ = await service.execute(plan)
            XCTAssertEqual(executor.batches.count, 1)
            let batch = executor.batches[0]
            XCTAssertEqual(batch.map(\.arguments), [["-TERM", "configd"], ["-TERM", "mDNSResponder"], ["-flushcache"]])
            XCTAssertEqual(batch[0].allowsFailure, false, "configd 不存在必须暴露失败")
            XCTAssertEqual(batch[1].allowsFailure, true)
        }
    }

    /// NR-03.6：三档收敛等待（可注入时钟），L1 = 0.5s。
    func testSettleSecondsPerLevel() async {
        XCTAssertEqual(NetworkRepairLevel.l1.settleSeconds, 0.5)
        XCTAssertEqual(NetworkRepairLevel.l2.settleSeconds, 0.8)
        XCTAssertEqual(NetworkRepairLevel.l3.settleSeconds, 2)
        XCTAssertEqual(NetworkRepairLevel.l4.settleSeconds, 3)

        for (action, expected) in [(NetworkRepairAction.flushDNSCache, 0.5),
                                   (.renewDHCP, 2.0),
                                   (.restartNetworkStack, 3.0)] {
            let executor = RepairFakeExecutor()
            let proxy = RepairFakeProxy(services: [wifi], configurations: [wifi: .direct])
            let network = RepairFakeNetwork()
            network.interfaces = [NetworkInterfaceInfo(name: "en0", isUp: true, isRunning: true, isLoopback: false, isVirtual: false)]
            let diagnoser = RepairFakeDiagnoser()
            diagnoser.afterReport = report(overall: .healthy, statuses: [:])
            let (service, clock) = makeService(executor: executor, proxy: proxy, network: network, diagnoser: diagnoser, repo: tempRepo())
            _ = await service.execute(await service.inspect(action))
            XCTAssertEqual(clock.recorded, [expected], "\(action.title) 收敛等待")
        }
    }

    /// NR-03.4：风险分级不串味（L1 不得出现断网措辞，L4 必须出现）。
    func testRiskWordingDoesNotLeakAcrossLevels() {
        let forbidden = ["全网中断", "SSH", "VPN"]
        for action in NetworkRepairAction.allCases where action.level == .l1 {
            let text = ([action.riskText, action.detail] + action.sideEffects).joined(separator: " ")
            for word in forbidden {
                XCTAssertFalse(text.contains(word), "\(action.title) 是 L1，不得出现「\(word)」")
            }
            XCTAssertEqual(action.riskText, "无中断")
            XCTAssertNil(action.confirmCheckTitle)
        }
        let l4 = NetworkRepairAction.restartNetworkStack
        let l4Text = ([l4.riskText, l4.detail] + l4.sideEffects).joined(separator: " ")
        XCTAssertTrue(l4Text.contains("全网中断"))
        XCTAssertTrue(l4Text.contains("SSH"))
        XCTAssertTrue(l4Text.contains("VPN"))
        XCTAssertTrue(l4Text.contains("launchd"))
        XCTAssertEqual(l4.confirmCheckTitle, "重启网络服务")
        XCTAssertEqual(NetworkRepairLevel.l3.riskText, "短断网 2–5s")
    }

    // MARK: - NR-03 第 6 入口：L3 重置网络服务（关闭 → 启用）

    /// 6 个入口齐备且等级映射正确（L3 有两个入口）。
    func testSixRepairActionsAndLevelMapping() {
        XCTAssertEqual(NetworkRepairAction.allCases.count, 6)
        XCTAssertEqual(NetworkRepairAction.allCases.filter { $0.level == .l1 }.count, 2)
        XCTAssertEqual(NetworkRepairAction.allCases.filter { $0.level == .l2 }.count, 1)
        XCTAssertEqual(NetworkRepairAction.allCases.filter { $0.level == .l3 }.count, 2)
        XCTAssertEqual(NetworkRepairAction.allCases.filter { $0.level == .l4 }.count, 1)

        let action = NetworkRepairAction.restartNetworkService
        XCTAssertEqual(action.level, .l3)
        XCTAssertEqual(action.riskText, "短断网 2–5s")
        XCTAssertEqual(action.sideEffects, ["服务关闭/启用期间该网卡短暂断开（2–5 s）"])
        XCTAssertFalse(action.needsProxySnapshot)
        XCTAssertNil(action.confirmCheckTitle)
        XCTAssertEqual(action.auditName, "重置网络服务（关闭→启用）")
        XCTAssertFalse(action.sideEffects.joined().contains("全网中断"), "L3 不得出现 L4 级措辞")
    }

    /// 每个启用服务生成「关 → 开」两条命令、同属一个批次；affectedServices 与服务名一致、预览两行/服务。
    func testRestartNetworkServiceBuildsOffOnPairsInOneBatch() async {
        let executor = RepairFakeExecutor()
        let proxy = RepairFakeProxy(services: [wifi, ethernet], configurations: [:])
        let network = RepairFakeNetwork()
        let diagnoser = RepairFakeDiagnoser()
        diagnoser.afterReport = report(overall: .healthy, statuses: [:])
        let (service, clock) = makeService(executor: executor, proxy: proxy, network: network, diagnoser: diagnoser, repo: tempRepo())

        let plan = await service.inspect(.restartNetworkService)
        XCTAssertNil(plan.blockedReason)
        XCTAssertEqual(plan.affectedServices, [wifi, ethernet])
        XCTAssertEqual(plan.commands.map(\.arguments), [
            ["-setnetworkserviceenabled", wifi, "off"],
            ["-setnetworkserviceenabled", wifi, "on"],
            ["-setnetworkserviceenabled", ethernet, "off"],
            ["-setnetworkserviceenabled", ethernet, "on"]
        ])
        XCTAssertTrue(plan.commands.allSatisfy { $0.tool == .networksetup })
        // 预览只在参数含空格时加引号（与 NetworkRepairService.render 规则一致）
        XCTAssertEqual(plan.preview, [
            "networksetup -setnetworkserviceenabled \(wifi) off",
            "networksetup -setnetworkserviceenabled \(wifi) on",
            "networksetup -setnetworkserviceenabled \"\(ethernet)\" off",
            "networksetup -setnetworkserviceenabled \"\(ethernet)\" on"
        ])
        XCTAssertNil(plan.snapshot, "该动作不改代理，不需要代理快照")

        let result = await service.execute(plan)
        XCTAssertEqual(executor.batches.count, 1, "6 个入口各自的写动作都只能 1 个批次")
        XCTAssertEqual(executor.batches[0].map(\.arguments), plan.commands.map(\.arguments))
        XCTAssertEqual(executor.singlePrivilegedCount, 0)
        XCTAssertEqual(clock.recorded, [2], "L3 收敛等待 2s")
        XCTAssertTrue(result.success)
    }

    /// 非法参数：白名单拒绝越界服务名/状态/参数数量；本动作生成的命令全部合规。
    func testRestartNetworkServiceArgumentsAreWhitelisted() async throws {
        let invalid: [[String]] = [
            ["-setnetworkserviceenabled", "Wi-Fi; rm -rf /", "off"],
            ["-setnetworkserviceenabled", "Wi-Fi", "maybe"],
            ["-setnetworkserviceenabled", "Wi-Fi"],
            ["-setnetworkserviceenabled", "", "on"],
            ["-setnetworkserviceenabled", "Wi-Fi", "off", "extra"]
        ]
        for arguments in invalid {
            XCTAssertThrowsError(try SafeProcessRunner.validatePrivileged(
                PrivilegedCommand(tool: .networksetup, arguments: arguments)),
                "越界参数必须被拒：\(arguments)")
        }

        let executor = RepairFakeExecutor()
        let proxy = RepairFakeProxy(services: [wifi], configurations: [:])
        let network = RepairFakeNetwork()
        let diagnoser = RepairFakeDiagnoser()
        diagnoser.afterReport = report(overall: .healthy, statuses: [:])
        let (service, _) = makeService(executor: executor, proxy: proxy, network: network, diagnoser: diagnoser, repo: tempRepo())
        let plan = await service.inspect(.restartNetworkService)
        for command in plan.commands {
            XCTAssertNoThrow(try SafeProcessRunner.validatePrivileged(command),
                             "本动作生成的命令必须过白名单：\(command.arguments)")
        }
    }

    /// 失败安全：批次非零退出时必须把服务重新启用（不允许留下「网卡被关闭」的断网状态）。
    func testRestartNetworkServiceFailureReenablesServices() async {
        let executor = RepairFakeExecutor(behaviors: [.exitCode(1), .ok])
        let proxy = RepairFakeProxy(services: [wifi], configurations: [:])
        let network = RepairFakeNetwork()
        let diagnoser = RepairFakeDiagnoser()
        diagnoser.afterReport = report(overall: .offline, statuses: [:])
        let (service, _) = makeService(executor: executor, proxy: proxy, network: network, diagnoser: diagnoser, repo: tempRepo())

        let plan = await service.inspect(.restartNetworkService)
        let result = await service.execute(plan)

        XCTAssertFalse(result.success)
        XCTAssertEqual(executor.batches.count, 2, "失败后追加一个「重新启用」批次")
        XCTAssertEqual(executor.batches[1].map(\.arguments),
                       [["-setnetworkserviceenabled", wifi, "on"]])
        XCTAssertEqual(result.rollback?.succeeded, true)
        XCTAssertTrue(result.rollback?.detail.contains("重新启用") ?? false)
    }

    /// NR-03.10：失败文案必须给下一步，不得静默。
    func testFailureMessageCarriesNextStep() async {
        let executor = RepairFakeExecutor(behaviors: [.exitCode(1), .ok])
        let proxy = RepairFakeProxy(services: [wifi], configurations: [wifi: deadProxyConfig()])
        let network = RepairFakeNetwork()
        network.dns = [wifi: ["198.18.0.2"]]
        let diagnoser = RepairFakeDiagnoser()
        diagnoser.afterReport = report(overall: .offline, statuses: [.dns: .critical])
        let (service, _) = makeService(executor: executor, proxy: proxy, network: network, diagnoser: diagnoser, repo: tempRepo())

        let plan = await service.inspect(.tunnelExit)
        let result = await service.execute(plan)
        XCTAssertFalse(result.success)
        XCTAssertTrue(result.message.contains("建议排查物理路由器"), "失败文案要给下一步建议")
        XCTAssertTrue(result.message.contains("回滚"))
    }

    /// NR-03.1 + NR-01 回归：每个动作生成的命令都必须能过提权白名单校验。
    func testEveryGeneratedCommandPassesPrivilegedWhitelist() async throws {
        let executor = RepairFakeExecutor(psOutput: "/usr/local/bin/mihomo\n")
        let proxy = RepairFakeProxy(services: [wifi], configurations: [wifi: deadProxyConfig()])
        let network = RepairFakeNetwork()
        network.dns = [wifi: ["198.18.0.2"]]
        network.routes = [utunRoute("198.18.0.0/15"), utunRoute("default", isDefault: true)]
        network.interfaces = [NetworkInterfaceInfo(name: "en0", isUp: true, isRunning: true, isLoopback: false, isVirtual: false)]
        let diagnoser = RepairFakeDiagnoser()
        diagnoser.afterReport = report(overall: .healthy, statuses: [:])
        let (service, _) = makeService(executor: executor, proxy: proxy, network: network, diagnoser: diagnoser, repo: tempRepo())

        var checked = 0
        for action in NetworkRepairAction.allCases {
            let plan = await service.inspect(action)
            XCTAssertNil(plan.blockedReason, "\(action.title) 不应被阻塞")
            for command in plan.commands {
                XCTAssertNoThrow(try SafeProcessRunner.validatePrivileged(command),
                                 "\(action.title) 的命令越界：\(command.tool.rawValue) \(command.arguments)")
                checked += 1
            }
        }
        XCTAssertGreaterThan(checked, 10, "5 个动作合计应校验到足够多的命令")
    }

    /// NR-02.13 / NR-03：执行中重复点击被忽略；两次修复各自基于当时状态。
    func testConcurrentExecuteIsIgnored() async {
        let repo = tempRepo()
        let executor = RepairFakeExecutor()
        let proxy = RepairFakeProxy(services: [wifi], configurations: [wifi: deadProxyConfig()])
        let network = RepairFakeNetwork()
        let diagnoser = RepairFakeDiagnoser()
        diagnoser.afterReport = report(overall: .healthy, statuses: [:])
        let (service, _) = makeService(executor: executor, proxy: proxy, network: network, diagnoser: diagnoser, repo: repo)
        let plan = await service.inspect(.tunnelExit)

        async let first = service.execute(plan)
        async let second = service.execute(plan)
        let (a, b) = await (first, second)
        let busyOne = [a, b].filter(\.busy)
        XCTAssertEqual(busyOne.count, 1, "并发第二次必须被幂等闸门忽略")
        XCTAssertEqual(executor.batches.count, 1, "只跑了一个批次")
        XCTAssertEqual(repo.loadSnapshots().count, 1, "不产生重复快照")
    }

    /// NR-02.1：未检测到代理进程时没有冲突段。
    func testNoConflictProcessesMeansNoWarning() async {
        let executor = RepairFakeExecutor(psOutput: "/usr/sbin/WindowServer\n/bin/zsh\n")
        let proxy = RepairFakeProxy(services: [wifi], configurations: [wifi: deadProxyConfig()])
        let network = RepairFakeNetwork()
        let diagnoser = RepairFakeDiagnoser()
        let (service, _) = makeService(executor: executor, proxy: proxy, network: network, diagnoser: diagnoser, repo: tempRepo())
        let plan = await service.inspect(.clearDeadProxy)
        XCTAssertTrue(plan.conflictProcesses.isEmpty)
        XCTAssertNil(plan.conflictWarning)
    }

    /// NR-02.9：审计 detail 含快照 ID、命令形状、复测结论、回滚结论。
    func testAuditDetailCarriesSnapshotCommandsAndRecheck() async {
        let executor = RepairFakeExecutor()
        let proxy = RepairFakeProxy(services: [wifi], configurations: [wifi: deadProxyConfig()])
        let network = RepairFakeNetwork()
        let before = report(overall: .degraded, statuses: [.proxyChain: .critical])
        let diagnoser = RepairFakeDiagnoser()
        diagnoser.afterReport = report(overall: .healthy, statuses: [:])
        let (service, _) = makeService(executor: executor, proxy: proxy, network: network, diagnoser: diagnoser, repo: tempRepo())

        let plan = await service.inspect(.tunnelExit, before: before)
        let result = await service.execute(plan)
        let detail = result.auditDetail

        XCTAssertTrue(detail.contains("写前快照"))
        XCTAssertTrue(detail.contains("networksetup"), "命令形状要进审计")
        XCTAssertTrue(detail.contains("复测："), "复测结论要进审计")
        XCTAssertTrue(detail.contains("部分异常 → 正常") || detail.contains("变化："), "修复前后整体结论")
        XCTAssertFalse(detail.contains(NSHomeDirectory()), "审计不得带明文家目录")
    }

    /// NR-02.10 / NR-03.8：Demo 模式拦截，runPrivilegedBatch 调用 = 0。
    @MainActor
    func testDemoModeBlocksAllRepairActions() async {
        let name = "sysbox.repair.demo.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        let settings = SettingsStore(defaults: defaults)
        settings.update { $0.demoMode = true }

        let executor = RepairFakeExecutor()
        let repo = tempRepo()
        let store = ToolboxStore(settingsStore: settings, auditLogger: AuditLogger(fileURL: nil, maxEntries: 20),
                                 executor: executor, proxyRepository: repo, startProxyMonitor: false)

        for action in NetworkRepairAction.allCases {
            let plan = NetworkRepairPlan(action: action,
                                         commands: [PrivilegedCommand(tool: .dscacheutil, arguments: ["-flushcache"])],
                                         preview: ["dscacheutil -flushcache"])
            let result = await store.repairNetwork(plan)
            XCTAssertFalse(result.success, "\(action.title) 在 Demo 模式必须被拦截")
            XCTAssertTrue(result.message.contains("演示模式"))
        }
        XCTAssertEqual(executor.batches.count, 0, "Demo 模式 runPrivilegedBatch 必须为 0")
    }

    /// NR-02.6 的 Store 侧：取消 → 1 条 cancelled 审计，authorization = 未执行。
    @MainActor
    func testCancelledRepairWritesOneCancelledAuditEntry() async {
        let name = "sysbox.repair.audit.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        let settings = SettingsStore(defaults: defaults)
        let audit = AuditLogger(fileURL: nil, maxEntries: 50)
        let executor = RepairFakeExecutor(behaviors: [.authorizationCancelled])
        let store = ToolboxStore(settingsStore: settings, auditLogger: audit, executor: executor,
                                 proxyRepository: tempRepo(), startProxyMonitor: false)

        let plan = NetworkRepairPlan(action: .tunnelExit,
                                     commands: [PrivilegedCommand(tool: .dscacheutil, arguments: ["-flushcache"])],
                                     preview: ["dscacheutil -flushcache"])
        let result = await store.repairNetwork(plan)

        XCTAssertFalse(result.success)
        let entries = audit.entries
        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries.first?.result, .cancelled)
        XCTAssertEqual(entries.first?.authorizationMethod, .degradedNotExecuted)
    }
}

/// 记录收敛等待调用（断言秒数，不真的等）。
final class RepairClock: @unchecked Sendable {
    private let lock = NSLock()
    private var _recorded: [TimeInterval] = []
    var recorded: [TimeInterval] { lock.withLock { _recorded } }
    func record(_ seconds: TimeInterval) {
        lock.withLock { _recorded.append(seconds) }
    }
}
