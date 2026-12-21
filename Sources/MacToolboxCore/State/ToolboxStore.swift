import Foundation
import Combine
import AppKit

/// 核心层统一状态模型：SwiftUI 直接 `@StateObject var store = ToolboxStore.shared` 使用。
/// 所有系统写入动作均通过显式方法触发，并写入本地审计日志。
@MainActor
public final class ToolboxStore: ObservableObject {
    public static let shared = ToolboxStore()

    // MARK: 依赖

    public let settingsStore: SettingsStore
    public let auditLogger: AuditLogger
    let launchService: LaunchItemService
    let processSampler: ProcessSampler
    let processController: ProcessController
    let perProcessNetworkService: PerProcessNetworkService
    let proxyService: ProxyService
    let wifiService: WiFiService
    let networkService: NetworkInfoService
    let connectivityService: ConnectivityService
    let networkRepairService: NetworkRepairService
    /// ND-01 六层体检（诊断页与修复后复测共用同一实例）。
    let diagnosticsService: NetworkDiagnosticsService
    /// ND-03 双通道出口的 HTTP 接缝：直连（显式禁代理）与当前通道（跟随系统代理）。
    let publicIPDirectFetcher: DiagnosticHTTP.Fetcher?
    let publicIPProxiedFetcher: DiagnosticHTTP.Fetcher?
    let systemToolsService: SystemToolsService
    let quickActionService: QuickActionService
    let systemCPUReader: SystemCPUReader
    let systemMemoryReader: SystemMemoryReader
    let sensorService: SensorService
    let executor: any SystemCommandExecuting
    private var proxyMonitor: ProxyChangeMonitor?
    private var refreshTask: Task<Void, Never>?
    private var throughputTracker = ThroughputTracker()
    private var perProcessNetworkBusy = false
    private var refreshInFlight = false
    private var processRefreshInFlight = false
    private var throughputRefreshInFlight = false
    private var wifiRefreshInFlight = false
    /// Wi-Fi 页可见时才做周期刷新：CoreWLAN 读取是同步 XPC，隐藏页时不打扰（其余页面 8s 采样应 0 次）。
    private var wifiRefreshEnabled = false
    private var periodicTick = 0
    private var lastSensorRefreshAt: Date?
    /// 传感器采样间隔（HID 读取约 30–90 ms，放在后台任务里，5 s 一次足够）。
    static let sensorRefreshInterval: TimeInterval = 5

    // MARK: 2s tick 发布去重（t9 / R2）

    /// 最近一次真正写入 `@Published` 的摘要/CPU/内存。
    /// 2 s tick 每次都会重建这些值，但采样时刻与显示精度以下的抖动不构成「画面变化」。
    private var publishedProcessSummary: ProcessSummary?
    private var publishedSystemCPUPercent: Double?
    private var publishedSystemMemory: SystemMemorySample?
    /// 本 tick 是否发布过数据：只有发表过才推进 `lastRefreshAt`，空闲 tick 保持 0 次 objectWillChange。
    private var didPublishDuringTick = false
    var lastKnownProxyConfigurations: [String: ProxyConfiguration] = [:]
    /// 代理变更嵌套计数：Bool 在并发写入时会被提前清掉，导致 ProxyChangeMonitor 把自家写入
    /// 误报为「外部变更」并触发并发写。计数保证只有最外层结束才算真正结束。
    private var proxyMutationDepth = 0
    var isApplyingProxy: Bool { proxyMutationDepth > 0 }

    func beginProxyMutation() { proxyMutationDepth += 1 }

    func endProxyMutation() { proxyMutationDepth = max(0, proxyMutationDepth - 1) }

    // MARK: 全局状态

    @Published public internal(set) var isRefreshing = false
    @Published public internal(set) var lastRefreshAt: Date?
    @Published public internal(set) var isDemoMode = false
    @Published public internal(set) var errorMessage: String?
    @Published public var toast: ToastMessage?

    // MARK: 进程

    @Published public internal(set) var processes: [ProcessSample] = []
    @Published public var processSearchText: String = ""
    /// 进程页默认按应用名排序（用户要求）：同应用子进程相邻，A→Z。
    @Published public var processSort: ProcessSortKey = .app
    @Published public var processSortAscending: Bool = true
    @Published public var processUserFilter: String? = nil
    @Published public var processOnlyOwned: Bool = false
    @Published public var processArchitectureFilter: ProcessArchitecture? = nil
    @Published public var cpuBasis: CPUBasis = .perCore
    @Published public internal(set) var suspendedPIDs: Set<Int32> = []
    /// 采样模式：前台按设置间隔；后台 10–30 s 降频；暂停时不采样（D-01）。
    @Published public internal(set) var samplingMode: SamplingMode = .foreground
    /// 轻量进程摘要（总览/菜单栏用），即使进程页不可见也会更新。
    @Published public internal(set) var processSummary: ProcessSummary = .empty
    /// 进程页可见时才发布完整 `processes` 数组，避免每 2 s 全量重发布触发 SwiftUI 布局风暴（D-01）。
    @Published public internal(set) var isProcessListPublishingEnabled: Bool = true
    private var latestProcesses: [ProcessSample] = []
    /// 滚动/缩放期间暂停全量进程发布，避免 2 s tick 撞帧；结束后补发最新快照。
    private var isProcessPublishingPaused = false
    /// 滚动/缩放期间暂停吞吐/图表发布；结束补发最新样本（防止网络页 2s 图表撞帧）。
    private var isThroughputPublishingPaused = false
    private var pendingThroughput: ThroughputSample?

