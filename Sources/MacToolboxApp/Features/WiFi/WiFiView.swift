// WiFiView.swift — Wi-Fi（⌘5）：当前连接 + 信号质量 + 信道拥塞 + 附近网络 + 定位权限降级（DESIGN-SYSTEM §8.5）
// 评审边界：无定位权限时 ssid/bssid == nil 是系统脱敏，不是「未连接」；显示明确占位与授权入口，绝不渲染空列表冒充无信号。

import SwiftUI
import AppKit
import MacToolboxCore

struct WiFiView: View {
    @EnvironmentObject private var store: ToolboxStore
    @Environment(AppModel.self) private var app
    @Environment(SBToastCenter.self) private var toasts
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var band: SBWiFiBand = .ghz5
    @State private var searchText = ""
    @State private var connectTarget: WiFiNetwork? = nil
    @State private var confirm: SBConfirmRequest? = nil
    @State private var rssiHistory: [Double] = []
    @State private var bannerDismissed = false
    @State private var didLoad = false
    @State private var didAutoPickBand = false
    @State private var focusSearchFlag = false
    @State private var didRestorePageState = false
    /// 页面区实测宽度（窗口宽 − 侧栏）：≥880 → 2 列，<880 → 1 列（PRD §3.5）。
    @State private var pageWidth: CGFloat = 0

    private var wifi: WiFiSnapshot { store.wifi }
    private var current: WiFiCurrentInfo? { wifi.current }
    private var auth: LocationAuthorizationState { wifi.locationAuthorization == .unknown ? store.permissions.locationAuthorization : wifi.locationAuthorization }
    private var locationGranted: Bool { auth == .authorized }
    private var powerOff: Bool { current?.powerOn == false }

