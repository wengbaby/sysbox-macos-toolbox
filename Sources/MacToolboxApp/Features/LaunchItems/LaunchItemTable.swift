// LaunchItemTable.swift — 启动项主表格：筛选条 / 批量栏 / 表头 / 当前页 / 空态 / 行视图（无抽屉、无弹窗）。
// AU-19a 纯结构拆分：代码逐字来自 LaunchItemsView.swift，行为/视觉/文案未改。

import SwiftUI
import AppKit
import MacToolboxCore

extension LaunchItemsView {
    // MARK: - 表格

    var tableArea: some View {
        VStack(spacing: 0) {
            cardFilterBar
            Rectangle().fill(SBColor.border.hairline).frame(height: 1)
            batchBar
            Rectangle().fill(SBColor.border.hairline).frame(height: 1)
            tableHeader
            Rectangle().fill(SBColor.border.strong).frame(height: 1)
            tableBody
            if !rows.isEmpty {
                SBPaginationBar(total: rows.count, pager: pager.clamped(total: rows.count),
                                focusTrigger: pageFocusToken) { newPager in
                    pager = newPager.clamped(total: rows.count)
                }
            }
        }
        .background(GeometryReader { geo in
            Color.clear.preference(key: LaunchTableWidthKey.self, value: geo.size.width)
        })
        .onPreferenceChange(LaunchTableWidthKey.self) { tableWidth = $0 }
        .background(SBColor.bg.surface)
        .clipShape(RoundedRectangle(cornerRadius: SBRadius.lg, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: SBRadius.lg, style: .continuous)
            .strokeBorder(SBColor.border.hairline, lineWidth: 1))
        .sbShadow(SBShadow.l1(colorScheme))
    }

    // MARK: 卡片筛选工具条（40 pt，chips + 搜索）

    /// 页面顶区只保留一个 44 pt 二级头（六来源分段）；筛选 chips 与搜索下沉到表格卡片内，
    /// 与批量栏同高（40 pt）、同左右内边距，只作用于本列表。
    private var cardFilterBar: some View {
        HStack(spacing: SBSpace.s2) {
            SBChip(title: "第三方", count: counts.thirdParty, isSelected: thirdPartyOnly) { thirdPartyOnly.toggle() }
            SBChip(title: "失效项", count: counts.orphaned, isSelected: orphanedOnly) { orphanedOnly.toggle() }
            SBChip(title: "运行中", count: counts.running, isSelected: runningOnly) { runningOnly.toggle() }
            SBChip(title: "最近新增", count: counts.recent, isSelected: recentOnly) { recentOnly.toggle() }
            Spacer(minLength: SBSpace.s2)
            SBSearchField(placeholder: "搜索友好名 / label / 路径…", text: $searchText, width: 210,
                          focusTrigger: focusSearchFlag) { focusSearchFlag = false }
        }
        .padding(.horizontal, SBSpace.s3)
        .frame(height: 40)
    }

    // MARK: 批量操作栏

    private var batchBar: some View {
        HStack(spacing: SBSpace.s2) {
            if selectedIDs.isEmpty {
                Text("共 \(store.launchItems.count) 项 · 失效 \(counts.orphans) · 系统锁定 \(counts.locked) · 当前筛选 \(rows.count)")
                    .font(SBFont.caption)
                    .foregroundStyle(SBColor.text.tertiary)
                    .monospacedDigit()
                    .lineLimit(1)
                Spacer(minLength: SBSpace.s2)
                SBButton(title: "删除全部失效 (\(counts.orphans))", systemImage: "trash",
                         kind: .destructiveGhost, size: .small,
                         isEnabled: counts.orphans > 0 && !store.isDemoMode,
                         help: "删除全部失效/孤儿启动项；系统保护项自动跳过，/Library 项合并一次管理员授权") {
                    askDeleteOrphans()
                }
            } else {
                Text("已选中 \(selectedIDs.count) 项")
                    .font(SBFont.bodyStrong)
                    .foregroundStyle(SBColor.accent.text)
                    .monospacedDigit()
                SBLinkButton(title: "取消选择") { selectedIDs.removeAll() }
                Spacer(minLength: SBSpace.s2)
                SBButton(title: "删除选中 (\(selectedIDs.count))", systemImage: "trash",
                         kind: .destructiveGhost, size: .small,
                         isEnabled: !store.isDemoMode,
                         help: "删除选中的启动项；系统保护项跳过，/Library 项合并一次管理员授权") {
                    askDeleteSelected()
                }
                SBButton(title: "删除全部失效 (\(counts.orphans))", systemImage: "trash",
                         kind: .ghost, size: .small,
                         isEnabled: counts.orphans > 0 && !store.isDemoMode) {
                    askDeleteOrphans()
                }
            }
        }
        .padding(.horizontal, SBSpace.s3)
        .frame(height: 40)
        .background(selectedIDs.isEmpty ? Color.clear : SBColor.accent.fill.opacity(0.08))
    }