    /// 实时过滤 + 排序后的进程列表（供 SwiftUI Table 直接使用）。
    public var visibleProcesses: [ProcessSample] {
        ProcessFilter(
            searchText: processSearchText,
            sortKey: processSort,
            ascending: processSortAscending,
            user: processUserFilter,
            onlyOwnedByCurrentUser: processOnlyOwned,
            architecture: processArchitectureFilter
        ).apply(to: processes)
    }

    /// 当前采样模式对应的实际间隔（暂停时为 nil）。
    public var effectiveRefreshInterval: TimeInterval? {
        samplingMode.interval(foregroundInterval: settingsStore.settings.refreshInterval)
    }

    /// 采样状态展示文案（侧栏/状态栏可直接使用）。
    public var samplingIntervalDescription: String {
        guard let interval = effectiveRefreshInterval else { return "已暂停" }
        return "\(samplingMode.displayName) · \(String(format: "%.1f", interval))s"
    }

    /// 用于 CPU 整机归一化口径。
    public var logicalCPUCount: Int {
        systemInfo?.logicalCPUCount ?? ProcessInfo.processInfo.processorCount
    }

    public var processUsers: [String] {
        Array(Set(processes.map { $0.user })).sorted()
    }

    // MARK: 系统吞吐

    @Published public internal(set) var throughputHistory: [ThroughputSample] = []
    @Published public internal(set) var latestThroughput: ThroughputSample = .zero
    @Published public internal(set) var perProcessNetwork: PerProcessNetworkState = .unavailable(reason: "尚未采样（点击按进程网速刷新）")

    // MARK: 启动项

    @Published public internal(set) var launchItems: [LaunchItem] = []
    @Published public internal(set) var loginItemStatus: LoginItemRegistrationState = .unknown
    @Published public internal(set) var launchItemsError: String?
    @Published public internal(set) var launchItemsLoaded = false

    // MARK: 代理

    @Published public internal(set) var proxyServices: [NetworkService] = []
    @Published public internal(set) var proxyConfigurations: [String: ProxyConfiguration] = [:]
    @Published public internal(set) var proxyProfiles: [ProxyProfile] = []
    @Published public internal(set) var proxySnapshots: [ProxySnapshot] = []
    @Published public internal(set) var externalProxyChange: ExternalProxyChange?
    @Published public internal(set) var lastProxyError: String?
    @Published public internal(set) var proxyLoaded = false

    // MARK: Wi-Fi

    @Published public internal(set) var wifi: WiFiSnapshot = .placeholder
    @Published public internal(set) var isScanningWiFi = false

    // MARK: 网络

    @Published public internal(set) var interfaces: [NetworkInterfaceInfo] = []
    @Published public internal(set) var defaultRoute: DefaultRouteInfo?
    @Published public internal(set) var routes: [RouteEntry] = []
    @Published public internal(set) var dnsResolvers: [DNSResolverInfo] = []
    @Published public internal(set) var dnsServiceServers: [String: [String]] = [:]
    @Published public internal(set) var connectivityResults: [ConnectivityResult] = []
    @Published public internal(set) var publicIP: PublicIPState = .idle
    /// 直连出口 vs 当前通道出口（`nil` = 尚未查询，仅手动触发）。
    @Published public internal(set) var publicIPChannels: PublicIPChannels?
    @Published public internal(set) var isTestingConnectivity = false
    /// 连通性测试轮次号：取消后旧任务的结果与收尾都作废（`ToolboxStore+Actions` 读写）。
    var connectivityRunToken = 0

    // MARK: ND-01 六层体检（仅手动触发：无后台常驻、无定时器）

    /// 最近一次体检报告；`nil` = 尚未体检。
    @Published public internal(set) var networkHealth: NetworkHealthReport?
    @Published public internal(set) var isCheckingNetworkHealth = false
    /// 体检失败原因（用户主动取消不算失败，不写这里）。
    @Published public internal(set) var networkHealthError: String?
    /// 进行中的体检任务：`cancelNetworkHealth()` 直接取消它。
    var networkHealthTask: Task<Void, Never>?
    var networkHealthRunToken = 0

    @Published public internal(set) var networkLoaded = false

    // MARK: 系统工具

    @Published public internal(set) var diskVolumes: [DiskVolumeInfo] = []
    @Published public internal(set) var battery: BatteryInfo?
    @Published public internal(set) var systemInfo: SystemInfo?
    @Published public internal(set) var portBindings: [PortBinding] = []
    @Published public internal(set) var memoryPressure: MemoryPressureInfo?
    @Published public internal(set) var permissions: PermissionSnapshot = PermissionSnapshot()
    @Published public internal(set) var systemLoaded = false

    // MARK: 系统级 CPU / 内存 / 传感器（总览与菜单栏的唯一数据源）

