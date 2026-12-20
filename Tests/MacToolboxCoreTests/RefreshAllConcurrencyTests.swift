import XCTest
@testable import MacToolboxCore

/// 带人为延迟的执行器：记录每次调用的起止时刻，用于证明「不同域真的并发」。
final class LatencyProbeExecutor: SystemCommandExecuting, @unchecked Sendable {
    private let latency: TimeInterval
    private let lock = NSLock()
    private var recorded: [(name: String, start: Date, end: Date)] = []
    private var active = 0
    private var peak = 0

    init(latency: TimeInterval) {
        self.latency = latency
    }

    var intervals: [(name: String, start: Date, end: Date)] { lock.withLock { recorded } }
    var maxActive: Int { lock.withLock { peak } }

    private func name(_ tool: SystemTool) -> String {
        tool.rawValue.split(separator: "/").last.map(String.init) ?? tool.rawValue
    }

    func run(_ tool: SystemTool, arguments: [String], timeout: TimeInterval) async throws -> CommandResult {
        let start = Date()
        lock.withLock {
            active += 1
            peak = max(peak, active)
        }
        try? await Task.sleep(nanoseconds: UInt64(latency * 1_000_000_000))
        lock.withLock {
            active -= 1
            recorded.append((name(tool), start, Date()))
        }
        return CommandResult(executable: tool.rawValue, arguments: arguments, exitCode: 0, stdout: "", stderr: "")
    }

    func runPrivileged(_ tool: SystemTool, arguments: [String], timeout: TimeInterval) async throws -> CommandResult {
        try await runPrivilegedBatch([PrivilegedCommand(tool: tool, arguments: arguments)], timeout: timeout)
    }

    func runPrivilegedBatch(_ commands: [PrivilegedCommand], timeout: TimeInterval) async throws -> CommandResult {
        CommandResult(executable: "fake(privileged)", arguments: commands.map(\.tool.rawValue), exitCode: 0, stdout: "", stderr: "")
    }
}

/// AU-14b：`refreshAll()` 里互不依赖的域必须真正并发，且不改变各域结果口径。
@MainActor
final class RefreshAllConcurrencyTests: XCTestCase {

    private let latency: TimeInterval = 0.35

    private func makeStore(executor: any SystemCommandExecuting) -> ToolboxStore {
        let name = "sysbox.refresh.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        let settingsStore = SettingsStore(defaults: defaults)
        let repo = ProxyRepository(directory: FileManager.default.temporaryDirectory.appendingPathComponent("sysbox-refresh-\(UUID().uuidString)", isDirectory: true))
        return ToolboxStore(
            settingsStore: settingsStore,
            auditLogger: AuditLogger(fileURL: nil, maxEntries: 20),
            executor: executor,
            proxyRepository: repo,
            startProxyMonitor: false
        )
    }

    func testRefreshAllRunsIndependentDomainsConcurrently() async {
        let executor = LatencyProbeExecutor(latency: latency)
        let store = makeStore(executor: executor)
        let started = Date()
        await store.refreshAll()
        let elapsed = Date().timeIntervalSince(started)

        let ps = executor.intervals.first { $0.name == "ps" }
        let lsof = executor.intervals.first { $0.name == "lsof" }
        XCTAssertNotNil(ps, "进程域应执行 ps")
        XCTAssertNotNil(lsof, "端口域应执行 lsof")
        if let ps, let lsof {
            XCTAssertTrue(ps.start < lsof.end && lsof.start < ps.end, "进程域与端口域必须在时间上重叠（串行执行不会重叠）")
        }
        XCTAssertGreaterThanOrEqual(executor.maxActive, 2)

        // 计时证据：墙钟必须明显小于「各命令延迟之和」（串行下限；串行实现不可能低于它）。
        let commandCount = executor.intervals.count
        XCTAssertGreaterThanOrEqual(commandCount, 6, "refreshAll 应触发多个域的命令")
        let serialLowerBound = Double(commandCount) * latency
        XCTAssertLessThan(
            elapsed, serialLowerBound * 0.75,
            "并发墙钟 \(String(format: "%.2f", elapsed))s 应明显低于串行下限 \(String(format: "%.2f", serialLowerBound))s（\(commandCount) 条命令 × \(latency)s）"
        )
        XCTAssertFalse(store.isRefreshing, "结束后必须复位刷新标志")
        XCTAssertNotNil(store.lastRefreshAt)
    }

    func testTwoDependentFreeDomainsWallClock() async {
        // 两个互不依赖的域直接并发：耗时 ≈ 单域，而不是两倍。
        let executor = LatencyProbeExecutor(latency: latency)
        let store = makeStore(executor: executor)
        let started = Date()
        async let processes: Void = store.refreshProcesses()
        async let ports: Void = store.refreshPorts()
        _ = await (processes, ports)
        let elapsed = Date().timeIntervalSince(started)
        XCTAssertLessThan(elapsed, latency * 1.6, "串行需 ~\(latency * 2)s，并发应接近 \(latency)s")
    }

    func testRefreshAllKeepsDemoModeShortCircuit() async {
        let name = "sysbox.refresh.demo.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        let settingsStore = SettingsStore(defaults: defaults)
        settingsStore.update { $0.demoMode = true }
        let store = ToolboxStore(
            settingsStore: settingsStore,
            auditLogger: AuditLogger(fileURL: nil, maxEntries: 20),
            executor: LatencyProbeExecutor(latency: 0),
            proxyRepository: ProxyRepository(directory: FileManager.default.temporaryDirectory.appendingPathComponent("sysbox-refresh-demo-\(UUID().uuidString)", isDirectory: true)),
            startProxyMonitor: false
        )
        await store.refreshAll()
        XCTAssertTrue(store.isDemoMode)
        XCTAssertFalse(store.launchItems.isEmpty, "演示模式仍走 loadDemoData，不触发真实命令")
    }
}
