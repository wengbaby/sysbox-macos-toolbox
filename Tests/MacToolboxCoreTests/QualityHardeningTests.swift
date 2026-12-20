import XCTest
@testable import MacToolboxCore

// MARK: - AU-02：提权 mv 目标收紧到当前用户废纸篓根目录

final class PrivilegedMVBoundaryTests: XCTestCase {

    private func command(_ destination: String) -> PrivilegedCommand {
        PrivilegedCommand(tool: .mv, arguments: ["-n", "/Library/LaunchAgents/com.foo.plist", destination])
    }

    func testTrashRootDestinationAllowed() {
        let destination = NSHomeDirectory() + "/.Trash/com.foo.plist"
        XCTAssertNoThrow(try SafeProcessRunner.validatePrivileged(command(destination)))
    }

    func testTemplatedAndSpacedFileNamesAllowed() {
        // AU-04 的真实产物名（含连字符）与含空格的旧格式名都必须放行，否则 AU-02 会反噬 AU-04。
        XCTAssertNoThrow(try SafeProcessRunner.validatePrivileged(command(NSHomeDirectory() + "/.Trash/com.foo-1734680000-a1b2c3d4.plist")))
        XCTAssertNoThrow(try SafeProcessRunner.validatePrivileged(command(NSHomeDirectory() + "/.Trash/com.foo 2026-12-20 123456.plist")))
    }

    func testSourceSideRulesUnchanged() {
        let trashFile = NSHomeDirectory() + "/.Trash/com.foo.plist"
        // 参数形状、源目录白名单、扩展名与 `..` 的既有拒绝不得回归。
        XCTAssertThrowsError(try SafeProcessRunner.validatePrivileged(PrivilegedCommand(tool: .mv, arguments: ["-f", "/Library/LaunchAgents/com.foo.plist", trashFile])))
        XCTAssertThrowsError(try SafeProcessRunner.validatePrivileged(PrivilegedCommand(tool: .mv, arguments: ["-n", "/Users/x/com.foo.plist", trashFile])))
        XCTAssertThrowsError(try SafeProcessRunner.validatePrivileged(PrivilegedCommand(tool: .mv, arguments: ["-n", "/Library/LaunchAgents/com.foo.txt", trashFile])))
        XCTAssertThrowsError(try SafeProcessRunner.validatePrivileged(PrivilegedCommand(tool: .mv, arguments: ["-n", "/Library/LaunchAgents/../LaunchDaemons/a.plist", trashFile])))
    }

    func testOtherUserTrashRejected() {
        XCTAssertThrowsError(try SafeProcessRunner.validatePrivileged(command("/Users/other/.Trash/a.plist")))
    }

    func testSubdirectoryOfTrashRejected() {
        XCTAssertThrowsError(try SafeProcessRunner.validatePrivileged(command(NSHomeDirectory() + "/.Trash/sub/a.plist")))
    }

    func testSymlinkedParentRejected() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("sysbox-aU02-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let link = root.appendingPathComponent("trash-link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: URL(fileURLWithPath: "/tmp"))
        XCTAssertThrowsError(try SafeProcessRunner.validatePrivileged(command(link.appendingPathComponent("a.plist").path)))
    }

    func testParentTraversalRejected() {
        XCTAssertThrowsError(try SafeProcessRunner.validatePrivileged(command(NSHomeDirectory() + "/.Trash/../Desktop/a.plist")))
    }

    func testHomeDirectoryItselfRejected() {
        // `~/.Trash` 是目录不是文件：父目录是 home，不等于废纸篓根目录。
        XCTAssertThrowsError(try SafeProcessRunner.validatePrivileged(command(NSHomeDirectory() + "/.Trash")))
    }
}

// MARK: - AU-10：子进程执行器（无 25 ms 延迟、大输出不截断、超时可终止）

final class SystemCommandExecutorTests: XCTestCase {

    private let chunkSize = 64 * 1024

