import XCTest
@testable import MacToolboxCore

/// t12：目录枚举阻塞的有界超时保护。
///
/// 背景（t5）：本机 `~/Downloads` 在 FileManager/open 层无限阻塞（`ls` 也卡），
/// 原实现用 FileManager 枚举会让扫描永远停在「扫描中」。现在枚举/度量全部走
/// `/usr/bin/find`、`/usr/bin/du` 子进程 + 硬超时（由 `SafeProcessRunner` kill）。
final class DiskCleanupTimeoutTests: XCTestCase {

    private let fileManager = FileManager.default

    // MARK: 夹具

    private func canonical(_ url: URL) -> String { DiskCleanupService.canonicalPath(of: url) }

    private struct Fixtures {
        let base: URL
        let roots: DiskCleanupRoots
    }

    private func makeFixtures() throws -> Fixtures {
        let base = fileManager.temporaryDirectory.appendingPathComponent("sysbox-timeout-\(UUID().uuidString)", isDirectory: true)
        let roots = DiskCleanupRoots(
            downloads: base.appendingPathComponent("Downloads", isDirectory: true),
            xcodeDerivedData: base.appendingPathComponent("DerivedData", isDirectory: true),
            userCaches: base.appendingPathComponent("Caches", isDirectory: true),
            trash: base.appendingPathComponent(".Trash", isDirectory: true)
        )
        for directory in [roots.downloads, roots.xcodeDerivedData, roots.userCaches, roots.trash] {
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        addTeardownBlock { try? FileManager.default.removeItem(at: base) }
        return Fixtures(base: base, roots: roots)
    }

    @discardableResult
    private func writeFile(_ url: URL, bytes: Int = 2_048) throws -> URL {
        try fileManager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 0x41, count: bytes).write(to: url)
        return url
    }

    // MARK: 脚本化执行器

    /// 记录调用并返回预置结果；`delay` 用于模拟「子进程一直不返回，直到被超时 kill」。
    private final class ScriptedExecutor: SystemCommandExecuting, @unchecked Sendable {
        struct Call {
            let tool: SystemTool
            let arguments: [String]
            let timeout: TimeInterval
        }

        private let lock = NSLock()
        private var recorded: [Call] = []
        private let respond: @Sendable (SystemTool, [String]) -> CommandResult
        private let delay: TimeInterval

        init(delay: TimeInterval = 0, respond: @escaping @Sendable (SystemTool, [String]) -> CommandResult) {
            self.delay = delay
            self.respond = respond
        }

        var calls: [Call] {
            lock.lock()
            defer { lock.unlock() }
            return recorded
        }

        private func record(_ call: Call) {
            lock.lock()
            defer { lock.unlock() }
            recorded.append(call)
        }

        func run(_ tool: SystemTool, arguments: [String], timeout: TimeInterval) async throws -> CommandResult {
            record(Call(tool: tool, arguments: arguments, timeout: timeout))
            if delay > 0 {
                // 模拟卡住的子进程：等到自己的超时窗口过去，再返回 timedOut。
                try? await Task.sleep(nanoseconds: UInt64(min(delay, timeout) * 1_000_000_000))
            }
            return respond(tool, arguments)
        }

        func runPrivileged(_ tool: SystemTool, arguments: [String], timeout: TimeInterval) async throws -> CommandResult {
            throw CommandError.authorizationFailed("测试替身：不执行提权命令")
        }

        func runPrivilegedBatch(_ commands: [PrivilegedCommand], timeout: TimeInterval) async throws -> CommandResult {
            throw CommandError.authorizationFailed("测试替身：不执行提权命令")
        }
    }

    private func result(
        _ tool: SystemTool,
        stdout: String = "",
        stderr: String = "",
        exitCode: Int32 = 0,
        timedOut: Bool = false
    ) -> CommandResult {
        CommandResult(
            executable: tool.rawValue,
            arguments: [],
            exitCode: timedOut ? -1 : exitCode,
            stdout: stdout,
            stderr: stderr,
            timedOut: timedOut
        )
    }