    /// 整机 CPU 占用率（0–100，内核 tick 差分口径）。尚未完成两次采样时为 nil。
    @Published public internal(set) var systemCPUPercent: Double?
    @Published public internal(set) var systemCPUSampledAt: Date?
    /// 系统物理内存（active + wired + compressor）。nil 表示尚未采样成功。
    @Published public internal(set) var systemMemory: SystemMemorySample?
    /// 内存采样健康（连续失败计数）。保留上一帧，3 次后 UI 显示「采样异常」胶囊。
    @Published public internal(set) var memorySampleHealth = MemorySampleHealth()
    @Published public internal(set) var sensors: SensorSnapshot = .unavailable(reason: "尚未采样")

    public var systemMemoryUsedBytes: Int64? { systemMemory?.usedBytes }

    public var systemMemoryTotalBytes: Int64 {
        systemMemory?.totalBytes ?? Int64(systemInfo?.memoryBytes ?? ProcessInfo.processInfo.physicalMemory)
    }

    // MARK: 便捷只读

    public var settings: AppSettings { settingsStore.settings }
    public var displayedInterfaces: [NetworkInterfaceInfo] {
        settingsStore.settings.showInternalInterfaces ? interfaces : interfaces.filter { !$0.isInternal }
    }
    public var sleepInhibitState: SleepInhibitState { quickActionService.sleepInhibitState }
    public var hiddenFilesShown: Bool { quickActionService.hiddenFilesShown }
    public var auditEntries: [AuditEntry] { auditLogger.entries }

    /// 每进程网络速率表（不可用时为空字典）。
    public var processNetworkRates: [Int32: ProcessNetworkRate] {
        var map: [Int32: ProcessNetworkRate] = [:]
        for rate in perProcessNetwork.samples { map[rate.pid] = rate }
        return map
    }

    // MARK: 初始化

    public init(
        settingsStore: SettingsStore? = nil,
        auditLogger: AuditLogger? = nil,
        executor: any SystemCommandExecuting = SafeProcessRunner.shared,
        proxyRepository: ProxyRepository = ProxyRepository(),
        systemCPUReader: SystemCPUReader = SystemCPUReader(),
        systemMemoryReader: SystemMemoryReader = SystemMemoryReader(),
        sensorService: SensorService = SensorService(),
        connectivityFetcher: DiagnosticHTTP.Fetcher? = nil,
        diagnosticsDirectFetcher: DiagnosticHTTP.Fetcher? = nil,
        startProxyMonitor: Bool = true
    ) {
        let resolvedSettings = settingsStore ?? SettingsStore.shared
        self.settingsStore = resolvedSettings
        self.auditLogger = auditLogger ?? AuditLogger()
        self.executor = executor
        let sampler = ProcessSampler(executor: executor)
        self.processSampler = sampler
        self.processController = ProcessController(executor: executor, sampler: sampler)
        self.launchService = LaunchItemService(executor: executor)
        self.perProcessNetworkService = PerProcessNetworkService(executor: executor)
        let proxy = ProxyService(executor: executor, repository: proxyRepository)
        self.proxyService = proxy
        self.wifiService = WiFiService()
        let network = NetworkInfoService(executor: executor)
        self.networkService = network
        // `connectivityFetcher` 只是测试接缝：HTTPS 探测注入假 fetcher 才能确定性地测并发与取消。
        self.connectivityService = ConnectivityService(networkInfoService: network, fetcher: connectivityFetcher)
        let diagnostics = NetworkDiagnosticsService(
            executor: executor,
            fetcher: connectivityFetcher,
            directFetcher: diagnosticsDirectFetcher
        )
        self.diagnosticsService = diagnostics
        self.publicIPDirectFetcher = diagnosticsDirectFetcher
        self.publicIPProxiedFetcher = connectivityFetcher
        // 修复后复测走 ND-01 的 6 层体检（PRD NR-02 步骤 4；同一套层定义与判定）。
        self.networkRepairService = NetworkRepairService(
            executor: executor,
            repository: proxyRepository,
            proxy: proxy,
            network: network,
            diagnoser: diagnostics
        )
        self.systemToolsService = SystemToolsService(executor: executor)
        self.quickActionService = QuickActionService(executor: executor, network: network)
        self.systemCPUReader = systemCPUReader
        self.systemMemoryReader = systemMemoryReader
        self.sensorService = sensorService
        self.isDemoMode = resolvedSettings.settings.demoMode
        self.proxyProfiles = proxy.loadProfiles()
        self.proxySnapshots = proxy.loadSnapshots()
        self.permissions = PermissionSnapshot(locationAuthorization: wifiService.authorizationStatus)
        if startProxyMonitor {
            self.proxyMonitor = ProxyChangeMonitor { [weak self] in
                Task { @MainActor [weak self] in
                    self?.handleProxyStateNotification()
                }
            }
            self.proxyMonitor?.start()
        }
        if self.isDemoMode {
            loadDemoData()
        }
    }

    deinit {
        refreshTask?.cancel()
        proxyMonitor?.stop()
    }

    // MARK: 自动刷新

    /// 启动后台自动刷新（默认按设置间隔刷新进程与系统吞吐；Wi-Fi 当前状态每 5 个周期刷新一次）。
    public func startAutoRefresh() {
        guard refreshTask == nil else { return }
        refreshTask = Task { [weak self] in
            await self?.autoRefreshLoop()
        }
    }

    public func stopAutoRefresh() {
        refreshTask?.cancel()
        refreshTask = nil
    }

