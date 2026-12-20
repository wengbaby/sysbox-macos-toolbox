// NetworkInterfacesTraffic.swift — 网络 · 接口 / 流量（NW-01 / NW-02）

import SwiftUI
import AppKit
import MacToolboxCore

// MARK: - 接口

struct NetworkInterfacesTab: View {
    @EnvironmentObject private var store: ToolboxStore
    @Environment(SBToastCenter.self) private var toasts
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var preview: SBPreviewPayload? = nil
    /// 卡片网格的真实宽度（AppKit 上报）：列数断点用它，SwiftUI 的 pageWidth 只作首帧兜底。
    @State private var gridWidth: CGFloat = 0
    /// AppKit 岛回传的真实列数与内容高度（列数断点也以它为准）。
    @State private var islandColumns: Int = 4
    @State private var islandHeight: CGFloat = 0
    /// 接口分页（PRD P1-1）：默认 12 条/页，12 / 24 / 全部。
    @State private var pager = SBPager(pageSize: 12, page: 1, pageSizes: [12, 24, SBPager.all])
    /// 接口列数按内容宽显式取整：adaptive(280) 在 1440 内容宽 1112 时只能放 3 列。
    @State private var pageWidth: CGFloat = 1200

    private var displayAll: Bool { store.settings.showInternalInterfaces }