    var body: some View {
        Group {
            if !didLoad && !wifi.isAvailable {
                loadingView
            } else if !wifi.isAvailable {
                SBPageScroll {
                    SBEmptyState(kind: .hardware, title: "未检测到活跃的 Wi-Fi 接口",
                                 message: wifi.message ?? "这台 Mac 没有可用的无线网卡，或无线已关闭。",
                                 primaryTitle: "打开网络设置", primaryImage: "arrow.up.right.square",
                                 primaryAction: { store.openSystemSettings(.wifi) },
                                 secondaryTitle: "重新读取", secondaryAction: { sbRun { await store.refreshWiFi() } })
                }
            } else if powerOff {
                SBPageScroll {
                    SBEmptyState(kind: .hardware, title: "Wi-Fi 已关闭",
                                 message: "打开 Wi-Fi 电源后才能读取当前连接与附近网络。",
                                 primaryTitle: "打开 Wi-Fi", primaryImage: "wifi",
                                 primaryAction: { askPowerOn() },
                                 secondaryTitle: "打开网络设置", secondaryAction: { store.openSystemSettings(.wifi) })
                }
            } else {
                content
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(SBColor.bg.canvas)
        .sbMeasureWidth(into: $pageWidth)
        .task {
            guard !didLoad else { return }
            await store.refreshWiFi()
            didLoad = true
            autoPickBandIfNeeded()
            if let rssi = store.wifi.current?.rssi {
                rssiHistory = [Double(rssi)]
            }
        }
        .onReceive(store.$wifi) { snapshot in
            guard app.selection == .wifi else { return }
            if let rssi = snapshot.current?.rssi {
                rssiHistory.append(Double(rssi))
                if rssiHistory.count > 30 { rssiHistory.removeFirst(rssiHistory.count - 30) }
            }
        }
        .onAppear {
            store.setWiFiRefreshEnabled(true)
            guard !didRestorePageState else { return }
            didRestorePageState = true
            band = app.wifiBand
            searchText = app.wifiSearchText
        }
        .onDisappear {
            store.setWiFiRefreshEnabled(false)
            app.wifiBand = band
            app.wifiSearchText = searchText
        }
        .onChange(of: app.refreshToken) { _, _ in sbRun { await store.refreshWiFi() } }
        .onChange(of: app.searchFocusToken) { _, _ in focusSearchFlag = true }
        .sheet(item: $connectTarget) { network in
            WiFiConnectSheet(network: network)
        }
        .sheet(item: $confirm) { request in SBConfirmSheet(request: request) }
    }

    private var loadingView: some View {
        SBPageScroll {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: SBSpace.s4), count: twoColumns ? 2 : 1), spacing: SBSpace.s4) {
                ForEach(0..<2, id: \.self) { _ in
                    VStack(alignment: .leading, spacing: SBSpace.s3) {
                        SBSkeletonBlock(height: 10, width: 80)
                        SBSkeletonBlock(height: 22, width: 180)
                        SBSkeletonBlock(height: 14, width: 220)
                        SBSkeletonBlock(height: 14, width: 200)
                    }
                    .sbCardSurface(padding: SBSpace.s5)
                }
            }
            SBSkeletonBlock(height: 12, width: 120)
        }
        .accessibilityLabel("正在读取 Wi-Fi 状态")
    }

    // MARK: - 主内容

    private var content: some View {
        SBPageScroll(spacing: SBSpace.s4) {
            pageBar
            if !locationGranted && !bannerDismissed {
                locationBanner
            }
            if twoColumns {
                // Grid 行高由该行最高卡片决定：同排两张卡底边齐平（Spacer 撑高，不缩短卡片）。
                Grid(horizontalSpacing: SBSpace.s4, verticalSpacing: SBSpace.s4) {
                    GridRow {
                        currentCard
                        signalCard
                    }
                    GridRow {
                        channelCard
                        nearbyCard
                    }
                }
            } else {
                VStack(spacing: SBSpace.s4) {
                    currentCard
                    signalCard
                    channelCard
                    nearbyCard
                }
            }
        }
    }

    private var twoColumns: Bool { pageWidth >= 880 }

    private var pageBar: some View {
        HStack(alignment: .center, spacing: SBSpace.s2) {
            VStack(alignment: .leading, spacing: 2) {
                Text(displayedSSID ?? "SSID 已隐藏")
                    .font(SBFont.section)
                    .foregroundStyle(SBColor.text.primary)
                    .lineLimit(1)
                Text("接口 \(current?.interfaceName ?? "—") · \(current?.band ?? "—") · 信道 \(current?.channel.map { "\($0)" } ?? "—")")
                    .font(SBFont.caption)
                    .foregroundStyle(SBColor.text.tertiary)
            }
            Spacer(minLength: SBSpace.s2)
            SBButton(title: "重新扫描", systemImage: "arrow.clockwise", kind: .secondary, size: .small, isLoading: store.isScanningWiFi) {
                scanNow()
            }
            SBButton(title: "断开", kind: .secondary, size: .small, isEnabled: current?.isAssociated == true,
                     help: (current?.isAssociated == true) ? "断开当前 Wi-Fi 连接" : "当前未连接任何网络") {
                askDisconnect()
            }
            SBButton(title: "关闭 Wi-Fi", systemImage: "wifi.slash", kind: .secondary, size: .small) {
                askPowerOff()
            }
        }
    }

    private var displayedSSID: String? {
        if let ssid = current?.ssid, !ssid.isEmpty { return ssid }
        return nil
    }

    private var locationBanner: some View {
        SBInlineBanner(kind: .warning,
                       title: "读取 Wi-Fi 名称与 BSSID 需要定位权限",
                       message: "macOS 14 起要求定位授权。仅用于读取 SSID/BSSID 与扫描结果，数据不离开本机。其余指标（RSSI、Noise、SNR、信道、速率）不受影响。") {
            SBButton(title: auth == .notDetermined ? "去授权" : "打开定位设置", systemImage: "location", kind: .secondary, size: .small) {
                if auth == .notDetermined {
                    store.requestLocationAuthorization()
                } else {
                    store.openLocationSettings()
                }
            }
            SBLinkButton(title: "稍后再说") { bannerDismissed = true }
        }
    }

    // MARK: - 当前连接卡

    private var currentCard: some View {
        SBCard(overline: "当前连接", padding: SBSpace.s5, spacing: SBSpace.s3, fillsHeight: true) {
            HStack(alignment: .firstTextBaseline, spacing: SBSpace.s2) {
                if let ssid = displayedSSID {
                    Text(ssid).font(.system(size: 17, weight: .semibold)).foregroundStyle(SBColor.text.primary).lineLimit(1).truncationMode(.tail)
                } else {
                    HStack(spacing: 6) {
                        Image(systemName: "lock.fill").font(.system(size: 12, weight: .medium)).foregroundStyle(SBColor.text.tertiary)
                        Text(current?.isAssociated == true ? "—（名称受限）" : "未连接")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(SBColor.text.secondary)
                    }
                }
                Spacer(minLength: SBSpace.s2)
                if let sec = current?.security, !sec.isEmpty {
                    SBStatusBadge(text: sec, kind: .neutral, systemImage: "lock.fill", compact: true)
                }
            }
            VStack(alignment: .leading, spacing: SBSpace.s2) {
                SBKVRow(label: "BSSID", value: current?.bssid ?? (locationGranted ? "—" : "—（受限）"))
                SBKVRow(label: "频段", value: current?.band ?? "—")
                SBKVRow(label: "信道", value: current?.channel.map { "\($0)" } ?? "—")
                SBKVRow(label: "频宽", value: current?.channelWidthMHz.map { "\($0) MHz" } ?? "—")
                SBKVRow(label: "国家码", value: current?.countryCode ?? "—")
                SBKVRow(label: "PHY", value: current?.phyMode ?? "—")
                SBKVRow(label: "接口", value: current?.interfaceName ?? "—")
                SBKVRow(label: "硬件地址", value: current?.hardwareAddress ?? "—")
            }
            if let note = current?.note, !note.isEmpty {
                Text(note).font(SBFont.caption).foregroundStyle(SBColor.text.tertiary).fixedSize(horizontal: false, vertical: true)
            }
            if current?.isAssociated != true {
                Text("当前接口未关联任何 Wi-Fi 网络。")
                    .font(SBFont.caption).foregroundStyle(SBColor.status.warning.text)
            }
        }
    }

    // MARK: - 信号质量卡

    private var signalCard: some View {
        SBCard(overline: "信号质量", padding: SBSpace.s5, spacing: SBSpace.s3, fillsHeight: true) {
            HStack(alignment: .firstTextBaseline, spacing: SBSpace.s3) {
                if let rssi = current?.rssi {
                    SBReadout(value: "−\(abs(rssi))", unit: "dBm", size: .xl)
                } else {
                    SBReadout(value: "—", unit: "dBm", size: .xl)
                }
                Spacer(minLength: SBSpace.s2)
                SBStatusBadge(text: current?.qualityLabel ?? "未知", kind: qualityKind, systemImage: "cellularbars", compact: false)
            }
            HStack(spacing: SBSpace.s4) {
                metricPill(label: "Noise", value: current?.noise.map { "−\(abs($0)) dBm" } ?? "—")
                metricPill(label: "SNR", value: current?.snr.map { "\($0) dB" } ?? "—")
                metricPill(label: "Tx Rate", value: current?.transmitRateMbps.map { String(format: "%.0f Mbps", $0) } ?? "—")
            }
            HStack(spacing: SBSpace.s2) {
                signalBars(level: signalLevel)
                Text(signalLevelText)
                    .font(SBFont.caption)
                    .foregroundStyle(SBColor.text.secondary)
                Spacer()
                Text("依据 SNR 评级")
                    .font(SBFont.caption)
                    .foregroundStyle(SBColor.text.tertiary)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("RSSI 趋势（最近 \(max(rssiHistory.count, 0)) 次采样）")
                    .font(SBFont.caption)
                    .foregroundStyle(SBColor.text.tertiary)
                if rssiHistory.count >= 4 {
                    // 固定 −95…−30 dBm 量程 + 30 个采样槽：1 dBm 波动不再被 min-max 拉伸成断崖。
                    SBSparkline(values: rssiHistory, height: 34, valueRange: -95...(-30), capacity: 30)
                } else {
                    Text("采样不足（\(rssiHistory.count)/4）：累计 4 次采样后绘制趋势。")
                        .font(SBFont.caption)
                        .foregroundStyle(SBColor.text.tertiary)
                        .frame(height: 34, alignment: .center)
                }
            }
            Spacer(minLength: 0)
        }
    }

    private func metricPill(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(SBFont.overline).foregroundStyle(SBColor.text.tertiary)
            Text(value).font(SBFont.monoM).foregroundStyle(SBColor.text.primary).lineLimit(1).minimumScaleFactor(0.8)
        }
        .padding(.horizontal, SBSpace.s2_5)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(SBColor.bg.sunken, in: RoundedRectangle(cornerRadius: SBRadius.md, style: .continuous))
    }

    private var signalLevel: Int {
        switch current?.qualityLabel {
        case "极佳", "优秀": return 4
        case "良好": return 3
        case "一般": return 2
        case "较差", "很差": return 1
        default: return 0
        }
    }

    private var signalLevelText: String {
        guard current?.rssi != nil else { return "信号未知" }
        return "信号等级：\(current?.qualityLabel ?? "未知")（\(signalLevel)/4）"
    }

    private var qualityKind: SBStatusKind {
        switch current?.qualityLabel {
        case "极佳", "优秀", "良好": return .success
        case "一般": return .warning
        case "较差", "很差": return .danger
        default: return .neutral
        }
    }

    private func signalBars(level: Int) -> some View {
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(0..<4, id: \.self) { i in
                RoundedRectangle(cornerRadius: 1, style: .continuous)
                    .fill(i < level ? SBColor.trace.primary : SBColor.bg.sunken)
                    .frame(width: 4, height: CGFloat(6 + i * 3))
            }
        }
        .accessibilityHidden(true)
    }

    // MARK: - 信道拥塞

    private var bandAPs: [SBChannelAP] {
        var list: [SBChannelAP] = []
        for network in wifi.networks {
            guard let ch = network.channel, networkBand(network) == band else { continue }
            let isCurrent = (network.bssid != nil && network.bssid == current?.bssid) || (network.ssid != nil && network.ssid == current?.ssid && current?.ssid != nil)
            list.append(SBChannelAP(id: network.id, ssid: network.ssid, bssid: network.bssid ?? "—", channel: ch,
                                    widthMHz: network.channelWidthMHz ?? 20, rssi: network.rssi, isCurrent: isCurrent, security: network.security))
        }
        if let cur = current, let ch = cur.channel, currentBand == band, !list.contains(where: { $0.isCurrent }) {
            list.append(SBChannelAP(id: "current-ap", ssid: cur.ssid, bssid: cur.bssid ?? "—", channel: ch,
                                    widthMHz: cur.channelWidthMHz ?? 20, rssi: cur.rssi ?? -90, isCurrent: true, security: cur.security))
        }
        return list
    }

    private var currentBand: SBWiFiBand {
        if let b = bandFromString(current?.band) { return b }
        if let ch = current?.channel { return ch <= 14 ? .ghz2_4 : .ghz5 }
        return .ghz5
    }

    private var channelCard: some View {
        SBCard(padding: SBSpace.s5, spacing: SBSpace.s3, fillsHeight: true) {
            // top 对齐：与 nearbyCard（含 28pt 搜索框）的 header 顶线一致，overline 不再被居中下压。
            HStack(alignment: .top, spacing: SBSpace.s2) {
                SBOverlineText(text: "信道拥塞分布")
                Spacer()
                HStack(spacing: SBSpace.s3) {
                    HStack(spacing: 4) {
                        Image(systemName: "triangle.fill").font(.system(size: 7)).rotationEffect(.degrees(180)).foregroundStyle(SBColor.accent.fill)
                        Text("本机（实心琥珀）").font(SBFont.caption).foregroundStyle(SBColor.text.secondary)
                    }
                    HStack(spacing: 4) {
                        RoundedRectangle(cornerRadius: 1).strokeBorder(SBColor.trace.primary, lineWidth: 1).frame(width: 10, height: 8)
                        Text("邻居 AP（青描边）").font(SBFont.caption).foregroundStyle(SBColor.text.secondary)
                    }
                }
            }
            SBSegmentedTabs(options: SBWiFiBand.allCases.map { SBSegmentedOption(id: $0, title: $0.displayName) }, selection: $band)
            if bandAPs.isEmpty {
                VStack(spacing: SBSpace.s2) {
                    Text("未扫描到 \(band.displayName) 的 AP")
                        .font(SBFont.bodyMedium).foregroundStyle(SBColor.text.secondary)
                    Text(wifi.lastScanAt == nil ? "点击「重新扫描」以读取附近网络；信道分布来自扫描结果。" : "本次扫描没有发现该频段的 AP（或此 Mac 不在此频段工作）。")
                        .font(SBFont.caption).foregroundStyle(SBColor.text.tertiary)
                    SBButton(title: "扫描附近网络", systemImage: "wifi", kind: .secondary, size: .small, isLoading: store.isScanningWiFi) { scanNow() }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 180)
                .background(SBColor.bg.sunken, in: RoundedRectangle(cornerRadius: SBRadius.md, style: .continuous))
            } else {
                SBChannelChart(aps: bandAPs, band: band, height: 222)
            }
            Spacer(minLength: 0)
            Text(channelSummary)
                .font(SBFont.caption)
                .foregroundStyle(SBColor.text.tertiary)
        }
    }

    private var channelSummary: String {
        let aps = bandAPs
        let mine = aps.first(where: { $0.isCurrent })
        if aps.count <= 1 {
            return "\(band.displayName) 未扫描到邻居网络（仅显示本机信道 \(mine?.channel ?? current?.channel ?? 0)）"
        }
        let counts = Dictionary(grouping: aps, by: { $0.channel }).mapValues { $0.count }
        let busiest = counts.max(by: { $0.value < $1.value })
        var parts: [String] = ["\(band.displayName) 共 \(aps.count) 个 AP"]
        if let busiest { parts.append("信道 \(busiest.key) 最拥挤（\(busiest.value) 个）") }
        if let mine { parts.append("本机位于信道 \(mine.channel)，RSSI \(SBFormat.rssi(mine.rssi))") }
        return parts.joined(separator: " · ")
    }

    // MARK: - 附近网络

    private var filteredNetworks: [WiFiNetwork] {
        var list = wifi.networks
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !q.isEmpty {
            list = list.filter { ($0.ssid ?? "").lowercased().contains(q) || ($0.bssid ?? "").lowercased().contains(q) }
        }
        let visible = list.filter { !($0.ssid ?? "").isEmpty }
        let hidden = list.filter { ($0.ssid ?? "").isEmpty }
        return visible.sorted { $0.rssi > $1.rssi } + hidden
    }

    private var nearbyCard: some View {
        SBCard(padding: SBSpace.s5, spacing: SBSpace.s3, fillsHeight: true) {
            HStack(alignment: .top, spacing: SBSpace.s2) {
                SBOverlineText(text: "附近网络")
                Text(nearbySummary)
                    .font(SBFont.caption).foregroundStyle(SBColor.text.tertiary)
                Spacer()
                SBSearchField(placeholder: "搜索名称 / BSSID", text: $searchText, width: 200, focusTrigger: focusSearchFlag) { focusSearchFlag = false }
            }
            if filteredNetworks.isEmpty {
                if store.isScanningWiFi {
                    HStack(spacing: SBSpace.s2) {
                        ProgressView().controlSize(.small)
                        Text("正在扫描附近网络…（CoreWLAN 后台队列，通常 1–4 秒）").font(SBFont.callout).foregroundStyle(SBColor.text.secondary)
                    }
                    .frame(maxWidth: .infinity).frame(height: 96)
                } else if wifi.lastScanAt == nil {
                    SBEmptyState(kind: .noData, title: "尚未扫描附近网络",
                                 message: "扫描仅在手动触发时进行，不后台轮询；结果受定位授权与系统限制。",
                                 primaryTitle: "扫描附近网络", primaryImage: "wifi", primaryAction: { scanNow() })
                } else {
                    SBEmptyState(kind: searchText.isEmpty ? .noData : .noResults,
                                 title: searchText.isEmpty ? "未扫描到附近网络" : "没有匹配「\(searchText)」的网络",
                                 message: searchText.isEmpty ? "请确认 Wi-Fi 已开启、定位已授权后重试；系统可能限制了扫描结果。" : "试试其他名称、BSSID，或清除搜索。",
                                 primaryTitle: searchText.isEmpty ? "重新扫描" : "清除搜索",
                                 primaryImage: searchText.isEmpty ? "arrow.clockwise" : "xmark.circle",
                                 primaryAction: { if searchText.isEmpty { scanNow() } else { searchText = "" } })
                }
            } else {
                networkTable
            }
            Spacer(minLength: 0)
            Text("仅显示已扫描到的结果；扫描由 CoreWLAN 在后台队列执行，仅在手动触发时进行。")
                .font(SBFont.caption).foregroundStyle(SBColor.text.tertiary)
        }
    }

    private var nearbySummary: String {
        let count = wifi.networks.count
        if store.isScanningWiFi { return "扫描中…" }
        if let at = wifi.lastScanAt { return "\(count) 个 · 最近扫描 \(SBFormat.time(at))" }
        return "尚未扫描"
    }

    private var networkTable: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Text("名称").frame(maxWidth: .infinity, alignment: .leading)
                Text("信号").frame(width: 118, alignment: .leading)
                Text("频段 / 信道 / 频宽").frame(width: 172, alignment: .leading)
                Text("安全").frame(width: 110, alignment: .leading)
                Text("操作").frame(width: 80, alignment: .trailing)
            }
            .font(SBFont.captionMedium)
            .foregroundStyle(SBColor.text.secondary)
            .padding(.horizontal, SBSpace.s2_5)
            .frame(height: 28)
            Rectangle().fill(SBColor.border.strong).frame(height: 1)
            ForEach(Array(filteredNetworks.enumerated()), id: \.element.id) { index, network in
                networkRow(network, index: index)
                if index < filteredNetworks.count - 1 {
                    Rectangle().fill(SBColor.border.hairline).frame(height: 1).padding(.leading, SBSpace.s2_5)
                }
            }
        }
    }

    private func networkRow(_ network: WiFiNetwork, index: Int) -> some View {
        let isCurrent: Bool = {
            if let b = network.bssid, let cb = current?.bssid, b == cb { return true }
            if let s = network.ssid, let cs = current?.ssid, s == cs { return true }
            return false
        }()
        let level = levelFromRSSI(network.rssi)
        return HStack(spacing: 0) {
            HStack(spacing: SBSpace.s2) {
                Text(network.ssid ?? "网络 \(index + 1)（已隐藏）")
                    .font(isCurrent ? SBFont.bodyStrong : SBFont.body)
                    .foregroundStyle(isCurrent ? SBColor.text.primary : (network.ssid == nil ? SBColor.text.secondary : SBColor.text.primary))
                    .lineLimit(1)
                    .truncationMode(.tail)
                if isCurrent { SBStatusBadge(text: "已连接", kind: .success, systemImage: "checkmark.circle.fill", compact: true) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 6) {
                signalBars(level: level, tint: level >= 3 ? SBColor.trace.primary : SBColor.text.secondary)
                Text(levelText(level)).font(SBFont.caption).foregroundStyle(SBColor.text.secondary).lineLimit(1)
                Text("\(SBFormat.rssi(network.rssi))").font(SBFont.monoS).foregroundStyle(SBColor.text.tertiary).lineLimit(1)
            }
            .frame(width: 118, alignment: .leading)

            Text("\(network.band ?? "—") · \(network.channel.map { "\($0)" } ?? "—") · \(network.channelWidthMHz.map { "\($0) MHz" } ?? "—")")
                .font(SBFont.monoS)
                .foregroundStyle(SBColor.text.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(width: 172, alignment: .leading)

            Text(network.security ?? (network.isSecure ? "加密网络" : "开放网络"))
                .font(SBFont.caption)
                .foregroundStyle(network.isSecure ? SBColor.text.secondary : SBColor.status.warning.text)
                .lineLimit(1)
                .frame(width: 110, alignment: .leading)

            Group {
                if isCurrent {
                    Text("已连接").font(SBFont.caption).foregroundStyle(SBColor.text.tertiary)
                } else {
                    SBButton(title: "连接", kind: .secondary, size: .small) {
                        if network.isSecure { connectTarget = network } else { join(network, password: nil) }
                    }
                }
            }
            .frame(width: 80, alignment: .trailing)
        }
        .padding(.horizontal, SBSpace.s2_5)
        .frame(height: 38)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(network.ssid ?? "隐藏网络 \(index + 1)")，信号 \(levelText(level))，\(SBFormat.rssi(network.rssi))，\(network.band ?? "") 信道 \(network.channel.map { "\($0)" } ?? "未知")")
    }

    private func signalBars(level: Int, tint: Color? = nil) -> some View {
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(0..<4, id: \.self) { i in
                RoundedRectangle(cornerRadius: 1, style: .continuous)
                    .fill(i < level ? (tint ?? SBColor.trace.primary) : SBColor.bg.sunken)
                    .frame(width: 3, height: CGFloat(5.0 + Double(i) * 2.5))
            }
        }
        .accessibilityHidden(true)
    }

    private func levelFromRSSI(_ rssi: Int) -> Int {
        if rssi >= -50 { return 4 }
        if rssi >= -65 { return 3 }
        if rssi >= -75 { return 2 }
        return 1
    }

    private func levelText(_ level: Int) -> String {
        switch level { case 4: return "优秀"; case 3: return "良好"; case 2: return "一般"; default: return "较弱" }
    }

    // MARK: - 频段映射与动作

    private func bandFromString(_ s: String?) -> SBWiFiBand? {
        guard let s else { return nil }
        if s.contains("6") { return .ghz6 }
        if s.contains("5") { return .ghz5 }
        if s.contains("2") { return .ghz2_4 }
        return nil
    }

    private func networkBand(_ n: WiFiNetwork) -> SBWiFiBand {
        if let b = bandFromString(n.band) { return b }
        guard let ch = n.channel else { return .ghz5 }
        if ch <= 14 { return .ghz2_4 }
        if ch > 177 { return .ghz6 }
        return .ghz5
    }

    private func autoPickBandIfNeeded() {
        guard !didAutoPickBand else { return }
        didAutoPickBand = true
        band = currentBand
    }

    private func scanNow() {
        guard !store.isScanningWiFi else { return }
        let started = Date()
        Task {
            await store.scanWiFi()
            let n = store.wifi.networks.count
            let elapsed = Date().timeIntervalSince(started)
            if store.wifi.lastScanAt != nil {
                toasts.show(kind: .info, title: "找到 \(n) 个网络", message: "耗时 \(SBFormat.duration(elapsed))" + (locationGranted ? "" : " · 未授权定位，名称受限"), mergeKey: "wifi-scan")
            }
        }
    }

    private func join(_ network: WiFiNetwork, password: String?) {
        Task {
            let result = await store.joinWiFi(network, password: password)
            if result.success, let ssid = network.ssid, ssid == store.wifi.current?.ssid {
                bannerDismissed = false
            }
        }
    }

    private func askDisconnect() {
        confirm = SBConfirmRequest(
            kind: .warning,
            systemImage: "wifi.slash",
            title: "断开当前 Wi-Fi？",
            message: "断开后这台 Mac 将失去无线网络连接，直到重新加入网络。",
            impacts: [
                SBImpactItem(label: "当前网络", value: displayedSSID ?? "已隐藏"),
                SBImpactItem(label: "接口", value: current?.interfaceName ?? "—"),
                SBImpactItem(label: "影响", value: "所有经由无线网络的连接将中断"),
                SBImpactItem(label: "可逆性", value: "可重新连接该网络（可能需要密码）")
            ],
            confirmTitle: "断开",
            onConfirm: { [store] in
                let result = await store.disconnectWiFi()
                if result.success { return nil }
                return result.message.contains("取消") ? nil : result.message
            })
    }

    private func askPowerOff() {
        confirm = SBConfirmRequest(
            kind: .danger,
            systemImage: "wifi.slash",
            title: "关闭 Wi-Fi 电源？",
            message: "关闭后所有无线网络连接将中断，附近网络扫描不可用；需要重新打开 Wi-Fi 才能恢复。",
            impacts: [
                SBImpactItem(label: "当前网络", value: displayedSSID ?? "已隐藏"),
                SBImpactItem(label: "影响范围", value: "全部无线连接与扫描能力"),
                SBImpactItem(label: "可逆性", value: "可重新打开 Wi-Fi（可能调用系统授权）")
            ],
            confirmCheckTitle: "我已了解，无线网络将中断",
            confirmTitle: "关闭 Wi-Fi",
            destructive: true,
            onConfirm: { [store] in
                let result = await store.setWiFiPower(false)
                if result.success { return nil }
                return result.message.contains("取消") ? nil : result.message
            })
    }

    private func askPowerOn() {
        confirm = SBConfirmRequest(
            kind: .info,
            systemImage: "wifi",
            title: "打开 Wi-Fi 电源？",
            message: "将请求系统重新启用无线接口；可能调用管理员授权。",
            impacts: [
                SBImpactItem(label: "动作", value: "启用 Wi-Fi 电源"),
                SBImpactItem(label: "影响", value: "无线接口恢复后会自动扫描当前连接")
            ],
            confirmTitle: "打开 Wi-Fi",
            onConfirm: { [store] in
                let result = await store.setWiFiPower(true)
                if result.success { return nil }
                return result.message.contains("取消") ? nil : result.message
            })
    }
}

