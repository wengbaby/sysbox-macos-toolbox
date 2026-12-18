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
    let systemToolsService: SystemToolsService
    let quickActionService: QuickActionService
    let executor: any SystemCommandExecuting
    private var proxyMonitor: ProxyChangeMonitor?
    private var refreshTask: Task<Void, Never>?
    private var throughputTracker = ThroughputTracker()
    private var perProcessNetworkBusy = false
    private var refreshInFlight = false
    private var periodicTick = 0
    var lastKnownProxyConfigurations: [String: ProxyConfiguration] = [:]
    var isApplyingProxy = false

    // MARK: 全局状态

    @Published public internal(set) var isRefreshing = false
    @Published public internal(set) var lastRefreshAt: Date?
    @Published public internal(set) var isDemoMode = false
    @Published public internal(set) var errorMessage: String?
    @Published public var toast: ToastMessage?

    // MARK: 进程

    @Published public internal(set) var processes: [ProcessSample] = []
    @Published public var processSearchText: String = ""
    @Published public var processSort: ProcessSortKey = .cpu
    @Published public var processSortAscending: Bool = false
    @Published public var processUserFilter: String? = nil
    @Published public var processOnlyOwned: Bool = false
    @Published public internal(set) var suspendedPIDs: Set<Int32> = []

    /// 实时过滤 + 排序后的进程列表（供 SwiftUI Table 直接使用）。
    public var visibleProcesses: [ProcessSample] {
        ProcessFilter(
            searchText: processSearchText,
            sortKey: processSort,
            ascending: processSortAscending,
            user: processUserFilter,
            onlyOwnedByCurrentUser: processOnlyOwned
        ).apply(to: processes)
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
    @Published public internal(set) var isTestingConnectivity = false
    @Published public internal(set) var networkLoaded = false

    // MARK: 系统工具

    @Published public internal(set) var diskVolumes: [DiskVolumeInfo] = []
    @Published public internal(set) var battery: BatteryInfo?
    @Published public internal(set) var systemInfo: SystemInfo?
    @Published public internal(set) var portBindings: [PortBinding] = []
    @Published public internal(set) var memoryPressure: MemoryPressureInfo?
    @Published public internal(set) var permissions: PermissionSnapshot = PermissionSnapshot()
    @Published public internal(set) var systemLoaded = false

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
        self.connectivityService = ConnectivityService(networkInfoService: network)
        self.systemToolsService = SystemToolsService(executor: executor)
        self.quickActionService = QuickActionService(executor: executor, network: network)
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
            let interval = settings.autoRefreshEnabled ? settings.refreshInterval : 1.0
            let nanos = UInt64(max(0.1, interval) * 1_000_000_000)
            try? await Task.sleep(nanoseconds: nanos)
        }
    }

    /// 周期轻量刷新：进程 + 系统吞吐；每 5 个周期刷新一次 Wi-Fi 当前连接（不主动扫描）。
    func refreshPeriodic() async {
        guard !refreshInFlight, !isDemoMode else { return }
        refreshInFlight = true
        defer { refreshInFlight = false }
        await refreshProcesses()
        await refreshThroughput()
        periodicTick += 1
        if periodicTick % 5 == 0 {
            await refreshWiFi()
        }
        lastRefreshAt = Date()
    }

    // MARK: 全量刷新

    public func refreshAll() async {
        if isDemoMode {
            loadDemoData()
            return
        }
        isRefreshing = true
        defer {
            isRefreshing = false
            lastRefreshAt = Date()
        }
        await refreshPermissions()
        await refreshProcesses()
        await refreshThroughput()
        await refreshLaunchItems()
        await refreshProxy()
        await refreshWiFi()
        await refreshNetwork()
        await refreshSystem()
        await refreshPorts()
    }

    // MARK: 各域刷新

    public func refreshProcesses() async {
        guard !isDemoMode else { return }
        let samples = await processSampler.sample()
        if !samples.isEmpty {
            processes = samples
            errorMessage = nil
        } else {
            errorMessage = "进程列表采集失败（ps 不可用或超时）"
        }
    }

    public func refreshThroughput() async {
        guard !isDemoMode else { return }
        let counters = InterfaceCounterReader.read()
        let sample = throughputTracker.sample(counters: counters, at: Date())
        latestThroughput = sample
        throughputHistory.append(sample)
        if throughputHistory.count > 120 {
            throughputHistory.removeFirst(throughputHistory.count - 120)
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
            let configs = await proxyService.readConfigurations(for: enabledNames)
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
        wifi = wifiService.readCurrent(previous: wifi)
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
            dnsServiceServers = await networkService.readDNSServers(for: enabledNames)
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
        processes = DemoDataProvider.processes()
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
        errorMessage = nil
        lastRefreshAt = Date()
    }

    private func clearDemoData() {
        processes = []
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
