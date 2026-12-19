import XCTest
@testable import MacToolboxCore

final class ProcessParsingTests: XCTestCase {

    func testParseElapsed() {
        XCTAssertEqual(PSOutputParser.parseElapsed("50:55") ?? -1, 3055, accuracy: 0.001)
        XCTAssertEqual(PSOutputParser.parseElapsed("01:02:03") ?? -1, 3723, accuracy: 0.001)
        XCTAssertEqual(PSOutputParser.parseElapsed("2-03:04:05") ?? -1, 183845, accuracy: 0.001)
        XCTAssertEqual(PSOutputParser.parseElapsed("0:05.50") ?? -1, 5.5, accuracy: 0.001)
        XCTAssertNil(PSOutputParser.parseElapsed("abc"))
        XCTAssertNil(PSOutputParser.parseElapsed(""))
    }

    func testParsePSRowsWithSpacesInPath() {
        let output = """
            1     0     0 root               0.1  35664     50:55 /sbin/launchd
        1003     1   501 dev               12.5  204800  2-03:04:05 /Applications/Google Chrome.app/Contents/MacOS/Google Chrome
          876   501   501 dev                0.0      0      0:05 (WebKit)
        """
        let rows = PSOutputParser.parseRows(output)
        XCTAssertEqual(rows.count, 3)
        XCTAssertEqual(rows[0].pid, 1)
        XCTAssertEqual(rows[0].user, "root")
        XCTAssertEqual(rows[0].commandPath, "/sbin/launchd")
        XCTAssertEqual(rows[1].cpuPercent, 12.5, accuracy: 0.001)
        XCTAssertEqual(rows[1].rssKilobytes, 204800)
        XCTAssertEqual(rows[1].commandPath, "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome")
        XCTAssertEqual(rows[1].elapsedSeconds, 183845, accuracy: 0.01)

        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let samples = PSOutputParser.parse(output, now: now, ownUID: 501, ownPID: 999999)
        XCTAssertEqual(samples.count, 3)
        XCTAssertEqual(samples[0].name, "launchd")
        XCTAssertTrue(samples[0].isProtected, "PID 1 launchd 必须受保护")
        XCTAssertFalse(samples[0].isOwnedByCurrentUser)
        XCTAssertEqual(samples[1].name, "Google Chrome")
        XCTAssertTrue(samples[1].isOwnedByCurrentUser)
        XCTAssertNil(samples[1].threadCount, "无 libproc 权限时线程数为 nil，不伪造 0")
        XCTAssertEqual(samples[1].startTime, now.addingTimeInterval(-183845))
    }

    func testProcessGuard() {
        let own = getpid()
        XCTAssertNotNil(ProcessGuard.protectionReason(pid: 0, name: "kernel_task", ownPID: own))
        XCTAssertNotNil(ProcessGuard.protectionReason(pid: 1, name: "launchd", ownPID: own))
        XCTAssertNotNil(ProcessGuard.protectionReason(pid: 222, name: "WindowServer", ownPID: own))
        XCTAssertNotNil(ProcessGuard.protectionReason(pid: 333, name: "loginwindow", ownPID: own))
        XCTAssertNotNil(ProcessGuard.protectionReason(pid: own, name: "MacToolboxApp", ownPID: own))
        XCTAssertNil(ProcessGuard.protectionReason(pid: 4242, name: "node", ownPID: own))
    }

