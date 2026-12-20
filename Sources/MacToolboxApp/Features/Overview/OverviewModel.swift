// OverviewModel.swift — 总览页的轻量观察模型（Gemini 性能评审第 2 步）
//
// 页面不再 @EnvironmentObject 订阅 30+ @Published 的 ToolboxStore；这里以 80–120 ms 去抖把
// 一轮采样中的多个发布合并为一次 snapshot 赋值，Overview 的 body 每个采样周期只求值 1 次。
// 动作（代理切换 / 刷新 DNS 等）仍通过 ToolboxStore.shared 显式调用。

import SwiftUI
import Combine
import MacToolboxCore

struct OverviewSnapshot {
    var systemInfo: SystemInfo? = nil
    var lastRefreshAt: Date? = nil
    var settings = AppSettings()
    var isDemoMode = false
    var permissions = PermissionSnapshot()
    var summary: ProcessSummary = .empty
    var logicalCPUCount: Int = max(1, ProcessInfo.processInfo.activeProcessorCount)
    var diskVolumes: [DiskVolumeInfo] = []
    var memoryPressure: MemoryPressureInfo? = nil
    var latestThroughput: ThroughputSample = .zero
    var defaultRoute: DefaultRouteInfo? = nil
    var interfaceCount = 0
    var displayedInterfaceCount = 0
    var wifi: WiFiSnapshot = .placeholder
    var proxyServices: [NetworkService] = []
    var proxyConfigurations: [String: ProxyConfiguration] = [:]
    var proxyProfiles: [ProxyProfile] = []
    var battery: BatteryInfo? = nil
    var auditRecent: [AuditEntry] = []
    var sleepInhibitState: SleepInhibitState = .inactive
    var hiddenFilesShown = false
    var lastSummaryAt: Date? = nil
    var lastNetAt: Date? = nil
    /// 系统级采样（整机 CPU / 物理内存 / 传感器）——不再由进程数组求和推导。
    var systemCPUPercent: Double? = nil
    var systemCPUSampledAt: Date? = nil
    /// 内存快照（v0.8：App / 联动 / 被压缩 分开，主值 = 三项之和，与「活动监视器」同口径）。
    var systemMemory: SystemMemorySample? = nil
    var memoryHealth = MemorySampleHealth()
    var sensors: SensorSnapshot = .unavailable(reason: "尚未采样")
    var cpuHistory: [Double] = []
    var memHistory: [Double] = []
    var netHistory: [Double] = []

    // MARK: 派生读数
    var primaryDisk: DiskVolumeInfo? {
        diskVolumes.first(where: { $0.mountPath == "/" })
            ?? diskVolumes.first(where: { $0.isInternal })
            ?? diskVolumes.first
    }
    var cores: Int { max(1, logicalCPUCount) }
    /// 整机 CPU 占用（0–100，`host_statistics` 内核 tick 差分口径）；尚未两次采样时为 nil。
    var cpuPercent: Double? {
        guard let systemCPUPercent else { return nil }
        return min(100, max(0, systemCPUPercent))
    }
    /// 物理内存已用 = App + 联动 + 被压缩（核心层 `SystemMemorySample.usedBytes`，与活动监视器同口径）。
    var memUsed: UInt64 { UInt64(max(0, systemMemory?.usedBytes ?? 0)) }
    /// 三项明细：App 内存 / 联动内存 / 被压缩（不做 UI 层重算，只做无符号兜底）。
    var memApp: UInt64 { UInt64(max(0, systemMemory?.appBytes ?? 0)) }
    var memWired: UInt64 { UInt64(max(0, systemMemory?.wiredBytes ?? 0)) }
    var memCompressed: UInt64 { UInt64(max(0, systemMemory?.compressedBytes ?? 0)) }
    /// 首帧尚未采样成功：卡片显示 `—` 而不是 `0.0 GB`（v0.8 验收 I.7）。
    var hasMemorySample: Bool { systemMemory != nil }
    var memTotal: UInt64 {
        if let total = systemMemory?.totalBytes, total > 0 { return UInt64(total) }
        return systemInfo?.memoryBytes ?? ProcessInfo.processInfo.physicalMemory
    }
    var memPercent: Double { memTotal > 0 ? min(100, Double(memUsed) / Double(memTotal) * 100) : 0 }
    /// 系统采样时间（总览时间戳与图表节拍都以它为准）。
    var sampledAt: Date? { systemCPUSampledAt }
    var top: [ProcessSummaryEntry] { Array(summary.topCPU.prefix(5)) }
    var processCount: Int { summary.totalCount }
    var isLoaded: Bool { lastRefreshAt != nil || summary.totalCount > 0 || systemInfo != nil || systemCPUPercent != nil }

