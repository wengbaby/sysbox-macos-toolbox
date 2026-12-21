// OverviewView.swift — 总览（⌘1）：四联读数 + 系统状态 + 快捷动作 + Top 5 + 最近操作（DESIGN-SYSTEM §8.1）

import SwiftUI
import MacToolboxCore

struct OverviewView: View {
    @Environment(AppModel.self) private var app
    @Environment(SBToastCenter.self) private var toasts

    // 性能：页面只观察 OverviewModel 的合并快照（每采样周期 1 次更新），不再订阅整个 ToolboxStore。
    @StateObject private var model = OverviewModel()
    @State private var confirm: SBConfirmRequest? = nil
    /// 页面区实测宽度（窗口宽 − 侧栏）：≥880 → 4 列，600–879 → 2×2，<600 → 1 列（PRD §3.2）。
    @State private var pageWidth: CGFloat = 0

    private var store: ToolboxStore { ToolboxStore.shared }
    private var snap: OverviewSnapshot { model.snapshot }

    private var disk: DiskVolumeInfo? { snap.primaryDisk }
    private var isLoading: Bool { !snap.isLoaded }
    private var cores: Int { snap.cores }
    private var cpuPercent: Double? { snap.cpuPercent }
    private var samplingAnnotation: String {
        let interval = SBFormat.interval(snap.settings.refreshInterval)
        guard let at = snap.sampledAt else { return "系统采样 · \(interval) · 等待首次采样" }
        return "系统采样 · \(interval) · \(SBFormat.time(at))"
    }