    /// 固定排序权重（PRD P1-1）：默认路由 → 已连接有 IP → VPN 隧道有 IP → 其他已连接 → Up·无 IP → Down；同层按接口名。
    private var sortedInterfaces: [NetworkInterfaceInfo] {
        store.displayedInterfaces.sorted { lhs, rhs in
            let l = sortWeight(lhs), r = sortWeight(rhs)
            if l != r { return l < r }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }

    private var pageRows: [NetworkInterfaceInfo] {
        Array(pager.clamped(total: sortedInterfaces.count).slice(sortedInterfaces))
    }

    private func sortWeight(_ iface: NetworkInterfaceInfo) -> Int {
        if iface.isDefaultRouteInterface { return 0 }
        let connected = iface.isUp && iface.isRunning && iface.primaryIPv4 != nil
        if connected { return isTunnel(iface) ? 2 : 1 }
        if iface.isUp { return iface.isRunning ? 3 : 4 }
        return 5
    }

    private func isTunnel(_ iface: NetworkInterfaceInfo) -> Bool {
        iface.name.hasPrefix("utun") || iface.name.hasPrefix("ipsec") || iface.name.hasPrefix("ppp")
    }

    var body: some View {
        // 惰性网格必须是 ScrollView 的直接子视图（R4）：卡在非惰性 VStack 里会把整页卡片一次性构建。
        ScrollView {
            headerBar
                .padding(.horizontal, SBSpace.s6)
                .padding(.top, SBSpace.s5)
                .padding(.bottom, SBSpace.s4)
            if sortedInterfaces.isEmpty {
                emptyOrSkeleton
                    .padding(.horizontal, SBSpace.s6)
            } else {
                // AppKit 岛（t29）：卡片网格改 NSCollectionView（固定高度、不内部滚动，由本页 ScrollView 滚动）。
                // 头栏 / 分页 / 空态 / 骨架仍是 SwiftUI；排序、分页、displayAll 仍由 rows 驱动。
                SBNetworkInterfacesView(
                    cards: networkCards(pageRows),
                    spacing: SBSpace.s4,
                    onLayout: { columns, height in
                        islandColumns = columns
                        islandHeight = height
                    },
                    onCopyIP: { payload in
                        sbCopyToPasteboard(payload)
                        toasts.show(kind: .info, title: "已复制接口地址", message: payload, mergeKey: "copy-ip")
                    },
                    onCopyJSON: { name in
                        guard let iface = store.interfaces.first(where: { $0.name == name }) else { return }
                        let encoder = JSONEncoder()
                        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                        if let data = try? encoder.encode(iface), let text = String(data: data, encoding: .utf8) {
                            sbCopyToPasteboard(text)
                            toasts.show(kind: .info, title: "已复制接口 JSON", message: iface.name, mergeKey: "copy-json")
                        }
                    },
                    onCopyIPv6: { text in
                        sbCopyToPasteboard(text)
                        toasts.show(kind: .info, title: "已复制 IPv6 地址", message: text, mergeKey: "copy-ipv6")
                    }
                )
                .frame(height: islandHeight > 0 ? islandHeight : networkGridHeight(pageRows.count))
                .padding(.horizontal, SBSpace.s6)
                SBPaginationBar(total: sortedInterfaces.count, pager: pager.clamped(total: sortedInterfaces.count), unit: "个接口") {
                    pager = $0
                }
                .padding(.top, SBSpace.s2)
            }
            Text("内部接口（awdl0 / llw0 / anpi* 等）默认折叠；VPN 隧道接口以 utun* 识别并标注。读取自 getifaddrs，不修改任何网络配置。")
                .font(SBFont.caption)
                .foregroundStyle(SBColor.text.tertiary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, SBSpace.s6)
                .padding(.top, SBSpace.s3)
                .padding(.bottom, SBSpace.s6)
        }
        .sbMeasureWidth(into: $pageWidth)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(SBColor.bg.canvas)
        .sheet(item: $preview) { payload in
            SBTextPreviewSheet(title: payload.title, subtitle: payload.subtitle, systemImage: payload.systemImage, text: payload.text)
        }
        .onChange(of: displayAll) { _, _ in pager.page = 1 }
        .onChange(of: sortedInterfaces.count) { _, total in pager = pager.clamped(total: total) }
    }

    private var headerBar: some View {
        HStack(spacing: SBSpace.s2) {
            Text("接口（显示 \(sortedInterfaces.count) / 共 \(store.interfaces.count) 个）")
                .font(SBFont.bodyMedium)
                .foregroundStyle(SBColor.text.primary)
            if let route = store.defaultRoute {
                SBStatusBadge(text: "默认路由接口：\(route.interfaceName)", kind: .info, systemImage: "arrow.triangle.branch", compact: true)
            }
            Spacer()
            SBToggle(title: "显示全部接口", isOn: displayAll, help: "包含 awdl0 / llw0 / anpi* 等系统内部接口；默认折叠") { newValue in
                store.settingsStore.update { $0.showInternalInterfaces = newValue }
            }
            .fixedSize()
        }
    }

    /// 列宽断点：优先用网格真实宽度（AppKit 上报），首帧退回 pageWidth。
    private var effectiveGridWidth: CGFloat { gridWidth > 0 ? gridWidth : pageWidth - 2 * SBSpace.s6 }

    private var interfaceColumnCount: Int { islandColumns }

    /// 固定 item 高度 220：行数 × 高度 + 行间距（外层 ScrollView 负责滚动）。
    private func networkGridHeight(_ count: Int) -> CGFloat {
        let cols = max(1, interfaceColumnCount)
        let rows = (count + cols - 1) / cols
        guard rows > 0 else { return 0 }
        return CGFloat(rows) * 220 + CGFloat(rows - 1) * SBSpace.s4
    }

    private func networkCards(_ items: [NetworkInterfaceInfo]) -> [SBNetworkCardModel] {
        items.map { iface in
            let hasAddress = iface.primaryIPv4 != nil
            let connected = iface.isUp && iface.isRunning && hasAddress
            let firstMask = iface.ipv4Addresses.first.map { cidrSuffix($0.netmask) }
            let gateway: String? = (store.defaultRoute?.interfaceName == iface.name) ? store.defaultRoute?.gateway : nil
            let ipv6Text = iface.ipv6Addresses.map { $0.address }.joined(separator: "  ")
            // 卡片内显示缩写（首 14 + 尾 10），完整值放 tooltip 与点击复制（避免 NSButton 中截断成怪串）。
            let ipv6Short: String? = ipv6Text.isEmpty ? nil : (ipv6Text.count <= 30
                ? ipv6Text
                : "\(ipv6Text.prefix(14))…\(ipv6Text.suffix(10))")
            let detail = [
                "网关 \(gateway ?? "—")    MTU \(iface.mtu.map { "\($0)" } ?? "—")",
                "MAC \(iface.macAddress ?? "—")"
            ]
            let ipPayload: String? = hasAddress
                ? iface.ipv4Addresses.map { "\(iface.name) \($0.address)/\(cidrSuffix($0.netmask))" }.joined(separator: "\n")
                : nil
            return SBNetworkCardModel(
                id: iface.name,
                name: iface.name,
                typeText: iface.typeDescription,
                ipText: iface.primaryIPv4 ?? "—",
                cidrText: firstMask.map { "/\($0)" },
                stateText: connected ? "已连接" : (iface.isUp ? "Up · 无 IP" : "未连接"),
                isConnected: connected,
                isDefaultRoute: iface.isDefaultRouteInterface,
                isVPN: isTunnel(iface),
                detailLines: detail,
                ipv6Full: ipv6Text.isEmpty ? nil : ipv6Text,
                ipv6Display: ipv6Short,
                copyIPPayload: ipPayload,
                tooltip: "\(iface.name) · \(iface.typeDescription)" + (ipv6Text.isEmpty ? "" : "\nIPv6：\(ipv6Text)")
            )
        }
    }

    private var interfaceColumns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: SBSpace.s4), count: interfaceColumnCount)
    }

    @ViewBuilder
    private var emptyOrSkeleton: some View {
        if !store.networkLoaded && store.interfaces.isEmpty {
            LazyVGrid(columns: interfaceColumns, spacing: SBSpace.s4) {
                ForEach(0..<3, id: \.self) { _ in
                    VStack(alignment: .leading, spacing: SBSpace.s2_5) {
                        SBSkeletonBlock(height: 14, width: 120)
                        SBSkeletonBlock(height: 22, width: 180)
                        SBSkeletonBlock(height: 12)
                        SBSkeletonBlock(height: 12)
                    }
                    .sbCardSurface(padding: SBSpace.s4)
                }
            }
        } else if !displayAll && !store.interfaces.isEmpty {
            // 已折叠内部接口且没有活跃有 IP 接口：给出「显示全部接口」出口，而不是空表格。
            SBEmptyState(kind: .noData, title: "未发现活跃有 IP 接口",
                         message: "已折叠 awdl0 / llw0 / anpi* / utun* 等系统内部接口（共 \(store.interfaces.count) 个）。打开「显示全部接口」可查看全部接口。",
                         primaryTitle: "显示全部接口", primaryImage: "eye",
                         primaryAction: { setDisplayAll(true) })
        } else {
            SBEmptyState(kind: .noData, title: "未检测到网络接口",
                         message: "getifaddrs 未返回任何接口；请检查系统网络状态或重新读取。",
                         primaryTitle: "重新读取", primaryImage: "arrow.clockwise",
                         primaryAction: { sbRun { await store.refreshNetwork() } })
        }
    }

    /// 「显示全部接口」只切内存过滤视图并回到第 1 页，不重调 getifaddrs（PRD P1-1）。
    private func setDisplayAll(_ value: Bool) {
        store.settingsStore.update { $0.showInternalInterfaces = value }
        pager.page = 1
    }

    private func interfaceCard(_ iface: NetworkInterfaceInfo) -> some View {
        // 「已连接」必须同时具备载波与 IP；仅 IFF_UP 而无 IP 的接口显示「Up · 无 IP」（灰）。
        let hasAddress = iface.primaryIPv4 != nil
        let connected = iface.isUp && iface.isRunning && hasAddress
        let isVPN = isTunnel(iface)
        // IPv6 长地址：行内单行省略，悬停看完整值、点击复制完整值（验收 C.8）。
        let ipv6Text = iface.ipv6Addresses.map(\.address).joined(separator: "  ")
        let gateway: String? = (store.defaultRoute?.interfaceName == iface.name) ? store.defaultRoute?.gateway : nil
        return VStack(alignment: .leading, spacing: SBSpace.s3) {
            HStack(alignment: .center, spacing: SBSpace.s2) {
                Group {
                    if connected {
                        Circle().fill(SBColor.status.success.fill).frame(width: 8, height: 8)
                    } else if iface.isUp {
                        Image(systemName: "circle.lefthalf.filled").font(.system(size: 11, weight: .medium)).foregroundStyle(SBColor.text.secondary)
                    } else {
                        Circle().strokeBorder(SBColor.border.control, lineWidth: 1.5).frame(width: 8, height: 8)
                    }
                }
                .frame(width: 12, height: 12)
                Text(iface.name)
                    .font(.system(size: 13, weight: .semibold, design: .monospaced))
                    .foregroundStyle(SBColor.text.primary)
                    .lineLimit(1)
                Text(iface.typeDescription)
                    .font(SBFont.caption)
                    .foregroundStyle(SBColor.text.secondary)
                    .lineLimit(1)
                Spacer(minLength: SBSpace.s1)
                if iface.isDefaultRouteInterface {
                    SBStatusBadge(text: "默认路由", kind: .accent, compact: true)
                }
                if isVPN {
                    SBStatusBadge(text: "VPN 隧道", kind: .info, systemImage: "lock.shield.fill", compact: true)
                }
            }
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(iface.primaryIPv4 ?? "—")
                    .font(.system(size: 19, weight: .semibold).monospacedDigit())
                    .foregroundStyle(iface.primaryIPv4 == nil ? SBColor.text.tertiary : SBColor.text.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if let first = iface.ipv4Addresses.first {
                    Text("/\(cidrSuffix(first.netmask))")
                        .font(SBFont.caption)
                        .foregroundStyle(SBColor.text.tertiary)
                        .lineLimit(1)
                        .help("掩码 \(first.netmask)（CIDR /\(cidrSuffix(first.netmask))）")
                }
                Spacer(minLength: 0)
                Text(connected ? "已连接" : (iface.isUp ? "Up · 无 IP" : "未连接"))
                    .font(SBFont.caption)
                    .foregroundStyle(connected ? SBColor.status.success.text : SBColor.text.tertiary)
            }
            VStack(alignment: .leading, spacing: 4) {
                // selectable: false —— 卡片内不再逐行开文本选择（滚动/悬停时的选择器开销是 R4 的次要来源）。
                SBKVRow(label: "网关", value: gateway ?? "—（非默认路由接口）", labelWidth: 64, selectable: false)
                SBKVRow(label: "MTU", value: iface.mtu.map { "\($0)" } ?? "—", labelWidth: 64, selectable: false)
                SBKVRow(label: "MAC", value: iface.macAddress ?? "—", labelWidth: 64, selectable: false)
                SBKVRow(label: "IPv6", value: ipv6Text.isEmpty ? "—" : ipv6Text, labelWidth: 64, selectable: false)
                    .help(ipv6Text.isEmpty ? "该接口没有 IPv6 地址" : "点击复制完整 IPv6：\(ipv6Text)")
                    .onTapGesture {
                        guard !ipv6Text.isEmpty else { return }
                        sbCopyToPasteboard(ipv6Text)
                        toasts.show(kind: .info, title: "已复制 IPv6 地址", message: iface.name, mergeKey: "copy-ipv6")
                    }
                if iface.ipv4Addresses.count > 1 {
                    SBKVRow(label: "其他 IPv4",
                            value: iface.ipv4Addresses.dropFirst().map { "\($0.address)/\(cidrSuffix($0.netmask))" }.joined(separator: "  "),
                            labelWidth: 64, selectable: false)
                        .help("原始掩码：" + iface.ipv4Addresses.dropFirst().map(\.netmask).joined(separator: "、"))
                }
            }
            HStack(spacing: SBSpace.s2) {
                SBButton(title: "复制 IP", systemImage: "doc.on.doc", kind: .ghost, size: .small, isEnabled: iface.primaryIPv4 != nil) {
                    let text = iface.ipv4Addresses.map { "\(iface.name) \($0.address)/\(cidrSuffix($0.netmask))" }.joined(separator: "\n")
                    sbCopyToPasteboard(text.isEmpty ? iface.name : text)
                    toasts.show(kind: .info, title: "已复制接口地址", message: text.isEmpty ? iface.name : text, mergeKey: "copy-ip")
                }
                SBButton(title: "复制 JSON", systemImage: "curlybraces", kind: .ghost, size: .small) {
                    let encoder = JSONEncoder()
                    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                    if let data = try? encoder.encode(iface), let text = String(data: data, encoding: .utf8) {
                        sbCopyToPasteboard(text)
                        toasts.show(kind: .info, title: "已复制接口 JSON", message: iface.name, mergeKey: "copy-json")
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .padding(SBSpace.s4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(SBColor.bg.surface, in: RoundedRectangle(cornerRadius: SBRadius.lg, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: SBRadius.lg, style: .continuous).strokeBorder(SBColor.border.hairline, lineWidth: 1))
        .sbShadow(SBShadow.l1(colorScheme))
        .opacity(connected ? 1 : 0.8)
        .accessibilityElement(children: .contain)
    }

    @Environment(\.colorScheme) private var colorScheme

    /// 点分十进制掩码 → CIDR 前缀长度；非法/非连续掩码原样返回。
    private func cidrSuffix(_ netmask: String) -> String {
        let octets = netmask.split(separator: ".").compactMap { Int($0) }
        guard octets.count == 4, octets.allSatisfy({ (0...255).contains($0) }) else { return netmask }
        var bits = 0
        var sawZero = false
        for octet in octets {
            for shift in stride(from: 7, through: 0, by: -1) {
                let bit = (octet >> shift) & 1
                if bit == 1 {
                    if sawZero { return netmask }
                    bits += 1
                } else {
                    sawZero = true
                }
            }
        }
        return "\(bits)"
    }
}

// MARK: - 流量

enum SBTrafficWindow: String, CaseIterable, Hashable, Identifiable {
    case last60 = "60 s"
    case last5m = "5 min"
    var id: String { rawValue }
    var pointLimit: Int { self == .last60 ? 30 : 120 }
}

struct NetworkTrafficTab: View {
    @EnvironmentObject private var store: ToolboxStore
    @State private var window: SBTrafficWindow = .last60

    private var samples: [ThroughputSample] {
        let valid = store.throughputHistory.filter { $0.timestamp != Date(timeIntervalSince1970: 0) }
        return Array(valid.suffix(window.pointLimit))
    }

    private var rxValues: [Double] { samples.map(\.rxBytesPerSecond) }
    private var txValues: [Double] { samples.map(\.txBytesPerSecond) }

    private var timeout: Bool { samples.count < 2 }

    var body: some View {
        SBPageScroll(spacing: SBSpace.s4) {
            SBCard(padding: SBSpace.s5, spacing: SBSpace.s3) {
                HStack(spacing: SBSpace.s2) {
                    SBOverlineText(text: "实时流量 · 全部接口汇总")
                    Spacer()
                    SBSegmentedTabs(options: SBTrafficWindow.allCases.map { SBSegmentedOption(id: $0, title: $0.rawValue) }, selection: $window)
                }
                HStack(alignment: .firstTextBaseline, spacing: SBSpace.s6) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("↓ Rx 下载").font(SBFont.caption).foregroundStyle(SBColor.text.tertiary)
                        SBReadout(value: SBFormat.rate(store.latestThroughput.rxBytesPerSecond), size: .l, valueColor: SBColor.trace.primary)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("↑ Tx 上传").font(SBFont.caption).foregroundStyle(SBColor.text.tertiary)
                        SBReadout(value: SBFormat.rate(store.latestThroughput.txBytesPerSecond), size: .l, valueColor: SBColor.trace.secondary)
                    }
                    Spacer(minLength: SBSpace.s2)
                    VStack(alignment: .trailing, spacing: 3) {
                        Text("累计  ↓ \(SBFormat.bytesInt(Int64(store.latestThroughput.totalRxBytes))) · ↑ \(SBFormat.bytesInt(Int64(store.latestThroughput.totalTxBytes)))")
                            .font(SBFont.monoS).foregroundStyle(SBColor.text.secondary)
                        Text("采样 \(SBFormat.interval(store.settings.refreshInterval)) · 显示 \(samples.count) 点")
                            .font(SBFont.caption).foregroundStyle(SBColor.text.tertiary)
                    }
                }
                if timeout {
                    VStack(spacing: SBSpace.s2) {
                        Text("等待至少 2 个吞吐采样点…")
                            .font(SBFont.bodyMedium).foregroundStyle(SBColor.text.secondary)
                        Text("系统吞吐来自 getifaddrs 的 AF_LINK 计数器差分，采样后自动出现曲线（不依赖 nettop）。")
                            .font(SBFont.caption).foregroundStyle(SBColor.text.tertiary)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 190)
                    .background(SBColor.bg.sunken, in: RoundedRectangle(cornerRadius: SBRadius.md, style: .continuous))
                } else {
                    SBLineChartView(
                        series: [
                            SBChartSeries(name: "Rx 下载", color: SBColor.trace.primary, values: rxValues, area: true),
                            SBChartSeries(name: "Tx 上传", color: SBColor.trace.secondary, values: txValues, dashed: true)
                        ],
                        timestamps: samples.map(\.timestamp),
                        height: 200,
                        yLabel: { SBFormat.rate($0) },
                        xLabel: { SBFormat.time($0) },
                        accessibilityTitle: "最近 \(window.rawValue) 网络吞吐",
                        accessibilitySummary: "下载平均 \(SBFormat.rate(average(rxValues)))，峰值 \(SBFormat.rate(rxValues.max() ?? 0))；上传平均 \(SBFormat.rate(average(txValues)))",
                        axisWidth: 74
                    )
                }
                HStack(spacing: SBSpace.s4) {
                    SBChartLegendItem(color: SBColor.trace.primary, name: "Rx 下载（实线）", value: SBFormat.rate(store.latestThroughput.rxBytesPerSecond))
                    SBChartLegendItem(color: SBColor.trace.secondary, name: "Tx 上传（虚线）", value: SBFormat.rate(store.latestThroughput.txBytesPerSecond), dashed: true)
                    Spacer()
                }
            }
            SBInlineBanner(kind: .info, title: "吞吐口径",
                           message: "系统级吞吐由 getifaddrs 接口计数器差分得到，始终可用；计数溢出 / 热插拔以断点处理，不产生负尖峰。每进程网络吞吐见「进程」页（不可用时显示「—」）。")
        }
    }

    private func average(_ values: [Double]) -> Double {
        values.isEmpty ? 0 : values.reduce(0, +) / Double(values.count)
    }
}
