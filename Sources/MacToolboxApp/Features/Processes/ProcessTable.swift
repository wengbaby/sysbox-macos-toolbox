// ProcessTable.swift — 进程主表格：列宽探测 / 表头 / 排序头 / 空态 / AppKit 行视图（无检查器、无弹窗）。
// AU-19a 纯结构拆分：代码逐字来自 ProcessesView.swift，行为/视觉/文案未改。

import SwiftUI
import MacToolboxCore

extension ProcessesView {
    // MARK: - 表格

    func tableContainer(rows pageRows: [ProcessSample]) -> some View {
        VStack(spacing: 0) {
            headerRow
            Rectangle().fill(SBColor.border.strong).frame(height: 1)
            if pageRows.isEmpty {
                emptyState
                    .frame(maxWidth: .infinity)
                    .onAppear { SBPagerSignpost.pageChangeEnd() }
            } else {
                // AppKit 岛（t21 原型）：NSTableView 只负责行渲染 / 点击选中 / 右键菜单；
                // 排序、分页、筛选、检查器仍由本页 rows + selectedPID 驱动（点击不滚动）。
                SBDataTableView(
                    rows: tableRows(pageRows),
                    wide: wideColumns,
                    selectedID: selectedPID,
                    revealID: reveal?.pid,
                    flashID: highlightPID,
                    scrollTopToken: scrollTopToken,
                    onWidthChange: { width in tableWidth = width },
                    containerWidth: tableWidth,
                    onSelect: { pid in
                        guard let sample = pageRows.first(where: { $0.pid == pid }) else { return }
                        select(sample, showInspector: true)
                    },
                    onMenuAction: handleTableMenu
                )
                .onAppear { SBPagerSignpost.pageChangeEnd() }
            }
            if rows.isEmpty {
                Rectangle().fill(SBColor.border.hairline).frame(height: 1)
            } else {
                // 粘性分页栏：固定 40 pt，仅渲染当前页；架构闭合统计并入同一条信息栏（P2-3）。
                SBPaginationBar(total: rows.count, pager: pager.clamped(total: rows.count),
                                unit: "行", extraMeta: architectureMeta,
                                focusTrigger: pageFocusToken) { newPager in
                    pager = newPager.clamped(total: rows.count)
                }
            }
        }
        .background(GeometryReader { geo in
            Color.clear.preference(key: ProcessTableWidthKey.self, value: geo.size.width)
        })
        .onPreferenceChange(ProcessTableWidthKey.self) { tableWidth = $0 }
        .background(SBColor.bg.surface)
        .clipShape(RoundedRectangle(cornerRadius: SBRadius.lg, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: SBRadius.lg, style: .continuous).strokeBorder(SBColor.border.hairline, lineWidth: 1))
        .sbShadow(SBShadow.l1(colorScheme))
    }

    func networkRate(for pid: Int32) -> ProcessNetworkRate? {
        store.processNetworkRates[pid]
    }

    /// 列分层：名称 + PID + 应用 + CPU + 内存 常显（应用列是 v0.6 的必守列，抽屉打开也不隐藏）；
    /// 架构 / 网络 / 用户 仅在 ≥ 1040 pt 的宽表出现，否则名称列会被挤成省略号。
    private var wideColumns: Bool { tableWidth >= 1040 }