    private func nul(_ urls: [URL]) -> String {
        urls.map(\.path).joined(separator: "\0") + (urls.isEmpty ? "" : "\0")
    }

    private func makeService(
        roots: DiskCleanupRoots,
        executor: any SystemCommandExecuting,
        rootTimeout: TimeInterval = 2.5,
        sizingTimeout: TimeInterval = 6
    ) -> DiskCleanupService {
        DiskCleanupService(
            executor: executor,
            roots: roots,
            rootTimeout: rootTimeout,
            sizingTimeout: sizingTimeout,
            runningBundleIDs: { [] },
            mountDetector: { .none }
        )
    }

    // MARK: 1) 枚举超时 → 跳过该类，不影响其它 root

    func testInstallerRootTimeoutSkipsCategoryWithoutBlockingOthers() async throws {
        let fixture = try makeFixtures()
        let trashed = try writeFile(fixture.roots.trash.appendingPathComponent("Old.dmg"))
        let downloads = canonical(fixture.roots.downloads)
        let trash = canonical(fixture.roots.trash)

        let executor = ScriptedExecutor { tool, args in
            let root = args.count > 1 ? DiskCleanupService.canonicalPath(of: URL(fileURLWithPath: args[1])) : ""
            switch tool {
            case .find where root == downloads:
                // ~/Downloads 卡死：子进程被超时 kill。
                return self.result(.find, timedOut: true)
            case .find where root == trash:
                return self.result(.find, stdout: self.nul([trashed]))
            default:
                return self.result(tool)
            }
        }
        let service = makeService(roots: fixture.roots, executor: executor)

        let started = Date()
        let result = await service.scan()
        let elapsed = Date().timeIntervalSince(started)

        XCTAssertEqual(result.timedOutCategories, [.installers], "枚举超时的类别要单独标出，供 UI 显示「扫描超时，已跳过」")
        XCTAssertTrue(result.items(in: .installers).isEmpty)
        XCTAssertEqual(result.items(in: .trash).map { canonical($0.url) }, [canonical(trashed)], "其它 root 必须照常出结果")
        XCTAssertLessThan(elapsed, 2, "超时不得把整次扫描拖住（假执行器立即返回）")
    }

    // MARK: 2) 权限拒绝 → deniedCategories

    func testPermissionDeniedRootMarksCategoryDenied() async throws {
        let fixture = try makeFixtures()
        let downloads = canonical(fixture.roots.downloads)

        let executor = ScriptedExecutor { tool, args in
            let root = args.count > 1 ? DiskCleanupService.canonicalPath(of: URL(fileURLWithPath: args[1])) : ""
            if tool == .find, root == downloads {
                return self.result(.find, stderr: "find: \(root): Permission denied", exitCode: 1)
            }
            return self.result(tool)
        }
        let service = makeService(roots: fixture.roots, executor: executor)

        let result = await service.scan()
        XCTAssertEqual(result.deniedCategories, [.installers])
        XCTAssertTrue(result.timedOutCategories.isEmpty, "权限拒绝不是超时")
        XCTAssertTrue(result.items.isEmpty)
    }

    // MARK: 3) 正常 root：固定参数 + 结果分类

