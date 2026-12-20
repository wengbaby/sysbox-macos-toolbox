import XCTest
@testable import MacToolboxCore

/// v0.8.1 Batch 1 核心层加固回归：AU-01 审计尾部截断 / AU-04 同名 plist 废纸篓目标 / AU-06 软链 du 体积。
final class CoreHardeningV081Tests: XCTestCase {

    private var temporaryRoots: [URL] = []

    override func tearDown() {
        for url in temporaryRoots { try? FileManager.default.removeItem(at: url) }
        temporaryRoots.removeAll()
        super.tearDown()
    }

    private func makeTemporaryDirectory(_ tag: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("sysbox-\(tag)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        temporaryRoots.append(url)
        return url
    }

    // MARK: AU-01：>4 MB 中文日志尾部截断不清空

    @MainActor
    func testTruncatedTailKeepsEntriesWhenCutSplitsAChineseCharacter() throws {
        let directory = try makeTemporaryDirectory("audit-trim")
        let fileURL = directory.appendingPathComponent("audit-log.jsonl")
        let limit = 4 * 1024 * 1024

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let anchor = "PADDING_ANCHOR"
        let template = String(
            decoding: try encoder.encode(AuditEntry(timestamp: Date(timeIntervalSince1970: 1_766_000_000), module: "D7 磁盘清理", action: "扫描", target: anchor, result: .success)),
            as: UTF8.self
        )

        // 首行是合法条目，target 换成超长中文串：让「最后 4 MB」落在多字节字符中间。
        var lines = [template.replacingOccurrences(of: anchor, with: String(repeating: "中", count: 1_450_000))]
        for index in 0..<300 {
            lines.append(try encodeEntry(encoder, index: index))
        }
        let body = lines.joined(separator: "\n") + "\n"
        // 尾部的 0/1/2 个 ASCII 字节把切点在中文串内挪 0/1/2 位，必有一次落在第 2/3 字节上。
        var data = Data(body.utf8)
        for trailing in 0..<3 {
            let candidate = Data((body + String(repeating: "a", count: trailing)).utf8)
            data = candidate
            if candidate.count > limit, candidate[candidate.count - limit] & 0xC0 == 0x80 { break }  // 10xxxxxx
        }
        try data.write(to: fileURL)

        let size = data.count
        XCTAssertGreaterThan(size, limit, "夹具必须大于 4 MB")
        let tail = data.subdata(in: (size - limit)..<size)
        XCTAssertEqual(tail[0] & 0xC0, 0x80, "前提：4 MB 尾窗必须从中文的第 2/3 字节开始")
        XCTAssertNil(String(data: tail, encoding: .utf8), "前提：旧实现 String(data:encoding:) 在这里返回 nil，整份日志被静默清空")

        let logger = AuditLogger(fileURL: fileURL, maxEntries: 500)
        XCTAssertEqual(logger.entries.count, 300, "尾部完整记录必须全部读回，不得返回空数组")
        XCTAssertEqual(logger.entries.last?.action, "磁盘清理扫描第 299 项")
        XCTAssertTrue(logger.entries.allSatisfy { !$0.target.contains("\u{FFFD}") }, "残行必须整条丢弃，不能把替换字符混进条目")
    }

    private func encodeEntry(_ encoder: JSONEncoder, index: Int) throws -> String {
        let entry = AuditEntry(
            timestamp: Date(timeIntervalSince1970: 1_766_000_000 + Double(index)),
            module: "D7 磁盘清理",
            action: "磁盘清理扫描第 \(index) 项",
            target: "缓存目录 \(index)",
            result: .success
        )
        return String(decoding: try encoder.encode(entry), as: UTF8.self)
    }

    @MainActor
    func testNoTruncationRoundTripsAllEntries() throws {
        let directory = try makeTemporaryDirectory("audit-exact")
        let fileURL = directory.appendingPathComponent("audit-log.jsonl")
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let lines = try (0..<500).map { try encodeEntry(encoder, index: $0) }
        try Data((lines.joined(separator: "\n") + "\n").utf8).write(to: fileURL)

        let logger = AuditLogger(fileURL: fileURL, maxEntries: 500)
        XCTAssertEqual(logger.entries.count, 500, "≤4MB 不得丢任何一行")
        XCTAssertEqual(logger.entries.first?.action, "磁盘清理扫描第 0 项")
        XCTAssertEqual(logger.entries.last?.action, "磁盘清理扫描第 499 项")
    }

    @MainActor
    func testWindowStartingOnLineBoundaryKeepsEveryEntry() throws {
        let directory = try makeTemporaryDirectory("audit-boundary")
        let limit = 4 * 1024 * 1024
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let lines = try (0..<200).map { try encodeEntry(encoder, index: $0) }
        let entriesText = lines.joined(separator: "\n") + "\n"

        // (a) 文件恰好 4 MiB、首字节是 '{' → 不得丢任何行。
        let exactURL = directory.appendingPathComponent("exact.jsonl")
        let exact = Data((entriesText + String(repeating: "a", count: limit - 1 - entriesText.utf8.count) + "\n").utf8)
        XCTAssertEqual(exact.count, limit)
        try exact.write(to: exactURL)
        XCTAssertEqual(AuditLogger(fileURL: exactURL, maxEntries: 500).entries.count, 200)

        // (b) 4 MiB + 3：切口正好落在行尾 '\n' 上 → 不得把下一条完整记录当残行丢掉。
        let rest = entriesText + String(repeating: "a", count: limit - 2 - entriesText.utf8.count) + "\n"
        let boundary = Data(("pad\n" + rest).utf8)
        XCTAssertEqual(boundary.count, limit + 3)
        XCTAssertEqual(boundary[boundary.count - limit], 0x0A, "前提：切口正好在换行上")
        let boundaryURL = directory.appendingPathComponent("boundary.jsonl")
        try boundary.write(to: boundaryURL)
        let loaded = AuditLogger(fileURL: boundaryURL, maxEntries: 500).entries
        XCTAssertEqual(loaded.count, 200, "窗口从行首开始，不得丢任何有效条目")
        XCTAssertEqual(Set(loaded.map(\.id)).count, loaded.count, "不得有重复/空条目")
    }

    /// §6.4 #4（AU01.5/09）：坏行只跳过自己；全坏文件不清空成崩、不写盘。
    @MainActor
    func testCorruptLinesAreSkippedWithoutLosingValidEntriesOrWritingFile() throws {
        let directory = try makeTemporaryDirectory("audit-corrupt")
        let limit = 4 * 1024 * 1024
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let valid = try (0..<200).map { try encodeEntry(encoder, index: $0) }.joined(separator: "\n") + "\n"

        // ① 尾窗首行是一段无换行的垃圾（>4 MiB 文件），其后是 200 条有效记录。
        let corruptURL = directory.appendingPathComponent("corrupt.jsonl")
        let corrupt = String(repeating: "x", count: limit / 2) + "\n" + String(repeating: "y", count: limit / 2) + "\n" + valid
        try Data(corrupt.utf8).write(to: corruptURL)
        let corruptBefore = try Data(contentsOf: corruptURL)
        let loaded = AuditLogger(fileURL: corruptURL, maxEntries: 500).entries
        XCTAssertEqual(loaded.count, 200, "坏行只能跳过自己，有效行必须全保留")
        XCTAssertEqual(loaded.last?.action, "磁盘清理扫描第 199 项")
        XCTAssertEqual(try Data(contentsOf: corruptURL), corruptBefore, "load 只读，不得改写日志")

        // ② 全坏：>4 MiB 垃圾（无一条合法 JSON）→ 不崩、entries 为空、文件一字节不变。
        let garbageURL = directory.appendingPathComponent("garbage.jsonl")
        try Data(String(repeating: "{broken", count: 600_000).utf8).write(to: garbageURL)
        let garbageBefore = try Data(contentsOf: garbageURL)
        XCTAssertGreaterThan(garbageBefore.count, limit)
        let empty = AuditLogger(fileURL: garbageURL, maxEntries: 500).entries
        XCTAssertTrue(empty.isEmpty, "全坏日志读成空数组，但不得抛错或改写文件")
        XCTAssertEqual(try Data(contentsOf: garbageURL), garbageBefore)
    }

    // MARK: AU-04：同批同名 plist 的废纸篓目标不碰撞

    func testSameNamedPlistInOneBatchGetsDistinctTrashTargets() async throws {
        let agents = try makeTemporaryDirectory("agents")
        let daemons = try makeTemporaryDirectory("daemons")
        let agent = try writePlist(agents, name: "com.acme.twin.plist")
        let daemon = try writePlist(daemons, name: "com.acme.twin.plist")
        let directories = LaunchItemDirectories(userAgent: agents.path, globalAgent: agents.path, globalDaemon: daemons.path)
        let recorder = PrivilegedRecordingExecutor()
        let service = LaunchItemService(executor: recorder, directories: directories)

        let result = await service.deleteItems([
            LaunchItem(id: "globalAgent|\(agent.path)", label: "com.acme.twin", plistPath: agent.path, scope: .globalAgent),
            LaunchItem(id: "globalDaemon|\(daemon.path)", label: "com.acme.twin", plistPath: daemon.path, scope: .globalDaemon)
        ])

        let moves = recorder.batches.first?.filter { $0.tool == .mv } ?? []
        XCTAssertEqual(recorder.batches.count, 1, "整批仍只弹一次授权")
        XCTAssertEqual(moves.count, 2, "两项都应进入同一次提权批处理")
        let destinations = moves.compactMap(\.arguments.last)
        XCTAssertEqual(Set(destinations).count, 2, "同秒同名 plist 必须落不同目标，否则第二个 mv -n 会静默跳过：\(destinations)")
        for destination in destinations {
            let name = (destination as NSString).lastPathComponent
            XCTAssertEqual((destination as NSString).deletingLastPathComponent, NSHomeDirectory() + "/.Trash", "目标必须是当前用户废纸篓根")
            XCTAssertTrue(name.hasPrefix("com.acme.twin-"), "目标名应保留原名并带批次/短 UUID 后缀：\(name)")
            XCTAssertTrue(name.hasSuffix(".plist"), name)
            XCTAssertFalse(name.contains("/"), "文件名不得含路径分隔符")
            XCTAssertNotEqual(name, "."); XCTAssertNotEqual(name, "..")
        }
        // 假提权执行器不动文件：结果必须如实报告失败，而不是假装删除。
        XCTAssertEqual(result.failed.count, 2)
    }

    private func writePlist(_ directory: URL, name: String) throws -> URL {
        let url = directory.appendingPathComponent(name)
        try Data("<?xml version=\"1.0\"?><plist version=\"1.0\"><dict/></plist>".utf8).write(to: url)
        return url
    }

    func testTrashDestinationIsUniqueAcrossRepeatsAndThreads() throws {
        let directory = try makeTemporaryDirectory("trash-name")
        let service = LaunchItemService(
            executor: PrivilegedRecordingExecutor(),
            directories: LaunchItemDirectories(userAgent: directory.path, globalAgent: directory.path, globalDaemon: directory.path)
        )
        let path = "/Library/LaunchDaemons/com.acme.twin.plist"
        let repeated = (0..<100).map { _ in service.trashDestination(for: path) }
        XCTAssertEqual(Set(repeated).count, 100, "同一路径连续 100 次必须互不相同")

        let lock = NSLock()
        var concurrent: [String] = []
        DispatchQueue.concurrentPerform(iterations: 1_000) { _ in
            let name = service.trashDestination(for: path)
            lock.lock(); concurrent.append(name); lock.unlock()
        }
        XCTAssertEqual(Set(concurrent).count, concurrent.count, "并发生成不得碰撞或畸形")

        let prefix = NSHomeDirectory() + "/.Trash/com.acme.twin-"
        for name in repeated + concurrent {
            XCTAssertTrue(name.hasPrefix(prefix), name)
            XCTAssertTrue(name.hasSuffix(".plist"), name)
            let suffix = String(name.dropFirst(prefix.count).dropLast(".plist".count))
            let parts = suffix.split(separator: "-")
            XCTAssertEqual(parts.count, 2, "后缀形状应为 <epoch秒>-<8位短UUID>：\(suffix)")
            XCTAssertEqual(parts.first?.count, 10)
            XCTAssertTrue(parts.first?.allSatisfy(\.isNumber) ?? false, suffix)
            XCTAssertEqual(parts.last?.count, 8)
            XCTAssertTrue(parts.last?.allSatisfy(\.isHexDigit) ?? false, suffix)
        }
    }

    /// §6.4 #14（AU04.2）：生成名必须真的能通过 AU-02 的提权 `mv` 校验；越界目标仍被拒。
    func testGeneratedTrashDestinationPassesPrivilegedMVValidation() throws {
        let directory = try makeTemporaryDirectory("trash-validate")
        let service = LaunchItemService(
            executor: PrivilegedRecordingExecutor(),
            directories: LaunchItemDirectories(userAgent: directory.path, globalAgent: directory.path, globalDaemon: directory.path)
        )
        let source = "/Library/LaunchDaemons/com.acme.twin.plist"
        let generated = service.trashDestination(for: source)
        XCTAssertTrue((generated as NSString).lastPathComponent.contains("-"), "夹具应带连字符与点：\(generated)")
        XCTAssertNoThrow(
            try SafeProcessRunner.validatePrivileged(PrivilegedCommand(tool: .mv, arguments: ["-n", source, generated])),
            "AU-04 生成名必须过 AU-02 校验：\(generated)"
        )
        // 旧格式（含空格）与纯文件名同样放行（AU02.1/02.3，兼容既有废纸篓项）。
        for destination in [NSHomeDirectory() + "/.Trash/com.foo 2026-12-20 123456.plist", NSHomeDirectory() + "/.Trash/com.foo.plist"] {
            XCTAssertNoThrow(try SafeProcessRunner.validatePrivileged(PrivilegedCommand(tool: .mv, arguments: ["-n", source, destination])), destination)
        }
        // 反例：他人废纸篓 / 深层子目录 / `..` 逃逸，一律拒绝。
        for destination in [
            "/Users/other/.Trash/com.foo.plist",
            NSHomeDirectory() + "/.Trash/sub/com.foo.plist",
            NSHomeDirectory() + "/.Trash/../Desktop/com.foo.plist"
        ] {
            XCTAssertThrowsError(try SafeProcessRunner.validatePrivileged(PrivilegedCommand(tool: .mv, arguments: ["-n", source, destination])), destination)
        }
    }

    // MARK: AU-05：磁盘扫描取消桥接与跳过计数（§6.4 #18/#19，Core 下沉项）
    func testParseDuSizesMatchesThroughSymlinkedRootPrefix() throws {
        let base = try makeTemporaryDirectory("du-link")
        let real = base.appendingPathComponent("real/caches", isDirectory: true)
        let cache = real.appendingPathComponent("com.example.app", isDirectory: true)
        try FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
        let link = base.appendingPathComponent("link", isDirectory: true)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: base.appendingPathComponent("real", isDirectory: true))
        // 生产同形：root 是 ~/Library/... 且路径中某一级是软链（外置盘 / DerivedData 迁移）。
        let linkedRoot = link.appendingPathComponent("caches", isDirectory: true)
        // du 按传入的 root 原样回显路径（实测 macOS `du -d 1 -k /tmp/link/caches` 就打印未解析的软链前缀）。
        let output = "12\t\(linkedRoot.path)/com.example.app\n0\t\(linkedRoot.path)\n"

        let sizes = DiskCleanupService.parseDuSizes(output, root: linkedRoot)
        XCTAssertEqual(sizes[DiskCleanupService.canonicalPath(of: cache)], 12 * 1_024, "软链前缀的 du 行必须匹配到规范化后的子目录")
        XCTAssertNil(sizes[DiskCleanupService.canonicalPath(of: linkedRoot)], "root 自身那行仍要丢弃")

        // 前缀相似不误匹配 + 畸形行不崩：`/…/caches` 不得吃掉 `/…/cachesc`。
        let malformed = "4\t\(linkedRoot.path)c/com.example.app\n8\tnot-a-number\tx\nbroken line\n\n"
        XCTAssertTrue(DiskCleanupService.parseDuSizes(malformed, root: linkedRoot).isEmpty)
    }

