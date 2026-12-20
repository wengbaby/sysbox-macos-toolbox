import XCTest
@testable import MacToolboxCore

@MainActor
final class SettingsStoreTests: XCTestCase {

    private func makeDefaults() -> UserDefaults {
        let name = "sysbox.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    func testSettingsRoundTripAndNormalization() {
        let defaults = makeDefaults()
        let store = SettingsStore(defaults: defaults)
        XCTAssertEqual(store.settings.refreshInterval, 2.0)
        XCTAssertEqual(store.settings.theme, .system)
        XCTAssertFalse(store.settings.demoMode)

        store.update { settings in
            settings.refreshInterval = 5.0
            settings.theme = .dark
            settings.demoMode = true
            settings.temperatureUnit = .fahrenheit
        }
        let reloaded = SettingsStore(defaults: defaults)
        XCTAssertEqual(reloaded.settings.refreshInterval, 5.0)
        XCTAssertEqual(reloaded.settings.theme, .dark)
        XCTAssertTrue(reloaded.settings.demoMode)
        XCTAssertEqual(reloaded.settings.temperatureUnit, .fahrenheit)

        store.update { $0.refreshInterval = 100 }
        XCTAssertEqual(store.settings.refreshInterval, 30.0, "刷新间隔被归一化到上限")
        store.update { $0.refreshInterval = 0.01 }
        XCTAssertEqual(store.settings.refreshInterval, 0.5, "刷新间隔被归一化到下限")

        store.reset()
        XCTAssertEqual(store.settings, AppSettings())
    }

    func testDecodeToleratesMissingFields() throws {
        let legacy = "{\"refreshInterval\":4.0}".data(using: .utf8)!
        let decoded = try JSONDecoder().decode(AppSettings.self, from: legacy)
        XCTAssertEqual(decoded.refreshInterval, 4.0)
        XCTAssertEqual(decoded.theme, .system)
        XCTAssertEqual(decoded.sleepInhibitMinutes, 60)
    }

    /// 旧配置里已删除的三个死键不得让解码失败（AU-08 向前兼容）。
    func testDecodeIgnoresRemovedLegacyKeys() throws {
        let legacy = "{\"refreshInterval\":4.0,\"menuBarShowCPU\":true,\"menuBarShowThroughput\":true,\"historyRetentionDays\":30}".data(using: .utf8)!
        let decoded = try JSONDecoder().decode(AppSettings.self, from: legacy)
        XCTAssertEqual(decoded.refreshInterval, 4.0)
        XCTAssertEqual(decoded, AppSettings(refreshInterval: 4.0))
    }
}

@MainActor
final class AuditLoggerTests: XCTestCase {

    func testLogPersistReloadClearAndSanitize() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("sysbox-audit-\(UUID().uuidString)", isDirectory: true)
        let fileURL = dir.appendingPathComponent("audit.jsonl")
        defer { try? FileManager.default.removeItem(at: dir) }

        let logger = AuditLogger(fileURL: fileURL, maxEntries: 3)
        logger.log(module: "D3 代理", action: "应用代理配置", target: "Wi-Fi", result: .success, rollbackState: .rollbackAvailable, privilegeLevel: .L2, authorizationMethod: .systemAuthorizationDialog, detail: "line1\nline2")
        logger.log(module: "D3 代理", action: "回滚代理快照", target: "Wi-Fi", result: .rolledBack, rollbackState: .rolledBack, privilegeLevel: .L2, authorizationMethod: .systemAuthorizationDialog)
        logger.log(module: "D2 进程", action: "终止进程", target: "node（PID 123）", result: .cancelled, privilegeLevel: .L1, authorizationMethod: .degradedNotExecuted)
        XCTAssertEqual(logger.entries.count, 3)
        XCTAssertEqual(logger.entries[0].detail, "line1line2", "控制字符被清理")

        let reloaded = AuditLogger(fileURL: fileURL, maxEntries: 3)
        XCTAssertEqual(reloaded.entries.count, 3)
        XCTAssertEqual(reloaded.entries[1].result, .rolledBack)
        XCTAssertEqual(reloaded.entries[1].rollbackState, .rolledBack)

        let markdown = reloaded.exportMarkdown()
        XCTAssertTrue(markdown.contains("| 时间 | 模块 | 动作 | 目标对象 | 结果 | 回滚状态 | 权限 | 授权方式 | 详情 |"))
        XCTAssertTrue(markdown.contains("应用代理配置"))
        XCTAssertTrue(markdown.contains("已回滚"))

        // 上限裁剪
        reloaded.log(module: "D6 快捷工具", action: "刷新 DNS 缓存", target: "mDNSResponder", result: .success, privilegeLevel: .L2, authorizationMethod: .systemAuthorizationDialog)
        XCTAssertEqual(reloaded.entries.count, 3)
        XCTAssertEqual(reloaded.entries.last?.action, "刷新 DNS 缓存")
        let again = AuditLogger(fileURL: fileURL, maxEntries: 3)
        XCTAssertEqual(again.entries.count, 3)
        XCTAssertEqual(again.entries.first?.action, "回滚代理快照")

