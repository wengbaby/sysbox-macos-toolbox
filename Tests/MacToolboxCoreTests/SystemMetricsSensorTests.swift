import XCTest
import Darwin
@testable import MacToolboxCore

// MARK: - 系统级 CPU

final class SystemCPUTests: XCTestCase {

    func testBusyPercentFromTickDelta() {
        let previous = CPUTicks(user: 100, system: 100, nice: 0, idle: 800)
        let current = CPUTicks(user: 150, system: 150, nice: 0, idle: 900)
        // busy 增量 = 50 + 50 + 0 = 100；总增量 = 100 + 100 = 200 → 50%
        let sample = SystemCPUReader.sample(previous: previous, current: current, interval: 1, sampledAt: Date())
        XCTAssertEqual(sample?.busyPercent ?? -1, 50, accuracy: 0.001)
        XCTAssertEqual(sample?.userPercent ?? -1, 25, accuracy: 0.001)
        XCTAssertEqual(sample?.systemPercent ?? -1, 25, accuracy: 0.001)
        XCTAssertEqual(sample?.interval ?? -1, 1, accuracy: 0.001)
    }

    func testIgnoresNiceOnlyChurnAndKeepsBusyBound() {
        let previous = CPUTicks(user: 0, system: 0, nice: 0, idle: 0)
        let current = CPUTicks(user: 0, system: 0, nice: 0, idle: 100)
        XCTAssertEqual(SystemCPUReader.sample(previous: previous, current: current, interval: 1, sampledAt: Date())?.busyPercent ?? -1, 0, accuracy: 0.001)

        let busyCurrent = CPUTicks(user: 700, system: 200, nice: 100, idle: 0)
        XCTAssertEqual(SystemCPUReader.sample(previous: previous, current: busyCurrent, interval: 1, sampledAt: Date())?.busyPercent ?? -1, 100, accuracy: 0.001)
    }

    func testTickWrapAroundIsCompensated() {
        let previous = CPUTicks(user: UInt32.max - 4, system: 0, nice: 0, idle: 0)
        let current = CPUTicks(user: 5, system: 0, nice: 0, idle: 0)
        // UInt32 回绕：增量应为 10 而不是 0 或巨大数。
        let sample = SystemCPUReader.sample(previous: previous, current: current, interval: 1, sampledAt: Date())
        XCTAssertEqual(sample?.busyPercent ?? -1, 100, accuracy: 0.001)
    }

    func testZeroDeltaReturnsNil() {
        let ticks = CPUTicks(user: 10, system: 10, nice: 0, idle: 10)
        XCTAssertNil(SystemCPUReader.sample(previous: ticks, current: ticks, interval: 1, sampledAt: Date()))
    }

    func testFirstSampleOnlyBuildsBaseline() async throws {
        let reader = SystemCPUReader()
        XCTAssertNil(reader.sample(), "首次采样只有基线，不能把「自开机累计」当作瞬时占用")
        // 内核 tick 约 1 s 刷新一次，窗口短于 0.5 s 会返回 nil（不发布假 0），这里最多重试 3 s。
        var sample: SystemCPUSample?
        for _ in 0..<12 {
            try await Task.sleep(nanoseconds: 250_000_000)
            if let value = reader.sample() { sample = value; break }
        }
        let second = try XCTUnwrap(sample, "多次采样后必须给出真实差分")
        XCTAssertGreaterThanOrEqual(second.busyPercent, 0)
        XCTAssertLessThanOrEqual(second.busyPercent, 100)
        XCTAssertGreaterThanOrEqual(second.interval, SystemCPUReader.minimumInterval)
    }

    func testRealKernelTicksAreReadable() {
        let ticks = SystemCPUReader.readTicks()
        XCTAssertNotNil(ticks, "host_statistics(HOST_CPU_LOAD_INFO) 在本机必须可读")
        if let ticks {
            XCTAssertGreaterThan(ticks.totalTicks, 0)
            XCTAssertLessThanOrEqual(ticks.busyTicks, ticks.totalTicks)
        }
    }
}

// MARK: - 系统级内存

final class SystemMemoryTests: XCTestCase {

    private func stats(
        internalPages: UInt32 = 0,
        purgeable: UInt32 = 0,
        external: UInt32 = 0,
        active: UInt32 = 0,
        wired: UInt32 = 0,
        compressed: UInt32 = 0,
        free: UInt32 = 0,
        inactive: UInt32 = 0
    ) -> vm_statistics64 {
        var stats = vm_statistics64()
        stats.internal_page_count = internalPages
        stats.purgeable_count = purgeable
        stats.external_page_count = external
        stats.active_count = active
        stats.wire_count = wired
        stats.compressor_page_count = compressed
        stats.free_count = free
        stats.inactive_count = inactive
        return stats
    }