    func testProcessFilteringAndSorting() {
        let samples = [
            ProcessSample(pid: 10, name: "Xcode", commandPath: "/Applications/Xcode.app/Contents/MacOS/Xcode", user: "dev", uid: 501, cpuPercent: 120.5, memoryBytes: 2_000, isOwnedByCurrentUser: true),
            ProcessSample(pid: 20, name: "kernel_task", commandPath: "/System/Library/KernelCollections", user: "root", uid: 0, cpuPercent: 6.0, memoryBytes: 500, isOwnedByCurrentUser: false, isProtected: true, protectionReason: "受保护"),
            ProcessSample(pid: 30, name: "node", commandPath: "/usr/local/bin/node", user: "dev", uid: 501, cpuPercent: 42.0, memoryBytes: 9_000, isOwnedByCurrentUser: true),
            ProcessSample(pid: 40, name: "Google Chrome", commandPath: "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome", user: "dev", uid: 501, cpuPercent: 18.0, memoryBytes: 5_000, isOwnedByCurrentUser: true)
        ]

        let byCPU = ProcessFilter(sortKey: .cpu, ascending: false).apply(to: samples)
        XCTAssertEqual(byCPU.map { $0.pid }, [10, 30, 40, 20])

        let byMemory = ProcessFilter(sortKey: .memory, ascending: false).apply(to: samples)
        XCTAssertEqual(byMemory.map { $0.pid }, [30, 40, 10, 20])

        let byName = ProcessFilter(sortKey: .name, ascending: true).apply(to: samples)
        XCTAssertEqual(byName.map { $0.name }, ["Google Chrome", "kernel_task", "node", "Xcode"])

        let byPID = ProcessFilter(sortKey: .pid, ascending: true).apply(to: samples)
        XCTAssertEqual(byPID.map { $0.pid }, [10, 20, 30, 40])

        XCTAssertEqual(ProcessFilter(searchText: "xcode").apply(to: samples).map { $0.pid }, [10])
        XCTAssertEqual(ProcessFilter(searchText: "3000").apply(to: samples).count, 0)
        XCTAssertEqual(ProcessFilter(searchText: "30").apply(to: samples).map { $0.pid }, [30])
        XCTAssertEqual(ProcessFilter(searchText: "root").apply(to: samples).map { $0.pid }, [20])
        XCTAssertEqual(ProcessFilter(searchText: "usr/local/bin").apply(to: samples).map { $0.pid }, [30])
        XCTAssertEqual(ProcessFilter(user: "dev").apply(to: samples).count, 3)
        XCTAssertEqual(ProcessFilter(onlyOwnedByCurrentUser: true).apply(to: samples).count, 3)
        XCTAssertEqual(ProcessFilter(searchText: "node", user: "root").apply(to: samples).count, 0)
    }

    func testProtectedProcessSignalIsBlockedWithoutTouchingSystem() async {
        let controller = ProcessController()
        let windowServer = ProcessSample(pid: 222, name: "WindowServer", user: "root", uid: 0, isProtected: true)
        let outcome = await controller.sendSignal(to: windowServer, signal: .terminate)
        if case .blocked(let reason) = outcome {
            XCTAssertTrue(reason.contains("WindowServer"))
        } else {
            XCTFail("关键进程必须被拦截，实际：\(outcome)")
        }
        let launchd = ProcessSample(pid: 1, name: "launchd", user: "root", uid: 0, isProtected: true)
        let outcome2 = await controller.sendSignal(to: launchd, signal: .forceKill)
        guard case .blocked = outcome2 else { return XCTFail("PID 1 必须被拦截") }
    }

    func testLiveProcessSamplerReturnsCurrentProcess() async throws {
        let sampler = ProcessSampler()
        let samples = await sampler.sample()
        XCTAssertFalse(samples.isEmpty, "真实系统应返回进程列表")
        XCTAssertTrue(samples.contains(where: { $0.pid == getpid() }), "应包含测试进程自身")
        let own = samples.first(where: { $0.pid == getpid() })
        XCTAssertNotNil(own?.threadCount, "自有进程应能通过 libproc 读取线程数")
        XCTAssertGreaterThan(own?.memoryBytes ?? 0, 0)
        XCTAssertNotNil(own?.startTime)
        XCTAssertEqual(own?.startTimeIsPrecise, true, "全量采样应对自有进程使用内核微秒启动时间")
        XCTAssertTrue(samples.contains(where: { $0.isProtected }), "应识别系统关键进程护栏")
    }

    func testSampleSingleUsesKernelStartTime() async throws {
        // 真实 PID 走 libproc：微秒精度 + 与全量采样一致（同一进程不得因精度差异被判定为复用）。
        let sampler = ProcessSampler()
        let samples = await sampler.sample()
        guard let own = samples.first(where: { $0.pid == getpid() }) else {
            return XCTFail("全量采样应包含测试进程")
        }
        let single = await sampler.sampleSingle(pid: getpid())
        let live = try XCTUnwrap(single)
        XCTAssertEqual(live.pid, getpid())
        XCTAssertEqual(live.startTimeIsPrecise, true)
        let singleStart = try XCTUnwrap(live.startTime)
        let listStart = try XCTUnwrap(own.startTime)
        XCTAssertEqual(singleStart.timeIntervalSince1970, listStart.timeIntervalSince1970, accuracy: 0.5, "两个采样路径必须给出同一启动时间")
        XCTAssertEqual(ProcessSampler.libprocStartTime(pid: getpid())?.timeIntervalSince1970 ?? 0, singleStart.timeIntervalSince1970, accuracy: 0.001)
        let missing = await sampler.sampleSingle(pid: 4_000_000)
        XCTAssertNil(missing, "不存在的 PID 必须返回 nil")
    }
}