    private func makeFile(bytes: Int) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("sysbox-aU10-\(UUID().uuidString).bin")
        try Data(repeating: 0x61, count: bytes).write(to: url)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    /// AU10.3：2.5 MiB stdout 与源文件字节数精确相等。
    func testLargeStdoutIsNotTruncated() async throws {
        let bytes = 2_621_440 // 2.5 MiB
        let file = try makeFile(bytes: bytes)
        let result = try await SafeProcessRunner().runForTesting(executable: "/bin/cat", arguments: [file.path], timeout: 60)
        XCTAssertFalse(result.timedOut)
        XCTAssertEqual(result.stdout.utf8.count, bytes, ">2 MB 输出必须完整读取，尾部不得截断")
        XCTAssertFalse(result.outputTruncated)
    }

    /// AU10.4：2.5 MiB stderr 同样精确相等。
    func testLargeStderrIsNotTruncated() async throws {
        let bytes = 2_621_440
        let file = try makeFile(bytes: bytes)
        let result = try await SafeProcessRunner().runForTesting(
            executable: "/bin/sh",
            arguments: ["-c", "cat '\(file.path)' >&2"],
            timeout: 60
        )
        XCTAssertEqual(result.stderr.utf8.count, bytes, "stderr 尾部不得截断")
        XCTAssertTrue(result.stdout.isEmpty, "stderr 不得串流到 stdout")
    }

    /// AU10.8：stdout/stderr 交替各 1 MiB，两路字节数精确相等且不串流。
    func testInterleavedStreamsKeepEveryByte() async throws {
        let file = try makeFile(bytes: chunkSize)
        let script = "i=0; while [ $i -lt 16 ]; do cat '\(file.path)'; cat '\(file.path)' >&2; i=$((i+1)); done"
        let result = try await SafeProcessRunner().runForTesting(
            executable: "/bin/sh",
            arguments: ["-c", script],
            timeout: 60
        )
        XCTAssertEqual(result.stdout.utf8.count, 16 * chunkSize)
        XCTAssertEqual(result.stderr.utf8.count, 16 * chunkSize)
    }

    /// AU10.7：上限处截断可观测，不再静默丢字节。
    func testTruncationIsObservable() async throws {
        let file = try makeFile(bytes: 512 * 1024)
        let result = try await SafeProcessRunner(maxOutputBytes: 1024)
            .runForTesting(executable: "/bin/cat", arguments: [file.path], timeout: 60)
        XCTAssertEqual(result.stdout.utf8.count, 1024)
        XCTAssertTrue(result.outputTruncated, "被上限切掉时必须可观测")
    }

    /// AU10.5：超时命令在 timeout + 100 ms 内返回 timedOut = true。
    func testTimeoutTerminatesAndReports() async throws {
        let started = Date()
        let result = try await SafeProcessRunner().run(.sleep, arguments: ["30"], timeout: 1)
        let elapsed = Date().timeIntervalSince(started)
        XCTAssertTrue(result.timedOut)
        XCTAssertLessThanOrEqual(elapsed, 1.1, "超时必须准时返回（进程由 terminate/SIGKILL + waitUntilExit 回收，无僵尸）")
    }

    /// AU10.6：短命令 200 次 P50 ≤ 8 ms、P95 ≤ 15 ms（旧实现固定 25 ms 起）。
    func testShortCommandLatency() async throws {
        let runner = SafeProcessRunner()
        var durations: [TimeInterval] = []
        durations.reserveCapacity(200)
        for _ in 0..<200 {
            let result = try await runner.runForTesting(executable: "/bin/echo", arguments: ["ok"], timeout: 5)
            XCTAssertTrue(result.succeeded)
            durations.append(result.duration)
        }
        let sorted = durations.sorted()
        let p50 = sorted[sorted.count / 2]
        let p95 = sorted[Int(Double(sorted.count) * 0.95)]
        XCTAssertLessThanOrEqual(p50, 0.008, "P50 \(p50 * 1000) ms 超预算")
        XCTAssertLessThanOrEqual(p95, 0.015, "P95 \(p95 * 1000) ms 超预算")
    }
}