    func testUsedEqualsAppPlusWiredPlusCompressed() {
        // internal 100 − purgeable 20 = App 80 页；wired 50；compressor 25。
        let sample = SystemMemoryReader.sample(
            from: stats(internalPages: 100, purgeable: 20, external: 300, active: 130, wired: 50, compressed: 25, free: 800, inactive: 25),
            pageSize: 16_384,
            totalBytes: 16_384 * 1_000,
            swapUsedBytes: 42,
            sampledAt: Date()
        )
        XCTAssertEqual(sample.appBytes, 80 * 16_384)
        XCTAssertEqual(sample.wiredBytes, 50 * 16_384)
        XCTAssertEqual(sample.compressedBytes, 25 * 16_384)
        XCTAssertEqual(sample.usedBytes, 155 * 16_384, "主值口径必须是 App + 联动 + 压缩（活动监视器），不是 active + wired + compressor")
        XCTAssertEqual(sample.cachedFilesBytes, 320 * 16_384, "已缓存文件 = (external + purgeable)，只作详情参考")
        // 兼容字段仍在，但不参与主值。
        XCTAssertEqual(sample.activeBytes, 130 * 16_384)
        XCTAssertEqual(sample.freeBytes, 800 * 16_384)
        XCTAssertEqual(sample.inactiveBytes, 25 * 16_384)
        XCTAssertEqual(sample.swapUsedBytes, 42)
        XCTAssertEqual(sample.usedFraction, 0.155, accuracy: 0.0001)
    }

    func testPurgeableAboveInternalDoesNotUnderflow() {
        // 非原子读取时 purgeable 可能瞬时超过 internal：App 必须钳到 0，不能变成巨大无符号值。
        let sample = SystemMemoryReader.sample(
            from: stats(internalPages: 10, purgeable: 4_000_000_000, wired: 7, compressed: 3, free: 1, inactive: 1),
            pageSize: 16_384,
            totalBytes: 96 * 1_073_741_824,
            sampledAt: Date()
        )
        XCTAssertEqual(sample.appBytes, 0, "purgeable > internal 时 App 内存下溢保护为 0")
        XCTAssertEqual(sample.usedBytes, 10 * 16_384)
        XCTAssertGreaterThanOrEqual(sample.usedBytes, 0)
        XCTAssertEqual(sample.cachedFilesBytes, (4_000_000_000 + 0) * 16_384)
    }

    func testPageSizeScalesLinearly() {
        let stats = stats(internalPages: 4, purgeable: 1, external: 2, active: 4, wired: 2, compressed: 1, free: 10, inactive: 1)
        let small = SystemMemoryReader.sample(from: stats, pageSize: 4_096, totalBytes: 1_000_000, sampledAt: Date())
        let appleSilicon = SystemMemoryReader.sample(from: stats, pageSize: 16_384, totalBytes: 1_000_000, sampledAt: Date())
        XCTAssertEqual(small.appBytes, 3 * 4_096)
        XCTAssertEqual(appleSilicon.appBytes, 3 * 16_384, "M2 Max 页大小 16384：硬编码 4096 会差 4 倍")
        XCTAssertEqual(appleSilicon.usedBytes, small.usedBytes * 4)
    }

    func testMemorySampleHealthDegradesAfterThreeFailures() {
        var health = MemorySampleHealth()
        XCTAssertFalse(health.isDegraded)
        XCTAssertNil(health.statusText)
        health.recordFailure()
        health.recordFailure()
        XCTAssertFalse(health.isDegraded, "连续 2 次失败仍保留上一帧，不进入降级态")
        health.recordFailure()
        XCTAssertTrue(health.isDegraded)
        XCTAssertEqual(health.consecutiveFailures, 3)
        XCTAssertEqual(health.statusText, "采样异常，正在重试")
        health.reset()
        XCTAssertFalse(health.isDegraded)
        XCTAssertEqual(health.consecutiveFailures, 0)
    }

    func testUsedFractionIsZeroWithoutTotal() {
        let sample = SystemMemoryReader.sample(from: stats(internalPages: 1, wired: 1, compressed: 1), pageSize: 4_096, totalBytes: 0, sampledAt: Date())
        XCTAssertEqual(sample.usedFraction, 0)
    }

    func testRealMachineSampleIsPlausible() throws {
        let sample = try XCTUnwrap(SystemMemoryReader().sample(), "host_statistics64(HOST_VM_INFO64) 必须可读")
        XCTAssertGreaterThan(sample.pageSize, 0)
        XCTAssertGreaterThan(sample.totalBytes, 0)
        XCTAssertGreaterThan(sample.usedBytes, 0)
        XCTAssertLessThanOrEqual(sample.usedBytes, sample.totalBytes)
        XCTAssertEqual(sample.usedBytes, sample.appBytes + sample.wiredBytes + sample.compressedBytes)
        XCTAssertGreaterThanOrEqual(sample.appBytes, 0)
        XCTAssertGreaterThanOrEqual(sample.cachedFilesBytes, 0)
    }
}

// MARK: - 进程应用名

final class ProcessAppIdentifierTests: XCTestCase {

    func testTopLevelAppExtraction() {
        let app = ProcessAppIdentifier.extract(from: "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome")
        XCTAssertEqual(app?.name, "Google Chrome")
        XCTAssertEqual(app?.bundlePath, "/Applications/Google Chrome.app")
    }

    func testNestedHelperBelongsToOuterApp() {
        let path = "/Applications/Google Chrome.app/Contents/Frameworks/Google Chrome Framework.framework/Versions/1/Helpers/Google Chrome Helper.app/Contents/MacOS/Google Chrome Helper"
        XCTAssertEqual(ProcessAppIdentifier.extract(from: path)?.name, "Google Chrome", "子进程应归属最外层应用，搜索「微信」才能命中它的 helper")
    }

    func testChineseAppNameIsPreserved() {
        XCTAssertEqual(ProcessAppIdentifier.extract(from: "/Applications/微信.app/Contents/MacOS/WeChat")?.name, "微信")
    }