    private func autoRefreshLoop() async {
        while !Task.isCancelled {
            let settings = settingsStore.settings
            if settings.autoRefreshEnabled && !isDemoMode {
                await refreshPeriodic()
            }
            // 暂停时用 2 s 心跳以便快速恢复；后台降频取 10–30 s；前台按设置间隔。
            let sleepInterval: TimeInterval
            if !settings.autoRefreshEnabled {
                sleepInterval = 1.0
            } else if let interval = samplingMode.interval(foregroundInterval: settings.refreshInterval) {
                sleepInterval = interval
            } else {
                sleepInterval = 2.0
            }
            try? await Task.sleep(nanoseconds: UInt64(max(0.1, sleepInterval) * 1_000_000_000))
        }
    }

    /// 周期轻量刷新：进程 + 系统吞吐；每 5 个周期刷新一次 Wi-Fi 当前连接（不主动扫描）。
    func refreshPeriodic() async {
        guard !refreshInFlight, !isDemoMode, samplingMode.isSampling else { return }
        refreshInFlight = true
        defer { refreshInFlight = false }
        await refreshProcesses()
        await refreshThroughput()
        // 整机 CPU / 内存来自内核 syscall（无子进程），每周期都采；传感器按 5 s 节流。
        refreshSystemCPU()
        refreshSystemMemory()
        if Date().timeIntervalSince(lastSensorRefreshAt ?? .distantPast) >= Self.sensorRefreshInterval {
            lastSensorRefreshAt = Date()
            await refreshSensors()
        }
        periodicTick += 1
        // Wi-Fi 当前状态只在 Wi-Fi 页可见时低频刷新（隐藏页不发起 CoreWLAN XPC）。
        if samplingMode == .foreground && wifiRefreshEnabled && periodicTick % 5 == 0 {
            await refreshWiFi()
        }
        finishPeriodicTick()
    }

    // MARK: 发布去重（t9 / R2）

    /// 摘要：只有界面可见切片变化才写 `@Published`（`sampledAt` 不参与比较）。
    @discardableResult
    func applyProcessSummary(_ summary: ProcessSummary) -> Bool {
        if let published = publishedProcessSummary, summary.isVisiblyUnchanged(comparedTo: published) {
            return false
        }
        publishedProcessSummary = summary
        processSummary = summary
        didPublishDuringTick = true
        return true
    }

    /// 整机 CPU：0.1pp 显示精度以内的抖动不重发。
    @discardableResult
    func applySystemCPU(percent: Double, sampledAt: Date) -> Bool {
        if let published = publishedSystemCPUPercent,
           abs(percent - published) < PublishTolerance.cpuPercentagePoints {
            return false
        }
        publishedSystemCPUPercent = percent
        systemCPUPercent = percent
        systemCPUSampledAt = sampledAt
        didPublishDuringTick = true
        return true
    }

    /// 系统内存：主值与三项明细都在 1MB 容差内则不重发。
    @discardableResult
    func applySystemMemory(_ sample: SystemMemorySample) -> Bool {
        if let published = publishedSystemMemory, sample.isWithinPublishTolerance(of: published) {
            return false
        }
        publishedSystemMemory = sample
        systemMemory = sample
        didPublishDuringTick = true
        return true
    }

    /// 吞吐：速率/累计/接口数都没变、且窗口内容也没变时不重发（空闲 tick 不再刷新整树）。
    @discardableResult
    func applyThroughput(_ sample: ThroughputSample) -> Bool {
        var published = false
        if !sample.hasSameVisibleValues(as: latestThroughput) {
            latestThroughput = sample
            published = true
        }
        var next = throughputHistory
        next.append(sample)
        if next.count > Self.throughputHistoryLimit {
            next.removeFirst(next.count - Self.throughputHistoryLimit)
        }
        if !Self.hasSameVisibleThroughput(next, throughputHistory) {
            throughputHistory = next
            published = true
        }
        if published { didPublishDuringTick = true }
        return published
    }

    /// tick 收尾：本 tick 没有任何可见变化就不写 `lastRefreshAt`，避免 2 s 一次的空转重绘。
    func finishPeriodicTick() {
        guard didPublishDuringTick else { return }
        didPublishDuringTick = false
        lastRefreshAt = Date()
    }

    // MARK: 采样退避（D-01）

    /// 切换采样模式（前台/后台降频/暂停）。会重启自动刷新循环以立即应用新间隔。
    public func setSamplingMode(_ mode: SamplingMode) {
        guard samplingMode != mode else { return }
        samplingMode = mode
        refreshTask?.cancel()
        refreshTask = nil
        if settingsStore.settings.autoRefreshEnabled && !isDemoMode {
            startAutoRefresh()
        }
    }

    /// 根据窗口可见性设置：可见 → 前台；遮挡/最小化 → 后台降频。暂停状态不会被覆盖。
    public func setWindowVisible(_ visible: Bool) {
        guard samplingMode != .paused else { return }
        setSamplingMode(visible ? .foreground : .background)
    }

    public func pauseSampling() {
        setSamplingMode(.paused)
    }

    public func resumeSampling() {
        setSamplingMode(.foreground)
    }