    func testDuAndFindArgumentsResolveSymlinkedRoot() throws {
        let base = try makeTemporaryDirectory("du-args")
        let real = base.appendingPathComponent("real", isDirectory: true)
        try FileManager.default.createDirectory(at: real, withIntermediateDirectories: true)
        let link = base.appendingPathComponent("link", isDirectory: true)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)

        let canonicalRoot = DiskCleanupService.canonicalPath(of: link)
        XCTAssertNotEqual(canonicalRoot, link.path, "前提：软链根必须能被解析")
        // 软链根不解析时 `find -x` 与 `du` 都只回显链接本身，子目录一条都枚举不到。
        XCTAssertEqual(DiskCleanupService.firstLevelFindArguments(root: link)[1], canonicalRoot)
        XCTAssertEqual(DiskCleanupService.duArguments(root: link).last, canonicalRoot)
    }

    // MARK: AU-05：磁盘扫描取消桥接与跳过计数（§6.4 #18/#19，Core 下沉项）

    /// #18（AU05.1/04）：`Task.detached` 内的循环必须能看到外层 `cancel()`，且 100 ms 内停止。
    func testDiskScanControlCancelIsVisibleWithin100ms() {
        let control = DiskScanControl()
        XCTAssertFalse(control.isCancelled)

        let observed = DispatchSemaphore(value: 0)
        let ready = DispatchSemaphore(value: 0)
        DispatchQueue.global(qos: .userInitiated).async {
            ready.signal()
            // 10 ms × 100 = 上限 1 s：只是防测试挂死，判据看下面 100 ms 断言。
            for _ in 0..<100 where !control.isCancelled { usleep(10_000) }
            observed.signal()
        }
        ready.wait()
        let start = Date()
        control.cancel()
        let signalled = observed.wait(timeout: .now() + 1) == .success
        let elapsed = Date().timeIntervalSince(start)
        XCTAssertTrue(signalled, "worker 必须观察到取消")
        XCTAssertTrue(control.isCancelled)
        XCTAssertLessThan(elapsed, 0.1, "取消必须 100 ms 内可见（实测 \(elapsed) s）")
    }

    /// #18：重复取消幂等，且不清空已累计的跳过计数。
    func testDiskScanControlRepeatedCancelIsIdempotent() {
        let control = DiskScanControl()
        control.noteSkipped()
        control.cancel()
        control.cancel()
        control.cancel()
        XCTAssertTrue(control.isCancelled)
        XCTAssertEqual(control.skipped, 1, "取消不得清零已计数")
        XCTAssertEqual(DiskScanControl().skipped, 0, "新实例从 0 开始")
    }

    /// #19（AU05.5/06）：并发 `noteSkipped` 不丢更新；计数口径统一为「条目」。
    func testDiskScanControlCountsSkippedEntriesConcurrently() {
        let control = DiskScanControl()
        DispatchQueue.concurrentPerform(iterations: 1_000) { _ in control.noteSkipped() }
        XCTAssertEqual(control.skipped, 1_000, "并发计数不得丢更新")
        control.cancel()
        XCTAssertEqual(control.skipped, 1_000)
    }

    // MARK: AU-08：温度统一格式化（§6.4 #26，Core 下沉项）

    /// #26（AU08.4/05）：°C/°F 同口径、1 位小数、空格单位；nil 保持「—」。
    func testTemperatureTextUsesSingleFormatForBothUnits() {
        XCTAssertEqual(SensorFormatting.temperatureText(0, unit: .celsius), "0.0 °C")
        XCTAssertEqual(SensorFormatting.temperatureText(0, unit: .fahrenheit), "32.0 °F")
        XCTAssertEqual(SensorFormatting.temperatureText(100, unit: .celsius), "100.0 °C")
        XCTAssertEqual(SensorFormatting.temperatureText(100, unit: .fahrenheit), "212.0 °F")
        XCTAssertEqual(SensorFormatting.temperatureText(-40, unit: .celsius), "-40.0 °C")
        XCTAssertEqual(SensorFormatting.temperatureText(-40, unit: .fahrenheit), "-40.0 °F")
        XCTAssertEqual(SensorFormatting.temperatureText(212, unit: .celsius), "212.0 °C")
        XCTAssertEqual(SensorFormatting.temperatureText(212, unit: .fahrenheit), "413.6 °F")
        // 1 位小数（不是整数，也不是原始 Double 全精度）
        XCTAssertEqual(SensorFormatting.temperatureText(12.34, unit: .celsius), "12.3 °C")
        XCTAssertEqual(SensorFormatting.temperatureText(12.36, unit: .celsius), "12.4 °C")
        XCTAssertEqual(SensorFormatting.temperatureText(37, unit: .fahrenheit), "98.6 °F")
        // 不可用传感器不得被换算成 0.0
        XCTAssertEqual(SensorFormatting.temperatureText(nil, unit: .celsius), "—")
        XCTAssertEqual(SensorFormatting.temperatureText(nil, unit: .fahrenheit), "—")
    }
}