    func testNonAppPathsReturnNil() {
        XCTAssertNil(ProcessAppIdentifier.extract(from: "/usr/sbin/sshd"))
        XCTAssertNil(ProcessAppIdentifier.extract(from: ""))
        XCTAssertNil(ProcessAppIdentifier.extract(from: "/Users/dev/My.app.backup/tool"))
        XCTAssertEqual(ProcessAppIdentifier.extract(from: "/Applications/Foo.app")?.name, "Foo")
    }

    func testFilterSearchesAppNameAndSortsByApp() {
        let samples = [
            ProcessSample(pid: 1, name: "WeChat Helper", commandPath: "/Applications/微信.app/Contents/MacOS/WeChat Helper", appName: "微信"),
            ProcessSample(pid: 2, name: "zulu-cli"),
            ProcessSample(pid: 3, name: "Chrome Helper", commandPath: "/Applications/Chrome.app/Contents/MacOS/Chrome Helper", appName: "Alpha App"),
            ProcessSample(pid: 4, name: "beta", appName: "Beta")
        ]
        let filtered = ProcessFilter(searchText: "微信").apply(to: samples)
        XCTAssertEqual(filtered.map(\.pid), [1], "搜索应用中文名必须命中其子进程")

        // 只对 ASCII 名做排序断言：中文与拉丁文的相对顺序由系统 collation 决定，不能写死。
        let sorted = ProcessFilter(sortKey: .app, ascending: true).apply(to: samples.filter { $0.pid != 1 })
        XCTAssertEqual(sorted.map(\.pid), [3, 4, 2], "按应用列排序：Alpha App → Beta → 回退可执行名 zulu-cli")
        XCTAssertEqual(samples[1].appDisplayName, "zulu-cli", "无 .app 归属时回退可执行名")
    }

    func testPSPipelineFillsAppName() {
        let output = """
          900010     1   501 dev   3.0  2048    10:00 /Applications/SysBox.app/Contents/MacOS/SysBox
          900011     1     0 root  0.1   512    10:00 /usr/sbin/sshd
        """
        let parsed = PSOutputParser.parse(output)
        XCTAssertEqual(parsed.first(where: { $0.pid == 900010 })?.appName, "SysBox")
        XCTAssertEqual(parsed.first(where: { $0.pid == 900010 })?.appBundlePath, "/Applications/SysBox.app")
        XCTAssertNil(parsed.first(where: { $0.pid == 900011 })?.appName)
    }
}

// MARK: - 启动项友好名

final class LaunchItemDisplayNameTests: XCTestCase {

    func testAppBundleNameWins() {
        let item = LaunchItem(
            id: "userAgent|/tmp/com.acme.sync.plist",
            label: "com.acme.sync",
            plistPath: "/tmp/com.acme.sync.plist",
            scope: .userAgent,
            programPath: "/Applications/Acme Sync.app/Contents/MacOS/AcmeSync"
        )
        XCTAssertEqual(item.displayName, "Acme Sync")
    }

    func testExecutableBasenameBeforeLabel() {
        XCTAssertEqual(
            LaunchItemDisplayName.friendly(label: "com.acme.agent", programPath: "/usr/local/bin/acme-agent"),
            "acme-agent"
        )
        XCTAssertEqual(
            LaunchItemDisplayName.friendly(label: "com.acme.agent", programPath: nil, programArguments: ["/usr/libexec/acme"]),
            "acme",
            "Program 缺失时应看 ProgramArguments[0]"
        )
    }

    func testHumanizedLabelFallback() {
        XCTAssertEqual(LaunchItemDisplayName.friendly(label: "com.acme.sync.agent", programPath: nil), "Acme Sync Agent")
        XCTAssertEqual(LaunchItemDisplayName.friendly(label: "org.example.tool.a1b2c3", programPath: nil), "Example Tool", "末尾哈希段应去掉")
        XCTAssertEqual(LaunchItemDisplayName.humanizedLabel("io.foo.20240101"), "Foo")
        XCTAssertNil(LaunchItemDisplayName.humanizedLabel("a1b2c3"))
    }

    func testFinalFallbackKeepsOriginalLabel() {
        XCTAssertEqual(LaunchItemDisplayName.friendly(label: "a1b2c3", programPath: nil), "a1b2c3")
        XCTAssertEqual(LaunchItemDisplayName.friendly(label: "", programPath: ""), "")
    }

    // MARK: 解释器脚本（用户反馈：python/bash/osascript 只显示解释器名）

    func testInterpreterNameNormalization() {
        for name in ["python", "python3", "python3.11", "/usr/bin/python3", "bash", "sh", "zsh", "node", "node18", "ruby", "perl", "osascript"] {
            XCTAssertTrue(LaunchItemDisplayName.isInterpreter((name as NSString).lastPathComponent), "\(name) 应识别为解释器")
        }
        for name in ["ssh", "fish", "shasum", "node_exporter", "pythonw3", "acme-agent"] {
            XCTAssertFalse(LaunchItemDisplayName.isInterpreter(name), "\(name) 不应识别为解释器")
        }
    }

