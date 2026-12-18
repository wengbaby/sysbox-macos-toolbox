// OverviewView.swift — 总览（⌘1）：四联读数 + 系统状态 + 快捷动作 + Top 5 + 最近操作（DESIGN-SYSTEM §8.1）

import SwiftUI
import MacToolboxCore

struct OverviewView: View {
    @EnvironmentObject private var store: ToolboxStore
    @Environment(AppModel.self) private var app
    @Environment(SBToastCenter.self) private var toasts
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var cpuHistory: [Double] = []
    @State private var memHistory: [Double] = []
    @State private var netHistory: [Double] = []
    @State private var confirm: SBConfirmRequest? = nil

    private var cores: Int { max(1, store.systemInfo?.logicalCPUCount ?? ProcessInfo.processInfo.activeProcessorCount) }
    private var cpuSum: Double { store.processes.reduce(0.0) { $0 + $1.cpuPercent } }
    private var cpuNormalized: Double { min(100, cpuSum / Double(cores)) }
    private var memUsed: UInt64 { store.processes.reduce(UInt64(0)) { $0 + $1.memoryBytes } }
    private var memTotal: UInt64 { store.systemInfo?.memoryBytes ?? ProcessInfo.processInfo.physicalMemory }
    private var memPercent: Double { memTotal > 0 ? min(100, Double(memUsed) / Double(memTotal) * 100) : 0 }

    private var disk: DiskVolumeInfo? {
        store.diskVolumes.first(where: { $0.mountPath == "/" }) ?? store.diskVolumes.first(where: { $0.isInternal }) ?? store.diskVolumes.first
    }

    private var isLoading: Bool {
        store.lastRefreshAt == nil && store.processes.isEmpty && store.systemInfo == nil
    }

    private var rollEnabled: Bool { store.settings.refreshInterval >= 1.0 }

