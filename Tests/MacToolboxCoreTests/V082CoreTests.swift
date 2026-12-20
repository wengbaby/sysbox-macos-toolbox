import XCTest
@testable import MacToolboxCore

/// v0.8.2 Batch2（AU-12 / AU-15 / AU-16）：PID 清理、回滚审计与快照栈、审计日志平摊压缩与 0600 权限。
@MainActor
final class V082CoreTests: XCTestCase {

    private var temporaryRoots: [URL] = []

    override func tearDown() {
        for url in temporaryRoots { try? FileManager.default.removeItem(at: url) }
        temporaryRoots.removeAll()
        super.tearDown()
    }

    private func makeTemporaryDirectory(_ tag: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("sysbox-v082-\(tag)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        temporaryRoots.append(url)
        return url
    }

    private func makeStore(executor: any SystemCommandExecuting, auditLogger: AuditLogger? = nil) throws -> ToolboxStore {
        let suite = "sysbox.v082.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return ToolboxStore(
            settingsStore: SettingsStore(defaults: defaults),
            auditLogger: auditLogger ?? AuditLogger(fileURL: nil, maxEntries: 50),
            executor: executor,
            proxyRepository: ProxyRepository(directory: try makeTemporaryDirectory("proxy")),
            startProxyMonitor: false
        )
    }

    // MARK: AU-12：进程刷新时清理已退出的 suspendedPIDs

    /// 夹具里的 `ps` 输出（列序与 `PSOutputParser.argumentsForPS()` 一致）。
    private final class PSFixture: @unchecked Sendable {
        var output = ""
    }

    func testRefreshProcessesPrunesSuspendedPIDsOfExitedProcesses() async throws {
        let fixture = PSFixture()
        fixture.output = """
              12345     1   501 dev               1.5  10240     10:00 /usr/bin/fake-agent
                777     1   501 dev               0.0   2048      1:00 /usr/bin/fake-keep
            """
        let executor = FakeCommandExecutor { _, _, _ in
            CommandResult(executable: "/bin/ps", arguments: [], exitCode: 0, stdout: fixture.output, stderr: "")
        }
        let store = try makeStore(executor: executor)

        await store.refreshProcesses()
        XCTAssertTrue(store.processes.contains { $0.pid == 12345 }, "夹具前提：首轮应采到 PID 12345")
        store.suspendedPIDs = [12345, 777]

        // 12345 已退出：新一轮 ps 只报 777。
        fixture.output = """
                777     1   501 dev               0.0   2048      2:00 /usr/bin/fake-keep
            """
        await store.refreshProcesses()
        XCTAssertFalse(store.suspendedPIDs.contains(12345), "PID 消失后必须自动移除，否则 PID 复用会把新进程误显示为「恢复」")
        XCTAssertTrue(store.suspendedPIDs.contains(777), "仍在运行的暂停 PID 不得被清掉")

        // 全部暂停进程都还在时不改动集合（避免每次 tick 多一次 @Published 发布）。
        store.suspendedPIDs = [777]
        await store.refreshProcesses()
        XCTAssertEqual(store.suspendedPIDs, [777])
    }

    // MARK: AU-15：回滚只写 1 条审计，且按 id 出栈不丢并发快照

    /// 在第一批提权命令返回后注入一条「并发新增」快照，模拟回滚期间别处入栈。
    private final class SnapshotInjectingExecutor: SystemCommandExecuting, @unchecked Sendable {
        private let base: FakeProxyExecutor
        private let onFirstBatch: @Sendable () async -> Void
        private let lock = NSLock()
        private var injected = false

        init(state: [String: ProxyConfiguration], onFirstBatch: @escaping @Sendable () async -> Void) {
            self.base = FakeProxyExecutor(state: state)
            self.onFirstBatch = onFirstBatch
        }

        func run(_ tool: SystemTool, arguments: [String], timeout: TimeInterval) async throws -> CommandResult {
            try await base.run(tool, arguments: arguments, timeout: timeout)
        }

        func runPrivileged(_ tool: SystemTool, arguments: [String], timeout: TimeInterval) async throws -> CommandResult {
            try await base.runPrivileged(tool, arguments: arguments, timeout: timeout)
        }

        func runPrivilegedBatch(_ commands: [PrivilegedCommand], timeout: TimeInterval) async throws -> CommandResult {
            let result = try await base.runPrivilegedBatch(commands, timeout: timeout)
            let first = lock.withLock { () -> Bool in
                guard !injected else { return false }
                injected = true
                return true
            }
            if first { await onFirstBatch() }
            return result
        }
    }

    private final class StoreBox: @unchecked Sendable {
        var store: ToolboxStore?
    }