    func testPythonScriptArgumentBecomesName() {
        // 用户反馈的 bananafix.py：不能显示 python，要显示 Bananafix
        XCTAssertEqual(
            LaunchItemDisplayName.friendly(
                label: "com.wpc.bananafix",
                programPath: "/usr/bin/python3",
                programArguments: ["/usr/bin/python3", "/Users/wpc/code/deepseek-harness/scripts/bananafix.py"]
            ),
            "Bananafix"
        )
        // Program 缺失、只有 ProgramArguments 的常见写法
        XCTAssertEqual(
            LaunchItemDisplayName.friendly(
                label: "com.wpc.qilinrefresh",
                programPath: nil,
                programArguments: ["/opt/homebrew/bin/python3", "/Users/wpc/Library/bin/qilinrefresh"]
            ),
            "Qilinrefresh"
        )
        // 开关选项（-u）不能被当成「选项取值」，后面的脚本仍要认出来
        XCTAssertEqual(
            LaunchItemDisplayName.friendly(
                label: "com.acme.task",
                programPath: "/usr/bin/python3",
                programArguments: ["/usr/bin/python3", "-u", "/opt/acme/clean_cache.py"]
            ),
            "Clean Cache"
        )
    }

    func testBashAndOsascriptCases() {
        // bash + 脚本路径（下划线转空格）
        XCTAssertEqual(
            LaunchItemDisplayName.friendly(
                label: "com.wpc.xiyourefresh",
                programPath: "/bin/sh",
                programArguments: ["/bin/sh", "/Users/wpc/code/zcode/iPhone/西柚加速器/scripts/refresh_xiyou.sh"]
            ),
            "Refresh Xiyou"
        )
        // osascript + .scpt 文件
        XCTAssertEqual(
            LaunchItemDisplayName.friendly(
                label: "ai.hermes.reporter",
                programPath: "/usr/bin/osascript",
                programArguments: ["/usr/bin/osascript", "/Users/wpc/Library/Scripts/hermes_report.scpt"]
            ),
            "Hermes Report"
        )
        // osascript -l JavaScript -e "<代码>"：JavaScript 是选项值、代码不是脚本 → 回退 Label
        XCTAssertEqual(
            LaunchItemDisplayName.friendly(
                label: "ai.hermes.gateway",
                programPath: "/usr/bin/osascript",
                programArguments: ["/usr/bin/osascript", "-l", "JavaScript", "-e", "ObjC.import(\"stdlib\"); $.exit(0)"]
            ),
            "Hermes Gateway"
        )
        // sh -c "<命令串>" → 没有脚本参数 → Label
        XCTAssertEqual(
            LaunchItemDisplayName.friendly(
                label: "v2rayN-LaunchAgent",
                programPath: "/bin/sh",
                programArguments: ["/bin/sh", "-c", "if ! pgrep -x v2rayN; then open -a v2rayN; fi"]
            ),
            "V2rayN LaunchAgent"
        )
    }

    func testInterpreterWithoutScriptUsesLabelSegments() {
        XCTAssertEqual(LaunchItemDisplayName.labelDerivedName("ai.pachat.listen"), "Pachat Listen")
        XCTAssertEqual(LaunchItemDisplayName.labelDerivedName("com.wpc.qilinrefresh"), "Qilinrefresh")
        XCTAssertEqual(LaunchItemDisplayName.labelDerivedName("com.tokless.headroom.proxy"), "Headroom Proxy")
        XCTAssertEqual(LaunchItemDisplayName.labelDerivedName("ai.pachat.listen.workbuddy-token-93a0b87c"), "Workbuddy Token")
        XCTAssertNil(LaunchItemDisplayName.labelDerivedName("com.20240101"))

        // 解释器 + 无脚本参数，走 Label 语义段（而不是 python/node）
        XCTAssertEqual(
            LaunchItemDisplayName.friendly(
                label: "ai.pachat.listen",
                programPath: "/opt/homebrew/bin/node",
                programArguments: ["/opt/homebrew/bin/node"]
            ),
            "Pachat Listen"
        )
    }

    func testLabelFieldStaysRawWhileDisplayNameDerived() {
        let item = LaunchItem(
            id: "userAgent|/tmp/ai.hermes.gateway.plist",
            label: "ai.hermes.gateway",
            plistPath: "/tmp/ai.hermes.gateway.plist",
            scope: .userAgent,
            programPath: "/usr/bin/osascript",
            programArguments: ["/usr/bin/osascript", "-l", "JavaScript", "-e", "0"]
        )
        XCTAssertEqual(item.label, "ai.hermes.gateway", "label 必须保持原样（表格 Label 列/launchctl 参数用）")
        XCTAssertEqual(item.displayName, "Hermes Gateway")
    }

    func testDemoItemsGetFriendlyNames() {
        let items = DemoDataProvider.launchItems()
        XCTAssertEqual(items.first(where: { $0.label == "com.demo.sync" })?.displayName, "demo-sync")
        XCTAssertEqual(items.first(where: { $0.label == "com.old.helper" })?.displayName, "OldApp")
        XCTAssertEqual(items.first(where: { $0.label == "com.apple.demodaemon" })?.displayName, "demodaemon")
    }
}

// MARK: - 批量删除

final class LaunchItemBatchDeletionTests: XCTestCase {

    private var temporaryRoots: [URL] = []

    override func tearDown() {
        for url in temporaryRoots { try? FileManager.default.removeItem(at: url) }
        temporaryRoots.removeAll()
        super.tearDown()
    }

    private func makeTemporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("sysbox-batch-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        temporaryRoots.append(url)
        return url
    }