// MARK: - AU-03：代理 / DNS 超时先回滚再报错

final class TimeoutRollbackTests: XCTestCase {

    private func tempDirectory() -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("sysbox-aU03-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private var desired: ProxyConfiguration {
        ProxyConfiguration(http: ProxyEndpoint(enabled: true, host: "127.0.0.1", port: 8888))
    }

    func testProxyTimeoutRollsBack() async throws {
        let dir = tempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let pre = ProxyConfiguration(http: ProxyEndpoint(enabled: true, host: "127.0.0.1", port: 1087))
        let fake = FakeProxyExecutor(state: ["Wi-Fi": pre])
        fake.timedOutBatchesRemaining = 1
        let service = ProxyService(executor: fake, repository: ProxyRepository(directory: dir))

        do {
            _ = try await service.apply(desired, to: ["Wi-Fi"])
            XCTFail("超时必须抛错")
        } catch let error as ProxyServiceError {
            guard case .applyTimedOut(let rolledBack) = error else {
                return XCTFail("错误类型不符：\(error)")
            }
            XCTAssertTrue(rolledBack, "超时后应自动回滚成功")
            // AU03.2/03.3：同时含「超时」与既有口径的「已自动恢复修改前快照」。
            XCTAssertTrue(error.localizedDescription.contains("超时"))
            XCTAssertTrue(error.localizedDescription.contains("已自动恢复修改前快照"))
        }
        XCTAssertEqual(fake.privilegedBatches.count, 2, "写入超时后必须再发一次回滚批次")
        XCTAssertEqual(fake.state["Wi-Fi"], pre)
    }

    func testProxyTimeoutReportsRollbackFailure() async throws {
        let dir = tempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let fake = FakeProxyExecutor(state: ["Wi-Fi": ProxyConfiguration()])
        fake.timedOutBatchesRemaining = 2
        let service = ProxyService(executor: fake, repository: ProxyRepository(directory: dir))

        do {
            _ = try await service.apply(desired, to: ["Wi-Fi"])
            XCTFail("超时必须抛错")
        } catch let error as ProxyServiceError {
            guard case .applyTimedOut(let rolledBack) = error else {
                return XCTFail("错误类型不符：\(error)")
            }
            XCTAssertFalse(rolledBack, "回滚批次同样超时时必须报「回滚未完成」")
            XCTAssertTrue(error.localizedDescription.contains("手动回滚"))
        }
    }

    func testDNSTimeoutRollsBack() async throws {
        let fake = FakeDNSServiceExecutor(state: ["Wi-Fi": ["192.168.1.1"]])
        fake.timedOutBatchesRemaining = 1
        let service = NetworkInfoService(executor: fake)

        do {
            try await service.setDNSServers(["1.1.1.1"], for: ["Wi-Fi"])
            XCTFail("超时必须抛错")
        } catch let error as NetworkServiceError {
            guard case .applyTimedOut(let rolledBack) = error else {
                return XCTFail("错误类型不符：\(error)")
            }
            XCTAssertTrue(rolledBack)
            XCTAssertTrue(error.localizedDescription.contains("超时") && error.localizedDescription.contains("恢复"))
        }
        XCTAssertEqual(fake.privilegedBatches.count, 2, "写入超时后必须再发一次恢复批次")
        XCTAssertEqual(fake.state["Wi-Fi"], ["192.168.1.1"], "用户原 DNS 不得残留被写入的新值")
    }
}

// MARK: - AU-09：多服务代理一次提权批处理与统一回滚

final class ProxyBatchApplyTests: XCTestCase {