    private var headerRow: some View {
        HStack(spacing: 0) {
            // 应用列放首列：抽屉是右侧覆盖层，首列在 1180/960 都不会被遮住（规范 §5 允许）。
            sortHeader("应用", key: .app, alignment: .leading)
                .frame(width: 156, alignment: .leading)
                .help("进程所属应用：App 名优先，取不到时回退可执行名；点击按应用名排序")
            sortHeader("名称", key: .name, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            sortHeader("PID", key: .pid, alignment: .trailing).frame(width: 56)
            sortHeader(store.cpuBasis == .perCore ? "CPU % · 单核" : "CPU % · 整机", key: .cpu, alignment: .trailing)
                .frame(width: 96)
                .help("当前口径：\(store.cpuBasis.displayName)")
            sortHeader("内存", key: .memory, alignment: .trailing).frame(width: 88)
            if wideColumns {
                sortHeader("架构", key: .architecture, alignment: .leading).frame(width: 108).padding(.leading, 10)
                Text("网络")
                    .font(SBFont.captionMedium)
                    .foregroundStyle(SBColor.text.secondary)
                    .frame(width: 168, alignment: .trailing)
                sortHeader("用户", key: .user, alignment: .trailing).frame(width: 92)
            }
        }
        .padding(.horizontal, SBSpace.s3)
        .frame(height: 30)
    }

    private func sortHeader(_ title: String, key: ProcessSortKey, alignment: HorizontalAlignment) -> some View {
        Button {
            if store.processSort == key {
                store.processSortAscending.toggle()
            } else {
                store.processSort = key
                store.processSortAscending = (key == .app || key == .name || key == .pid || key == .user || key == .architecture)
            }
        } label: {
            HStack(spacing: 4) {
                if alignment == .trailing { Spacer(minLength: 0) }
                Text(title)
                    .font(SBFont.captionMedium)
                    .foregroundStyle(store.processSort == key ? SBColor.text.primary : SBColor.text.secondary)
                Image(systemName: arrowSymbol(for: key))
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(store.processSort == key ? SBColor.accent.text : SBColor.text.tertiary.opacity(0.6))
                    .rotationEffect(.degrees((store.processSort == key && store.processSortAscending) ? 0 : 180))
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: store.processSortAscending)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: store.processSort)
            }
            .contentShape(Rectangle())
            .frame(maxWidth: .infinity, alignment: alignment == .trailing ? .trailing : .leading)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("按\(title)排序")
        .accessibilityValue(store.processSort == key ? (store.processSortAscending ? "升序" : "降序") : "未排序")
    }

    private func arrowSymbol(for key: ProcessSortKey) -> String {
        if store.processSort == key {
            return store.processSortAscending ? "arrow.up" : "arrow.down"
        }
        return "arrow.up.arrow.down"
    }

    private var emptyState: some View {
        Group {
            if rows.isEmpty && store.processSummary.totalCount == 0 {
                SBEmptyState(kind: .noData, title: "还没有可显示的进程",
                             message: "采样将在 \(SBFormat.interval(store.settings.refreshInterval)) 后自动刷新；若持续为空请检查 ps 是否可用。",
                             primaryTitle: "立即刷新", primaryImage: "arrow.clockwise",
                             primaryAction: { sbRun { await store.refreshProcesses() } })
            } else {
                SBEmptyState(kind: .noResults,
                             title: "没有匹配「\(store.processSearchText.isEmpty ? (highCPUOnly ? highCPUChipTitle : "当前筛选") : store.processSearchText)」的进程",
                             message: "试试进程名、PID 或用户名，或清除筛选条件。",
                             primaryTitle: "清除筛选", primaryImage: "xmark.circle",
                             primaryAction: {
                                 store.processSearchText = ""
                                 store.processOnlyOwned = false
                                 highCPUOnly = false
                             })
            }
        }
    }

    /// P2-3：架构统计必须闭合——`arm64 + x86_64 + 其他` 必须等于进程总数（差额就是 unknown / 僵尸桶）。
    private var architectureMeta: String {
        let summary = store.processSummary
        let arm = summary.architectureCounts[ProcessArchitecture.arm64.rawValue] ?? 0
        let intel = summary.architectureCounts[ProcessArchitecture.x86_64.rawValue] ?? 0
        let other = max(0, summary.totalCount - arm - intel)
        // 960 窗要在一条 40 pt 栏里放下「总数 + 架构闭合 + 上次更新」：时间取 HH:mm，省掉「架构」前缀，
        // 完整口径放在分页栏 tooltip 上（P2-3）。
        let updated = store.lastRefreshAt.map { SBFormat.shortTime($0) } ?? "—"
        return "· arm64 \(arm) · x86_64 \(intel) · 其他 \(other) · 更新 \(updated)"
    }

    /// 每进程网速（nettop）状态：并入二级头，底部不再单开一行（P2-3 只允许一条 40 pt 信息栏）。
    /// 只在「采样中 / 不可用」这两种需要解释的状态占位，正常可用时不占宽度（960 窗 chips 不被挤扁）。
    @ViewBuilder var networkSamplingStatus: some View {
        if isSamplingNetwork {
            HStack(spacing: 4) {
                ProgressView().controlSize(.mini)
                Text("网速采样中…").font(SBFont.caption).foregroundStyle(SBColor.text.secondary)
            }
            .help("每进程网速采样中：nettop 两次采样，约 1–2 s")
        } else if !store.perProcessNetwork.isAvailable {
            SBIconButton(systemImage: "exclamationmark.triangle",
                         label: "每进程网速不可用",
                         help: "每进程网速不可用：\(store.perProcessNetwork.unavailableReason ?? "原因未知")。系统总吞吐（getifaddrs）不受影响；点按重新采样。",
                         tint: SBColor.status.warning.text) {
                samplePerProcessNetwork()
            }
        }
    }