    // MARK: 表头

    private var tableHeader: some View {
        HStack(spacing: 0) {
            selectAllButton.frame(width: Col.check)
            Text("启动项")
                .frame(maxWidth: .infinity, alignment: .leading)
            Text("来源").frame(width: Col.source, alignment: .leading)
            Text("状态").frame(width: Col.state, alignment: .leading)
            Text("PID").frame(width: Col.pid, alignment: .trailing)
            Text("启用").frame(width: Col.toggle, alignment: .center)
            Color.clear.frame(width: Col.more)
        }
        .font(SBFont.captionMedium)
        .foregroundStyle(SBColor.text.secondary)
        .padding(.horizontal, SBSpace.s3)
        .frame(height: 30)
    }

    enum PageSelection { case none, some, all }

    var pageSelection: PageSelection {
        let ids = pageItems.map(\.id)
        guard !ids.isEmpty else { return .none }
        let hit = ids.filter { selectedIDs.contains($0) }.count
        if hit == 0 { return .none }
        return hit == ids.count ? .all : .some
    }

    private var selectAllButton: some View {
        Button {
            toggleSelectPage()
        } label: {
            Image(systemName: pageSelection == .all ? "checkmark.square.fill"
                  : (pageSelection == .some ? "minus.square.fill" : "square"))
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(pageSelection == .none ? SBColor.text.tertiary : SBColor.accent.text)
                .frame(width: 22, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(pageSelection == .all ? "取消选择当前页" : "全选当前页（\(pageItems.count) 项）")
        .accessibilityLabel("全选当前页")
        .accessibilityValue(pageSelection == .all ? "已全选" : (pageSelection == .some ? "部分选中" : "未选中"))
    }

    // MARK: 表体

    @ViewBuilder private var tableBody: some View {
        if isScanning {
            loadingState
        } else if store.launchItems.isEmpty {
            emptyState
        } else if rows.isEmpty {
            emptyState.onAppear { SBPagerSignpost.pageChangeEnd() }
        } else {
            // AppKit 岛（L1）：NSTableView 只负责行渲染 / 复选 / 开关 / 菜单 / 点击；
            // 六来源分段、筛选、分页、批量栏、抽屉仍由本页 rows 与 selectedIDs 驱动。
            SBLaunchTableView(
                rows: launchTableRows(pageItems),
                focusedID: drawerShown ? drawerID : nil,
                scrollTopToken: scrollTopToken,
                containerWidth: tableWidth,
                onWidthChange: { tableWidth = $0 },
                onCheck: { id, isOn in
                    if isOn { selectedIDs.insert(id) } else { selectedIDs.remove(id) }
                },
                onAction: { action, id in
                    guard let item = store.launchItems.first(where: { $0.id == id }) else { return }
                    handle(rowAction(action), item: item)
                }
            )
            .onAppear { SBPagerSignpost.pageChangeEnd() }
        }
    }

    /// SwiftUI → AppKit 行快照：文案/状态色在页面算好，单元格只负责画。
    private func launchTableRows(_ items: [LaunchItem]) -> [SBLaunchTableRow] {
        items.map { item in
            SBLaunchTableRow(
                id: item.id,
                displayName: item.displayName,
                label: item.label,
                symbol: sbProcessSymbol(for: item.displayName),
                bundlePath: sbAppBundlePath(in: item.programPath ?? item.programArguments.first),
                scopeText: scopeShortName(item.scope),
                stateText: rowStateWord(item.state),
                stateTint: rowStateTint(item.state),
                pidText: item.pid.map { String($0) } ?? "—",
                isChecked: selectedIDs.contains(item.id),
                isFocused: drawerShown && drawerID == item.id,
                isLocked: item.isSystemLocked,
                canToggle: item.scope == .userAgent && !item.isSystemLocked,
                isActive: item.state == .running || item.state == .loaded,
                plistPath: item.plistPath,
                tooltip: "\(item.displayName)\n\(item.label)\n\(item.plistPath)"
            )
        }
    }

    private func rowStateWord(_ state: LaunchItemState) -> String {
        switch state {
        case .running: return "运行中"
        case .loaded: return "已加载"
        case .disabled: return "已禁用"
        case .orphaned: return "失效"
        case .notLoaded: return "未加载"
        case .unknown: return "未知"
        }
    }

    private func rowStateTint(_ state: LaunchItemState) -> SBDataTableTint {
        switch state {
        case .running: return .success
        case .loaded: return .tertiary
        case .disabled, .notLoaded, .unknown: return .disabled
        case .orphaned: return .warning
        }
    }

    private func rowAction(_ action: SBLaunchTableAction) -> LaunchRowAction {
        switch action {
        case .open: return .open
        case .reveal: return .reveal
        case .copyPath: return .copyPath
        case .exportPlist: return .exportPlist
        case .toggle: return .toggle
        case .trash: return .trash
        }
    }

    private var loadingState: some View {
        VStack(spacing: SBSpace.s2) {
            ProgressView().controlSize(.small)
            Text("正在枚举六类启动项来源…")
                .font(SBFont.caption)
                .foregroundStyle(SBColor.text.tertiary)
        }
        .frame(maxWidth: .infinity, minHeight: 220)
    }

    @ViewBuilder private var emptyState: some View {
        if store.launchItemsLoaded && store.launchItems.isEmpty {
            SBEmptyState(kind: .noData, title: "未读取到任何启动项",
                         message: store.launchItemsError ?? "六个来源目录均不可读或为空。",
                         primaryTitle: "重新读取", primaryImage: "arrow.clockwise",
                         primaryAction: { sbRun { await store.refreshLaunchItems() } })
                .frame(minHeight: 220)
        } else {
            SBEmptyState(kind: .noResults,
                         title: anyFilterActive ? "没有符合筛选条件的启动项" : "此来源下没有启动项",
                         message: anyFilterActive ? "当前来源与筛选组合下没有匹配项。可以清除筛选查看全部。" : "该来源目录当前为空。",
                         primaryTitle: anyFilterActive ? "清除筛选" : nil,
                         primaryImage: anyFilterActive ? "xmark.circle" : nil,
                         primaryAction: anyFilterActive ? {
                             thirdPartyOnly = false; orphanedOnly = false; runningOnly = false
                             recentOnly = false; searchText = ""
                         } : nil)
                .frame(minHeight: 220)
        }
    }
}

private struct LaunchTableWidthKey: PreferenceKey {
    static var defaultValue: CGFloat = 900
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

// MARK: - 表格行

/// 旧 SwiftUI 行渲染器：AppKit 岛（SBLaunchTableView）替换期保留作回退基准，验收通过后删除。
struct LaunchItemTableRow: View {
    let item: LaunchItem
    let isChecked: Bool
    let isFocused: Bool
    let showsDivider: Bool
    let onCheck: (Bool) -> Void
    let onAction: (LaunchRowAction) -> Void

    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @State private var hovering = false

    private var isActive: Bool { item.state == .running || item.state == .loaded }
    private var canToggle: Bool { item.scope == .userAgent && !item.isSystemLocked }

    var body: some View {
        HStack(spacing: 0) {
            SBCheckbox(title: "选择 \(item.displayName)", isOn: isChecked, showLabel: false) { onCheck($0) }
                .frame(width: 36, alignment: .center)

            // 友好名（主）+ Label（副）；18×18 图标取 Bundle 图标，daemon 回退 SF Symbol（R8.2）
            Button { onAction(.open) } label: {
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 5) {
                        SBAppIcon(bundlePath: sbAppBundlePath(in: item.programPath ?? item.programArguments.first),
                                  symbol: sbProcessSymbol(for: item.displayName))
                        Text(item.displayName)
                            .font(SBFont.bodyStrong)
                            .foregroundStyle(SBColor.text.primary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        if item.isSystemLocked {
                            Image(systemName: "lock.fill")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(SBColor.text.tertiary)
                                .help("系统锁定（SIP 保护）· 只读")
                        }
                    }
                    Text(item.label)
                        .font(SBFont.monoS)
                        .foregroundStyle(SBColor.text.tertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(item.displayName)，\(item.stateSummary)")
            .accessibilityHint("查看详情抽屉")

            Text(scopeShortName)
                .font(SBFont.caption)
                .foregroundStyle(SBColor.text.secondary)
                .lineLimit(1)
                .frame(width: 96, alignment: .leading)

            HStack(spacing: 4) {
                Circle().fill(stateColor).frame(width: 6, height: 6)
                Text(stateWord)
                    .font(SBFont.caption)
                    .foregroundStyle(item.state == .orphaned ? SBColor.status.warning.text : SBColor.text.secondary)
                    .lineLimit(1)
            }
            .frame(width: 90, alignment: .leading)

            // Text(verbatim:)：避免 LocalizedStringKey 给数字加千分位（PID 85165 → 「85,165」）。
            Text(verbatim: item.pid.map { String($0) } ?? "—")
                .font(SBFont.monoS)
                .foregroundStyle(SBColor.text.tertiary)
                .monospacedDigit()
                .frame(width: 64, alignment: .trailing)

            Toggle("", isOn: Binding(get: { isActive }, set: { newValue in
                guard newValue != isActive else { return }
                onAction(.toggle)
            }))
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.mini)
            .tint(SBColor.accent.switchTint)
            .disabled(!canToggle)
            .opacity(canToggle ? 1 : 0.35)
            .frame(width: 48, alignment: .center)
            .help(canToggle ? "启用 / 禁用（launchctl，跨重启生效）"
                  : (item.isSystemLocked ? "系统锁定 · 只读" : "系统级项请在系统设置 / launchctl 中启停"))

            Menu {
                Button("查看详情") { onAction(.open) }
                Button("在 Finder 中显示") { onAction(.reveal) }
                Button("复制 plist 路径") { onAction(.copyPath) }
                Button("导出 plist 备份") { onAction(.exportPlist) }
                if canToggle {
                    Divider()
                    Button(isActive ? "禁用并停止（bootout）" : "启用（bootstrap）") { onAction(.toggle) }
                    Divider()
                    Button("移入废纸篓…", role: .destructive) { onAction(.trash) }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(SBColor.text.secondary)
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .frame(width: 36, alignment: .center)
            .accessibilityLabel("更多动作")
        }
        .padding(.horizontal, SBSpace.s3)
        .frame(height: 44)
        .background {
            if isFocused {
                SBColor.accent.selection(for: scheme)
            } else if hovering {
                SBColor.bg.hover
            }
        }
        .overlay(alignment: .bottom) {
            if showsDivider {
                Rectangle().fill(SBColor.border.hairline).frame(height: 1).padding(.leading, 44)
            }
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .opacity(item.isSystemLocked ? 0.85 : 1)
    }

    var scopeShortName: String {
        switch item.scope {
        case .userAgent: return "用户 Agent"
        case .globalAgent: return "全局 Agent"
        case .globalDaemon: return "全局 Daemon"
        case .systemAgent: return "系统 Agent"
        case .systemDaemon: return "系统 Daemon"
        }
    }

    private var stateWord: String {
        switch item.state {
        case .running: return "运行中"
        case .loaded: return "已加载"
        case .disabled: return "已禁用"
        case .orphaned: return "失效"
        case .notLoaded: return "未加载"
        case .unknown: return "未知"
        }
    }

    private var stateColor: Color {
        switch item.state {
        case .running: return SBColor.status.success.fill
        case .loaded: return SBColor.trace.tertiary
        case .disabled, .notLoaded, .unknown: return SBColor.text.disabled
        case .orphaned: return SBColor.status.warning.fill
        }
    }
}