/// 确定性进程身份采样器：用于验证 PID 复用 fail-closed 逻辑（不触碰真实进程）。
final class FakeIdentitySampler: ProcessIdentitySampling, @unchecked Sendable {
    var samples: [Int32: ProcessSample]

    init(_ samples: [ProcessSample]) {
        self.samples = Dictionary(uniqueKeysWithValues: samples.map { ($0.pid, $0) })
    }

    func sampleSingle(pid: Int32) async -> ProcessSample? {
        samples[pid]
    }
}

final class ProcessControllerIdentityTests: XCTestCase {

    private let targetPID: Int32 = 424242

    private func sample(
        name: String = "node",
        uid: UInt32 = 987_654,
        startOffset: TimeInterval = 0,
        precise: Bool = true,
        startTime: Date? = nil
    ) -> ProcessSample {
        ProcessSample(
            pid: targetPID,
            name: name,
            user: "someone",
            uid: uid,
            startTime: startTime ?? Date(timeIntervalSince1970: 1_700_000_000 + startOffset),
            startTimeIsPrecise: precise,
            isOwnedByCurrentUser: false
        )
    }

    func testSignalRefusedWhenExpectedStartTimeMissing() async {
        let live = sample()
        let controller = ProcessController(sampler: FakeIdentitySampler([live]))
        var anonymous = live
        anonymous.startTime = nil
        let outcome = await controller.sendSignal(to: anonymous, signal: .terminate, allowPrivileged: false)
        guard case .failed(let message) = outcome else {
            return XCTFail("startTime 缺失必须 fail-closed，实际：\(outcome)")
        }
        XCTAssertTrue(message.contains("启动时间"))
    }

    func testSignalRefusedWhenLiveStartTimeMissing() async {
        var live = sample()
        live.startTime = nil
        let controller = ProcessController(sampler: FakeIdentitySampler([live]))
        let outcome = await controller.sendSignal(to: sample(), signal: .terminate, allowPrivileged: false)
        guard case .failed = outcome else {
            return XCTFail("实时启动时间缺失必须 fail-closed，实际：\(outcome)")
        }
    }

    func testSignalRefusedWhenStartTimeShiftedBeyondHalfSecond() async {
        let expected = sample()
        let live = sample(startOffset: 0.6, precise: true)
        let controller = ProcessController(sampler: FakeIdentitySampler([live]))
        let outcome = await controller.sendSignal(to: expected, signal: .terminate, allowPrivileged: false)
        guard case .failed(let message) = outcome else {
            return XCTFail("启动时间变化必须中止，实际：\(outcome)")
        }
        XCTAssertTrue(message.contains("复用") || message.contains("启动时间"))
    }

    func testSignalAcceptsPreciseMatchWithinHalfSecond() async {
        let expected = sample()
        let live = sample(startOffset: 0.4, precise: true)
        let controller = ProcessController(sampler: FakeIdentitySampler([live]))
        // 属主不是当前用户 + 不允许提权 → 身份校验通过后停在「需要管理员授权」。
        let outcome = await controller.sendSignal(to: expected, signal: .terminate, allowPrivileged: false)
        guard case .requiresAdminAuthorization = outcome else {
            return XCTFail("0.4s 误差（两侧都是内核精度）应视为同一进程，实际：\(outcome)")
        }
    }

    func testSignalUsesCoarseToleranceWhenStartTimeIsApproximate() async {
        let expected = sample()
        // 实时侧降级为 ps 秒级 etime：0.8s 误差在 1s 容差内，仍应视为同一进程。
        let live = sample(startOffset: 0.8, precise: false)
        let controller = ProcessController(sampler: FakeIdentitySampler([live]))
        let outcome = await controller.sendSignal(to: expected, signal: .terminate, allowPrivileged: false)
        guard case .requiresAdminAuthorization = outcome else {
            return XCTFail("降级精度下应放宽到 1s 容差，实际：\(outcome)")
        }
    }