    func samplePerProcessNetwork() {
        guard !isSamplingNetwork else { return }
        isSamplingNetwork = true
        Task {
            await store.refreshPerProcessNetwork()
            isSamplingNetwork = false
        }
    }
}

private struct ProcessTableWidthKey: PreferenceKey {
    static var defaultValue: CGFloat = 900
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

// MARK: - 进程行

/// 旧 SwiftUI 行渲染器：AppKit 岛（SBDataTableView）替换期保留作回退基准，验收通过后删除。
struct ProcessRow: View {
    let sample: ProcessSample
    let isSelected: Bool
    let isSuspended: Bool
    let networkRate: ProcessNetworkRate?
    let networkAvailable: Bool
    let highlighted: Bool
    let showsDivider: Bool
    var wide: Bool = false
    var cpuBasis: CPUBasis = .perCore
    var logicalCPUCount: Int = max(1, ProcessInfo.processInfo.activeProcessorCount)
    let action: () -> Void

    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @State private var hovering = false
    @State private var highlightOpacity: Double = 0

    var body: some View {
        Button(action: action) {
            HStack(spacing: 0) {
                // 应用列常显且位于首列：右侧抽屉覆盖时仍可见（核心层 appDisplayName = appName ?? name）。
                // 18×18 图标取 `appBundlePath` 的 bundle 图标，缓存命中不读盘；无 .app 时回退 SF Symbol（R8.1）。
                HStack(spacing: 6) {
                    SBAppIcon(bundlePath: sample.appBundlePath,
                              symbol: sbProcessSymbol(for: sample.name, hasBundle: sample.appBundlePath != nil))
                    Text(sample.appDisplayName)
                        .font(SBFont.body)
                        .foregroundStyle(SBColor.text.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .frame(width: 156, alignment: .leading)
                .help("应用：\(sample.appDisplayName)\n可执行：\(sample.name)")

                // 名称
                HStack(spacing: 6) {
                    if isSelected {
                        Capsule().fill(SBColor.accent.text).frame(width: 3, height: 16)
                    } else {
                        Color.clear.frame(width: 3, height: 16)
                    }
                    if sample.isProtected {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(SBColor.text.tertiary)
                            .help(sample.protectionReason ?? "受系统保护")
                    }
                    Image(systemName: sbProcessSymbol(for: sample.name, hasBundle: sample.appBundlePath != nil))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(SBColor.text.secondary)
                        .frame(width: 18, height: 18)   // P2-2：与 SBAppIcon 统一 18×18 视觉基准
                    Text(sample.name)
                        .font(isSelected ? SBFont.bodyStrong : SBFont.body)
                        .foregroundStyle(SBColor.text.primary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    if isSuspended {
                        SBStatusBadge(text: "已挂起", kind: .info, compact: true)
                    }
                    Spacer(minLength: 4)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                // PID
                Text(verbatim: "\(sample.pid)")
                    .font(SBFont.monoS)
                    .foregroundStyle(SBColor.text.secondary)
                    .frame(width: 56, alignment: .trailing)

                // CPU%：mini 条形背景 + 等宽数字（固定宽度推算比例，避免每行 GeometryReader 触发布局）
                let cpu = sample.cpuPercent(basis: cpuBasis, logicalCPUCount: logicalCPUCount)
                ZStack(alignment: .trailing) {
                    HStack(spacing: 0) {
                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                            .fill(SBColor.trace.primary.opacity(0.14))
                            .frame(width: max(1, 92 * CGFloat(min(1, cpu / 100.0))), height: 14)
                        Spacer(minLength: 0)
                    }
                    Text(SBFormat.percent(cpu))
                        .font(SBFont.monoBadge)
                        .foregroundStyle(SBColor.text.primary)
                        .monospacedDigit()
                        .padding(.trailing, 4)
                }
                .frame(width: 96, height: 20)

                // 内存
                Text(SBFormat.bytes(Double(sample.memoryBytes)))
                    .font(SBFont.monoS)
                    .foregroundStyle(SBColor.text.primary)
                    .monospacedDigit()
                    .frame(width: 88, alignment: .trailing)

                // 架构（窄表隐藏，完整信息在检查器）
                if wide {
                    Text(sample.architectureSummary)
                        .font(SBFont.monoS)
                        .foregroundStyle(sample.isTranslated ? SBColor.status.warning.text : (sample.architecture == .unknown ? SBColor.text.tertiary : SBColor.text.secondary))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(width: 108, alignment: .leading)
                        .padding(.leading, 10)
                        .help(sample.isTranslated ? "在 Apple Silicon 上以 Rosetta 2 翻译运行（x86_64）" : "进程实际运行架构：\(sample.architecture.displayName)")
                }

                // 网络（窄表隐藏，避免挤掉名称列）
                if wide {
                Group {
                    if networkAvailable {
                        if let rate = networkRate {
                            Text("↓\(SBFormat.rate(rate.bytesInPerSecond)) ↑\(SBFormat.rate(rate.bytesOutPerSecond))")
                                .font(SBFont.monoS)
                                .foregroundStyle(SBColor.text.primary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        } else {
                            Text("—")
                                .font(SBFont.monoS)
                                .foregroundStyle(SBColor.text.tertiary)
                                .help("该进程暂无可见网络吞吐数据（不显示为 0）")
                        }
                    } else {
                        Text("—")
                            .font(SBFont.monoS)
                            .foregroundStyle(SBColor.text.tertiary)
                            .help("每进程网速不可用：\(networkUnavailableHint)")
                    }
                }
                .frame(width: 168, alignment: .trailing)
                }

                // 用户（窄表隐藏）；悬停显示完整用户名（QA D-07）
                if wide {
                    Text(sample.user)
                        .font(SBFont.monoS)
                        .foregroundStyle(SBColor.text.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(width: 92, alignment: .trailing)
                        .help(sample.user)
                }
            }
            .padding(.horizontal, SBSpace.s3)
            .frame(height: 32)
            .background {
                ZStack {
                    if isSelected {
                        SBColor.accent.selection(for: scheme)
                    } else if hovering {
                        SBColor.bg.hover
                    }
                    if highlightOpacity > 0 {
                        SBColor.accent.fill.opacity(highlightOpacity)
                    }
                }
            }
            .overlay(alignment: .bottom) {
                if showsDivider {
                    Rectangle().fill(SBColor.border.hairline).frame(height: 1).padding(.leading, 40)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { inside in hovering = inside }
        .onChange(of: highlighted) { _, isOn in
            if isOn {
                highlightOpacity = 0.12
                if reduceMotion {
                    highlightOpacity = 0
                } else {
                    withAnimation(.easeOut(duration: 0.8)) { highlightOpacity = 0 }
                }
            }
        }
        .accessibilityElement(children: .combine)
        // 用 String 拼接而不是 LocalizedStringKey 插值：后者会给 Int 加千分位，与表格口径不一致。
        .accessibilityLabel(sample.name + "，PID " + String(sample.pid))
        .accessibilityValue(accessibilitySummary)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    private var accessibilitySummary: String {
        var parts = ["CPU \(SBFormat.percent(sample.cpuPercent(basis: cpuBasis, logicalCPUCount: logicalCPUCount)))", "内存 \(SBFormat.bytes(Double(sample.memoryBytes)))", "架构 \(sample.architectureSummary)"]
        if let appName = sample.appName, appName != sample.name { parts.insert("应用 \(appName)", at: 0) }
        if let rate = networkRate, networkAvailable {
            parts.append("网络下载 \(SBFormat.rate(rate.bytesInPerSecond))，上传 \(SBFormat.rate(rate.bytesOutPerSecond))")
        } else {
            parts.append("网络吞吐不可用")
        }
        if sample.isProtected { parts.append("受系统保护") }
        if isSuspended { parts.append("已挂起") }
        return parts.joined(separator: "，")
    }

    private var networkUnavailableHint: String {
        "当前不可用（原因见二级头网速状态提示）"
    }
}

/// 外部跳转（命令面板 / 总览 Top 5）专用的滚动请求：token 每次新建，保证同一 PID 连续跳转也会触发。