    var activeProxyService: NetworkService? { proxyServices.first(where: { $0.isEnabled }) }
    var activeProxyConfiguration: ProxyConfiguration {
        guard let name = activeProxyService?.name else { return .direct }
        return proxyConfigurations[name] ?? ProxyConfiguration()
    }
    var activeProxyProfile: ProxyProfile? {
        proxyProfiles.first(where: { $0.configuration.normalizedEquals(activeProxyConfiguration) })
    }
}

@MainActor
final class OverviewModel: ObservableObject {
    @Published private(set) var snapshot = OverviewSnapshot()

    private let store = ToolboxStore.shared
    private var cancellables = Set<AnyCancellable>()
    private var pending: Task<Void, Never>?

    func start() {
        guard cancellables.isEmpty else { return }
        refresh()
        store.objectWillChange
            .debounce(for: .milliseconds(100), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.scheduleRefresh() }
            .store(in: &cancellables)
        // 启动补采：refreshAll 的磁盘 / 电池 / 系统信息发布可能在 Overview 首次订阅的
        // 去抖窗口内被合并掉，导致页面停留在空卷 / 交流供电状态；在启动后几个时间点再读一次。
        for delay in [0.8, 2.0, 4.0] {
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(delay))
                guard let self, !self.cancellables.isEmpty else { return }
                self.refresh()
            }
        }
    }

    func stop() {
        cancellables.removeAll()
        pending?.cancel()
        pending = nil
    }

    private func scheduleRefresh() {
        guard pending == nil else { return }
        pending = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(20))
            guard let self, !Task.isCancelled else { return }
            self.pending = nil
            self.refresh()
        }
    }

    private func refresh() {
        var s = snapshot
        s.systemInfo = store.systemInfo
        s.lastRefreshAt = store.lastRefreshAt
        s.settings = store.settings
        s.isDemoMode = store.isDemoMode
        s.permissions = store.permissions
        s.summary = store.processSummary
        s.logicalCPUCount = store.logicalCPUCount
        s.diskVolumes = store.diskVolumes
        s.memoryPressure = store.memoryPressure
        s.latestThroughput = store.latestThroughput
        s.defaultRoute = store.defaultRoute
        s.interfaceCount = store.interfaces.count
        s.displayedInterfaceCount = store.displayedInterfaces.count
        s.wifi = store.wifi
        s.proxyServices = store.proxyServices
        s.proxyConfigurations = store.proxyConfigurations
        s.proxyProfiles = store.proxyProfiles
        s.battery = store.battery
        s.systemCPUPercent = store.systemCPUPercent
        s.systemCPUSampledAt = store.systemCPUSampledAt
        s.systemMemory = store.systemMemory
        s.memoryHealth = store.memorySampleHealth
        s.sensors = store.sensors
        s.auditRecent = Array(store.auditEntries.suffix(4).reversed())
        s.sleepInhibitState = store.sleepInhibitState
        s.hiddenFilesShown = store.hiddenFilesShown

        // 每来一次新的系统采样，向定长环缓冲追加 1 点（图表只追加，不补间）。
        let sampleAt = store.systemCPUSampledAt
        if let sampleAt, sampleAt != s.lastSummaryAt, let cpu = s.cpuPercent {
            s.lastSummaryAt = sampleAt
            s.cpuHistory.append(cpu)
            s.memHistory.append(s.memPercent)
            if s.cpuHistory.count > 48 { s.cpuHistory.removeFirst(s.cpuHistory.count - 48) }
            if s.memHistory.count > 48 { s.memHistory.removeFirst(s.memHistory.count - 48) }
        }
        if s.cpuHistory.isEmpty, let cpu = s.cpuPercent {
            s.cpuHistory = [cpu, cpu]
            s.memHistory = [s.memPercent, s.memPercent]
        }
        let netAt = store.latestThroughput.timestamp
        if netAt != s.lastNetAt, netAt != Date(timeIntervalSince1970: 0) {
            s.lastNetAt = netAt
            s.netHistory.append(store.latestThroughput.rxBytesPerSecond)
            if s.netHistory.count > 48 { s.netHistory.removeFirst(s.netHistory.count - 48) }
        }
        if s.netHistory.isEmpty {
            let rx = store.throughputHistory.map(\.rxBytesPerSecond)
            s.netHistory = rx.isEmpty ? [0, 0] : Array(rx.suffix(48))
        }

        snapshot = s
    }
}