    private func writePlist(_ directory: URL, name: String) throws -> URL {
        let url = directory.appendingPathComponent(name)
        try Data("<?xml version=\"1.0\"?><plist version=\"1.0\"><dict/></plist>".utf8).write(to: url)
        return url
    }

    private func item(_ url: URL, scope: LaunchItemScope, label: String) -> LaunchItem {
        LaunchItem(id: "\(scope.rawValue)|\(url.path)", label: label, plistPath: url.path, scope: scope)
    }

    func testPlanSkipsProtectedScopesAndAppleLabels() {
        XCTAssertEqual(
            LaunchItemService.deletionPlan(for: LaunchItem(id: "systemAgent|x", label: "com.vendor.agent", plistPath: "/System/Library/LaunchAgents/com.vendor.agent.plist", scope: .systemAgent)),
            .skipped(reason: "系统启动项目录（/System/Library）受 SIP 保护，只读")
        )
        XCTAssertEqual(
            LaunchItemService.deletionPlan(for: LaunchItem(id: "userAgent|y", label: "com.apple.something", plistPath: NSHomeDirectory() + "/Library/LaunchAgents/com.apple.something.plist", scope: .userAgent)),
            .skipped(reason: "Apple 系统启动项（com.apple.*）不提供删除")
        )
        if case .skipped(let reason) = LaunchItemService.deletionPlan(for: LaunchItem(id: "userAgent|z", label: "bad label", plistPath: "/tmp/x.plist", scope: .userAgent)) {
            XCTAssertTrue(reason.contains("Label 不合法"), "非法 Label 必须跳过：\(reason)")
        } else {
            XCTFail("非法 Label 必须跳过")
        }
    }

