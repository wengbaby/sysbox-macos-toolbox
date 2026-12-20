import XCTest
@testable import MacToolboxCore

/// 记录调用的可编程执行器：按 (tool, 首个参数) 返回预置结果或抛错。不执行真实命令、不触发提权。
final class ScriptedExecutor: SystemCommandExecuting, @unchecked Sendable {
    struct Reply {
        var exitCode: Int32 = 0
        var stdout: String = ""
        var stderr: String = ""
        var error: Error?
    }

    private let lock = NSLock()
    private var replies: [String: Reply] = [:]
    private(set) var calls: [(tool: SystemTool, arguments: [String])] = []

    /// key 形如 "defaults read"、"killall Finder"。
    func stub(_ tool: SystemTool, _ arguments: [String], reply: Reply) {
        let key = "\(tool.rawValue.split(separator: "/").last ?? "") \(arguments.first ?? "")"
        lock.withLock { replies[key] = reply }
    }

    func stubBatch(reply: Reply) {
        lock.withLock { replies["privileged-batch"] = reply }
    }

    private func record(_ tool: SystemTool, _ arguments: [String]) {
        lock.withLock { calls.append((tool, arguments)) }
    }

    func run(_ tool: SystemTool, arguments: [String], timeout: TimeInterval) async throws -> CommandResult {
        record(tool, arguments)
        let name = tool.rawValue.split(separator: "/").last.map(String.init) ?? tool.rawValue
        let reply = lock.withLock { replies["\(name) \(arguments.first ?? "")"] }
        if let error = reply?.error { throw error }
        return CommandResult(
            executable: tool.rawValue,
            arguments: arguments,
            exitCode: reply?.exitCode ?? 0,
            stdout: reply?.stdout ?? "",
            stderr: reply?.stderr ?? ""
        )
    }

    func runPrivileged(_ tool: SystemTool, arguments: [String], timeout: TimeInterval) async throws -> CommandResult {
        try await runPrivilegedBatch([PrivilegedCommand(tool: tool, arguments: arguments)], timeout: timeout)
    }

    func runPrivilegedBatch(_ commands: [PrivilegedCommand], timeout: TimeInterval) async throws -> CommandResult {
        let reply = lock.withLock { replies["privileged-batch"] }
        if let error = reply?.error { throw error }
        return CommandResult(
            executable: "fake(privileged)",
            arguments: commands.map(\.tool.rawValue),
            exitCode: reply?.exitCode ?? 0,
            stdout: reply?.stdout ?? "",
            stderr: reply?.stderr ?? ""
        )
    }
}

/// AU-17：快捷动作的非 Demo 正常/异常分支（执行器注入，无真实命令、无提权弹窗、无 UI 副作用）。
@MainActor
final class QuickActionServiceTests: XCTestCase {

    private func makeService(_ configure: (ScriptedExecutor) -> Void = { _ in }) -> (QuickActionService, ScriptedExecutor) {
        let executor = ScriptedExecutor()
        configure(executor)
        return (QuickActionService(executor: executor, network: NetworkInfoService(executor: executor)), executor)
    }

    // MARK: 隐藏文件状态读取

    func testRefreshHiddenFilesStateParsesTruthyValues() async {
        for value in ["1", "true", "YES", " yes \n"] {
            let (service, _) = makeService { $0.stub(.defaults, ["read"], reply: .init(stdout: value + "\n")) }
            await service.refreshHiddenFilesState()
            XCTAssertTrue(service.hiddenFilesShown, "\(value) 应视为已显示隐藏文件")
        }
        let (service, _) = makeService { $0.stub(.defaults, ["read"], reply: .init(stdout: "0\n")) }
        await service.refreshHiddenFilesState()
        XCTAssertFalse(service.hiddenFilesShown)
    }

    func testRefreshHiddenFilesStateIgnoresFailure() async {
        // 读取失败不得把状态翻成 true/false，保留上一次已知值。
        let (service, _) = makeService { $0.stub(.defaults, ["read"], reply: .init(exitCode: 1, stderr: "does not exist")) }
        await service.refreshHiddenFilesState()
        XCTAssertFalse(service.hiddenFilesShown)
    }

    // MARK: restartProcess 三个分支（Finder/Dock/SystemUIServer 同一实现）

    func testRestartProcessSuccess() async {
        let (service, executor) = makeService()
        let result = await service.perform(.restartFinder)
        XCTAssertTrue(result.success)
        XCTAssertEqual(result.message, "已请求重启 Finder")
        XCTAssertEqual(executor.calls.first?.tool, .killall)
        XCTAssertEqual(executor.calls.first?.arguments, ["Finder"])
    }