    private var greeting: String {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 5..<12: return "早上好"
        case 12..<18: return "下午好"
        case 18..<23: return "晚上好"
        default: return "夜深了"
        }
    }

    private var deviceLine: String {
        guard let info = store.systemInfo else { return "正在读取设备信息…" }
        return "\(info.chipName) · \(info.osVersion)"
    }

    var body: some View {
        SBPageScroll(spacing: SBSpace.s4) {
            if isLoading {
                loadingSkeleton
            } else {
                greetingRow
                permissionBannerIfNeeded
                metricsGrid
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 420), spacing: SBSpace.s4)], spacing: SBSpace.s4) {
                    systemStatusCard
                    quickActionsCard
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 420), spacing: SBSpace.s4)], spacing: SBSpace.s4) {
                    topProcessesCard
                    recentAuditCard
                }
            }
        }
        .onAppear { seedHistoryIfNeeded() }
        .onReceive(store.$processes) { _ in recordHistory() }
        .onReceive(store.$latestThroughput) { sample in
            guard sample.timestamp != Date(timeIntervalSince1970: 0) else { return }
            netHistory.append(sample.rxBytesPerSecond)
            if netHistory.count > 48 { netHistory.removeFirst(netHistory.count - 48) }
        }
        .sheet(item: $confirm) { request in
            SBConfirmSheet(request: request)
        }
    }

    // MARK: - 数据收集

    private func seedHistoryIfNeeded() {
        if cpuHistory.isEmpty, !store.processes.isEmpty {
            cpuHistory = [cpuNormalized, cpuNormalized]
            memHistory = [memPercent, memPercent]
        }
        if netHistory.isEmpty {
            let rx = store.throughputHistory.map(\.rxBytesPerSecond)
            netHistory = rx.isEmpty ? [0, 0] : Array(rx.suffix(48))
        }
    }

    private func recordHistory() {
        guard app.selection == .overview, !store.processes.isEmpty else { return }
        cpuHistory.append(cpuNormalized)
        if cpuHistory.count > 48 { cpuHistory.removeFirst(cpuHistory.count - 48) }
        memHistory.append(memPercent)
        if memHistory.count > 48 { memHistory.removeFirst(memHistory.count - 48) }
    }

    // MARK: - 问候行 / 权限横幅

    private var greetingRow: some View {
        HStack(alignment: .firstTextBaseline, spacing: SBSpace.s2) {
            Text(greeting)
                .font(SBFont.section)
                .foregroundStyle(SBColor.text.primary)
            Text("·").foregroundStyle(SBColor.text.tertiary)
            Text(deviceLine)
                .font(SBFont.callout)
                .foregroundStyle(SBColor.text.secondary)
                .lineLimit(1)
            if let info = store.systemInfo {
                Text("\(info.modelIdentifier) · \(info.architecture)")
                    .font(SBFont.caption)
                    .foregroundStyle(SBColor.text.tertiary)
                    .lineLimit(1)
            }
            Spacer(minLength: SBSpace.s2)
            if let at = store.lastRefreshAt {
                Text("最近采样 \(SBFormat.time(at))")
                    .font(SBFont.monoS)
                    .foregroundStyle(SBColor.text.tertiary)
            }
        }
    }

    @ViewBuilder private var permissionBannerIfNeeded: some View {
        let loc = store.permissions.locationAuthorization
        let fda = store.permissions.fullDiskAccess
        let locBad = loc != .authorized && loc != .unknown
        let fdaBad = fda == .likelyDenied
        if !store.isDemoMode && (locBad || fdaBad) {
            SBInlineBanner(kind: .info,
                           title: "部分功能需要授权才能完整工作",
                           message: (locBad ? "定位服务：\(loc.displayName)（Wi-Fi 名称与 BSSID 读取受限）。" : "") + (fdaBad ? "完全磁盘访问：未授权（受保护目录将被跳过）。" : "") + "数据只在本机使用。") {
                SBButton(title: "查看权限", kind: .secondary, size: .small) { app.select(.access) }
            }
        }
    }

    // MARK: - 四联指标卡

    private var metricsGrid: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: SBSpace.s4)], spacing: SBSpace.s4) {
            cpuCard
            memCard
            diskCard
            netCard
        }
    }

    private var cpuCard: some View {
        SBMetricCard(overline: "01 · CPU",
                     value: SBNumericText(value: cpuNormalized, fractionDigits: 1, unit: "%", size: .xl, rollEnabled: rollEnabled),
                     graphic: SBSparkline(values: cpuHistory, height: 34),
                     footer: "\(cores) 核 · 单核基准合计 \(SBFormat.percent(cpuSum))",
                     help: "CPU 使用率：整机归一化（单核基准 ÷ 逻辑核心数）",
                     accessibilityLabel: "CPU 使用率",
                     accessibilityValue: "\(SBFormat.percent(cpuNormalized))，\(cores) 核，单核基准合计 \(SBFormat.percent(cpuSum))",
                     action: { app.select(.processes) })
    }

    private var memCard: some View {
        SBMetricCard(overline: "02 · MEM",
                     value: SBNumericText(value: Double(memUsed) / 1_073_741_824, fractionDigits: 1, unit: "/ \(SBFormat.bytes(Double(memTotal)))", size: .xl, rollEnabled: rollEnabled),
                     graphic: SBSparkline(values: memHistory, height: 34),
                     footer: memoryFooter,
                     help: "内存：进程 RSS 合计 / 物理内存总量",
                     accessibilityLabel: "内存使用",
                     accessibilityValue: "\(SBFormat.bytes(Double(memUsed)))，共 \(SBFormat.bytes(Double(memTotal)))，\(SBFormat.percent(memPercent))",
                     action: { app.select(.processes) })
    }

    private var memoryFooter: String {
        if let mp = store.memoryPressure {
            return "交换 \(SBFormat.bytesInt(mp.swapUsedBytes ?? 0)) · 压力 \(mp.levelDescription)"
        }
        return "内存压力 未知（待采样）"
    }

    private var diskCard: some View {
        SBMetricCard(overline: "03 · DISK",
                     value: SBReadout(value: disk.map { SBFormat.bytes(Double($0.usedBytes)) } ?? "—", unit: disk.map { "/ \(SBFormat.bytes(Double($0.totalBytes)))" }, size: .xl),
                     graphic: SBStorageBar(usedFraction: disk?.usedFraction ?? 0,
                                          purgeableFraction: disk.map { $0.totalBytes > 0 ? Double($0.purgeableBytes) / Double($0.totalBytes) : 0 } ?? 0,
                                          height: 12),
                     footer: diskFooter,
                     help: "磁盘：实际已用（总容量 − 立即可用）/ 总容量；可清除空间为系统估算",
                     accessibilityLabel: "磁盘使用",
                     accessibilityValue: disk.map { "已用 \(SBFormat.bytesInt($0.usedBytes))，共 \(SBFormat.bytesInt($0.totalBytes))，可清除 \(SBFormat.bytesInt($0.purgeableBytes))" } ?? "暂无磁盘数据",
                     action: { app.openTools(tab: .disk) })
    }

    private var diskFooter: String {
        guard let disk else { return "暂无卷信息" }
        var parts: [String] = ["可清除 \(SBFormat.bytesInt(disk.purgeableBytes))"]
        if let n = disk.snapshotCount { parts.append("快照 \(n)") }
        return parts.joined(separator: " · ")
    }

    private var netCard: some View {
        SBMetricCard(overline: "04 · NET",
                     value: VStack(alignment: .leading, spacing: 2) {
                         HStack(alignment: .firstTextBaseline, spacing: 4) {
                             Text("↓").font(SBFont.callout).foregroundStyle(SBColor.trace.primary)
                             SBNumericText(value: store.latestThroughput.rxBytesPerSecond / 1024, fractionDigits: 1, unit: "KB/s", size: .l, rollEnabled: rollEnabled)
                         }
                         HStack(alignment: .firstTextBaseline, spacing: 4) {
                             Text("↑").font(SBFont.callout).foregroundStyle(SBColor.trace.secondary)
                             Text(SBFormat.rate(store.latestThroughput.txBytesPerSecond))
                                 .font(SBFont.readoutM)
                                 .foregroundStyle(SBColor.text.secondary)
                         }
                     },
                     graphic: SBSparkline(values: netHistory, height: 34),
                     footer: netFooter,
                     help: "系统总吞吐（getifaddrs 计数器差值，2 s 采样）",
                     accessibilityLabel: "网络吞吐",
                     accessibilityValue: "下载 \(SBFormat.rate(store.latestThroughput.rxBytesPerSecond))，上传 \(SBFormat.rate(store.latestThroughput.txBytesPerSecond))",
                     action: { app.openNetwork(tab: .traffic) })
    }

    private var netFooter: String {
        let iface = store.defaultRoute.map { "\($0.interfaceName) 默认路由" } ?? "系统总吞吐"
        return "\(iface) · \(store.latestThroughput.interfaceCount) 个接口"
    }

    // MARK: - 系统状态

    private var systemStatusCard: some View {
        SBCard(overline: "系统状态", title: "一眼看清当前连接与权限", padding: SBSpace.s5) {
            VStack(spacing: 0) {
                wifiStatusRow
                SBDivider()
                proxyStatusRow
                SBDivider()
                batteryStatusRow
                SBDivider()
                permissionStatusRow
            }
        }
    }

    private func statusRow(symbol: String, color: Color, name: String, value: String, trailing: String?, trailingKind: SBStatusKind = .neutral, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: SBSpace.s2_5) {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(color)
                    .frame(width: 16, height: 16)
                Text(name)
                    .font(SBFont.bodyMedium)
                    .foregroundStyle(SBColor.text.secondary)
                    .frame(width: 52, alignment: .leading)
                Text(value)
                    .font(SBFont.monoM)
                    .foregroundStyle(SBColor.text.primary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: SBSpace.s2)
                if let trailing {
                    Text(trailing)
                        .font(SBFont.caption)
                        .foregroundStyle(trailingKind == .warning ? SBColor.status.warning.text : SBColor.text.tertiary)
                        .lineLimit(1)
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(SBColor.text.tertiary)
            }
            .frame(height: 34)
            .contentShape(Rectangle())
        }
        .buttonStyle(SBRowHoverButtonStyle())
    }

    private var wifiStatusRow: some View {
        let w = store.wifi
        let symbol: String
        let value: String
        let trailing: String?
        var color: Color = SBColor.text.secondary
        if !w.isAvailable {
            symbol = "wifi.slash"; value = "未检测到无线接口"; trailing = nil
        } else if w.current?.powerOn == false {
            symbol = "wifi.slash"; value = "Wi-Fi 已关闭"; trailing = nil
        } else if let ssid = w.current?.ssid, !ssid.isEmpty {
            symbol = "wifi"; value = ssid
            color = SBColor.status.success.fill
            if let rssi = w.current?.rssi {
                trailing = "\(SBFormat.rssi(rssi)) · \(w.current?.qualityLabel ?? "未知")"
            } else { trailing = "已连接" }
        } else {
            symbol = "wifi"; value = "已连接（SSID 已隐藏）"; trailing = "需定位权限"
            color = SBColor.status.warning.fill
        }
        return statusRow(symbol: symbol, color: color, name: "Wi-Fi", value: value, trailing: trailing, trailingKind: trailing == "需定位权限" ? .warning : .neutral) { app.select(.wifi) }
    }

    private var proxyStatusRow: some View {
        let services = store.proxyServices.filter { $0.isEnabled }
        let active = services.first
        let config = active.flatMap { store.proxyConfigurations[$0.name] }
        let isDirect = config?.isDirect ?? true
        let value: String
        if let config, !isDirect {
            let profileName = store.proxyProfiles.first(where: { $0.configuration.normalizedEquals(config) })?.name
            value = "\(profileName ?? config.summary)（\(active?.name ?? "系统")）"
        } else {
            value = "直连（系统）"
        }
        return statusRow(symbol: "arrow.triangle.swap", color: isDirect ? SBColor.text.secondary : SBColor.status.info.fill, name: "代理", value: value, trailing: isDirect ? nil : "已启用") { app.select(.proxy) }
    }

    private var batteryStatusRow: some View {
        if let b = store.battery, b.hasBattery {
            let state = b.isCharging ? "充电中" : (b.isPluggedIn ? "已接电" : "电池供电")
            let health = b.healthPercent.map { "健康 \(String(format: "%.0f", $0))%" } ?? "健康 —"
            return statusRow(symbol: b.isCharging ? "battery.75" : "battery.50", color: SBColor.text.secondary, name: "电池",
                             value: "\(b.currentCapacityPercent ?? 0)% · \(state) · \(health)",
                             trailing: b.cycleCount.map { "循环 \($0) 次" }) { app.openTools(tab: .battery) }
        }
        return statusRow(symbol: "powerplug", color: SBColor.text.secondary, name: "电池", value: "交流供电（未检测到内置电池）", trailing: nil) { app.openTools(tab: .battery) }
    }

    private var permissionStatusRow: some View {
        let p = store.permissions
        let locText = p.locationAuthorization == .authorized ? "定位 已授权" : "定位 \(p.locationAuthorization.displayName)"
        let fdaText = p.fullDiskAccess == .likelyGranted ? "完全磁盘访问 已授权" : "完全磁盘访问 未授权"
        let bad = p.locationAuthorization != .authorized || p.fullDiskAccess != .likelyGranted
        return statusRow(symbol: bad ? "exclamationmark.triangle.fill" : "checkmark.shield.fill",
                         color: bad ? SBColor.status.warning.fill : SBColor.status.success.fill,
                         name: "权限", value: "\(locText) · \(fdaText)",
                         trailing: bad ? "去授权 →" : "正常",
                         trailingKind: bad ? .warning : .success) { app.select(.access) }
    }

    // MARK: - 快捷动作

    private var quickActionsCard: some View {
        SBCard(overline: "快捷动作", title: "白名单动作 · 写入前预览 · 可回滚", padding: SBSpace.s5) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: SBSpace.s2), GridItem(.flexible(), spacing: SBSpace.s2)], spacing: SBSpace.s2) {
                SBButton(title: "切换代理方案", systemImage: "arrow.triangle.swap", kind: .secondary, size: .regular, fillWidth: true) { cycleProxy() }
                SBButton(title: "刷新 DNS 缓存", systemImage: "arrow.triangle.2.circlepath", kind: .secondary, size: .regular, fillWidth: true) { askFlushDNS() }
                SBButton(title: store.sleepInhibitState.active ? "结束防休眠" : "防休眠 \(store.settings.sleepInhibitMinutes) 分钟", systemImage: "cup.and.saucer", kind: .secondary, size: .regular, fillWidth: true) {
                    sbRun { _ = await store.performQuickAction(.toggleSleepInhibit) }
                }
                SBButton(title: store.hiddenFilesShown ? "隐藏隐藏文件" : "显示隐藏文件", systemImage: "eye", kind: .secondary, size: .regular, fillWidth: true) {
                    sbRun { _ = await store.performQuickAction(.toggleHiddenFiles) }
                }
                SBButton(title: "打开 LaunchAgents", systemImage: "folder", kind: .secondary, size: .regular, fillWidth: true) {
                    sbRun { _ = await store.performQuickAction(.openLaunchAgentsFolder) }
                }
                SBButton(title: "查看内存压力", systemImage: "memorychip", kind: .secondary, size: .regular, fillWidth: true) {
                    sbRun { _ = await store.performQuickAction(.showMemoryPressure) }
                }
            }
            HStack {
                if store.sleepInhibitState.active, let expires = store.sleepInhibitState.expiresAt {
                    Text("防休眠生效中 · 至 \(SBFormat.shortTime(expires))")
                        .font(SBFont.caption).foregroundStyle(SBColor.status.success.text)
                } else if store.isDemoMode {
                    Text("演示模式：快捷动作不会修改真实系统").font(SBFont.caption).foregroundStyle(SBColor.text.tertiary)
                }
                Spacer()
                SBLinkButton(title: "更多动作 →") { app.openTools(tab: .quick) }
            }
        }
    }

    private func cycleProxy() {
        guard !store.proxyProfiles.isEmpty else {
            toasts.show(kind: .info, title: "还没有代理方案", message: "在代理页新建方案后即可一键切换。", mergeKey: "no-profile")
            app.select(.proxy)
            return
        }
        let active = store.proxyServices.filter { $0.isEnabled }.first
        let config = active.flatMap { store.proxyConfigurations[$0.name] }
        let next: ProxyProfile
        if let config, let idx = store.proxyProfiles.firstIndex(where: { $0.configuration.normalizedEquals(config) }) {
            next = store.proxyProfiles[(idx + 1) % store.proxyProfiles.count]
        } else {
            next = store.proxyProfiles[0]
        }
        sbRun { _ = await store.applyProxyProfile(next, confirmed: true) }
    }

    private func askFlushDNS() {
        confirm = SBConfirmRequest(
            kind: .warning,
            systemImage: "arrow.triangle.2.circlepath",
            title: "刷新 DNS 缓存？",
            message: "将清空系统 DNS 解析缓存并通知 mDNSResponder 重新加载。已有连接不会中断，正在进行中的解析可能短暂重试。",
            impacts: [
                SBImpactItem(label: "待执行命令", value: "dscacheutil -flushcache; killall -HUP mDNSResponder"),
                SBImpactItem(label: "影响范围", value: "本机全部网络服务的 DNS 缓存"),
                SBImpactItem(label: "可逆性", value: "不可撤销；缓存会按需自动重建")
            ],
            requiresAdmin: true,
            confirmTitle: "授权并刷新 DNS 缓存",
            onConfirm: { [store] in
                let result = await store.refreshDNSCache(confirmed: true)
                if result.success || result.message.contains("取消") { return nil }
                return result.message
            })
    }

    // MARK: - Top 5

    private var topProcessesCard: some View {
        let top = Array(store.processes.sorted { $0.cpuPercent > $1.cpuPercent }.prefix(5))
        return SBCard(overline: "资源占用 TOP 5", title: "按 CPU 排序", padding: SBSpace.s5) {
            if top.isEmpty {
                Text("暂无高占用进程")
                    .font(SBFont.callout)
                    .foregroundStyle(SBColor.text.tertiary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .frame(height: 60)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(top.enumerated()), id: \.element.id) { index, sample in
                        Button {
                            app.openProcess(pid: sample.pid)
                        } label: {
                            HStack(spacing: SBSpace.s2) {
                                Text("\(index + 1)")
                                    .font(SBFont.monoS)
                                    .foregroundStyle(SBColor.text.tertiary)
                                    .frame(width: 14, alignment: .leading)
                                Image(systemName: sbProcessSymbol(for: sample.name))
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(SBColor.text.secondary)
                                    .frame(width: 16, height: 16)
                                Text(sample.name)
                                    .font(SBFont.body)
                                    .foregroundStyle(SBColor.text.primary)
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                                Spacer(minLength: SBSpace.s2)
                                Text(SBFormat.percent(sample.cpuPercent))
                                    .font(SBFont.monoBadge)
                                    .foregroundStyle(SBColor.text.primary)
                                    .frame(width: 62, alignment: .trailing)
                                Text(SBFormat.bytes(Double(sample.memoryBytes)))
                                    .font(SBFont.monoS)
                                    .foregroundStyle(SBColor.text.secondary)
                                    .frame(width: 72, alignment: .trailing)
                            }
                            .frame(height: 34)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(SBRowHoverButtonStyle())
                        .accessibilityLabel("\(sample.name)，PID \(sample.pid)")
                        .accessibilityValue("CPU \(SBFormat.percent(sample.cpuPercent))，内存 \(SBFormat.bytes(Double(sample.memoryBytes)))")
                    }
                }
            }
            HStack {
                Spacer()
                SBLinkButton(title: "在进程页查看全部 →") { app.select(.processes) }
            }
        }
    }

    // MARK: - 最近操作

    private var recentAuditCard: some View {
        let recent = Array(store.auditEntries.suffix(4).reversed())
        return SBCard(overline: "最近操作", title: "本地审计 · 最近 4 条", padding: SBSpace.s5) {
            if recent.isEmpty {
                Text("还没有操作记录。所有 L1 / L2 写操作都会留痕在本机。")
                    .font(SBFont.callout)
                    .foregroundStyle(SBColor.text.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .frame(height: 60)
            } else {
                VStack(spacing: 0) {
                    ForEach(recent) { entry in
                        HStack(spacing: SBSpace.s2) {
                            Text(SBFormat.shortTime(entry.timestamp))
                                .font(SBFont.monoS)
                                .foregroundStyle(SBColor.text.tertiary)
                                .frame(width: 40, alignment: .leading)
                            Text(shortModule(entry.module))
                                .font(SBFont.caption)
                                .foregroundStyle(SBColor.text.secondary)
                                .padding(.horizontal, 6)
                                .frame(height: 18)
                                .background(SBColor.bg.sunken, in: RoundedRectangle(cornerRadius: SBRadius.xs, style: .continuous))
                            Text(entry.action)
                                .font(SBFont.callout)
                                .foregroundStyle(SBColor.text.primary)
                                .lineLimit(1)
                            Spacer(minLength: SBSpace.s2)
                            Text(entry.result.displayName)
                                .font(SBFont.caption)
                                .foregroundStyle(auditColor(entry.result))
                        }
                        .frame(height: 32)
                    }
                }
            }
            HStack {
                Spacer()
                SBLinkButton(title: "查看全部审计日志 →") { app.select(.access) }
            }
        }
    }

    private func shortModule(_ module: String) -> String {
        if let range = module.range(of: " ") { return String(module[range.upperBound...]) }
        return module
    }

    private func auditColor(_ result: AuditResult) -> Color {
        switch result {
        case .success: return SBColor.status.success.text
        case .failure: return SBColor.status.danger.text
        case .partial, .degraded: return SBColor.status.warning.text
        case .cancelled: return SBColor.text.tertiary
        case .rolledBack: return SBColor.status.info.text
        }
    }

    // MARK: - 骨架

    private var loadingSkeleton: some View {
        VStack(alignment: .leading, spacing: SBSpace.s4) {
            SBSkeletonBlock(height: 16, width: 260)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: SBSpace.s4)], spacing: SBSpace.s4) {
                ForEach(0..<4, id: \.self) { _ in SBMetricCardSkeleton() }
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 420), spacing: SBSpace.s4)], spacing: SBSpace.s4) {
                ForEach(0..<2, id: \.self) { _ in
                    VStack(alignment: .leading, spacing: SBSpace.s2_5) {
                        SBSkeletonBlock(height: 12, width: 90)
                        ForEach(0..<4, id: \.self) { _ in SBSkeletonBlock(height: 22) }
                    }
                    .sbCardSurface(padding: SBSpace.s5)
                }
            }
        }
        .accessibilityLabel("正在加载总览数据")
    }
}