    func testDeletablePathGuardRejectsUnsafeTargets() throws {
        let directory = try makeTemporaryDirectory()
        let regular = try writePlist(directory, name: "com.acme.agent.plist")
        XCTAssertNoThrow(try LaunchItemService.validatedDeletablePlistPath(regular.path, directory: directory.path))

        // 路径穿越
        XCTAssertThrowsError(try LaunchItemService.validatedDeletablePlistPath(directory.path + "/../evil.plist", directory: directory.path))
        // 非 .plist
        let text = directory.appendingPathComponent("agent.txt")
        try Data("x".utf8).write(to: text)
        XCTAssertThrowsError(try LaunchItemService.validatedDeletablePlistPath(text.path, directory: directory.path))
        // 软链
        let link = directory.appendingPathComponent("link.plist")
        try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: regular.path)
        XCTAssertThrowsError(try LaunchItemService.validatedDeletablePlistPath(link.path, directory: directory.path)) { error in
            guard case LaunchItemError.unsafePrivilegedPath(_, let reason) = error else {
                return XCTFail("软链必须被拒绝：\(error)")
            }
            XCTAssertTrue(reason.contains("不是常规文件"), reason)
        }
        // 子目录（父目录必须严格相等）
        let nested = directory.appendingPathComponent("nested", isDirectory: true)
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        let nestedPlist = try writePlist(nested, name: "com.acme.nested.plist")
        XCTAssertThrowsError(try LaunchItemService.validatedDeletablePlistPath(nestedPlist.path, directory: directory.path))
        // 缺失文件
        XCTAssertThrowsError(try LaunchItemService.validatedDeletablePlistPath(directory.appendingPathComponent("missing.plist").path, directory: directory.path))
        // 目录前缀相同但不是同一目录
        let sibling = directory.deletingLastPathComponent().appendingPathComponent(directory.lastPathComponent + "-evil", isDirectory: true)
        try FileManager.default.createDirectory(at: sibling, withIntermediateDirectories: true)
        temporaryRoots.append(sibling)
        let siblingPlist = try writePlist(sibling, name: "com.acme.agent.plist")
        XCTAssertThrowsError(try LaunchItemService.validatedDeletablePlistPath(siblingPlist.path, directory: directory.path))
    }

    func testPlanRejectsSymlinkedUserAgent() throws {
        let directory = try makeTemporaryDirectory()
        let regular = try writePlist(directory, name: "com.acme.agent.plist")
        let link = directory.appendingPathComponent("com.acme.link.plist")
        try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: regular.path)
        let directories = LaunchItemDirectories(userAgent: directory.path, globalAgent: directory.path, globalDaemon: directory.path)
        guard case .skipped(let reason) = LaunchItemService.deletionPlan(for: item(link, scope: .userAgent, label: "com.acme.link"), directories: directories) else {
            return XCTFail("软链启动项必须跳过")
        }
        XCTAssertTrue(reason.contains("不是常规文件"), reason)
    }

    func testDeleteUserAgentMovesPlistToTrash() async throws {
        let userDirectory = try makeTemporaryDirectory()
        let plist = try writePlist(userDirectory, name: "com.acme.disposable.plist")
        let directories = LaunchItemDirectories(userAgent: userDirectory.path, globalAgent: userDirectory.path, globalDaemon: userDirectory.path)
        let executor = FakeCommandExecutor { tool, arguments, _ in
            CommandResult(executable: tool.rawValue, arguments: arguments, exitCode: 0, stdout: "", stderr: "")
        }
        let service = LaunchItemService(executor: executor, directories: directories)
        let result = await service.deleteItems([item(plist, scope: .userAgent, label: "com.acme.disposable")])
        defer {
            for deletion in result.deleted { if let trashPath = deletion.trashPath { try? FileManager.default.removeItem(atPath: trashPath) } }
        }
        XCTAssertEqual(result.deleted.count, 1, "用户级启动项应移入废纸篓：\(result.items.map(\.message))")
        XCTAssertEqual(result.items.first?.status, .deleted)
        XCTAssertNotNil(result.items.first?.trashPath)
        XCTAssertFalse(FileManager.default.fileExists(atPath: plist.path), "源 plist 必须已移走")
        XCTAssertEqual(result.summary, "已删除 1 项")
        let bootout = executor.recorded.contains { $0.0 == .launchctl && $0.1.contains("bootout") }
        XCTAssertTrue(bootout, "删除前应先 bootout")
    }

    func testDeletePrivilegedItemsUseSingleAuthorizationBatch() async throws {
        let globalDirectory = try makeTemporaryDirectory()
        let agent = try writePlist(globalDirectory, name: "com.acme.daemon.plist")
        let daemon = try writePlist(globalDirectory, name: "com.acme.daemon2.plist")
        let directories = LaunchItemDirectories(userAgent: globalDirectory.path, globalAgent: globalDirectory.path, globalDaemon: globalDirectory.path)
        let recorder = PrivilegedRecordingExecutor()
        let service = LaunchItemService(executor: recorder, directories: directories)
        let result = await service.deleteItems([
            item(agent, scope: .globalAgent, label: "com.acme.daemon"),
            item(daemon, scope: .globalDaemon, label: "com.acme.daemon2")
        ])
        XCTAssertEqual(recorder.batches.count, 1, "多个系统级项必须合并为一次管理员授权")
        let commands = recorder.batches.first ?? []
        XCTAssertEqual(commands.filter { $0.tool == .mv }.count, 2)
        XCTAssertEqual(commands.filter { $0.tool == .launchctl }.count, 2)
        let domains = commands.filter { $0.tool == .launchctl }.compactMap { $0.arguments.first == "bootout" ? $0.arguments.element(at: 1) : nil }
        XCTAssertEqual(domains, ["gui/\(getuid())/com.acme.daemon", "system/com.acme.daemon2"])
        for command in commands where command.tool == .mv {
            XCTAssertEqual(command.arguments.first, "-n")
            XCTAssertTrue(command.arguments.element(at: 2)?.contains("/.Trash/") ?? false)
        }
        // 假的提权执行器不动文件：结果必须如实报告失败，而不是假装成功。
        XCTAssertEqual(result.failed.count, 2)
        XCTAssertTrue(result.failed.allSatisfy { $0.message.contains("仍在原处") })
    }

    func testDeletedAppleAndSystemItemsAreSkippedWithoutBatch() async throws {
        let directory = try makeTemporaryDirectory()
        let directories = LaunchItemDirectories(userAgent: directory.path, globalAgent: directory.path, globalDaemon: directory.path)
        let recorder = PrivilegedRecordingExecutor()
        let service = LaunchItemService(executor: recorder, directories: directories)
        let result = await service.deleteItems([
            LaunchItem(id: "systemAgent|1", label: "com.vendor.x", plistPath: "/System/Library/LaunchAgents/com.vendor.x.plist", scope: .systemAgent),
            LaunchItem(id: "userAgent|2", label: "com.apple.y", plistPath: directory.path + "/com.apple.y.plist", scope: .userAgent)
        ])
        XCTAssertEqual(result.skipped.count, 2)
        XCTAssertTrue(recorder.batches.isEmpty, "跳过项不得触发任何提权命令")
        XCTAssertEqual(result.summary, "2 项跳过")
    }

    func testPrivilegedMVCommandValidation() {
        let source = "/Library/LaunchAgents/com.acme.agent.plist"
        let destination = NSHomeDirectory() + "/.Trash/com.acme.agent 2026-12-19 213000.plist"
        XCTAssertNoThrow(try SafeProcessRunner.validatePrivileged(PrivilegedCommand(tool: .mv, arguments: ["-n", source, destination])))
        // 源必须在 /Library 启动项目录内
        XCTAssertThrowsError(try SafeProcessRunner.validatePrivileged(PrivilegedCommand(tool: .mv, arguments: ["-n", "/etc/hosts", destination])))
        XCTAssertThrowsError(try SafeProcessRunner.validatePrivileged(PrivilegedCommand(tool: .mv, arguments: ["-n", NSHomeDirectory() + "/Library/LaunchAgents/x.plist", destination])))
        XCTAssertThrowsError(try SafeProcessRunner.validatePrivileged(PrivilegedCommand(tool: .mv, arguments: ["-n", "/Library/LaunchAgents/x.txt", destination])))
        // 目标必须是本用户废纸篓
        XCTAssertThrowsError(try SafeProcessRunner.validatePrivileged(PrivilegedCommand(tool: .mv, arguments: ["-n", source, "/tmp/x.plist"])))
        // 必须带 -n（禁止覆盖）
        XCTAssertThrowsError(try SafeProcessRunner.validatePrivileged(PrivilegedCommand(tool: .mv, arguments: [source, destination])))
    }
}

// MARK: - 传感器

final class SensorServiceTests: XCTestCase {