    func testRollbackLastProxyChangeAuditsOnceAndKeepsConcurrentSnapshot() async throws {
        let directory = try makeTemporaryDirectory("audit")
        let logger = AuditLogger(fileURL: directory.appendingPathComponent("audit-log.jsonl"), maxEntries: 50)
        let before = ProxyConfiguration(http: ProxyEndpoint(enabled: true, host: "127.0.0.1", port: 7890))
        let current = ProxyConfiguration(http: ProxyEndpoint(enabled: true, host: "10.0.0.1", port: 8080))
        let snapshotA = ProxySnapshot(reason: "较早快照", services: ["Wi-Fi"], configurations: ["Wi-Fi": before])
        let snapshotB = ProxySnapshot(reason: "最近快照", services: ["Wi-Fi"], configurations: ["Wi-Fi": before])
        let concurrent = ProxySnapshot(reason: "并发新增", services: ["Wi-Fi"], configurations: ["Wi-Fi": before])

        let box = StoreBox()
        let executor = SnapshotInjectingExecutor(state: ["Wi-Fi": current]) { @Sendable in
            // 回滚期间另一处动作入栈一条快照：内存与仓库都要写（真实并发动作两边都会动）。
            await MainActor.run {
                guard let store = box.store else { return }
                store.proxySnapshots.append(concurrent)
                _ = store.proxyService.repository.saveSnapshots(store.proxySnapshots)
            }
        }
        let store = try makeStore(executor: executor, auditLogger: logger)
        box.store = store
        // 快照栈落盘：rollbackToSnapshot 内部的 refreshProxy 会从仓库重载快照，只在内存里塞会被冲掉。
        XCTAssertTrue(store.proxyService.repository.saveSnapshots([snapshotA, snapshotB]))
        store.proxySnapshots = [snapshotA, snapshotB]

        let result = await store.rollbackLastProxyChange()
        XCTAssertTrue(result.success, result.message)
        XCTAssertEqual(store.proxySnapshots.map(\.reason), ["较早快照", "并发新增"], "只移除被回滚的 last.id，回滚期间的并发快照不得被旧数组整表覆盖")

        let rollbackAudits = store.auditLogger.entries.filter { $0.action.contains("回滚") }
        XCTAssertEqual(rollbackAudits.count, 1, "一次回滚只写 1 条审计：\(rollbackAudits.map(\.action))")
        XCTAssertEqual(store.proxySnapshots.first?.id, snapshotA.id)
    }

    // MARK: AU-16：审计日志平摊压缩、原子替换与 0600 权限

    private func lineCount(_ url: URL) throws -> Int {
        String(decoding: try Data(contentsOf: url), as: UTF8.self).split(whereSeparator: \.isNewline).count
    }

    private func permissions(_ url: URL) throws -> Int {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        return (attributes[.posixPermissions] as? NSNumber)?.intValue ?? -1
    }

    private func inode(_ url: URL) throws -> Int {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        return (attributes[.systemFileNumber] as? NSNumber)?.intValue ?? -1
    }

    func testAuditLogAppendsUntilSixHundredThenCompactsToFiveHundred() throws {
        let directory = try makeTemporaryDirectory("trim")
        let fileURL = directory.appendingPathComponent("audit-log.jsonl")
        let logger = AuditLogger(fileURL: fileURL, maxEntries: 500)

        for index in 1...550 {
            logger.log(module: "D7 磁盘清理", action: "第 \(index) 条", target: "缓存目录", result: .success)
        }
        logger.flush()
        XCTAssertEqual(try lineCount(fileURL), 550, "550 条只做 O(1) 追加，不得触发全量重写")
        XCTAssertEqual(try permissions(fileURL), 0o600, "任意时刻审计日志必须是 0600")
        let inodeBefore = try inode(fileURL)

        for index in 551...600 {
            logger.log(module: "D7 磁盘清理", action: "第 \(index) 条", target: "缓存目录", result: .success)
        }
        logger.flush()
        XCTAssertEqual(try lineCount(fileURL), 500, "第 600 条触达一次平摊压缩，回落到 500 条")
        XCTAssertEqual(try permissions(fileURL), 0o600, "压缩后仍保持 0600")
        XCTAssertNotEqual(try inode(fileURL), inodeBefore, "压缩必须先写临时文件再 rename 原子替换（inode 变化）")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path).filter { $0.contains(".tmp-") }, [], "临时文件不得残留")

        let text = String(decoding: try Data(contentsOf: fileURL), as: UTF8.self)
        XCTAssertTrue(text.contains("第 600 条"), "保留最新 500 条")
        XCTAssertFalse(text.contains("第 100 条"), "最旧的 100 条应被裁掉：\(text.prefix(120))")
        XCTAssertEqual(logger.entries.count, 500, "内存侧同样只保留 500 条")
    }

    func testAuditLogTightensWideExistingPermissionsBeforeFirstWrite() throws {
        let directory = try makeTemporaryDirectory("perm")
        let fileURL = directory.appendingPathComponent("audit-log.jsonl")
        try Data("{}\n".utf8).write(to: fileURL)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: fileURL.path)
        XCTAssertEqual(try permissions(fileURL), 0o644, "夹具前提：模拟旧版本/外部工具留下的 0644")

        let logger = AuditLogger(fileURL: fileURL, maxEntries: 500)
        logger.log(module: "D7 磁盘清理", action: "追加", target: "缓存目录", result: .success)
        logger.flush()
        XCTAssertEqual(try permissions(fileURL), 0o600, "写入前就把权限收到 0600，不留 0644 暴露窗口")
    }
}