    func testNormalRootProducesItemsAndUsesFixedFindArguments() async throws {
        let fixture = try makeFixtures()
        let dmg = try writeFile(fixture.roots.downloads.appendingPathComponent("Tool.dmg"))
        let pkg = try writeFile(fixture.roots.downloads.appendingPathComponent("Installer.pkg"))
        let derived = fixture.roots.xcodeDerivedData.appendingPathComponent("App-abc", isDirectory: true)
        try writeFile(derived.appendingPathComponent("blob.o"), bytes: 4_096)
        let downloads = canonical(fixture.roots.downloads)

        let executor = ScriptedExecutor { tool, args in
            let root = args.count > 1 ? DiskCleanupService.canonicalPath(of: URL(fileURLWithPath: args[1])) : ""
            if tool == .find, root == downloads {
                return self.result(.find, stdout: self.nul([dmg, pkg]))
            }
            if tool == .find, root == DiskCleanupService.canonicalPath(of: fixture.roots.xcodeDerivedData) {
                return self.result(.find, stdout: self.nul([derived]))
            }
            if tool == .du {
                return self.result(.du, stdout: "4\t\(derived.path)\n")
            }
            return self.result(tool)
        }
        let service = makeService(roots: fixture.roots, executor: executor)

        let result = await service.scan()
        XCTAssertEqual(Set(result.items(in: .installers).map { canonical($0.url) }), Set([canonical(dmg), canonical(pkg)]))
        let derivedItem = try XCTUnwrap(result.items(in: .xcodeDerivedData).first)
        XCTAssertEqual(canonical(derivedItem.url), canonical(derived))
        XCTAssertEqual(derivedItem.allocatedBytes, 4 * 1_024, "目录体积取 du 的 KB 值")
        XCTAssertTrue(result.timedOutCategories.isEmpty)
        XCTAssertTrue(result.unsizedCategories.isEmpty)

        // 参数固定、无 shell：绝对 root + -maxdepth + -type + 扩展名谓词 + -print0。
        let findCall = try XCTUnwrap(executor.calls.first { $0.tool == .find && $0.arguments.contains(downloads) })
        XCTAssertEqual(findCall.arguments.first, "-x")
        XCTAssertTrue(findCall.arguments.contains("-maxdepth"))
        XCTAssertTrue(findCall.arguments.contains("-print0"))
        XCTAssertTrue(findCall.arguments.contains("*.dmg"))
        XCTAssertTrue(findCall.arguments.contains("*.mpkg"))
        let joined = findCall.arguments.joined(separator: " ")
        for forbidden in [";", "|", "&&", "$(", "`"] {
            XCTAssertFalse(joined.contains(forbidden), "find 参数里不得出现 shell 元字符：\(forbidden)")
        }
        XCTAssertLessThanOrEqual(findCall.timeout, 2.5 + 0.001, "枚举超时必须落在 rootTimeout 内")
    }

    // MARK: 4) 总耗时受 root 数 × 超时限制

    func testScanDurationBoundedByRootCountsTimesTimeout() async throws {
        let fixture = try makeFixtures()
        // 每个子进程都「卡住」到自己的超时窗口结束，再返回 timedOut。
        let executor = ScriptedExecutor(delay: 0.05) { tool, _ in
            self.result(tool, timedOut: true)
        }
        let service = makeService(roots: fixture.roots, executor: executor, rootTimeout: 0.05, sizingTimeout: 0.05)

        let started = Date()
        let result = await service.scan()
        let elapsed = Date().timeIntervalSince(started)

        // 4 个 root × (0.05 枚举 [+ 0.05 度量]) 上界 ≈ 0.4s；给 3 倍余量吸收调度抖动。
        XCTAssertLessThan(elapsed, 4 * (0.05 + 0.05) * 3, "scan 总耗时受 root 数 × 超时限制")
        XCTAssertEqual(Set(result.timedOutCategories), Set([.installers, .trash, .xcodeDerivedData, .userCaches]))
        for call in executor.calls {
            XCTAssertLessThanOrEqual(call.timeout, 0.05 + 0.001, "每个子进程的超时窗口都受预算约束")
        }
    }

    // MARK: 5) 枚举到的条目读不到 → permissionDenied 行内提示

    func testUnreadableEntryGetsPermissionDeniedSkipReason() async throws {
        let fixture = try makeFixtures()
        let ghost = fixture.roots.downloads.appendingPathComponent("Gone.dmg")
        let downloads = canonical(fixture.roots.downloads)

        let executor = ScriptedExecutor { tool, args in
            let root = args.count > 1 ? DiskCleanupService.canonicalPath(of: URL(fileURLWithPath: args[1])) : ""
            if tool == .find, root == downloads {
                // find 列出了路径，但随后 stat 失败（权限/竞态删除）。
                return self.result(.find, stdout: self.nul([ghost]))
            }
            return self.result(tool)
        }
        let service = makeService(roots: fixture.roots, executor: executor)

        let result = await service.scan()
        let item = try XCTUnwrap(result.items.first { $0.url.lastPathComponent == "Gone.dmg" })
        XCTAssertEqual(item.skipReason, .permissionDenied)
        XCTAssertFalse(item.isSelectable, "UI 行内显示「需要完全磁盘访问权限」且不可勾选")
        XCTAssertTrue(result.deniedCategories.contains(.installers))
    }