    private func tempDirectory() -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("sysbox-aU09-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private let wifiPre = ProxyConfiguration(http: ProxyEndpoint(enabled: true, host: "127.0.0.1", port: 1087))
    private let lanPre = ProxyConfiguration()
    private var wifiDesired: ProxyConfiguration { ProxyConfiguration(http: ProxyEndpoint(enabled: true, host: "127.0.0.1", port: 8888)) }
    private var lanDesired: ProxyConfiguration { ProxyConfiguration(http: ProxyEndpoint(enabled: true, host: "10.0.0.1", port: 3128)) }

    func testBatchUsesSinglePrivilegedPrompt() async throws {
        let dir = tempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let fake = FakeProxyExecutor(state: ["Wi-Fi": wifiPre, "USB LAN": lanPre])
        let repository = ProxyRepository(directory: dir)
        let service = ProxyService(executor: fake, repository: repository)

        let snapshot = try await service.applyBatch([
            ProxyServicePlan(service: "Wi-Fi", configuration: wifiDesired),
            ProxyServicePlan(service: "USB LAN", configuration: lanDesired)
        ], reason: "批量切换")

        XCTAssertEqual(fake.privilegedBatches.count, 1, "多服务必须合并为一次授权批次")
        let wifiPost = try await service.readConfiguration(for: "Wi-Fi")
        let lanPost = try await service.readConfiguration(for: "USB LAN")
        XCTAssertTrue(wifiDesired.normalizedEquals(wifiPost))
        XCTAssertTrue(lanDesired.normalizedEquals(lanPost))
        XCTAssertEqual(snapshot.services, ["Wi-Fi", "USB LAN"])
        XCTAssertEqual(snapshot.configurations["Wi-Fi"], wifiPre)
        XCTAssertEqual(snapshot.configurations["USB LAN"], lanPre)
        XCTAssertEqual(repository.loadSnapshots().count, 1, "批量成功后快照必须入栈（AU09.9 回滚可用）")
    }

    func testBatchCancelChangesNothing() async throws {
        let dir = tempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let fake = FakeProxyExecutor(state: ["Wi-Fi": wifiPre, "USB LAN": lanPre])
        fake.denyAuthorization = true
        let service = ProxyService(executor: fake, repository: ProxyRepository(directory: dir))

        do {
            _ = try await service.applyBatch([
                ProxyServicePlan(service: "Wi-Fi", configuration: wifiDesired),
                ProxyServicePlan(service: "USB LAN", configuration: lanDesired)
            ])
            XCTFail("取消授权必须抛错")
        } catch let error as CommandError {
            guard case .authorizationCancelled = error else {
                return XCTFail("错误类型不符：\(error)")
            }
        }
        XCTAssertTrue(fake.privilegedBatches.isEmpty)
        XCTAssertEqual(fake.state["Wi-Fi"], wifiPre)
        XCTAssertEqual(fake.state["USB LAN"], lanPre)
    }

    func testBatchMidFailureRollsBackAllServices() async throws {
        let dir = tempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let fake = FakeProxyExecutor(state: ["Wi-Fi": wifiPre, "USB LAN": lanPre])
        // 第 3 条命令后失败：Wi-Fi 已被改动一部分，USB LAN 还没轮到。
        fake.failAfterCommands = 3
        let service = ProxyService(executor: fake, repository: ProxyRepository(directory: dir))

        do {
            _ = try await service.applyBatch([
                ProxyServicePlan(service: "Wi-Fi", configuration: wifiDesired),
                ProxyServicePlan(service: "USB LAN", configuration: lanDesired)
            ])
            XCTFail("批次失败必须抛错")
        } catch let error as ProxyServiceError {
            guard case .applyFailed(_, let rolledBack) = error else {
                return XCTFail("错误类型不符：\(error)")
            }
            XCTAssertTrue(rolledBack, "前半段已生效的服务必须被回滚")
        }
        XCTAssertEqual(fake.privilegedBatches.count, 2, "失败后必须再发一次回滚批次")
        XCTAssertEqual(fake.state["Wi-Fi"], wifiPre, "已改动的服务必须回到快照状态")
        XCTAssertEqual(fake.state["USB LAN"], lanPre)
        let rollbackServices = Set(fake.privilegedBatches[1].map(\.arguments).compactMap { $0.count >= 2 ? $0[1] : nil })
        XCTAssertEqual(rollbackServices, ["Wi-Fi"], "只回滚实际变更的服务，未变更的 USB LAN 不重写（AU09.5）")
    }
}