    func testUnavailableChannelsKeepNilAndReason() {
        let raw = SensorRawReadings(temperatureError: "无法创建 IOHIDEventSystemClient", temperatureUnsupported: false, fanError: "未发现 AppleSMC 服务", fanUnsupported: true)
        let snapshot = SensorService.snapshot(from: raw)
        XCTAssertEqual(snapshot.cpuTemperature.availability, .unavailable)
        XCTAssertNil(snapshot.cpuTemperature.value, "不可用时不能有数值")
        XCTAssertEqual(snapshot.cpuTemperature.displayText, "—")
        XCTAssertTrue(snapshot.cpuTemperature.reason?.contains("IOHIDEventSystemClient") ?? false)
        XCTAssertEqual(snapshot.fanRPM.availability, .unsupported)
        XCTAssertNil(snapshot.fanRPM.value)
        XCTAssertFalse(snapshot.isAnyAvailable)
        XCTAssertNotNil(snapshot.note)
    }

    func testUnsupportedTemperatureSubsystem() {
        let raw = SensorRawReadings(temperatureError: "该 macOS 版本未导出 IOHIDEventSystemClient", temperatureUnsupported: true)
        let snapshot = SensorService.snapshot(from: raw)
        XCTAssertEqual(snapshot.cpuTemperature.availability, .unsupported)
        XCTAssertEqual(snapshot.gpuTemperature.availability, .unsupported)
        XCTAssertEqual(snapshot.batteryTemperature.availability, .unsupported)
    }

    func testAggregationPeakAndAverage() {
        let raw = SensorRawReadings(
            cpuDieTemperatures: [41.2, 57.64, 55.0],
            gpuClusterTemperatures: [44.44, 46.06],
            batteryTemperatures: [30.0, 32.0],
            fanRPMs: [1_000, 1_400],
            fanMinimumRPM: 1_350,
            fanMaximumRPM: 5_349
        )
        let snapshot = SensorService.snapshot(from: raw)
        XCTAssertEqual(snapshot.cpuTemperature.value ?? -1, 57.6, accuracy: 0.001, "CPU 取 die 峰值")
        XCTAssertEqual(snapshot.cpuTemperature.sourceCount, 3)
        XCTAssertEqual(snapshot.gpuTemperature.value ?? -1, 46.1, accuracy: 0.001, "GPU 取簇峰值")
        XCTAssertEqual(snapshot.batteryTemperature.value ?? -1, 31, accuracy: 0.001, "电池取平均")
        XCTAssertEqual(snapshot.fanRPM.value ?? -1, 1_200, accuracy: 0.001, "多风扇取平均")
        XCTAssertEqual(snapshot.fanCount, 2)
        XCTAssertEqual(snapshot.fanMinimumRPM, 1_350)
        XCTAssertTrue(snapshot.isAnyAvailable)
        XCTAssertNil(snapshot.note)
    }

    func testZeroFanIsReportedAsStoppedNotHidden() {
        let snapshot = SensorService.snapshot(from: SensorRawReadings(cpuDieTemperatures: [50], fanRPMs: [0]))
        XCTAssertTrue(snapshot.fanRPM.isAvailable, "硬件真的上报 0 时属于可用读数")
        XCTAssertEqual(snapshot.fanRPM.displayText, "停转 (0 RPM)")
    }

    func testZeroTemperatureIsNotPresentedAsReading() {
        let snapshot = SensorService.snapshot(from: SensorRawReadings(cpuDieTemperatures: [0]))
        XCTAssertEqual(snapshot.cpuTemperature.availability, .unavailable)
        XCTAssertNil(snapshot.cpuTemperature.value)
        XCTAssertEqual(snapshot.cpuTemperature.displayText, "—")
    }

    func testServiceUsesInjectedReader() {
        let raw = SensorRawReadings(cpuDieTemperatures: [55.5], gpuClusterTemperatures: [48.0], batteryTemperatures: [30.5], fanRPMs: [1_200])
        let service = SensorService(reader: { raw })
        let snapshot = service.sample()
        XCTAssertEqual(snapshot.cpuTemperature.value ?? -1, 55.5, accuracy: 0.001)
        XCTAssertEqual(snapshot.gpuTemperature.value ?? -1, 48, accuracy: 0.001)
    }

    func testSMCByteDecoding() {
        // "flt"：小端 IEEE754，0x44FA0000 = 2000.0 RPM
        XCTAssertEqual(SMCFanReader.decode(dataType: UInt32(0x666C_7400), bytes: [0x00, 0x00, 0xFA, 0x44]) ?? -1, 2000, accuracy: 0.001)
        // "fpe2"：大端 14.4 定点，0x1E00 / 4 = 1920
        XCTAssertEqual(SMCFanReader.decode(dataType: UInt32(0x6670_6532), bytes: [0x1E, 0x00]) ?? -1, 1920, accuracy: 0.001)
        XCTAssertEqual(SMCFanReader.decode(dataType: UInt32(0x7569_3136), bytes: [0x04, 0xB0]) ?? -1, 1200, accuracy: 0.001)
        XCTAssertNil(SMCFanReader.decode(dataType: UInt32(0x7A7A_7A7A), bytes: [1, 2, 3, 4]), "未知类型不得猜值")
        XCTAssertEqual(SMCFanReader.fourCCString(UInt32(0x4630_4163)), "F0Ac")
    }