// MARK: - 连接密码 Sheet

struct WiFiConnectSheet: View {
    let network: WiFiNetwork
    @EnvironmentObject private var store: ToolboxStore
    @Environment(\.dismiss) private var dismiss
    @State private var password = ""
    @State private var showPassword = false
    @State private var busy = false
    @State private var errorText: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: SBSpace.s4) {
            HStack(alignment: .top, spacing: SBSpace.s2_5) {
                Image(systemName: "wifi").font(.system(size: 18, weight: .semibold)).foregroundStyle(SBColor.accent.text).frame(width: 24, height: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text("连接到「\(network.displayName)」").font(SBFont.dialogTitle).foregroundStyle(SBColor.text.primary)
                    Text("\(network.band ?? "—") · 信道 \(network.channel.map { "\($0)" } ?? "—") · \(network.security ?? "加密网络")")
                        .font(SBFont.caption).foregroundStyle(SBColor.text.tertiary)
                }
                Spacer()
            }
            Text("输入网络密码。密码仅交给系统加入网络使用，不落盘、不显示在日志；加入结果以系统回读为准。")
                .font(SBFont.callout).foregroundStyle(SBColor.text.secondary)
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 4) {
                Text("密码").font(SBFont.caption).foregroundStyle(SBColor.text.secondary)
                HStack(spacing: SBSpace.s2) {
                    Group {
                        if showPassword {
                            TextField("网络密码", text: $password).textFieldStyle(.plain).font(SBFont.body)
                        } else {
                            SecureField("网络密码", text: $password).textFieldStyle(.plain).font(SBFont.body)
                        }
                    }
                    .padding(.horizontal, SBSpace.s2_5)
                    .frame(height: 30)
                    .background(SBColor.bg.sunken, in: RoundedRectangle(cornerRadius: SBRadius.md, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: SBRadius.md, style: .continuous).strokeBorder(errorText != nil ? SBColor.status.danger.fill : SBColor.border.control, lineWidth: errorText != nil ? 1.5 : 1))
                    .disabled(busy)
                    Button {
                        showPassword.toggle()
                    } label: {
                        Image(systemName: showPassword ? "eye.slash" : "eye").font(.system(size: 12, weight: .medium)).foregroundStyle(SBColor.text.secondary).frame(width: 28, height: 28)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(showPassword ? "隐藏密码" : "显示密码")
                }
            }
            if let errorText {
                Label(errorText, systemImage: "xmark.octagon.fill").font(SBFont.callout).foregroundStyle(SBColor.status.danger.text).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: SBSpace.s2) {
                Spacer()
                SBButton(title: "取消", kind: .secondary) { dismiss() }.keyboardShortcut(.cancelAction).disabled(busy)
                SBButton(title: "加入网络", systemImage: "wifi", kind: .primary, isLoading: busy, isEnabled: !password.isEmpty) {
                    busy = true; errorText = nil
                    Task {
                        let result = await store.joinWiFi(network, password: password)
                        busy = false
                        if result.success && store.wifi.current?.ssid == network.ssid {
                            dismiss()
                        } else if result.success {
                            // 回读未确认连接成功：不乐观关闭
                            errorText = "已提交加入请求，但回读未确认已连接「\(network.displayName)」。请检查当前连接状态后重试。"
                        } else {
                            errorText = result.message
                        }
                    }
                }
            }
        }
        .padding(SBSpace.s6)
        .frame(width: 440)
        .background(SBColor.bg.elevated)
        .onAppear { password = ""; showPassword = false }
    }
}