    /// 进程页可见性驱动：不可见时只更新摘要，不发布全量进程数组。
    public func setProcessListPublishingEnabled(_ enabled: Bool) {
        guard isProcessListPublishingEnabled != enabled else { return }
        isProcessListPublishingEnabled = enabled
        if enabled, !latestProcesses.isEmpty {
            processes = latestProcesses
        }
    }
    /// 滚动/窗口缩放期间暂存进程数组；结束后的下一帧补发，避免交互期整表重排。
    public func setProcessPublishingPaused(_ paused: Bool) {
        guard isProcessPublishingPaused != paused else { return }
        isProcessPublishingPaused = paused
        if !paused, isProcessListPublishingEnabled, !latestProcesses.isEmpty {
            processes = latestProcesses
            didPublishDuringTick = true
        }
    }

    /// 滚动/缩放期间冻结吞吐图；结束时补最后一个样本。
    public func setThroughputPublishingPaused(_ paused: Bool) {
        guard isThroughputPublishingPaused != paused else { return }
        isThroughputPublishingPaused = paused
        if !paused, let pending = pendingThroughput {
            pendingThroughput = nil
            applyThroughput(pending)
        }
    }


    /// Wi-Fi 页可见性驱动：隐藏时停止周期读取（CoreWLAN 同步 XPC 会拖慢整窗）。
    /// 进入页面立即补一次读数，避免最多 10 s 的陈旧窗口。
    public func setWiFiRefreshEnabled(_ enabled: Bool) {
        guard wifiRefreshEnabled != enabled else { return }
        wifiRefreshEnabled = enabled
        if enabled && !isDemoMode {
            Task { await refreshWiFi() }
        }
    }

    // MARK: 全量刷新

    public func refreshAll() async {
        if isDemoMode {
            loadDemoData()
            return
        }
        // 防重入：前一次全量刷新未结束时不再叠加一轮。
        // 与周期刷新重叠本身无副作用，真正的共享状态（ProcessSampler.previous、吞吐基线）
        // 由各域自己的 in-flight 守卫保护，所以这里只挡住「全量 × 全量」。
        guard !isRefreshing else { return }
        isRefreshing = true
        defer {
            isRefreshing = false
            lastRefreshAt = Date()
        }
        // AU-14b：互不依赖的域并发刷新——各域自带 in-flight 守卫，重复触发只会被挡掉，
        // 因此并发化只缩短墙钟时间，不改变任何域的结果/错误口径。
        async let permissions = refreshPermissions()
        async let processes = refreshProcesses()
        async let throughput = refreshThroughput()
        async let launchItems = refreshLaunchItems()
        async let proxy = refreshProxy()
        async let wifi = refreshWiFi()
        async let system = refreshSystem()
        async let ports = refreshPorts()
        async let sensors = refreshSensors()
        _ = await (permissions, processes, throughput, launchItems, proxy, wifi, system, ports, sensors)
        // 网络域读 `proxyServices`（代理域的产出）判断要查哪些服务的 DNS，必须排在代理之后。
        await refreshNetwork()
        refreshSystemCPU()
        refreshSystemMemory()
    }

    // MARK: 各域刷新

    public func refreshProcesses() async {
        guard !isDemoMode else { return }
        // `ProcessSampler.previous` 是跨调用共享状态：两次并发采样会乱序覆盖，产生虚假 CPU 尖峰。
        guard !processRefreshInFlight else { return }
        processRefreshInFlight = true
        defer { processRefreshInFlight = false }
        let samples = await processSampler.sample()
        guard !samples.isEmpty else {
            let message = "进程列表采集失败（ps 不可用或超时）"
            if errorMessage != message {
                errorMessage = message
                didPublishDuringTick = true
            }
            return
        }
        latestProcesses = samples
        // 已退出的 PID 必须从暂停集合移除：否则系统复用该 PID 后，毫不相干的新进程会显示「恢复」（AU-12）。
        pruneSuspendedPIDs(keeping: samples)
        // 摘要按「可见切片」去重：采样时刻、0.1pp CPU、1MB 内存以内的抖动不再触发整树刷新。
        applyProcessSummary(ProcessSummary(samples: samples))
        // 进程页不可见时停止发布全量数组，避免 1010 行 @Published 触发整树重新布局。
        if isProcessListPublishingEnabled && !isProcessPublishingPaused {
            processes = samples
            didPublishDuringTick = true
        }
        if errorMessage != nil { errorMessage = nil }
    }

    /// 只保留仍在运行的暂停 PID；集合没变化时不写 `@Published`，避免每次 2 s tick 多一次发布。
    private func pruneSuspendedPIDs(keeping samples: [ProcessSample]) {
        guard !suspendedPIDs.isEmpty else { return }
        let alive = Set(samples.map(\.pid))
        let pruned = suspendedPIDs.intersection(alive)
        if pruned != suspendedPIDs { suspendedPIDs = pruned }
    }

    public func refreshThroughput() async {
        guard !isDemoMode else { return }
        guard !throughputRefreshInFlight else { return }
        throughputRefreshInFlight = true
        defer { throughputRefreshInFlight = false }
        let counters = InterfaceCounterReader.read()
        let sample = throughputTracker.sample(counters: counters, at: Date())
        if isThroughputPublishingPaused {
            pendingThroughput = sample
        } else {
            applyThroughput(sample)
        }
    }