        reloaded.clear()
        XCTAssertTrue(reloaded.entries.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: fileURL.path))
    }

    func testAuditLoggerRejectsSymlinkTarget() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("sysbox-audit-link-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let target = dir.appendingPathComponent("target.jsonl")
        let link = dir.appendingPathComponent("audit.jsonl")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
        let logger = AuditLogger(fileURL: link, maxEntries: 10)
        logger.log(module: "D2 进程", action: "终止进程", target: "x", result: .success, privilegeLevel: .L1, authorizationMethod: .systemAuthorizationDialog)
        XCTAssertFalse(FileManager.default.fileExists(atPath: target.path), "不得跟随符号链接写目标文件")
        XCTAssertNotNil(logger.lastWriteError)
    }

    func testMemoryOnlyLogger() {
        let logger = AuditLogger(fileURL: nil, maxEntries: 10)
        logger.log(module: "D1 启动项", action: "注册登录项", target: "com.sysbox.mactoolbox", result: .success, privilegeLevel: .L1, authorizationMethod: .userPreconfirmation)
        XCTAssertEqual(logger.entries.count, 1)
        logger.clear()
        XCTAssertTrue(logger.entries.isEmpty)
    }
}

struct ThrowingExecutor: SystemCommandExecuting {
    func run(_ tool: SystemTool, arguments: [String], timeout: TimeInterval) async throws -> CommandResult {
        throw CommandError.launchFailed("测试替身：不执行命令")
    }
    func runPrivileged(_ tool: SystemTool, arguments: [String], timeout: TimeInterval) async throws -> CommandResult {
        throw CommandError.authorizationFailed("测试替身：不执行提权命令")
    }
    func runPrivilegedBatch(_ commands: [PrivilegedCommand], timeout: TimeInterval) async throws -> CommandResult {
        throw CommandError.authorizationFailed("测试替身：不执行提权命令")
    }
}

@MainActor
final class ToolboxStoreTests: XCTestCase {

    private func makeStore(demo: Bool, executor: any SystemCommandExecuting = ThrowingExecutor()) -> ToolboxStore {
        let name = "sysbox.store.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        let settingsStore = SettingsStore(defaults: defaults)
        settingsStore.update { $0.demoMode = demo }
        let audit = AuditLogger(fileURL: nil, maxEntries: 50)
        let repo = ProxyRepository(directory: FileManager.default.temporaryDirectory.appendingPathComponent("sysbox-store-\(UUID().uuidString)", isDirectory: true))
        return ToolboxStore(settingsStore: settingsStore, auditLogger: audit, executor: executor, proxyRepository: repo, startProxyMonitor: false)
    }

    func testDemoModeLoadsSampleDataAndFiltering() async {
        let store = makeStore(demo: true)
        XCTAssertTrue(store.isDemoMode)
        XCTAssertFalse(store.processes.isEmpty)
        XCTAssertFalse(store.visibleProcesses.isEmpty)
        XCTAssertEqual(store.visibleProcesses.first?.name, "Docker Desktop", "默认按应用名 A→Z")
        XCTAssertFalse(store.launchItems.isEmpty)
        XCTAssertFalse(store.proxyServices.isEmpty)
        XCTAssertTrue(store.wifi.isAvailable)
        XCTAssertFalse(store.interfaces.isEmpty)
        XCTAssertNotNil(store.systemInfo)
        XCTAssertNotNil(store.battery)
        XCTAssertFalse(store.diskVolumes.isEmpty)

        store.processSearchText = "node"
        XCTAssertEqual(store.visibleProcesses.map { $0.name }, ["node"])
        store.processSearchText = ""
        store.processSort = .pid
        store.processSortAscending = true
        XCTAssertEqual(store.visibleProcesses.first?.pid, 1001)
        store.processSort = .name
        store.processSortAscending = true
        XCTAssertEqual(store.visibleProcesses.first?.name, "Docker Desktop")
        store.processOnlyOwned = true
        XCTAssertFalse(store.visibleProcesses.contains(where: { $0.user == "root" }))

        // 演示模式下不执行真实系统写操作
        store.processOnlyOwned = false
        let result = await store.terminateProcess(store.processes[0], force: false, confirmed: true)
        XCTAssertFalse(result.success)
        XCTAssertTrue(result.message.contains("演示模式"))
        let proxyResult = await store.applyProxy(ProxyConfiguration(http: ProxyEndpoint(enabled: true, host: "127.0.0.1", port: 8888)), to: ["Wi-Fi"], confirmed: true)
        XCTAssertFalse(proxyResult.success)

        store.setDemoMode(false)
        XCTAssertFalse(store.isDemoMode)
        XCTAssertTrue(store.processes.isEmpty)
    }

