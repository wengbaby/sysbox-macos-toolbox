import XCTest
@testable import MacToolboxCore

/// 记录假 HTTPS 探测的起止区间（证明它与 ping/dig 重叠，而不是排在其后）。
private final class SpanRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var spans: [(start: Date, end: Date)] = []

    func record(start: Date, end: Date) {
        lock.lock()
        spans.append((start, end))
        lock.unlock()
    }

    var all: [(start: Date, end: Date)] {
        lock.lock()
        defer { lock.unlock() }
        return spans
    }
}

/// AU2-03：网络刷新去重（一次刷新只跑一组 netstat）、连通性三项并发、取消即复位且丢弃迟到结果。
@MainActor
final class V100NetworkDiagnosticsTests: XCTestCase {

    private func makeStore(executor: any SystemCommandExecuting,
                           fetcher: DiagnosticHTTP.Fetcher? = nil) -> ToolboxStore {
        let name = "sysbox.au203.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        let repo = ProxyRepository(directory: FileManager.default.temporaryDirectory
            .appendingPathComponent("sysbox-au203-\(UUID().uuidString)", isDirectory: true))
        return ToolboxStore(
            settingsStore: SettingsStore(defaults: defaults),
            auditLogger: AuditLogger(fileURL: nil, maxEntries: 20),
            executor: executor,
            proxyRepository: repo,
            connectivityFetcher: fetcher,
            startProxyMonitor: false
        )
    }

    /// 轮询等待条件成立（Task 调度不保证下一次代码执行前就跑起来）。
    private func waitUntil(timeout: TimeInterval = 2, _ condition: @MainActor () -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        return condition()
    }

    /// 固定延迟的假 HTTPS 响应：让 `testHTTPS()` 与另两项一样慢，才能量并发墙钟。
    /// 状态码 418 同时证明「真的走了注入的 fetcher」（真实 apple.com 只会回 200）。
    private func slowFetcher(latency: TimeInterval, recorder: SpanRecorder? = nil) -> DiagnosticHTTP.Fetcher {
        { request in
            let start = Date()
            try? await Task.sleep(nanoseconds: UInt64(latency * 1_000_000_000))
            recorder?.record(start: start, end: Date())
            let response = HTTPURLResponse(url: request.url!, statusCode: 418, httpVersion: "HTTP/1.1", headerFields: nil)!
            return (Data(), response)
        }
    }

    private func overlaps(_ aStart: Date, _ aEnd: Date, _ bStart: Date, _ bEnd: Date) -> Bool {
        aStart < bEnd && bStart < aEnd
    }

    /// A3.3：`refreshNetwork()` 内部只跑一次 `routes()`（netstat v4 + v6 各一条），刷新路径不再叠加一遍。
    func testRefreshNetworkRunsOneNetstatGroup() async {
        let executor = LatencyProbeExecutor(latency: 0.01)
        let store = makeStore(executor: executor)

        await store.refreshNetwork()

        let netstatCalls = executor.intervals.filter { $0.name == "netstat" }
        XCTAssertEqual(netstatCalls.count, 2, "一次刷新只应有 v4 + v6 两条 netstat -rn；重复调 refreshRoutes() 会变成 4 条")
        XCTAssertTrue(store.networkLoaded)
    }

    /// AU2-03.3 / .4：三项各 800 ms 并发 → 墙钟 ≤ 1.8 s（串行 ≈ 2.4 s），三个区间两两重叠，结果与顺序不变。
    func testConnectivityChecksRunConcurrently() async {
        let latency: TimeInterval = 0.8
        let executor = LatencyProbeExecutor(latency: latency)
        let httpsSpans = SpanRecorder()
        let store = makeStore(executor: executor, fetcher: slowFetcher(latency: latency, recorder: httpsSpans))
        // 预置默认路由：省掉 gateway 探测前额外的一次 `route -n get default`，墙钟只反映三项本身。
        store.defaultRoute = DefaultRouteInfo(gateway: "192.0.2.1", interfaceName: "en0")

        let started = Date()
        await store.runConnectivityChecks()
        let elapsed = Date().timeIntervalSince(started)

        XCTAssertLessThanOrEqual(elapsed, 1.8, "三项必须并发：墙钟 ≤ 1.8 s（串行约 2.4 s），实测 \(elapsed) s")
        XCTAssertFalse(store.isTestingConnectivity)

        // .4 并发不改结果与顺序：值由 fake 决定，与并发无关。
        XCTAssertEqual(store.connectivityResults.map(\.kind), [.gateway, .publicDNS, .https], "顺序必须仍是 网关 → 公网 DNS → HTTPS")
        let gateway = store.connectivityResults.first { $0.kind == .gateway }
        XCTAssertEqual(gateway?.target, "192.0.2.1")
        XCTAssertEqual(gateway?.success, false)
        XCTAssertEqual(gateway?.message, "网关无响应（可能禁 Ping 或不可达）")
        let dns = store.connectivityResults.first { $0.kind == .publicDNS }
        XCTAssertEqual(dns?.target, "apple.com @223.5.5.5 / @1.1.1.1", "ND-01 修正：真实指定 @server，不再拿假的 223.5.5.5 当目标")
        XCTAssertEqual(dns?.success, false)
        XCTAssertEqual(dns?.message, "无解析结果")
        let https = store.connectivityResults.first { $0.kind == .https }
        XCTAssertEqual(https?.success, false)
        XCTAssertEqual(https?.message, "HTTPS 返回状态码 418", "HTTPS 探测必须走注入的假 fetcher")

        // .3 三个探测区间至少两两重叠（串行执行不可能重叠）。
        guard let ping = executor.intervals.first(where: { $0.name == "ping" }),
              let dig = executor.intervals.first(where: { $0.name == "dig" }),
              let httpsSpan = httpsSpans.all.first else {
            return XCTFail("网关 ping、公网 DNS dig、HTTPS 三个探测都应有区间记录")
        }
        XCTAssertTrue(overlaps(ping.start, ping.end, dig.start, dig.end), "网关 Ping 与 DNS 查询必须重叠")
        XCTAssertTrue(overlaps(ping.start, ping.end, httpsSpan.start, httpsSpan.end), "网关 Ping 与 HTTPS 必须重叠")
        XCTAssertTrue(overlaps(dig.start, dig.end, httpsSpan.start, httpsSpan.end), "DNS 查询与 HTTPS 必须重叠")
    }

    /// A3.6 / A3.8：取消立即复位空闲态，被取消那一轮的结果不再写回。
    func testCancelConnectivityChecksResetsStateAndDropsLateResults() async {
        let latency: TimeInterval = 0.5
        let executor = LatencyProbeExecutor(latency: latency)
        let store = makeStore(executor: executor, fetcher: slowFetcher(latency: latency))
        store.defaultRoute = DefaultRouteInfo(gateway: "192.0.2.1", interfaceName: "en0")

        let run = Task { await store.runConnectivityChecks() }
        let started = await waitUntil { store.isTestingConnectivity }
        XCTAssertTrue(started, "启动后应进入「测试中」")

        store.cancelConnectivityChecks()
        XCTAssertFalse(store.isTestingConnectivity, "取消必须立即复位，不能等三项探测跑完")

        await run.value
        XCTAssertTrue(store.connectivityResults.isEmpty, "被取消的一轮结果不得写回")
    }

    /// A3.10：取消只作废本轮，不碰其它网络状态（接口/路由/DNS 读数与刷新互不影响）。
    func testCancelDoesNotTouchOtherNetworkState() async {
        let executor = LatencyProbeExecutor(latency: 0.01)
        let store = makeStore(executor: executor)
        await store.refreshNetwork()
        let routesBefore = store.routes
        let loadedBefore = store.networkLoaded

        store.cancelConnectivityChecks()

        XCTAssertEqual(store.routes, routesBefore)
        XCTAssertEqual(store.networkLoaded, loadedBefore)
        XCTAssertTrue(store.connectivityResults.isEmpty)
    }

    /// AU2-03.5 的机制层：取消 Task 必须真的终止子进程（`/bin/sleep 30` 不应被等满 30 s）。
    func testTaskCancellationTerminatesChildProcess() async throws {
        let runner = SafeProcessRunner(defaultTimeout: 30, maxOutputBytes: 4096)
        let started = Date()
        let run = Task { try await runner.runForTesting(executable: "/bin/sleep", arguments: ["30"], timeout: 30) }
        try? await Task.sleep(nanoseconds: 200_000_000)  // 等子进程起来再取消
        run.cancel()
        _ = try? await run.value
        XCTAssertLessThan(Date().timeIntervalSince(started), 5, "取消后必须终止子进程，不能留在后台把 30 s 睡完")
    }
}