    func testRestartProcessNotRunningIsSuccess() async {
        let (service, _) = makeService {
            $0.stub(.killall, ["Dock"], reply: .init(exitCode: 1, stderr: "No matching processes belonging to you were found"))
        }
        let result = await service.perform(.restartDock)
        XCTAssertTrue(result.success)
        XCTAssertEqual(result.message, "Dock 当前未运行，无需重启")
    }

    func testRestartProcessFailureSurfacesOutput() async {
        let (service, _) = makeService {
            $0.stub(.killall, ["SystemUIServer"], reply: .init(exitCode: 1, stderr: "Operation not permitted"))
        }
        let result = await service.perform(.restartSystemUIServer)
        XCTAssertFalse(result.success)
        XCTAssertTrue(result.message.contains("Operation not permitted"))
    }

    func testRestartProcessThrowsBecomesFailure() async {
        let (service, _) = makeService {
            $0.stub(.killall, ["Finder"], reply: .init(error: CommandError.launchFailed("可执行文件不存在")))
        }
        let result = await service.perform(.restartFinder)
        XCTAssertFalse(result.success)
        XCTAssertTrue(result.message.contains("无法启动系统工具") || result.message.contains("失败"))
    }

    // MARK: 隐藏文件开关

    func testToggleHiddenFilesWritesAndRestartsFinder() async {
        let (service, executor) = makeService {
            $0.stub(.defaults, ["read"], reply: .init(stdout: "0\n"))
            $0.stub(.defaults, ["write"], reply: .init())
            $0.stub(.killall, ["Finder"], reply: .init())
        }
        let result = await service.perform(.toggleHiddenFiles)
        XCTAssertTrue(result.success)
        XCTAssertTrue(service.hiddenFilesShown)
        let write = executor.calls.first { $0.arguments.first == "write" }
        XCTAssertEqual(write?.arguments, ["write", "com.apple.finder", "AppleShowAllFiles", "-bool", "true"])
    }

    func testToggleHiddenFilesWriteFailureAbortsBeforeRestart() async {
        let (service, executor) = makeService {
            $0.stub(.defaults, ["read"], reply: .init(stdout: "0\n"))
            $0.stub(.defaults, ["write"], reply: .init(exitCode: 1, stderr: "permission denied"))
        }
        let result = await service.perform(.toggleHiddenFiles)
        XCTAssertFalse(result.success)
        XCTAssertFalse(service.hiddenFilesShown)
        XCTAssertFalse(executor.calls.contains { $0.tool == .killall }, "写偏好失败后不得再重启 Finder")
    }

    // MARK: QuickLook / DNS / 只读动作

    func testFlushQuickLookCacheSuccessAndFailure() async {
        let (ok, _) = makeService { $0.stub(.qlmanage, ["-r"], reply: .init()) }
        let okResult = await ok.perform(.flushQuickLookCache)
        XCTAssertTrue(okResult.success)

        let (bad, _) = makeService { $0.stub(.qlmanage, ["-r"], reply: .init(exitCode: 1, stderr: "boom")) }
        let badResult = await bad.perform(.flushQuickLookCache)
        XCTAssertFalse(badResult.success)
        XCTAssertTrue(badResult.message.contains("boom"))
    }

    func testFlushDNSCacheUsesPrivilegedBatch() async {
        let (service, _) = makeService { $0.stubBatch(reply: .init()) }
        let result = await service.perform(.flushDNSCache)
        XCTAssertTrue(result.success)
        XCTAssertEqual(result.message, "DNS 缓存已刷新")
    }

    func testFlushDNSCacheAuthorizationCancelled() async {
        let (service, _) = makeService {
            $0.stubBatch(reply: .init(error: CommandError.authorizationCancelled))
        }
        let result = await service.perform(.flushDNSCache)
        XCTAssertFalse(result.success)
        XCTAssertTrue(result.message.contains("取消"))
    }

    func testShowMemoryPressureIsReadOnlyHint() async {
        let (service, _) = makeService()
        let result = await service.perform(.showMemoryPressure)
        XCTAssertTrue(result.success)
        XCTAssertTrue(result.message.contains("只读"))
    }

    func testReleaseSleepInhibitWithoutActiveAssertionIsNoOp() {
        // 不创建真实 IOPMAssertion：只验证「无活跃断言时释放」是安全的幂等成功。
        let (service, _) = makeService()
        let result = service.releaseSleepInhibit()
        XCTAssertTrue(result.success)
        XCTAssertEqual(result.message, "当前未开启防休眠")
        XCTAssertFalse(service.sleepInhibitState.active)
    }
}