    func testDemoQuickActionsAndMemoryPressureAreReadOnly() async {
        let store = makeStore(demo: true)
        let action = await store.performQuickAction(.flushDNSCache)
        XCTAssertFalse(action.success)
        let infoAction = await store.performQuickAction(.showMemoryPressure)
        XCTAssertFalse(infoAction.success)
        await store.scanWiFi()
        XCTAssertFalse(store.wifi.networks.isEmpty)
        await store.refreshPerProcessNetwork()
        XCTAssertTrue(store.perProcessNetwork.isAvailable)
        XCTAssertFalse(store.processNetworkRates.isEmpty)
    }

    func testFailureDegradationWithThrowingExecutor() async {
        let store = makeStore(demo: false)
        await store.refreshProcesses()
        XCTAssertTrue(store.processes.isEmpty)
        XCTAssertNotNil(store.errorMessage, "ps 失败必须给出错误状态而非假数据")

        await store.refreshLaunchItems()
        XCTAssertTrue(store.launchItemsLoaded)
        // launchctl 不可用时仍能降级展示 plist 元数据；运行状态合并为空 → 至少标为 notLoaded / unknown 而非崩溃
        XCTAssertTrue(store.launchItems.allSatisfy { $0.state != .running }, "launchctl 失败时不得虚报运行中")

        await store.refreshProxy()
        XCTAssertTrue(store.proxyLoaded)
        XCTAssertNotNil(store.lastProxyError)

        await store.refreshNetwork()
        // 接口读取走 getifaddrs，不依赖外部命令，应始终可用
        XCTAssertFalse(store.interfaces.isEmpty)
        XCTAssertTrue(store.dnsResolvers.isEmpty)

        await store.refreshPerProcessNetwork()
        guard case .unavailable = store.perProcessNetwork else {
            return XCTFail("nettop 不可用时应显式标注 unavailable")
        }
        XCTAssertNil(store.processNetworkRates.first?.value)

        // 非演示模式下未确认的操作被拒绝
        let sample = ProcessSample(pid: 424242, name: "nonexistent", user: "dev", uid: 501, isOwnedByCurrentUser: true)
        let unconfirmed = await store.terminateProcess(sample, force: false, confirmed: false)
        XCTAssertFalse(unconfirmed.success)
        XCTAssertTrue(unconfirmed.message.contains("确认"))
    }

    func testSettingsPersistenceIsReflectedByStore() async {
        let store = makeStore(demo: true)
        store.settingsStore.update { $0.refreshInterval = 3.5 }
        XCTAssertEqual(store.settings.refreshInterval, 3.5)
        await store.refreshAll() // 演示模式：reload demo
        XCTAssertFalse(store.processes.isEmpty)
    }

    /// 只读真实系统冒烟：不执行任何写操作，验证核心层能在本机取到真实数据。
    func testLiveReadOnlyRefreshOnThisMac() async {
        let name = "sysbox.live.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        let store = ToolboxStore(
            settingsStore: SettingsStore(defaults: defaults),
            auditLogger: AuditLogger(fileURL: nil, maxEntries: 10),
            executor: SafeProcessRunner.shared,
            proxyRepository: ProxyRepository(directory: FileManager.default.temporaryDirectory.appendingPathComponent("sysbox-live-\(UUID().uuidString)", isDirectory: true)),
            startProxyMonitor: false
        )
        XCTAssertFalse(store.isDemoMode)
        await store.refreshProcesses()
        XCTAssertFalse(store.processes.isEmpty, "应采集到真实进程")
        XCTAssertTrue(store.processes.contains(where: { $0.pid == getpid() }))

        await store.refreshThroughput()
        try? await Task.sleep(nanoseconds: 250_000_000)
        await store.refreshThroughput()
        XCTAssertGreaterThanOrEqual(store.throughputHistory.count, 2)
        XCTAssertGreaterThan(store.latestThroughput.totalRxBytes + store.latestThroughput.totalTxBytes, 0, "真实接口累计流量应大于 0")

        await store.refreshWiFi()
        XCTAssertTrue(store.wifi.isAvailable, "本机 Wi-Fi 接口应可用")
        XCTAssertNotNil(store.wifi.current?.rssi, "RSSI 在无定位权限时仍可读")

        await store.refreshNetwork()
        XCTAssertFalse(store.interfaces.isEmpty)
        XCTAssertNotNil(store.defaultRoute, "应能读取默认路由")
        XCTAssertFalse(store.dnsResolvers.isEmpty, "应能读取 DNS resolver")

        await store.refreshSystem()
        XCTAssertNotNil(store.systemInfo)
        XCTAssertFalse(store.diskVolumes.isEmpty)
        await store.refreshPermissions()
        XCTAssertNotNil(store.permissions.updatedAt)

        await store.refreshLaunchItems()
        XCTAssertTrue(store.launchItemsLoaded)
        XCTAssertFalse(store.launchItems.isEmpty, "应枚举到启动项")

        await store.refreshProxy()
        XCTAssertTrue(store.proxyLoaded)
        if let error = store.lastProxyError {
            XCTFail("读取系统代理失败：\(error)")
        }
        XCTAssertFalse(store.proxyServices.isEmpty, "应列出网络服务")
    }
}