    public func refreshPerProcessNetwork() async {
        if isDemoMode {
            perProcessNetwork = DemoDataProvider.perProcessNetwork()
            return
        }
        guard !perProcessNetworkBusy else { return }
        perProcessNetworkBusy = true
        let state = await perProcessNetworkService.sample()
        perProcessNetwork = state
        perProcessNetworkBusy = false
    }

    public func refreshLaunchItems() async {
        if isDemoMode {
            launchItems = DemoDataProvider.launchItems()
            loginItemStatus = .notRegistered
            launchItemsError = nil
            launchItemsLoaded = true
            return
        }
        let items = await launchService.listItems()
        launchItems = items
        loginItemStatus = launchService.loginItemStatus()
        launchItemsLoaded = true
        if items.isEmpty {
            launchItemsError = "未读取到任何启动项（目录不可读或系统限制）"
        } else {
            launchItemsError = nil
        }
    }

    public func refreshProxy() async {
        if isDemoMode {
            proxyServices = DemoDataProvider.proxyServices()
            proxyConfigurations = DemoDataProvider.proxyConfigurations()
            proxyProfiles = DemoDataProvider.proxyProfiles()
            proxySnapshots = []
            lastKnownProxyConfigurations = proxyConfigurations
            lastProxyError = nil
            proxyLoaded = true
            return
        }
        do {
            let services = try await proxyService.listServices()
            proxyServices = services
            let enabledNames = services.filter { $0.isEnabled }.map { $0.name }
            // 读取失败即报错，不再用 `.direct` 冒充真实配置（那会让「外部变更」提示与回滚都基于假数据）。
            let configs = try await proxyService.readConfigurations(for: enabledNames)
            proxyConfigurations = configs
            if !isApplyingProxy {
                lastKnownProxyConfigurations = configs
            }
            proxyProfiles = proxyService.loadProfiles()
            proxySnapshots = proxyService.loadSnapshots()
            lastProxyError = nil
            proxyLoaded = true
        } catch {
            lastProxyError = error.localizedDescription
            proxyLoaded = true
        }
    }

    public func refreshWiFi() async {
        if isDemoMode {
            wifi = DemoDataProvider.wifiSnapshot()
            return
        }
        guard !wifiRefreshInFlight else { return }
        wifiRefreshInFlight = true
        defer { wifiRefreshInFlight = false }
        wifi = await wifiService.readCurrent(previous: wifi)
        permissions.locationAuthorization = wifi.locationAuthorization
    }

    public func scanWiFi() async {
        if isDemoMode {
            wifi = DemoDataProvider.wifiSnapshot()
            return
        }
        guard !isScanningWiFi else { return }
        isScanningWiFi = true
        wifi.isScanning = true
        let result = await wifiService.scan(previous: wifi)
        wifi = result
        isScanningWiFi = false
        permissions.locationAuthorization = result.locationAuthorization
    }

    public func refreshNetwork() async {
        if isDemoMode {
            interfaces = DemoDataProvider.interfaces()
            defaultRoute = DemoDataProvider.defaultRoute()
            dnsResolvers = DemoDataProvider.dnsResolvers()
            dnsServiceServers = DemoDataProvider.dnsServiceServers()
            networkLoaded = true
            return
        }
        let route = await networkService.defaultRoute()
        defaultRoute = route
        var ifaces = networkService.readInterfaces()
        if let route {
            for index in ifaces.indices {
                ifaces[index].isDefaultRouteInterface = (ifaces[index].name == route.interfaceName)
            }
        }
        interfaces = ifaces
        dnsResolvers = await networkService.dnsResolvers()
        if proxyServices.isEmpty {
            if let services = try? await proxyService.listServices() {
                proxyServices = services
            }
        }
        let enabledNames = proxyServices.filter { $0.isEnabled }.map { $0.name }
        if !enabledNames.isEmpty {
            // 只读展示路径：失败时保留上一次成功结果并标注，不伪造空配置。
            if let servers = try? await networkService.readDNSServers(for: enabledNames) {
                dnsServiceServers = servers
            }
        }
        let routeEntries = await networkService.routes()
        routes = routeEntries
        networkLoaded = true
    }

    public func refreshRoutes() async {
        guard !isDemoMode else { return }
        routes = await networkService.routes()
    }

    public func refreshSystem() async {
        if isDemoMode {
            diskVolumes = DemoDataProvider.diskVolumes()
            battery = DemoDataProvider.battery()
            systemInfo = DemoDataProvider.systemInfo()
            memoryPressure = DemoDataProvider.memoryPressure()
            portBindings = DemoDataProvider.portBindings()
            permissions = DemoDataProvider.permissions()
            systemLoaded = true
            return
        }
        diskVolumes = systemToolsService.diskVolumes()
        systemInfo = systemToolsService.systemInfo()
        battery = await systemToolsService.battery()
        memoryPressure = await systemToolsService.memoryPressure()
        await refreshPermissions()
        systemLoaded = true
    }

    public func refreshPorts() async {
        guard !isDemoMode else { return }
        portBindings = await systemToolsService.portBindings()
    }

    /// 整机 CPU：内核 tick 差分。首次调用只建立基线（不发布「自开机平均」冒充瞬时值）。
    public func refreshSystemCPU() {
        if isDemoMode {
            systemCPUPercent = 11.2
            systemCPUSampledAt = Date()
            return
        }
        guard let sample = systemCPUReader.sample() else { return }
        applySystemCPU(percent: sample.busyPercent, sampledAt: sample.sampledAt)
    }