    func testSignalBlockedByLiveProtectionCheck() async {
        // 旧快照叫 "node"，实时进程已变成受保护的关键进程：必须按实时名称拦截。
        let expected = sample(name: "node")
        let live = sample(name: "WindowServer")
        let controller = ProcessController(sampler: FakeIdentitySampler([live]))
        let outcome = await controller.sendSignal(to: expected, signal: .forceKill, allowPrivileged: false)
        guard case .blocked(let reason) = outcome else {
            return XCTFail("实时进程名命中护栏必须拦截，实际：\(outcome)")
        }
        XCTAssertTrue(reason.contains("WindowServer"))
    }

    func testSignalBlockedWhenPrivilegedRecheckSeesProtection() async {
        // 提权分支会再次采样：第二次采样发现目标已变成关键进程 → 拦截（而不是直接下发 kill）。
        let expected = sample()
        let sampler = FakeIdentitySampler([expected])
        let controller = ProcessController(sampler: sampler)
        sampler.samples[targetPID] = sample(name: "loginwindow")
        let outcome = await controller.sendSignal(to: expected, signal: .terminate, allowPrivileged: true)
        guard case .blocked(let reason) = outcome else {
            return XCTFail("提权前复核命中护栏必须拦截，实际：\(outcome)")
        }
        XCTAssertTrue(reason.contains("loginwindow"))
    }

    func testSignalReportsNotFoundWhenProcessDisappeared() async {
        let expected = sample()
        let controller = ProcessController(sampler: FakeIdentitySampler([]))
        let outcome = await controller.sendSignal(to: expected, signal: .terminate, allowPrivileged: false)
        guard case .notFound = outcome else {
            return XCTFail("进程已消失应返回 notFound，实际：\(outcome)")
        }
    }
}

final class ThroughputTests: XCTestCase {

    func testDelta32NormalWrapAndReset() {
        XCTAssertEqual(CounterMath.delta32(current: 150, previous: 100), 50)
        XCTAssertEqual(CounterMath.delta32(current: 100, previous: 100), 0)
        // 32 位回绕：previous 位于高半区，current 位于低半区
        let wrapped = CounterMath.delta32(current: 10, previous: UInt32.max - 9)
        XCTAssertEqual(wrapped, 20)
        // 接口重置/热插拔：从大值直接掉到小值（非回绕边界）→ 0，不显示极大尖峰
        XCTAssertEqual(CounterMath.delta32(current: 100, previous: 900), 0)
        XCTAssertEqual(CounterMath.delta64(current: 500, previous: 100), 400)
        XCTAssertEqual(CounterMath.delta64(current: 50, previous: 100), 0)
    }