    // MARK: 6) du 超时：条目保留 + 已打印的部分体积可用

    func testSizingTimeoutKeepsItemsAndMarksUnsized() async throws {
        let fixture = try makeFixtures()
        let cache = fixture.roots.userCaches.appendingPathComponent("com.example.app", isDirectory: true)
        try writeFile(cache.appendingPathComponent("blob.bin"), bytes: 4_096)
        let caches = canonical(fixture.roots.userCaches)

        let executor = ScriptedExecutor { tool, args in
            let root = args.count > 1 ? DiskCleanupService.canonicalPath(of: URL(fileURLWithPath: args[1])) : ""
            if tool == .find, root == caches {
                return self.result(.find, stdout: self.nul([cache]))
            }
            if tool == .du, let duRoot = args.last, DiskCleanupService.canonicalPath(of: URL(fileURLWithPath: duRoot)) == caches {
                // du 是流式输出：被 kill 前已完成子目录仍有真实体积。
                return self.result(.du, stdout: "8\t\(cache.path)\n", timedOut: true)
            }
            return self.result(tool)
        }
        let service = makeService(roots: fixture.roots, executor: executor)

        let result = await service.scan()
        let item = try XCTUnwrap(result.items(in: .userCaches).first)
        XCTAssertEqual(canonical(item.url), canonical(cache))
        XCTAssertEqual(item.allocatedBytes, 8 * 1_024, "部分结果必须保留")
        XCTAssertEqual(result.unsizedCategories, [.userCaches], "体积未测完要标注，供 UI 说明总量偏小")
        XCTAssertTrue(result.timedOutCategories.isEmpty, "条目已列出，不算整类跳过")
        XCTAssertTrue(item.isSelectable)
    }

    // MARK: 7) 纯解析函数

    func testParseNULSeparatedPaths() {
        let output = "/a/b.dmg\u{0}/a/c d.pkg\u{0}"
        XCTAssertEqual(
            DiskCleanupService.parseNULSeparatedPaths(output).map(\.path),
            ["/a/b.dmg", "/a/c d.pkg"]
        )
        XCTAssertTrue(DiskCleanupService.parseNULSeparatedPaths("").isEmpty)
    }

    func testParseDuSizesKeepsOnlyDirectChildren() {
        let root = URL(fileURLWithPath: "/tmp/caches")
        let output = "12\t/tmp/caches/com.example.app\n8\t/tmp/caches\n4\t/tmp/other\nbroken line\n"
        let sizes = DiskCleanupService.parseDuSizes(output, root: root)
        XCTAssertEqual(sizes["/tmp/caches/com.example.app"], 12 * 1_024)
        XCTAssertNil(sizes["/tmp/caches"], "root 自身那行要丢弃")
        XCTAssertNil(sizes["/tmp/other"], "非直接子项不得混入")
    }

    func testInstallerFindArgumentsAreFixedAndShellFree() {
        let args = DiskCleanupService.installerFindArguments(root: URL(fileURLWithPath: "/Users/x/Downloads"))
        XCTAssertEqual(args[0], "-x")
        XCTAssertEqual(args[1], "/Users/x/Downloads")
        XCTAssertEqual(args[2], "-maxdepth")
        XCTAssertEqual(args[3], "\(DiskCleanupService.installerMaxDepth)")
        XCTAssertTrue(args.contains("-print0"))
        for ext in ["dmg", "iso", "pkg", "mpkg"] {
            XCTAssertTrue(args.contains("*.\(ext)"), "缺扩展名谓词：\(ext)")
        }
    }
}