    /// 系统内存：used = App + 联动 + 压缩。失败时保留上一次成功值（不发布 0），连续 3 次失败转降级态。
    public func refreshSystemMemory() {
        if isDemoMode {
            memorySampleHealth = MemorySampleHealth()
            systemMemory = DemoDataProvider.systemMemory()
            return
        }
        guard let sample = systemMemoryReader.sample() else {
            // 保留上一帧；连续 3 次失败后界面显示「采样异常，正在重试」。
            memorySampleHealth.recordFailure()
            return
        }
        if memorySampleHealth.consecutiveFailures != 0 { memorySampleHealth.reset() }
        applySystemMemory(sample)
    }

    /// 传感器采样（HID 温度 + SMC 风扇）。耗时几十毫秒，放后台任务避免阻塞主线程。
    public func refreshSensors() async {
        if isDemoMode {
            sensors = DemoDataProvider.sensors()
            return
        }
        let service = sensorService
        sensors = await Task.detached(priority: .utility) { service.sample() }.value
    }

    public func refreshPermissions() async {
        if isDemoMode {
            permissions = DemoDataProvider.permissions()
            return
        }
        let location = wifiService.authorizationStatus
        permissions = PermissionService.snapshot(locationAuthorization: location)
    }

    // MARK: 演示模式

    public func setDemoMode(_ enabled: Bool) {
        settingsStore.update { $0.demoMode = enabled }
        isDemoMode = enabled
        if enabled {
            loadDemoData()
            showToast(.info, "演示模式已开启", detail: "当前展示示例数据，不会读取或修改真实系统状态。")
        } else {
            clearDemoData()
            showToast(.info, "演示模式已关闭", detail: "将读取真实系统数据。")
            Task { await refreshAll() }
        }
    }

    /// 填充演示数据（确定性，不访问系统）。
    public func loadDemoData() {
        let demoProcesses = DemoDataProvider.processes()
        latestProcesses = demoProcesses
        processes = demoProcesses
        processSummary = ProcessSummary(samples: demoProcesses)
        samplingMode = .foreground
        throughputHistory = DemoDataProvider.throughputHistory()
        latestThroughput = DemoDataProvider.latestThroughput()
        perProcessNetwork = DemoDataProvider.perProcessNetwork()
        launchItems = DemoDataProvider.launchItems()
        loginItemStatus = .notRegistered
        launchItemsError = nil
        launchItemsLoaded = true
        proxyServices = DemoDataProvider.proxyServices()
        proxyConfigurations = DemoDataProvider.proxyConfigurations()
        proxyProfiles = DemoDataProvider.proxyProfiles()
        proxySnapshots = []
        lastKnownProxyConfigurations = proxyConfigurations
        lastProxyError = nil
        proxyLoaded = true
        wifi = DemoDataProvider.wifiSnapshot()
        interfaces = DemoDataProvider.interfaces()
        defaultRoute = DemoDataProvider.defaultRoute()
        routes = []
        dnsResolvers = DemoDataProvider.dnsResolvers()
        dnsServiceServers = DemoDataProvider.dnsServiceServers()
        connectivityResults = DemoDataProvider.connectivityResults()
        publicIP = .success(ip: "203.0.113.42", provider: "api.ipify.org（演示）", queriedAt: Date())
        diskVolumes = DemoDataProvider.diskVolumes()
        battery = DemoDataProvider.battery()
        systemInfo = DemoDataProvider.systemInfo()
        portBindings = DemoDataProvider.portBindings()
        memoryPressure = DemoDataProvider.memoryPressure()
        permissions = DemoDataProvider.permissions()
        networkLoaded = true
        systemLoaded = true
        systemCPUPercent = 11.2
        systemCPUSampledAt = Date()
        systemMemory = DemoDataProvider.systemMemory()
        resetPublishDeduplication()
        sensors = DemoDataProvider.sensors()
        errorMessage = nil
        lastRefreshAt = Date()
    }

    private func clearDemoData() {
        processes = []
        latestProcesses = []
        processSummary = .empty
        throughputHistory = []
        latestThroughput = .zero
        perProcessNetwork = .unavailable(reason: "尚未采样（点击按进程网速刷新）")
        launchItems = []
        launchItemsLoaded = false
        proxyServices = []
        proxyConfigurations = [:]
        proxyLoaded = false
        wifi = .placeholder
        interfaces = []
        defaultRoute = nil
        routes = []
        dnsResolvers = []
        dnsServiceServers = [:]
        connectivityResults = []
        publicIP = .idle
        diskVolumes = []
        battery = nil
        systemInfo = nil
        portBindings = []
        memoryPressure = nil
        networkLoaded = false
        systemLoaded = false
        systemCPUPercent = nil
        systemCPUSampledAt = nil
        systemMemory = nil
        memorySampleHealth = MemorySampleHealth()
        resetPublishDeduplication()
        sensors = .unavailable(reason: "尚未采样")
    }

    /// 绕过去重缓存直接改写 @Published 后调用：否则切回真实数据时首次合法变化会被旧缓存吞掉。
    private func resetPublishDeduplication() {
        publishedProcessSummary = nil
        publishedSystemCPUPercent = nil
        publishedSystemMemory = nil
        didPublishDuringTick = false
    }