    /// 卡片 footer 只有一行：贴短文案；完整口径放 help 与无障碍值。
    private var samplingHelp: String {
        let interval = SBFormat.interval(snap.settings.refreshInterval)
        guard let at = snap.sampledAt else { return "系统采样 · \(interval) · 等待首次采样" }
        return "系统采样 · \(interval) · 上次更新 \(SBFormat.time(at))（host_statistics 内核 tick 差分，0–100）"
    }
    private var memUsed: UInt64 { snap.memUsed }
    private var memTotal: UInt64 { snap.memTotal }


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
        guard let info = snap.systemInfo else { return "正在读取设备信息…" }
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
                SBEqualCardPair(minColumnWidth: 260) {
                    systemStatusCard
                } right: {
                    quickActionsCard
                }
                SBEqualCardPair(minColumnWidth: 260) {
                    topProcessesCard
                } right: {
                    recentAuditCard
                }
            }
        }
        .sbMeasureWidth(into: $pageWidth)
        .task { model.start() }
        // AU-14：⌘R 只递增 token，由当前页自己刷新；总览的数据来自采样镜像，补一次进程/吞吐读取即可。
        .onChange(of: app.refreshToken) { _, _ in
            sbRun {
                await store.refreshProcesses()
                await store.refreshThroughput()
            }
        }
        .onDisappear { model.stop() }
        .sheet(item: $confirm) { request in
            SBConfirmSheet(request: request)
        }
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
            if let info = snap.systemInfo {
                Text("\(info.modelIdentifier) · \(info.architecture)")
                    .font(SBFont.caption)
                    .foregroundStyle(SBColor.text.tertiary)
                    .lineLimit(1)
            }
            Spacer(minLength: SBSpace.s2)
            if let at = snap.sampledAt ?? snap.lastRefreshAt {
                Text("系统采样 \(SBFormat.time(at))")
                    .font(SBFont.monoS)
                    .foregroundStyle(SBColor.text.tertiary)
                    .help(samplingAnnotation)
            }
        }
    }

    @ViewBuilder private var permissionBannerIfNeeded: some View {
        let loc = snap.permissions.locationAuthorization
        let fda = snap.permissions.fullDiskAccess
        // AU-11：与侧栏徽章、页头胶囊同一套判定。
        let locBad = PermissionSummary.locationNeedsAttention(loc)
        let fdaBad = PermissionSummary.fullDiskNeedsAttention(fda)
        if !snap.isDemoMode && (locBad || fdaBad) {
            SBInlineBanner(kind: .warning,
                           title: "部分功能需要授权才能完整工作",
                           message: (locBad ? "定位服务：\(loc.displayName)（Wi-Fi 名称与 BSSID 读取受限）。" : "") + (fdaBad ? "完全磁盘访问：未授权（受保护目录将被跳过）。" : "") + "数据只在本机使用。") {
                SBButton(title: "查看权限", kind: .secondary, size: .small) { app.select(.access) }
            }
        }
    }

    // MARK: - 四联指标卡

    private var metricColumns: [GridItem] {
        let count = pageWidth >= 880 ? 4 : (pageWidth >= 600 ? 2 : 1)
        return Array(repeating: GridItem(.flexible(), spacing: SBSpace.s4), count: count)
    }

    /// 下方两列卡片：与四卡同宽同步拉伸（≥600 两列，窄窗 1 列）。
    private var pairColumns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: SBSpace.s4), count: pageWidth >= 600 ? 2 : 1)
    }

    private var metricsGrid: some View {
        LazyVGrid(columns: metricColumns, spacing: SBSpace.s4) {
            cpuCard
            memCard
            diskCard
            netCard
        }
    }

    private var cpuCard: some View {
        SBMetricCard(overline: "01 · CPU · 全部核心",
                     value: SBReadout(value: cpuPercent.map { String(format: "%.1f", $0) } ?? "—", unit: "%", size: .xl),
                     graphic: SBSparkline(values: snap.cpuHistory, height: 34, valueRange: 0...100, capacity: 48),
                     footer: cpuFooter,
                     help: "全部 CPU 占用（user + system + nice）/ 全部 \(cores) 个逻辑核心；\(samplingHelp)",
                     accessibilityLabel: "全部 CPU 占用",
                     accessibilityValue: "系统级全部 CPU 占用 \(cpuPercent.map { SBFormat.percent($0) } ?? "等待采样")，整机 \(cores) 个逻辑核心，\(samplingHelp)",
                     action: { app.select(.processes) })
    }

    /// CPU footer：一行交代「全部 CPU 占用」口径 + 采样间隔 + 采样时间。
    private var cpuFooter: String {
        let interval = SBFormat.interval(snap.settings.refreshInterval)
        guard let at = snap.sampledAt else { return "全部 CPU 占用 · \(interval) · 等待采样" }
        return "全部 CPU 占用 · \(interval) · \(SBFormat.time(at))"
    }

    private var memCard: some View {
        let loaded = snap.hasMemorySample
        let degraded = snap.memoryHealth.isDegraded
        return SBMetricCard(overline: "02 · MEM",
                     value: SBReadout(value: loaded ? String(format: "%.1f", Double(memUsed) / 1_073_741_824) : "—",
                                      unit: "/ \(SBFormat.bytes(Double(memTotal)))", size: .xl),
                     graphic: SBSparkline(values: snap.memHistory, height: 34, valueRange: 0...100, capacity: 48),
                     footer: memoryFooterDetail,
                     badgeAlternates: degraded ? ["采样异常 · 点击重试"] : (loaded ? memoryBadgeAlternates : []),
                     footerAlternates: degraded ? ["采样异常，正在重试"] : (loaded ? memoryFooterAlternates : ["正在采样内存…"]),
                     badgeTextColor: degraded ? SBColor.status.warning.text : SBColor.text.tertiary,
                     footerLineLimit: 2,
                     footerFont: .system(size: 10),
                     help: degraded ? "内存采样连续失败，点击重试" : "内存：已使用 = App 内存 + 联动内存 + 被压缩（与「活动监视器 → 已使用内存」同口径）；\(memorySwapLine)",
                     accessibilityLabel: "内存使用",
                     accessibilityValue: loaded
                        ? "已使用 \(SBFormat.bytes(Double(memUsed)))，共 \(SBFormat.bytes(Double(memTotal)))，App 内存 \(gb(snap.memApp)) GB，联动内存 \(gb(snap.memWired)) GB，被压缩 \(gb(snap.memCompressed)) GB，\(memorySwapLine)"
                        : "内存采样中，共 \(SBFormat.bytes(Double(memTotal)))",
                     action: {
                         if degraded { Task { store.refreshSystemMemory() } }
                         else { app.select(.processes) }
                     })
    }

    private func gb(_ bytes: UInt64) -> String {
        String(format: "%.1f", Double(bytes) / 1_073_741_824)
    }

    /// 副行三项（I.2）：首选全称；4 列窄卡放不下时依次降级为紧凑文案，最后一级永远能放下。
    private var memoryFooterAlternates: [String] {
        let app = gb(snap.memApp), wired = gb(snap.memWired), compressed = gb(snap.memCompressed)
        // 显式两行，避免 1180 把数值与单位拆开；用 NBSP 绑住数值+GB。
        return ["App 内存 \(app)\u{00A0}GB\n联动内存 \(wired)\u{00A0}GB · 被压缩 \(compressed)\u{00A0}GB"]
    }

    private var memoryFooterDetail: String { memoryFooterAlternates.first ?? "内存" }

    /// 交换 / 压力上移到卡片右上角（PRD P0-1），窄卡只留压力。
    private var memoryBadgeAlternates: [String] {
        let pressure = snap.memoryPressure?.levelDescription ?? "未知"
        guard let mp = snap.memoryPressure else { return ["压力 \(pressure)"] }
        return ["交换 \(SBFormat.bytesInt(mp.swapUsedBytes ?? 0)) · 压力 \(pressure)", "压力 \(pressure)"]
    }

    private var memorySwapLine: String {
        guard let mp = snap.memoryPressure else { return "内存压力未知（待采样）" }
        return "交换 \(SBFormat.bytesInt(mp.swapUsedBytes ?? 0)) · 压力 \(mp.levelDescription)"
    }

    private var diskCard: some View {
        let usedFraction = disk.map { $0.totalBytes > 0 ? Double($0.usedBytes) / Double($0.totalBytes) : 0 } ?? 0
        let usedColor: Color = usedFraction >= 0.92 ? SBColor.status.danger.text
            : (usedFraction >= 0.85 ? SBColor.status.warning.text : SBColor.text.primary)
        return SBMetricCard(overline: "03 · DISK",
                     value: SBReadout(value: disk.map { SBFormat.bytes(Double($0.usedBytes)) } ?? "—",
                                      unit: disk.map { "/ \(SBFormat.bytes(Double($0.totalBytes)))" },
                                      size: .xl, valueColor: usedColor),
                     graphic: SBStorageBar(usedFraction: disk?.usedFraction ?? 0,
                                          purgeableFraction: disk.map { $0.totalBytes > 0 ? Double($0.purgeableBytes) / Double($0.totalBytes) : 0 } ?? 0,
                                          height: 12, showHatch: false),
                     footer: diskFooter,
                     help: "磁盘：实际已用（总容量 − 立即可用）/ 总容量；可清除空间为系统估算" + (disk?.snapshotCount.map { "；本地快照 \($0) 个" } ?? ""),
                     accessibilityLabel: "磁盘使用",
                     accessibilityValue: disk.map { "已用 \(SBFormat.bytesInt($0.usedBytes))，共 \(SBFormat.bytesInt($0.totalBytes))，可清除 \(SBFormat.bytesInt($0.purgeableBytes))" } ?? "暂无磁盘数据",
                     action: { app.openTools(tab: .disk) })
    }

    private var diskFooter: String {
        guard let disk else { return "暂无卷信息" }
        let usedFraction = disk.totalBytes > 0 ? Double(disk.usedBytes) / Double(disk.totalBytes) : 0
        var parts: [String] = []
        if usedFraction >= 0.92 { parts.append("空间严重不足") }
        else if usedFraction >= 0.85 { parts.append("空间紧张") }
        parts.append("可清除 \(SBFormat.bytesInt(disk.purgeableBytes))")
        return parts.joined(separator: " · ")
    }

    private var netCard: some View {
        SBMetricCard(overline: "04 · NET",
                     value: VStack(alignment: .leading, spacing: 2) {
                         HStack(alignment: .firstTextBaseline, spacing: 4) {
                             Text("↓").font(SBFont.callout).foregroundStyle(SBColor.trace.primary)
                             SBReadout(value: SBFormat.rate(snap.latestThroughput.rxBytesPerSecond), size: .m)
                         }
                         HStack(alignment: .firstTextBaseline, spacing: 4) {
                             Text("↑").font(SBFont.caption).foregroundStyle(SBColor.trace.secondary)
                             Text(SBFormat.rate(snap.latestThroughput.txBytesPerSecond))
                                 .font(SBFont.monoM)
                                 .foregroundStyle(SBColor.text.secondary)
                         }
                     },
                     graphic: SBSparkline(values: snap.netHistory, height: 34),
                     footer: netFooter,
                     help: "系统总吞吐（getifaddrs 计数器差值，2 s 采样）",
                     accessibilityLabel: "网络吞吐",
                     accessibilityValue: "下载 \(SBFormat.rate(snap.latestThroughput.rxBytesPerSecond))，上传 \(SBFormat.rate(snap.latestThroughput.txBytesPerSecond))",
                     action: { app.openNetwork(tab: .traffic) })
    }

    private var netFooter: String {
        let iface = snap.defaultRoute.map { "\($0.interfaceName) 默认路由" } ?? "系统总吞吐"
        // 1180 pt 下页脚只有 ~170 pt：缩短为「22/30 接口 · en0 默认路由」，避免省略号吞掉口径。
        return "\(snap.displayedInterfaceCount)/\(snap.interfaceCount) 接口 · \(iface)"
    }

    // MARK: - 系统状态

    private var systemStatusCard: some View {
        SBCard(overline: "系统状态", title: "一眼看清当前连接与权限", padding: SBSpace.s5, fillsHeight: true) {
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
            HStack(alignment: .top, spacing: SBSpace.s2_5) {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(color)
                    .frame(width: 16, height: 16)
                    .padding(.top, 2)
                // 设计验收 DR-02：名称收窄到 44 pt，值允许 2 行并优先占用剩余宽度；
                // 权限 / 代理等长值不再被截成「未…」。
                Text(name)
                    .font(SBFont.bodyMedium)
                    .foregroundStyle(SBColor.text.secondary)
                    .frame(width: 44, alignment: .leading)
                    .padding(.top, 1)
                Text(value)
                    .font(SBFont.monoM)
                    .foregroundStyle(SBColor.text.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .layoutPriority(1)
                Spacer(minLength: SBSpace.s1)
                if let trailing {
                    Text(trailing)
                        .font(SBFont.caption)
                        .foregroundStyle(trailingKind == .warning ? SBColor.status.warning.text : SBColor.text.tertiary)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.top, 1)
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(SBColor.text.tertiary)
                    .padding(.top, 3)
            }
            .padding(.vertical, 5)
            .frame(minHeight: 36)
            .contentShape(Rectangle())
        }
        .buttonStyle(SBRowHoverButtonStyle())
        .help([name, value, trailing].compactMap { $0 }.joined(separator: " · "))
        .accessibilityLabel(name)
        .accessibilityValue([value, trailing].compactMap { $0 }.joined(separator: "，"))
    }

    private var wifiStatusRow: some View {
        let w = snap.wifi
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
        let services = snap.proxyServices.filter { $0.isEnabled }
        let active = services.first
        let config = active.flatMap { snap.proxyConfigurations[$0.name] }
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
        if let b = snap.battery, b.hasBattery {
            let state = b.isCharging ? "充电中" : (b.isPluggedIn ? "已接电" : "电池供电")
            let health = b.healthPercent.map { "健康 \(String(format: "%.0f", $0))%" } ?? "健康 —"
            return statusRow(symbol: b.isCharging ? "battery.75" : "battery.50", color: SBColor.text.secondary, name: "电池",
                             value: "\(b.currentCapacityPercent ?? 0)% · \(state) · \(health)",
                             trailing: b.cycleCount.map { "循环 \($0) 次" }) { app.openTools(tab: .battery) }
        }
        return statusRow(symbol: "powerplug", color: SBColor.text.secondary, name: "电池", value: "交流供电（未检测到内置电池）", trailing: nil) { app.openTools(tab: .battery) }
    }

    private var permissionStatusRow: some View {
        let p = snap.permissions
        // AU-11：与侧栏徽章、页头胶囊同一判定；`.unknown` 写「待确认」，不再谎称「未授权」。
        let locText = p.locationAuthorization == .unknown ? "定位 待确认" : (p.locationAuthorization == .authorized ? "定位 已授权" : "定位 \(p.locationAuthorization.displayName)")
        let fdaText = p.fullDiskAccess == .unknown ? "完全磁盘访问 待确认" : (p.fullDiskAccess == .likelyGranted ? "完全磁盘访问 已授权" : "完全磁盘访问 未授权")
        let bad = PermissionSummary.requiresAttention(p)
        let pending = !bad && PermissionSummary.hasUnconfirmed(p)
        return statusRow(symbol: bad ? "exclamationmark.triangle.fill" : "checkmark.shield.fill",
                         color: bad ? SBColor.status.warning.fill : (pending ? SBColor.text.secondary : SBColor.status.success.fill),
                         name: "权限", value: "\(locText) · \(fdaText)",
                         trailing: bad ? "去授权" : (pending ? "待确认" : "正常"),
                         trailingKind: bad ? .warning : (pending ? .neutral : .success)) { app.select(.access) }
    }

    // MARK: - 快捷动作

    private var quickActionsCard: some View {
        SBCard(overline: "快捷动作", title: "白名单动作 · 写入前预览 · 可回滚", padding: SBSpace.s5, fillsHeight: true) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: SBSpace.s2), GridItem(.flexible(), spacing: SBSpace.s2)], spacing: SBSpace.s2) {
                SBButton(title: "切换代理方案", systemImage: "arrow.triangle.swap", kind: .secondary, size: .regular, fillWidth: true) { cycleProxy() }
                SBButton(title: "刷新 DNS 缓存", systemImage: "arrow.triangle.2.circlepath", kind: .secondary, size: .regular, fillWidth: true) { askFlushDNS() }
                SBButton(title: snap.sleepInhibitState.active ? "结束防休眠" : "防休眠 \(store.settings.sleepInhibitMinutes) 分钟", systemImage: "cup.and.saucer", kind: .secondary, size: .regular, fillWidth: true) {
                    sbRun { _ = await store.performQuickAction(.toggleSleepInhibit) }
                }
                SBButton(title: snap.hiddenFilesShown ? "隐藏隐藏文件" : "显示隐藏文件", systemImage: "eye", kind: .secondary, size: .regular, fillWidth: true) {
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
                if snap.sleepInhibitState.active, let expires = snap.sleepInhibitState.expiresAt {
                    Text("防休眠生效中 · 至 \(SBFormat.shortTime(expires))")
                        .font(SBFont.caption).foregroundStyle(SBColor.status.success.text)
                } else if snap.isDemoMode {
                    Text("演示模式：快捷动作不会修改真实系统").font(SBFont.caption).foregroundStyle(SBColor.text.tertiary)
                }
                Spacer()
                SBLinkButton(title: "更多动作 →") { app.openTools(tab: .quick) }
            }
        }
    }

    private func cycleProxy() {
        guard !snap.proxyProfiles.isEmpty else {
            toasts.show(kind: .info, title: "还没有代理方案", message: "在代理页新建方案后即可一键切换。", mergeKey: "no-profile")
            app.select(.proxy)
            return
        }
        let next: ProxyProfile
        if let profile = snap.activeProxyProfile,
           let idx = snap.proxyProfiles.firstIndex(where: { $0.id == profile.id }) {
            next = snap.proxyProfiles[(idx + 1) % snap.proxyProfiles.count]
        } else {
            next = snap.proxyProfiles[0]
        }
        let profile = next
        let services = snap.proxyServices.filter { $0.isEnabled }.map(\.name)
        // 写系统代理前先展示影响清单（L2 预确认），不再从快捷动作直接调起系统授权（Ponytail P1-1）。
        confirm = SBConfirmRequest(
            kind: .warning,
            systemImage: "arrow.triangle.swap",
            title: "切换到代理方案「\(profile.name)」？",
            message: "将把该方案写入所有已启用的网络服务，覆盖当前系统代理配置。写入前自动保存修改前快照，可随时回滚。",
            impacts: [
                SBImpactItem(label: "目标服务", value: services.isEmpty ? "没有已启用的网络服务" : services.joined(separator: "、")),
                SBImpactItem(label: "目标配置", value: profile.configuration.summary),
                SBImpactItem(label: "权限级别", value: "管理员授权（每次认证，不缓存密码）"),
                SBImpactItem(label: "可逆性", value: "是，写入前自动保存快照，可一键回滚")
            ],
            requiresAdmin: true,
            confirmTitle: "授权并切换",
            onConfirm: { [store] in
                let result = await store.applyProxyProfile(profile, confirmed: true)
                if result.success || result.message.contains("取消") { return nil }
                return result.message
            })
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
        let top = snap.top
        return SBCard(overline: "资源占用 TOP 5", title: "按 CPU 排序 · 共 \(snap.processCount) 个进程", padding: SBSpace.s5, fillsHeight: true) {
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
                        .accessibilityLabel(sample.name + "，PID " + String(sample.pid))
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
        let recent = snap.auditRecent
        return SBCard(overline: "最近操作", title: "本地审计 · 最近 4 条", padding: SBSpace.s5, fillsHeight: true) {
            if recent.isEmpty {
                Text("还没有操作记录。所有写操作都会留痕在本机。")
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
                            Text(sbDisplayModule(entry.module))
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
            LazyVGrid(columns: metricColumns, spacing: SBSpace.s4) {
                ForEach(0..<4, id: \.self) { _ in SBMetricCardSkeleton() }
            }
            LazyVGrid(columns: pairColumns, spacing: SBSpace.s4) {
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
    /// 右上角轻量角标（如内存卡的「交换 · 压力」）：按顺序降级，第一个能放下的才显示。
    var badgeAlternates: [String] = []
    /// 副行降级文案（如内存三项）：为空时直接渲染 `footer`；非空时第一项即 `footer`。
    var footerAlternates: [String] = []
    var badgeTextColor: Color = SBColor.text.tertiary
    var footerLineLimit: Int = 1
    var footerFont: Font = SBFont.caption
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
                HStack(spacing: SBSpace.s2) {
                    SBOverlineText(text: overline)
                    Spacer(minLength: SBSpace.s1)
                    if !badgeAlternates.isEmpty {
                        ViewThatFits(in: .horizontal) {
                            ForEach(badgeAlternates, id: \.self) { text in
                                Text(text)
                                    .font(SBFont.caption)
                                    .foregroundStyle(badgeTextColor)
                                    .lineLimit(1)
                            }
                        }
                    }
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(hovering ? SBColor.text.secondary : SBColor.text.tertiary)
                }
                // 固定值槽 / 图形槽：四卡内容高度一致，宽度变化时不再出现高度差（PRD §3.2）。
                value
                    .frame(maxWidth: .infinity, minHeight: 42, alignment: .bottomLeading)
                graphic
                    .frame(maxWidth: .infinity, minHeight: 34, maxHeight: 34, alignment: .leading)
                if footerLineLimit > 1, let primary = footerAlternates.first {
                    // 1180/1440 四卡内宽放不下全称单行：允许两行，保留 App/联动/被压缩 标签。
                    Text(primary)
                        .font(footerFont)
                        .foregroundStyle(SBColor.text.tertiary)
                        .lineLimit(footerLineLimit)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .help(footer)
                } else if footerAlternates.isEmpty {
                    Text(footer)
                        .font(SBFont.caption)
                        .foregroundStyle(SBColor.text.tertiary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.9)
                        .truncationMode(.tail)
                } else {
                    // 宽度不够时换更短的文案，绝不截断（验收 I.2 的 960 档要求单行完整）。
                    ViewThatFits(in: .horizontal) {
                        ForEach(footerAlternates, id: \.self) { text in
                            Text(text)
                                .font(SBFont.caption)
                                .foregroundStyle(SBColor.text.tertiary)
                                .lineLimit(1)
                        }
                    }
                    .help(footer)
                }
            }
            .padding(SBSpace.s5)
            .frame(maxWidth: .infinity, minHeight: 156, maxHeight: .infinity, alignment: .topLeading)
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