    func testHardwareSnapshotNeverFakesValues() {
        let snapshot = SensorService.snapshot(from: SensorService.readHardware())
        for reading in [snapshot.cpuTemperature, snapshot.gpuTemperature, snapshot.batteryTemperature] {
            if let value = reading.value {
                XCTAssertGreaterThan(value, 0, "温度读数必须为正")
                XCTAssertLessThan(value, 150, "温度读数必须可信：\(value)")
                XCTAssertEqual(reading.availability, .available)
            } else {
                XCTAssertFalse(reading.isAvailable)
                XCTAssertFalse(reading.reason?.isEmpty ?? true, "不可用必须带原因")
                XCTAssertEqual(reading.displayText, "—")
            }
        }
        if let rpm = snapshot.fanRPM.value {
            XCTAssertGreaterThanOrEqual(rpm, 0)
            XCTAssertLessThan(rpm, 20_000)
        } else {
            XCTAssertFalse(snapshot.fanRPM.reason?.isEmpty ?? true)
        }
    }
}

// MARK: - Store 发布

@MainActor
final class SystemMetricsStoreTests: XCTestCase {

    private func makeDefaults() -> UserDefaults {
        let name = "sysbox.metrics.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    private func makeStore(sensorService: SensorService = SensorService()) -> ToolboxStore {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("sysbox-metrics-\(UUID().uuidString)", isDirectory: true)
        return ToolboxStore(
            settingsStore: SettingsStore(defaults: makeDefaults()),
            auditLogger: AuditLogger(fileURL: nil, maxEntries: 20),
            executor: FakeCommandExecutor { tool, arguments, _ in
                CommandResult(executable: tool.rawValue, arguments: arguments, exitCode: 0, stdout: "", stderr: "")
            },
            proxyRepository: ProxyRepository(directory: directory),
            sensorService: sensorService,
            startProxyMonitor: false
        )
    }

    func testStorePublishesSystemCPUAndMemory() async throws {
        let store = makeStore()
        store.refreshSystemCPU()
        XCTAssertNil(store.systemCPUPercent, "第一次只建立基线")
        // 内核 tick 约 1 s 粒度：最多重试 3 s，避免窗口内 tick 未推进导致的偶发 nil。
        for _ in 0..<12 where store.systemCPUPercent == nil {
            try await Task.sleep(nanoseconds: 250_000_000)
            store.refreshSystemCPU()
        }
        let percent = try XCTUnwrap(store.systemCPUPercent, "多次采样后必须发布整机 CPU")
        XCTAssertGreaterThanOrEqual(percent, 0)
        XCTAssertLessThanOrEqual(percent, 100)
        XCTAssertNotNil(store.systemCPUSampledAt)

        store.refreshSystemMemory()
        let memory = try XCTUnwrap(store.systemMemory)
        XCTAssertGreaterThan(memory.usedBytes, 0)
        XCTAssertEqual(store.systemMemoryUsedBytes, memory.usedBytes)
        XCTAssertEqual(store.systemMemoryTotalBytes, memory.totalBytes)
    }

    func testStoreUsesInjectedSensorService() async {
        let service = SensorService(reader: {
            SensorRawReadings(cpuDieTemperatures: [52.5], gpuClusterTemperatures: [45.0], batteryTemperatures: [30.0], fanRPMs: [1_300])
        })
        let store = makeStore(sensorService: service)
        XCTAssertEqual(store.sensors.cpuTemperature.availability, .unavailable, "采样前必须是明确的未采样状态，而不是 0")
        await store.refreshSensors()
        XCTAssertEqual(store.sensors.cpuTemperature.value ?? -1, 52.5, accuracy: 0.001)
        XCTAssertEqual(store.sensors.fanRPM.displayText, "1300 RPM")
    }

    func testDemoModeProvidesSyntheticMetrics() async {
        let store = makeStore()
        store.setDemoMode(true)
        XCTAssertEqual(store.systemCPUPercent ?? -1, 11.2, accuracy: 0.001)
        XCTAssertNotNil(store.systemMemory)
        XCTAssertTrue(store.sensors.isAnyAvailable)
        store.setDemoMode(false)
        XCTAssertNil(store.systemCPUPercent)
        XCTAssertNil(store.systemMemory)
        XCTAssertFalse(store.sensors.isAnyAvailable)
    }

    func testDeleteAllOrphanedWithoutCandidatesIsReportedAsBlocked() async {
        let store = makeStore()
        let result = await store.deleteAllOrphaned(confirmed: true)
        XCTAssertTrue(result.isBlocked)
        XCTAssertTrue(result.summary.contains("失效启动项"))
    }
}

// MARK: - 提权批次记录器

/// 只记录 `runPrivilegedBatch` 的假执行器：用于验证「一次授权」与命令形状，不会真的移动文件。
final class PrivilegedRecordingExecutor: SystemCommandExecuting, @unchecked Sendable {
    private(set) var batches: [[PrivilegedCommand]] = []
    private let lock = NSLock()

    func run(_ tool: SystemTool, arguments: [String], timeout: TimeInterval) async throws -> CommandResult {
        CommandResult(executable: tool.rawValue, arguments: arguments, exitCode: 0, stdout: "", stderr: "")
    }

    func runPrivileged(_ tool: SystemTool, arguments: [String], timeout: TimeInterval) async throws -> CommandResult {
        try await runPrivilegedBatch([PrivilegedCommand(tool: tool, arguments: arguments)], timeout: timeout)
    }

    func runPrivilegedBatch(_ commands: [PrivilegedCommand], timeout: TimeInterval) async throws -> CommandResult {
        lock.withLock { batches.append(commands) }
        return CommandResult(executable: "fake-privileged", arguments: [], exitCode: 0, stdout: "", stderr: "")
    }
}

private extension Array {
    func element(at index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