    // MARK: 公共辅助（扩展文件使用）

    func showToast(_ style: ToastStyle, _ title: String, detail: String? = nil) {
        toast = ToastMessage(style: style, title: title, detail: detail)
    }

    public func dismissToast() {
        toast = nil
    }

    public func clearAuditLog() {
        auditLogger.clear()
        showToast(.info, "审计日志已清除")
    }

    public func exportAuditLog() -> String {
        auditLogger.exportMarkdown()
    }
}

// MARK: - tick 发布去重：可见变化判定（t9 / R2）

/// 与界面显示精度对齐的容差：CPU 0.1 个百分点、内存 1 MB。
enum PublishTolerance {
    static let cpuPercentagePoints = 0.1
    static let megabytes: Int64 = 1_048_576
}

extension ProcessSummary {
    /// 2 s tick 去重：只比较状态栏/菜单栏/总览真正显示的字段。
    /// `sampledAt` 不算变化；CPU 0.1pp 与内存 1MB 内的抖动不算变化。
    func isVisiblyUnchanged(comparedTo previous: ProcessSummary) -> Bool {
        guard totalCount == previous.totalCount,
              currentUserCount == previous.currentUserCount,
              protectedCount == previous.protectedCount,
              architectureCounts == previous.architectureCounts,
              Self.isClose(totalCPUPercent, previous.totalCPUPercent, tolerance: PublishTolerance.cpuPercentagePoints),
              Self.isClose(totalMemoryBytes, previous.totalMemoryBytes),
              Self.isClose(totalFootprintBytes, previous.totalFootprintBytes),
              Self.entriesMatch(topCPU, previous.topCPU),
              Self.entriesMatch(topMemory, previous.topMemory)
        else { return false }
        return true
    }

    private static func entriesMatch(_ lhs: [ProcessSummaryEntry], _ rhs: [ProcessSummaryEntry]) -> Bool {
        guard lhs.count == rhs.count else { return false }
        for (a, b) in zip(lhs, rhs) {
            guard a.pid == b.pid,
                  a.name == b.name,
                  a.architectureSummary == b.architectureSummary,
                  isClose(a.cpuPercent, b.cpuPercent, tolerance: PublishTolerance.cpuPercentagePoints),
                  isClose(a.memoryBytes, b.memoryBytes)
            else { return false }
        }
        return true
    }

    private static func isClose(_ lhs: Double, _ rhs: Double, tolerance: Double) -> Bool {
        // NaN/∞ 一律视为「变了」：宁可多发布一次，也不要把异常值永久冻结在界面。
        guard lhs.isFinite, rhs.isFinite else { return false }
        return abs(lhs - rhs) <= tolerance
    }

    private static func isClose(_ lhs: UInt64, _ rhs: UInt64) -> Bool {
        let diff = lhs > rhs ? lhs - rhs : rhs - lhs
        return diff <= UInt64(PublishTolerance.megabytes)
    }
}

extension SystemMemorySample {
    /// 2 s tick 去重：主值与三项小字（App/联动/压缩）+ 缓存/交换都在 1MB 容差内则不发布。
    func isWithinPublishTolerance(of previous: SystemMemorySample) -> Bool {
        totalBytes == previous.totalBytes
            && pageSize == previous.pageSize
            && Self.isClose(appBytes, previous.appBytes)
            && Self.isClose(wiredBytes, previous.wiredBytes)
            && Self.isClose(compressedBytes, previous.compressedBytes)
            && Self.isClose(cachedFilesBytes, previous.cachedFilesBytes)
            && Self.isClose(freeBytes, previous.freeBytes)
            && Self.isClose(swapUsedBytes, previous.swapUsedBytes)
    }

    private static func isClose(_ lhs: Int64, _ rhs: Int64) -> Bool {
        let diff = lhs > rhs ? lhs - rhs : rhs - lhs
        return diff <= PublishTolerance.megabytes
    }

    private static func isClose(_ lhs: Int64?, _ rhs: Int64?) -> Bool {
        switch (lhs, rhs) {
        case (nil, nil): return true
        case let (l?, r?): return isClose(l, r)
        default: return false
        }
    }
}

extension ThroughputSample {
    /// 界面可见字段（速率/累计/接口数）。`id` 与 `timestamp` 每次采样都不同，不参与比较。
    func hasSameVisibleValues(as other: ThroughputSample) -> Bool {
        rxBytesPerSecond == other.rxBytesPerSecond
            && txBytesPerSecond == other.txBytesPerSecond
            && totalRxBytes == other.totalRxBytes
            && totalTxBytes == other.totalTxBytes
            && interfaceCount == other.interfaceCount
    }
}

extension ToolboxStore {
    static let throughputHistoryLimit = 120

    /// 图表窗口按可见字段逐点比较：全零空闲窗口不重发；真实流量（累计值变化）必然发布。
    static func hasSameVisibleThroughput(_ lhs: [ThroughputSample], _ rhs: [ThroughputSample]) -> Bool {
        guard lhs.count == rhs.count else { return false }
        for (a, b) in zip(lhs, rhs) where !a.hasSameVisibleValues(as: b) {
            return false
        }
        return true
    }
}