    func testTrackerComputesRatesAndHandlesHotplug() {
        var tracker = ThroughputTracker()
        let t0 = Date(timeIntervalSince1970: 1_000)
        let en0 = InterfaceCounters(name: "en0", bytesIn: 1_000, bytesOut: 200, isUp: true, isRunning: true)
        let utun = InterfaceCounters(name: "utun4", bytesIn: 9_999, bytesOut: 9_999, isUp: true, isRunning: true)
        let lo0 = InterfaceCounters(name: "lo0", bytesIn: 5_000, bytesOut: 5_000, isUp: true, isRunning: true, isLoopback: true)

        let first = tracker.sample(counters: [en0, utun, lo0], at: t0)
        XCTAssertEqual(first.rxBytesPerSecond, 0)
        XCTAssertEqual(first.txBytesPerSecond, 0)
        XCTAssertEqual(first.interfaceCount, 1, "仅 en0 计入系统吞吐（排除 utun/lo0）")

        let t1 = t0.addingTimeInterval(2.0)
        let en0b = InterfaceCounters(name: "en0", bytesIn: 5_000, bytesOut: 1_200, isUp: true, isRunning: true)
        let second = tracker.sample(counters: [en0b, utun, lo0], at: t1)
        XCTAssertEqual(second.rxBytesPerSecond, 2_000, accuracy: 0.001)
        XCTAssertEqual(second.txBytesPerSecond, 500, accuracy: 0.001)
        XCTAssertEqual(second.totalRxBytes, 4_000)
        XCTAssertEqual(second.totalTxBytes, 1_000)

        // 接口热插拔消失（仅剩其他接口）：不产生负值，基线重置
        let t2 = t1.addingTimeInterval(1.0)
        let third = tracker.sample(counters: [utun, lo0], at: t2)
        XCTAssertEqual(third.rxBytesPerSecond, 0)
        XCTAssertEqual(third.txBytesPerSecond, 0)
        XCTAssertEqual(third.interfaceCount, 0)

        // 接口重新出现：首个采样只建立基线，不把累计值当速率
        let t3 = t2.addingTimeInterval(1.0)
        let en0c = InterfaceCounters(name: "en0", bytesIn: 100, bytesOut: 100, isUp: true, isRunning: true)
        let fourth = tracker.sample(counters: [en0c], at: t3)
        XCTAssertEqual(fourth.rxBytesPerSecond, 0)
        XCTAssertEqual(fourth.totalRxBytes, 4_000)

        let t4 = t3.addingTimeInterval(1.0)
        let en0d = InterfaceCounters(name: "en0", bytesIn: 600, bytesOut: 300, isUp: true, isRunning: true)
        let fifth = tracker.sample(counters: [en0d], at: t4)
        XCTAssertEqual(fifth.rxBytesPerSecond, 500, accuracy: 0.001)
        XCTAssertEqual(fifth.txBytesPerSecond, 200, accuracy: 0.001)
    }

    func testInterfaceCountersFilter() {
        XCTAssertTrue(InterfaceCounters(name: "en0", bytesIn: 0, bytesOut: 0, isUp: true, isRunning: true).isCountedInSystemThroughput)
        XCTAssertFalse(InterfaceCounters(name: "utun3", bytesIn: 0, bytesOut: 0, isUp: true, isRunning: true).isCountedInSystemThroughput)
        XCTAssertFalse(InterfaceCounters(name: "awdl0", bytesIn: 0, bytesOut: 0, isUp: true, isRunning: true).isCountedInSystemThroughput)
        XCTAssertFalse(InterfaceCounters(name: "en0", bytesIn: 0, bytesOut: 0, isUp: false, isRunning: false).isCountedInSystemThroughput)
    }

    func testInterfaceReaderLiveReturnsCounters() {
        let counters = InterfaceCounterReader.read()
        XCTAssertFalse(counters.isEmpty, "getifaddrs 应始终可用并返回接口计数")
        XCTAssertTrue(counters.contains(where: { $0.name == "en0" }) || counters.contains(where: { $0.name == "lo0" }), "至少包含 en0 或 lo0")
    }
}

final class NettopTests: XCTestCase {

    private let sampleOutput = """
    ,bytes_in,bytes_out,
    launchd.1,0,0,
    "Safari, Helper.371",7860,15348,
    apsd.372,0,0,
    mDNSResponder.417,1000,2000,
    ,bytes_in,bytes_out,
    launchd.1,0,0,
    "Safari, Helper.371",17860,25348,
    apsd.372,0,0,
    mDNSResponder.417,1500,2200,
    """

    func testParseSnapshotsAndQuotedNames() {
        let snapshots = NettopParser.parseSnapshots(sampleOutput)
        XCTAssertEqual(snapshots.count, 2)
        XCTAssertEqual(snapshots[0].count, 4)
        let helper = snapshots[0].first(where: { $0.pid == 371 })
        XCTAssertEqual(helper?.name, "Safari, Helper")
        XCTAssertEqual(helper?.bytesIn, 7860)
        XCTAssertEqual(helper?.bytesOut, 15348)
        XCTAssertEqual(snapshots[1].first(where: { $0.pid == 417 })?.bytesIn, 1500)
    }

    func testRatesComputation() {
        let snapshots = NettopParser.parseSnapshots(sampleOutput)
        let rates = NettopParser.rates(previous: snapshots[0], current: snapshots[1], interval: 1.0)
        XCTAssertEqual(rates.count, 2, "速率 > 0 的只有 Helper 与 mDNSResponder")
        let helper = rates.first(where: { $0.pid == 371 })
        XCTAssertEqual(helper?.bytesInPerSecond ?? 0, 10_000, accuracy: 0.001)
        XCTAssertEqual(helper?.bytesOutPerSecond ?? 0, 10_000, accuracy: 0.001)
        let mdns = rates.first(where: { $0.pid == 417 })
        XCTAssertEqual(mdns?.bytesInPerSecond ?? 0, 500, accuracy: 0.001)
        XCTAssertEqual(rates.first?.pid, 371, "按总速率降序")
    }