// MARK: - 指标卡（静态数据卡：hover 仅描边加深，不缩放/不上移）

struct SBMetricCard<Value: View, Graphic: View>: View {
    let overline: String
    let value: Value
    let graphic: Graphic
    let footer: String
    var help: String = ""
    var accessibilityLabel: String = ""
    var accessibilityValue: String = ""
    let action: () -> Void

    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: SBSpace.s3) {
                HStack {
                    SBOverlineText(text: overline)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(hovering ? SBColor.text.secondary : SBColor.text.tertiary)
                }
                value
                graphic
                Text(footer)
                    .font(SBFont.caption)
                    .foregroundStyle(SBColor.text.tertiary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .padding(SBSpace.s5)
            .frame(maxWidth: .infinity, minHeight: 148, alignment: .topLeading)
            .background(SBColor.bg.surface, in: RoundedRectangle(cornerRadius: SBRadius.lg, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: SBRadius.lg, style: .continuous)
                    .strokeBorder(hovering ? SBColor.border.strong : SBColor.border.hairline,
                                  lineWidth: contrast == .increased ? 1.5 : 1)
            }
            .sbShadow(SBShadow.l1(scheme))
            .contentShape(RoundedRectangle(cornerRadius: SBRadius.lg, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { inside in hovering = inside }
        .animation(reduceMotion ? nil : SBMotion.hoverOut, value: hovering)
        .help(help)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityValue(accessibilityValue)
        .accessibilityHint("按下查看对应模块")
    }
}

/// 列表行 hover 底色样式（不缩放、不加阴影）。
struct SBRowHoverButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        SBRowHoverBody(configuration: configuration)
    }
}

private struct SBRowHoverBody: View {
    let configuration: ButtonStyleConfiguration
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        configuration.label
            .padding(.horizontal, SBSpace.s2)
            .background {
                RoundedRectangle(cornerRadius: SBRadius.sm, style: .continuous)
                    .fill(configuration.isPressed ? SBColor.bg.pressed : (hovering ? SBColor.bg.hover : Color.clear))
            }
            .onHover { hovering = $0 }
            .animation(reduceMotion ? nil : SBMotion.hoverOut, value: hovering)
    }
}
