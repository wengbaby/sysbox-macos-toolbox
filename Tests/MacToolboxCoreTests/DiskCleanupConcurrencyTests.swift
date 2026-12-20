import XCTest
@testable import MacToolboxCore

/// AU-20：4 个清理根目录并发扫描。
/// 判据：总耗时 ≈ 单根耗时（4×2s mock → ≤2.2s，串行需 ~8s），且条目集合/排序/被拒/超时/未测标记与
/// 串行（零延迟）结果**逐字段一致**；每个 root 仍是自己的预算与硬超时。
final class DiskCleanupConcurrencyTests: XCTestCase {

    // MARK: 夹具

    private struct Fixtures {
        let base: URL
        let roots: DiskCleanupRoots
    }

    @discardableResult
    private func writeFile(_ url: URL, bytes: Int = 2_048) throws -> URL {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 0x41, count: bytes).write(to: url)
        return url
    }

    private func makeFixtures() throws -> Fixtures {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("sysbox-aU20-\(UUID().uuidString)", isDirectory: true)
        let roots = DiskCleanupRoots(
            downloads: base.appendingPathComponent("Downloads", isDirectory: true),
            xcodeDerivedData: base.appendingPathComponent("DerivedData", isDirectory: true),
            userCaches: base.appendingPathComponent("Caches", isDirectory: true),
            trash: base.appendingPathComponent(".Trash", isDirectory: true)
        )
        for directory in [roots.downloads, roots.xcodeDerivedData, roots.userCaches, roots.trash] {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        addTeardownBlock { try? FileManager.default.removeItem(at: base) }
        return Fixtures(base: base, roots: roots)
    }

    // MARK: 按 root 延迟的执行器

    /// `find` 按 root 延迟（模拟 4 个各卡 2s 的根目录），`du` 立即返回；记录每个 root 的起止与超时窗口。
    private final class PerRootProbeExecutor: SystemCommandExecuting, @unchecked Sendable {
        struct Window {
            let tool: SystemTool
            let root: String
            let timeout: TimeInterval
            let start: Date
            let end: Date
        }

        private let lock = NSLock()
        private var windows: [Window] = []
        private var active = 0
        private var peak = 0
        private let findDelay: TimeInterval
        private let respond: @Sendable (SystemTool, [String]) -> CommandResult

        init(findDelay: TimeInterval, respond: @escaping @Sendable (SystemTool, [String]) -> CommandResult) {
            self.findDelay = findDelay
            self.respond = respond
        }

        var recordedWindows: [Window] { lock.withLock { windows } }
        var maxActive: Int { lock.withLock { peak } }

        func run(_ tool: SystemTool, arguments: [String], timeout: TimeInterval) async throws -> CommandResult {
            let root = arguments.first { $0.hasPrefix("/") } ?? ""
            let start = Date()
            lock.withLock {
                active += 1
                peak = max(peak, active)
            }
            if tool == .find, findDelay > 0 {
                try? await Task.sleep(nanoseconds: UInt64(findDelay * 1_000_000_000))
            }
            lock.withLock {
                active -= 1
                windows.append(Window(tool: tool, root: root, timeout: timeout, start: start, end: Date()))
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

    // MARK: 主判据

    func testFourRootsScanConcurrentlyAndMatchSerialResult() async throws {
        let fixture = try makeFixtures()
        let dmg = try writeFile(fixture.roots.downloads.appendingPathComponent("Tool.dmg"))
        let pkg = try writeFile(fixture.roots.downloads.appendingPathComponent("Installer.pkg"))
        let trashed = try writeFile(fixture.roots.trash.appendingPathComponent("Old.dmg"))
        let derived = fixture.roots.xcodeDerivedData.appendingPathComponent("App-abc123", isDirectory: true)
        try writeFile(derived.appendingPathComponent("blob.o"), bytes: 4_096)
        let cache = fixture.roots.userCaches.appendingPathComponent("com.example.app", isDirectory: true)
        try writeFile(cache.appendingPathComponent("data.bin"), bytes: 8_192)

        let canonical = { (url: URL) in DiskCleanupService.canonicalPath(of: url) }
        let downloads = canonical(fixture.roots.downloads)
        let trash = canonical(fixture.roots.trash)
        let derivedRoot = canonical(fixture.roots.xcodeDerivedData)
        let cachesRoot = canonical(fixture.roots.userCaches)

        let nul: ([URL]) -> String = { $0.map(\.path).joined(separator: "\0") + "\0" }
        let respond: @Sendable (SystemTool, [String]) -> CommandResult = { tool, args in
            let root = args.first { $0.hasPrefix("/") } ?? ""
            func result(_ stdout: String = "") -> CommandResult {
                CommandResult(executable: tool.rawValue, arguments: args, exitCode: 0, stdout: stdout, stderr: "")
            }
            switch tool {
            case .find where root == downloads: return result(nul([dmg, pkg]))
            case .find where root == trash: return result(nul([trashed]))
            case .find where root == derivedRoot: return result(nul([derived]))
            case .find where root == cachesRoot: return result(nul([cache]))
            case .du where root == derivedRoot: return result("4\t\(derived.path)\n")
            case .du where root == cachesRoot: return result("8\t\(cache.path)\n")
            default: return result()
            }
        }

        let fixedNow = Date(timeIntervalSince1970: 1_800_000_000)
        func makeService(_ executor: any SystemCommandExecuting) -> DiskCleanupService {
            DiskCleanupService(
                executor: executor,
                roots: fixture.roots,
                rootTimeout: 4,
                sizingTimeout: 4,
                runningBundleIDs: { [] },
                mountDetector: { .none }
            )
        }

        // 4 个 root 各 2s（每个 root 一次 find；du 立即返回）。
        let slow = PerRootProbeExecutor(findDelay: 2, respond: respond)
        let started = Date()
        let concurrent = await makeService(slow).scan(now: fixedNow)
        let elapsed = Date().timeIntervalSince(started)

        // 串行等价基线：同样内容、零延迟（结果不应依赖延迟/执行顺序）。
        let fast = PerRootProbeExecutor(findDelay: 0, respond: respond)
        let serial = await makeService(fast).scan(now: fixedNow)

        XCTAssertLessThanOrEqual(elapsed, 2.2, "4 根并发总耗时 \(elapsed)s 应 ≈ 单根 2s（串行需 ~8s）")
        XCTAssertEqual(concurrent, serial, "并发结果必须与串行逐字段一致（scannedAt 固定）")
        XCTAssertEqual(
            concurrent.items.map(\.canonicalPath), serial.items.map(\.canonicalPath),
            "条目集合与排序（分类 → 体积降序 → 路径）不得改变"
        )
        XCTAssertEqual(concurrent.deniedCategories, serial.deniedCategories)
        XCTAssertEqual(concurrent.timedOutCategories, serial.timedOutCategories)
        XCTAssertEqual(concurrent.unsizedCategories, serial.unsizedCategories)
        XCTAssertEqual(concurrent.inaccessiblePaths, serial.inaccessiblePaths, "被拒路径的累积顺序也不得改变")

        // 四个 root 的 find 必须同时在飞（串行时不可能重叠）。
        let finds = slow.recordedWindows.filter { $0.tool == .find }
        XCTAssertEqual(finds.count, 4, "每个 root 一次 find")
        XCTAssertGreaterThanOrEqual(slow.maxActive, 4, "4 个 root 的子进程必须并发在飞")
        let latestStart = try XCTUnwrap(finds.map(\.start).max())
        let earliestEnd = try XCTUnwrap(finds.map(\.end).min())
        XCTAssertLessThan(latestStart, earliestEnd, "4 个 find 的时间区间必须相互重叠")
        for window in finds {
            XCTAssertLessThanOrEqual(window.timeout, 4 + 0.001, "每根仍受自己的 rootTimeout 约束")
        }
    }

    /// 并发不改变「单根超时只跳过该类别」的既有语义（AU-20 非目标：不改超时口径）。
    func testPerRootTimeoutStillIsolatesCategory() async throws {
        let fixture = try makeFixtures()
        let trashed = try writeFile(fixture.roots.trash.appendingPathComponent("Old.dmg"))
        let downloads = DiskCleanupService.canonicalPath(of: fixture.roots.downloads)
        let nulTrashed = trashed.path + "\0"

        let executor = PerRootProbeExecutor(findDelay: 0) { tool, args in
            let root = args.first { $0.hasPrefix("/") } ?? ""
            if tool == .find, root == downloads {
                return CommandResult(executable: tool.rawValue, arguments: args, exitCode: -1, stdout: "", stderr: "", timedOut: true)
            }
            if tool == .find {
                return CommandResult(executable: tool.rawValue, arguments: args, exitCode: 0, stdout: nulTrashed, stderr: "")
            }
            return CommandResult(executable: tool.rawValue, arguments: args, exitCode: 0, stdout: "", stderr: "")
        }
        let service = DiskCleanupService(
            executor: executor,
            roots: fixture.roots,
            rootTimeout: 2,
            sizingTimeout: 2,
            runningBundleIDs: { [] },
            mountDetector: { .none }
        )
        let result = await service.scan()
        XCTAssertEqual(result.timedOutCategories, [.installers], "超时只标记该 root 的类别")
        XCTAssertTrue(result.items(in: .installers).isEmpty)
        XCTAssertEqual(result.items(in: .trash).map { $0.canonicalPath }, [DiskCleanupService.canonicalPath(of: trashed)], "其它 root 照常出结果")
    }
}