    func testRateCounterResetIsZeroNotNegative() {
        let previous = [NettopProcessCounters(pid: 5, name: "x", bytesIn: 10_000, bytesOut: 10_000)]
        let current = [NettopProcessCounters(pid: 5, name: "x", bytesIn: 10, bytesOut: 10)]
        let rates = NettopParser.rates(previous: previous, current: current, interval: 1.0)
        XCTAssertTrue(rates.isEmpty)
    }

    func testMalformedCSVIsIgnored() {
        let output = ",bytes_in,bytes_out,\ngarbage\nfoo.bar,1,2\nvalid.9,10,20,\n"
        let snapshots = NettopParser.parseSnapshots(output)
        XCTAssertEqual(snapshots.count, 1)
        XCTAssertEqual(snapshots[0].map { $0.pid }, [9])
    }

    func testPerProcessNetworkServiceUnavailableOnFailure() async {
        let fake = FakeCommandExecutor { tool, _, _ in
            XCTAssertEqual(tool, .nettop)
            return CommandResult(executable: tool.rawValue, arguments: [], exitCode: 1, stdout: "", stderr: "nettop: Operation not permitted")
        }
        let service = PerProcessNetworkService(executor: fake)
        let state = await service.sample()
        guard case .unavailable(let reason) = state else {
            return XCTFail("失败时必须明确标注不可用")
        }
        XCTAssertTrue(reason.contains("nettop"))
        XCTAssertTrue(state.samples.isEmpty)
    }

    func testPerProcessNetworkServiceAvailableWithTwoSamples() async {
        let output = sampleOutput
        let fake = FakeCommandExecutor { _, _, _ in
            CommandResult(executable: "/usr/bin/nettop", arguments: [], exitCode: 0, stdout: output, stderr: "")
        }
        let service = PerProcessNetworkService(executor: fake)
        let state = await service.sample()
        XCTAssertTrue(state.isAvailable)
        XCTAssertEqual(state.samples.count, 2)
        XCTAssertNil(state.unavailableReason)
    }

    func testPerProcessNetworkServiceUnavailableWhenSingleSample() async {
        let fake = FakeCommandExecutor { _, _, _ in
            CommandResult(executable: "/usr/bin/nettop", arguments: [], exitCode: 0, stdout: ",bytes_in,bytes_out,\nfoo.1,1,2,\n", stderr: "")
        }
        let state = await PerProcessNetworkService(executor: fake).sample()
        guard case .unavailable(let reason) = state else { return XCTFail("采样不足应标注不可用") }
        XCTAssertTrue(reason.contains("采样点"))
    }
}

/// 测试用命令执行器：由闭包返回结果；未实现提权（记录调用）。
final class FakeCommandExecutor: SystemCommandExecuting, @unchecked Sendable {
    var handler: (SystemTool, [String], TimeInterval) -> CommandResult
    private(set) var recorded: [(SystemTool, [String])] = []
    private let lock = NSLock()

    init(handler: @escaping (SystemTool, [String], TimeInterval) -> CommandResult) {
        self.handler = handler
    }

    func run(_ tool: SystemTool, arguments: [String], timeout: TimeInterval) async throws -> CommandResult {
        lock.withLock { recorded.append((tool, arguments)) }
        return handler(tool, arguments, timeout)
    }

    func runPrivileged(_ tool: SystemTool, arguments: [String], timeout: TimeInterval) async throws -> CommandResult {
        try await runPrivilegedBatch([PrivilegedCommand(tool: tool, arguments: arguments)], timeout: timeout)
    }

    func runPrivilegedBatch(_ commands: [PrivilegedCommand], timeout: TimeInterval) async throws -> CommandResult {
        CommandResult(executable: "fake-privileged", arguments: commands.map { $0.arguments.joined(separator: " ") }, exitCode: 0, stdout: "", stderr: "")
    }
}
