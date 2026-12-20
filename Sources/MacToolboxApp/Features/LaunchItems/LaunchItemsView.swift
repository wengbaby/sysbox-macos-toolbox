// LaunchItemsView.swift — 启动项（⌘3）：紧凑多列表格 + 批量删除 + overlay 抽屉（UI-REDESIGN §3/§4）
//
// 边界（核心层判定，UI 只做展示与确认）：
// ① ~/Library/LaunchAgents（用户级）→ 应用内确认后 bootout + 移入废纸篓；
// ② /Library（全局 Agent/Daemon）→ 合并为**一次**管理员授权后移入废纸篓；
// ③ /System/Library、com.apple.*、SIP 保护项 → 只读，删除时 skipped 并说明原因。
// 布局：筛选条 → 登录项条 → 表格（批量栏 + 表头 + 当前页行 + 粘性分页栏）；详情为右侧 overlay 抽屉，不挤压主表。

import SwiftUI
import AppKit
import MacToolboxCore

enum LaunchRowAction {
    case open
    case reveal
    case copyPath
    case exportPlist
    case toggle
    case trash
}

/// 筛选 chip 与批量栏的计数快照（一次遍历算出，避免 body 里反复全量 filter）。
private struct LaunchCounts {
    var thirdParty = 0
    var orphaned = 0
    var running = 0
    var recent = 0
    var orphans = 0
    var locked = 0
}

struct LaunchItemsView: View {
    @EnvironmentObject private var store: ToolboxStore
    @Environment(AppModel.self) private var app
    @Environment(SBToastCenter.self) private var toasts
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    // 筛选
    @State private var scopeFilter: LaunchItemScope? = nil
    @State private var searchText = ""
    @State private var thirdPartyOnly = false
    @State private var orphanedOnly = false
    @State private var runningOnly = false
    @State private var recentOnly = false

    // 表格 / 分页 / 选择 / 抽屉
    @State private var selectedIDs: Set<String> = []
    @State private var drawerID: String? = nil
    @State private var drawerShown = false
    @State private var pager = SBPager()
    @State private var scrollTopToken = 0
    @State private var pageFocusToken = 0
    @State private var tableWidth: CGFloat = 900
    /// 筛选 + 排序后的快照：只在数据或筛选条件变化时求值一次，body 不遍历 940+ 行（R3.3 / R3.7）。
    @State private var rows: [LaunchItem] = []
    /// chip 计数（一次遍历算出，替代 body 里 4 次全量 filter）。
    @State private var counts = LaunchCounts()
    /// 页面内容宽度：决定 6 来源分段是否降级为紧凑下拉（P2-1，960 最小窗放不下 6 个标签）。
    @State private var pageWidth: CGFloat = 0

    // 弹层
    @State private var confirm: SBConfirmRequest? = nil
    @State private var preview: SBPreviewPayload? = nil
    @State private var signatureCache: [String: String] = [:]
    @State private var focusSearchFlag = false
    @State private var didLoad = false
    @State private var didRestorePageState = false
    /// 搜索防抖：输入停止 150 ms 后才重排 950 行（排序 + 筛选仍立即作用于其余筛选条件）。
    @State private var searchDebounce: Task<Void, Never>?

    private static let topID = "launch-table-top"

    // MARK: - 派生数据

    /// 只渲染当前页切片（R3.3）。
    private var pageItems: [LaunchItem] { Array(pager.slice(rows)) }
    private var selectedItems: [LaunchItem] { store.launchItems.filter { selectedIDs.contains($0.id) } }
    private var drawerItem: LaunchItem? { drawerID.flatMap { id in store.launchItems.first { $0.id == id } } }
    private var orphanItems: [LaunchItem] { store.launchItems.filter { $0.isOrphaned || $0.state == .orphaned } }
    private var anyFilterActive: Bool {
        scopeFilter != nil || thirdPartyOnly || orphanedOnly || runningOnly || recentOnly || !searchText.isEmpty
    }
    private var isScanning: Bool { !store.launchItemsLoaded }

    /// 一次遍历：算 chip 计数，再筛 + 排序出快照。只在数据 / 筛选条件变化时调用。
    private func refreshRows() {
        let all = store.launchItems
        let cutoff = Date().addingTimeInterval(-7 * 86_400)
        var c = LaunchCounts()
        for item in all {
            let isOrphan = item.isOrphaned || item.state == .orphaned
            if isOrphan { c.orphans += 1 }
            if item.isSystemLocked { c.locked += 1 }
            guard scopeFilter == nil || item.scope == scopeFilter else { continue }
            if item.isThirdParty { c.thirdParty += 1 }
            if isOrphan { c.orphaned += 1 }
            if item.state == .running { c.running += 1 }
            if (item.plistModifiedAt ?? .distantPast) >= cutoff { c.recent += 1 }
        }
        counts = c

        var list = all
        if let scopeFilter { list = list.filter { $0.scope == scopeFilter } }
        if thirdPartyOnly { list = list.filter { $0.isThirdParty } }
        if orphanedOnly { list = list.filter { $0.isOrphaned || $0.state == .orphaned } }
        if runningOnly { list = list.filter { $0.state == .running } }
        if recentOnly { list = list.filter { ($0.plistModifiedAt ?? .distantPast) >= cutoff } }
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !q.isEmpty {
            list = list.filter {
                $0.displayName.lowercased().contains(q) || $0.label.lowercased().contains(q)
                || $0.plistPath.lowercased().contains(q)
                || ($0.programPath ?? "").lowercased().contains(q)
                || ($0.signingStatus ?? "").lowercased().contains(q)
            }
        }
        let order = Dictionary(uniqueKeysWithValues: LaunchItemScope.allCases.enumerated().map { ($1, $0) })
        rows = list.sorted { lhs, rhs in
            let lo = order[lhs.scope] ?? 0, ro = order[rhs.scope] ?? 0
            if lo != ro { return lo < ro }
            let byName = lhs.displayName.localizedStandardCompare(rhs.displayName)
            return byName == .orderedSame ? lhs.label < rhs.label : byName == .orderedAscending
        }
        pager = pager.clamped(total: rows.count)
    }

    /// 表格列宽：复选框 / 名称（弹性）/ 来源 / 状态 / PID / 开关 / 更多。
    private enum Col {
        static let check: CGFloat = 36
        static let source: CGFloat = 96
        static let state: CGFloat = 90
        static let pid: CGFloat = 64
        static let toggle: CGFloat = 48
        static let more: CGFloat = 36
    }

    // MARK: - Body

    var body: some View {
        ZStack(alignment: .topTrailing) {
            VStack(spacing: 0) {
                scopeSubheader
                VStack(spacing: 0) {
                    loginItemStrip
                    tableArea
                }
                .padding(.horizontal, SBSpace.s6)
                .padding(.top, SBSpace.s2_5)
                .padding(.bottom, SBSpace.s4)
            }

            if drawerShown, let item = drawerItem {
                // 轻遮罩：只拦截点击，不做视觉压暗（任务允许无遮罩或轻遮罩）。
                Color.black.opacity(0.08)
                    .onTapGesture { closeDrawer() }
                    .transition(.opacity)
                drawerBody(item)
                    .padding(8)
                    .transition(reduceMotion ? .opacity : .move(edge: .trailing).combined(with: .opacity))
                    .zIndex(2)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(SBColor.bg.canvas)
        .sbMeasureWidth(into: $pageWidth)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: drawerShown)
        .task {
            guard !didLoad else { return }
            didLoad = true
            await store.refreshLaunchItems()
        }
        .onAppear {
            restorePageState()
            refreshRows()
        }
        .onDisappear { savePageState() }
        .onReceive(store.$launchItems) { items in
            pruneState(items)
            refreshRows()
        }
        .onChange(of: app.searchFocusToken) { _, _ in focusSearchFlag = true }
        .onChange(of: app.refreshToken) { _, _ in sbRun { await store.refreshLaunchItems() } }
        .onChange(of: searchText) { _, _ in scheduleSearchRefresh() }
        .onChange(of: scopeFilter) { _, _ in refreshRows(); resetPaging() }
        .onChange(of: thirdPartyOnly) { _, _ in refreshRows(); resetPaging() }
        .onChange(of: orphanedOnly) { _, _ in refreshRows(); resetPaging() }
        .onChange(of: runningOnly) { _, _ in refreshRows(); resetPaging() }
        .onChange(of: recentOnly) { _, _ in refreshRows(); resetPaging() }
        .onChange(of: pager.page) { _, _ in
            scrollTopToken &+= 1
            SBPagerSignpost.pageChangeBegin(pager, total: rows.count)
        }
        .onReceive(NotificationCenter.default.publisher(for: .sbPagerPrev)) { _ in goPage(pager.page - 1) }
        .onReceive(NotificationCenter.default.publisher(for: .sbPagerNext)) { _ in goPage(pager.page + 1) }
        .onReceive(NotificationCenter.default.publisher(for: .sbPagerFocus)) { _ in pageFocusToken &+= 1 }
        .sheet(item: $confirm) { request in SBConfirmSheet(request: request) }
        .sheet(item: $preview) { payload in
            SBTextPreviewSheet(title: payload.title, subtitle: payload.subtitle,
                               systemImage: payload.systemImage, text: payload.text)
        }
    }

    // MARK: - 页内状态

    private func restorePageState() {
        guard !didRestorePageState else { return }
        didRestorePageState = true
        scopeFilter = app.launchScopeFilter
        searchText = app.launchSearchText
        thirdPartyOnly = app.launchThirdPartyOnly
        orphanedOnly = app.launchOrphanedOnly
        runningOnly = app.launchRunningOnly
        recentOnly = app.launchRecentOnly
        drawerID = app.launchSelectedID
        drawerShown = app.launchInspectorShown && drawerID != nil
    }

    private func savePageState() {
        app.launchScopeFilter = scopeFilter
        app.launchSearchText = searchText
        app.launchThirdPartyOnly = thirdPartyOnly
        app.launchOrphanedOnly = orphanedOnly
        app.launchRunningOnly = runningOnly
        app.launchRecentOnly = recentOnly
        app.launchSelectedID = drawerID
        app.launchInspectorShown = drawerShown
    }

    /// 删除 / 刷新后：清理已不存在项的选中与抽屉目标，页码收回有效范围。
    private func pruneState(_ items: [LaunchItem]) {
        let ids = Set(items.map(\.id))
        selectedIDs.formIntersection(ids)
        if let id = drawerID, !ids.contains(id) {
            drawerID = nil
            drawerShown = false
        }
    }

    /// 搜索 / 筛选变化：回到第 1 页、滚回顶部，并清空勾选——
    /// 否则会保留「看不见的目标」，删除时命中当前筛选范围之外的项目。
    private func resetPaging() {
        pager.page = 1
        scrollTopToken &+= 1
        selectedIDs.removeAll()
    }

    private func goPage(_ target: Int) {
        // 用 copy 改 page：直接 new SBPager(pageSize:page:) 会把 pageSizes（12/24/全部 等）冲回默认档。
        var next = pager
        next.page = target
        pager = next.clamped(total: rows.count)
    }

    private func scheduleSearchRefresh() {
        searchDebounce?.cancel()
        searchDebounce = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            refreshRows()
            resetPaging()
        }
    }

    private func closeDrawer() {
        drawerShown = false
        drawerID = nil
    }

    // MARK: - 顶部控制区（二级头 + 筛选条，均 44 pt）

    /// 二级头（44 pt）：左侧来源说明 + 四类来源分段，右侧刷新（统一组件 SBPageSubheader）。
    private var scopeSubheader: some View {
        SBPageSubheader {
            SBSubheaderText(text: "六类来源 · 共 \(store.launchItems.count) 项 · 失效 \(counts.orphans)")
            // P2-1：960 最小窗（内容宽 728）放不下 6 个标签 → 降级为紧凑下拉，禁止换行 / 挤压裁切。
            if pageWidth >= 880 {
                SBSegmentedTabs(options: scopeOptions,
                                selection: scopeBinding)
            } else {
                Picker("来源", selection: scopeBinding) {
                    ForEach(scopeOptions, id: \.id) { option in
                        Text(option.title).tag(option.id)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .frame(width: 148)
                .help("按来源筛选启动项（窄窗紧凑下拉）")
            }
        } right: {
            SBIconButton(systemImage: "arrow.clockwise", label: "刷新启动项",
                         help: "重新枚举六类来源（⌘R）") {
                sbRun { await store.refreshLaunchItems() }
            }
        }
    }

    private var scopeBinding: Binding<String> {
        Binding(get: { scopeFilter?.rawValue ?? "all" },
                set: { scopeFilter = LaunchItemScope(rawValue: $0) })
    }

    private var scopeOptions: [SBSegmentedOption<String>] {
        var options: [SBSegmentedOption<String>] = [SBSegmentedOption(id: "all", title: "全部")]
        for scope in LaunchItemScope.allCases {
            options.append(SBSegmentedOption(id: scope.rawValue, title: scopeShortName(scope)))
        }
        return options
    }

    private func scopeShortName(_ scope: LaunchItemScope) -> String {
        switch scope {
        case .userAgent: return "用户 Agent"
        case .globalAgent: return "全局 Agent"
        case .globalDaemon: return "全局 Daemon"
        case .systemAgent: return "系统 Agent"
        case .systemDaemon: return "系统 Daemon"
        }
    }

    // MARK: - 登录项（SysBox 自身，SMAppService）

    private var loginItemStrip: some View {
        HStack(spacing: SBSpace.s2) {
            Image(systemName: "arrow.right.circle")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(SBColor.text.tertiary)
            Text("SysBox 登录项")
                .font(SBFont.captionMedium)
                .foregroundStyle(SBColor.text.secondary)
            SBStatusBadge(text: store.loginItemStatus.displayName, kind: loginKind, systemImage: loginSymbol, compact: true)
            Text("仅本 App 自身登录项；第三方登录项由系统「登录项与后台项目」管理")
                .font(SBFont.caption)
                .foregroundStyle(SBColor.text.tertiary)
                .lineLimit(1)
            Spacer(minLength: SBSpace.s2)
            if store.loginItemStatus == .enabled || store.loginItemStatus == .requiresApproval {
                SBLinkButton(title: "注销") { sbRun { _ = await store.unregisterLoginItem() } }
            } else {
                SBLinkButton(title: "注册") { sbRun { _ = await store.registerLoginItem() } }
            }
            SBLinkButton(title: "系统设置") { store.openLoginItemsSettings() }
        }
        .padding(.horizontal, SBSpace.s3)
        .frame(height: 34)
        .background(SBColor.bg.surface)
        .clipShape(RoundedRectangle(cornerRadius: SBRadius.md, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: SBRadius.md, style: .continuous)
            .strokeBorder(SBColor.border.hairline, lineWidth: 1))
        .padding(.bottom, SBSpace.s2_5)
    }

    private var loginKind: SBStatusKind {
        switch store.loginItemStatus {
        case .enabled: return .success
        case .requiresApproval: return .warning
        case .notRegistered, .notFound, .unknown: return .neutral
        }
    }

    private var loginSymbol: String? {
        switch store.loginItemStatus {
        case .enabled: return "checkmark.circle.fill"
        case .requiresApproval: return "exclamationmark.triangle.fill"
        default: return "minus.circle"
        }
    }

    // MARK: - 表格

    private var tableArea: some View {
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

    private enum PageSelection { case none, some, all }

    private var pageSelection: PageSelection {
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

    // MARK: - 选择

    private func toggleSelectPage() {
        let ids = pageItems.map(\.id)
        if pageSelection == .all {
            selectedIDs.subtract(ids)
        } else {
            selectedIDs.formUnion(ids)
        }
    }

    // MARK: - 抽屉

    private func drawerBody(_ item: LaunchItem) -> some View {
        VStack(spacing: 0) {
            drawerHeader(item)
            Rectangle().fill(SBColor.border.hairline).frame(height: 1)
            ScrollView {
                VStack(alignment: .leading, spacing: SBSpace.s4) {
                    statusSection(item)
                    Rectangle().fill(SBColor.border.hairline).frame(height: 1)
                    fieldsSection(item)
                    Rectangle().fill(SBColor.border.hairline).frame(height: 1)
                    filesSection(item)
                    if item.scope != .userAgent {
                        SBInlineBanner(kind: .info,
                                       title: item.isSystemLocked ? "系统锁定 · 只读（SIP 保护）" : "系统级启动项 · 需要管理员授权",
                                       message: item.isSystemLocked
                                       ? "位于 /System/Library 的启动项受 SIP 保护；SysBox 不提供启停或删除入口，仅可查看、复制与导出备份。"
                                       : "位于 /Library 的启动项删除时会合并为一次管理员授权；启停仍请在系统设置或 launchctl 中操作。")
                    }
                }
                .padding(SBSpace.s5)
            }
            Rectangle().fill(SBColor.border.hairline).frame(height: 1)
            drawerActions(item)
        }
        .frame(width: 344)
        .frame(maxHeight: .infinity)
        .background(SBColor.bg.surface)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .strokeBorder(SBColor.border.hairline, lineWidth: 1))
        .shadow(color: Color.black.opacity(0.18), radius: 24, x: -6, y: 0)
    }

    private func drawerHeader(_ item: LaunchItem) -> some View {
        HStack(alignment: .top, spacing: SBSpace.s2_5) {
            Image(systemName: item.isSystemLocked ? "gearshape.2" : "gearshape")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(SBColor.text.secondary)
                .frame(width: 28, height: 28)
                .background(SBColor.bg.sunken, in: RoundedRectangle(cornerRadius: SBRadius.sm, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(item.displayName)
                    .font(SBFont.section)
                    .foregroundStyle(SBColor.text.primary)
                    .lineLimit(2)
                    .truncationMode(.tail)
                HStack(spacing: SBSpace.s1_5) {
                    SBStatusBadge(text: item.stateSummary, kind: stateKind(item), systemImage: stateSymbol(item), compact: true)
                    if item.isSystemLocked {
                        SBStatusBadge(text: "系统锁定 · 只读", kind: .neutral, systemImage: "lock.fill", compact: true)
                    } else if item.scope != .userAgent {
                        SBStatusBadge(text: "需管理员", kind: .warning, systemImage: "lock.shield", compact: true)
                    }
                }
            }
            Spacer(minLength: SBSpace.s2)
            Button { closeDrawer() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(SBColor.text.secondary)
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.cancelAction)   // Esc 关闭
            .help("关闭（Esc）")
            .accessibilityLabel("关闭详情")
        }
        .padding(SBSpace.s5)
    }

    private func statusSection(_ item: LaunchItem) -> some View {
        VStack(alignment: .leading, spacing: SBSpace.s2_5) {
            SBOverlineText(text: "01 · 状态")
            SBKVRow(label: "来源", value: item.scope.displayName)
            SBKVRow(label: "状态", value: item.state.displayName)
            SBKVRow(label: "PID", value: item.pid.map { "\($0)" } ?? "—")
            SBKVRow(label: "上次退出码", value: item.lastExitCode.map { "\($0)" } ?? "—")
            SBKVRow(label: "已禁用", value: item.isDisabled ? "是" : "否")
            SBKVRow(label: "失效 / 孤儿", value: item.isOrphaned ? "是" : "否")
            SBKVRow(label: "属主", value: item.owner)
            SBKVRow(label: "签名", value: signatureText(item),
                    valueColor: signatureIsWarning(item) ? SBColor.status.warning.text : SBColor.text.primary)
            SBKVRow(label: "plist 修改", value: item.plistModifiedAt.map { SBFormat.dateTime($0) } ?? "—")
            if let note = item.note, !note.isEmpty {
                Text(note).font(SBFont.caption).foregroundStyle(SBColor.text.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func signatureText(_ item: LaunchItem) -> String {
        signatureCache[item.id] ?? item.signingStatus ?? "待核验（点击下方「核验签名」）"
    }

    private func signatureIsWarning(_ item: LaunchItem) -> Bool {
        let s = signatureText(item)
        return s.contains("无效") || s.contains("未签名") || s.contains("不存在")
    }

    private func fieldsSection(_ item: LaunchItem) -> some View {
        VStack(alignment: .leading, spacing: SBSpace.s2_5) {
            SBOverlineText(text: "02 · 关键字段")
            SBKVRow(label: "Label", value: item.label)
            SBKVRow(label: "Program", value: item.programPath ?? "—")
            if !item.programArguments.isEmpty {
                SBKVRow(label: "参数", value: item.programArguments.joined(separator: " "))
            }
            SBKVRow(label: "RunAtLoad", value: item.runAtLoad ? "true" : "false")
            SBKVRow(label: "KeepAlive", value: item.keepAlive ? "true" : "false")
            if let interval = item.startInterval { SBKVRow(label: "StartInterval", value: "\(interval) s") }
            if let cal = item.startCalendarIntervalDescription { SBKVRow(label: "日历定时", value: cal) }
            if let out = item.standardOutPath { SBKVRow(label: "标准输出", value: out) }
            if let err = item.standardErrorPath { SBKVRow(label: "标准错误", value: err) }
            if let wd = item.workingDirectory { SBKVRow(label: "工作目录", value: wd) }
            if !item.environmentVariableNames.isEmpty {
                SBKVRow(label: "环境变量名", value: item.environmentVariableNames.joined(separator: ", "))
            }
        }
    }

    private func filesSection(_ item: LaunchItem) -> some View {
        VStack(alignment: .leading, spacing: SBSpace.s2_5) {
            HStack {
                SBOverlineText(text: "03 · 关联文件")
                Spacer()
                SBLinkButton(title: "复制 plist 路径") { handle(.copyPath, item: item) }
            }
            SBWell {
                Text(item.plistPath)
                    .font(SBFont.monoM)
                    .foregroundStyle(SBColor.text.primary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: SBSpace.s2) {
                SBButton(title: "在 Finder 中显示", systemImage: "folder", kind: .ghost, size: .small) {
                    handle(.reveal, item: item)
                }
                SBButton(title: "核验签名", systemImage: "checkmark.seal", kind: .ghost, size: .small) {
                    sbRun {
                        let status = await store.verifySignature(for: item)
                        await MainActor.run { signatureCache[item.id] = status }
                    }
                }
            }
            if let logPath = item.standardOutPath ?? item.standardErrorPath, !logPath.isEmpty {
                SBLinkButton(title: "查看日志末尾 200 行") { previewLogTail(item, path: logPath) }
            }
        }
    }

    private func drawerActions(_ item: LaunchItem) -> some View {
        let userWritable = item.scope == .userAgent && !item.isSystemLocked
        let isActive = item.state == .running || item.state == .loaded
        return VStack(alignment: .leading, spacing: SBSpace.s2_5) {
            HStack(spacing: SBSpace.s2) {
                if userWritable {
                    if isActive {
                        SBButton(title: "禁用并停止", systemImage: "stop.fill", kind: .secondary, size: .small,
                                 help: "launchctl disable + bootout：本次停止且重启后不再自启动") {
                            toggle(item, enabled: false)
                        }
                    } else {
                        SBButton(title: "启用", systemImage: "play.fill", kind: .secondary, size: .small,
                                 help: "launchctl enable + bootstrap 重新加载该用户级 LaunchAgent") {
                            toggle(item, enabled: true)
                        }
                    }
                }
                SBButton(title: "导出 plist", systemImage: "square.and.arrow.up", kind: .ghost, size: .small,
                         isEnabled: FileManager.default.isReadableFile(atPath: item.plistPath),
                         help: "以只读预览展示 plist 内容，可复制保存为备份") {
                    handle(.exportPlist, item: item)
                }
                Spacer(minLength: 0)
            }
            if userWritable {
                Rectangle().fill(SBColor.status.danger.border).frame(height: 1).padding(.top, SBSpace.s1)
                SBOverlineText(text: "危险操作", color: SBColor.status.danger.text)
                HStack(spacing: SBSpace.s2) {
                    SBButton(title: "移入废纸篓…", systemImage: "trash", kind: .destructiveGhost, size: .small,
                             help: "删除该用户级 LaunchAgent plist；可从废纸篓恢复") {
                        askDelete([item])
                    }
                    Spacer(minLength: 0)
                }
            } else {
                Text(item.isSystemLocked
                     ? "系统锁定项（SIP 保护）：不提供启停、禁用或删除入口。"
                     : "系统级项：启停在系统设置 / launchctl 中操作；删除将请求一次管理员授权。")
                    .font(SBFont.caption)
                    .foregroundStyle(SBColor.text.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(SBSpace.s5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(SBColor.bg.surface)
    }

    // MARK: - 行动作

    private func handle(_ action: LaunchRowAction, item: LaunchItem) {
        switch action {
        case .open:
            drawerID = item.id
            drawerShown = true
        case .reveal:
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: item.plistPath)])
        case .copyPath:
            sbCopyToPasteboard(item.plistPath)
            toasts.show(kind: .info, title: "已复制 plist 路径", message: item.plistPath, mergeKey: "copy")
        case .exportPlist:
            exportPlist(item)
        case .toggle:
            let active = item.state == .running || item.state == .loaded
            toggle(item, enabled: !active)
        case .trash:
            askDelete([item])
        }
    }

    private func toggle(_ item: LaunchItem, enabled: Bool) {
        guard item.scope == .userAgent else {
            toasts.show(kind: .warning, title: "系统级启动项只读",
                        message: "仅 ~/Library/LaunchAgents 下的用户级项可在此启停。", mergeKey: "launch-readonly")
            return
        }
        guard !item.isSystemLocked else { return }
        let verb = enabled ? "启用" : "禁用并停止"
        confirm = SBConfirmRequest(
            kind: .warning,
            systemImage: enabled ? "play.fill" : "stop.fill",
            title: "\(verb) \(item.displayName)？",
            message: enabled
                ? "将执行 launchctl enable + bootstrap，重新加载该用户级 LaunchAgent；回读状态一致才算成功。"
                : "将执行 launchctl disable + bootout：本次停止，且重启后不再自启动；可随时再次「启用」恢复。",
            impacts: [
                SBImpactItem(label: "目标启动项", value: "\(item.displayName)（\(item.label)）"),
                SBImpactItem(label: "plist", value: item.plistPath),
                SBImpactItem(label: "当前状态", value: item.stateSummary),
                SBImpactItem(label: "可逆性", value: enabled ? "可再次禁用" : "可再次启用并恢复自启动"),
                SBImpactItem(label: "权限级别", value: "当前用户级（应用内预确认，不弹管理员授权）")
            ],
            requiresAdmin: false,
            confirmTitle: verb,
            onConfirm: { [store] in
                let result = await store.setLaunchItemEnabled(item, enabled: enabled, confirmed: true)
                return result.success ? nil : result.message
            })
    }

    private func exportPlist(_ item: LaunchItem) {
        Task {
            if let text = await sbReadTextFileAsync(path: item.plistPath) {
                preview = SBPreviewPayload(title: "导出 plist 备份 · \(item.displayName)",
                                           subtitle: item.plistPath, text: text)
            } else {
                toasts.show(kind: .error, title: "无法读取 plist",
                            message: "文件不可读、不是普通文本 plist、为符号链接或超过 512 KB：\(item.plistPath)",
                            mergeKey: "plist-read")
            }
        }
    }

    private func previewLogTail(_ item: LaunchItem, path: String) {
        Task {
            if let text = await sbReadLogTailAsync(path: path), !text.isEmpty {
                preview = SBPreviewPayload(title: "日志末尾 · \(item.displayName)",
                                           subtitle: path, systemImage: "doc.text", text: text)
            } else {
                toasts.show(kind: .info, title: "日志不可读或为空", message: path, mergeKey: "log-tail")
            }
        }
    }

    // MARK: - 删除（单个 / 选中 / 全部失效）

    /// 删除计划统计（与核心层同一判定，避免 UI 承诺与执行不一致）。
    private func deletionBreakdown(_ items: [LaunchItem]) -> (user: Int, admin: Int, skipped: Int) {
        var user = 0, admin = 0, skipped = 0
        for item in items {
            switch LaunchItemService.deletionPlan(for: item) {
            case .userAgent: user += 1
            case .privileged: admin += 1
            case .skipped: skipped += 1
            }
        }
        return (user, admin, skipped)
    }

    private func askDelete(_ items: [LaunchItem]) {
        let unique = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }).values
        let targets = Array(unique)
        guard !targets.isEmpty else { return }
        let plan = deletionBreakdown(targets)
        var impacts: [SBImpactItem] = [
            SBImpactItem(label: "目标数量", value: "\(targets.count) 项（用户级 \(plan.user) · 系统级 \(plan.admin) · 跳过 \(plan.skipped)）"),
            SBImpactItem(label: "示例 plist", value: targets.prefix(3).map(\.plistPath).joined(separator: "\n")),
            SBImpactItem(label: "可逆性", value: "移入废纸篓，可从废纸篓恢复；运行中的服务会先被停止"),
            SBImpactItem(label: "权限级别", value: plan.admin > 0
                         ? "其中 \(plan.admin) 项需要管理员授权（合并为一次系统授权框）"
                         : "当前用户级（应用内预确认）")
        ]
        if plan.skipped > 0 {
            impacts.insert(SBImpactItem(label: "将跳过", value: "\(plan.skipped) 项：/System/Library、com.apple.* 或 SIP 保护项（只读）"), at: 2)
        }
        let title = targets.count == 1
            ? "确定要删除「\(targets[0].displayName)」吗？"
            : "确定要删除所选的 \(targets.count) 个启动项吗？"
        confirm = SBConfirmRequest(
            kind: .danger,
            systemImage: "trash",
            title: title,
            message: "这些启动项对应的 .plist 文件将被移入废纸篓，正在运行的服务将先被停止。"
                + (plan.admin > 0 ? "\n其中包含 \(plan.admin) 个系统/全局项，操作将请求一次管理员密码。" : ""),
            impacts: impacts,
            requiresAdmin: plan.admin > 0,
            confirmCheckTitle: "我已了解，plist 将移入废纸篓（可从废纸篓恢复）",
            confirmTitle: "移入废纸篓",
            destructive: true,
            onConfirm: { [store] in
                let result = await store.deleteLaunchItems(targets, confirmed: true)
                await MainActor.run { reconcile(after: result) }
                if result.isBlocked { return result.summary }
                return result.failed.isEmpty ? nil : result.failed.first?.message
            })
    }

    private func askDeleteSelected() {
        askDelete(selectedItems)
    }

    private func askDeleteOrphans() {
        let orphans = orphanItems
        guard !orphans.isEmpty else {
            toasts.show(kind: .info, title: "没有可删除的失效启动项", message: "当前列表中没有失效/孤儿项。", mergeKey: "launch-orphans")
            return
        }
        askDelete(orphans)
    }

    /// 删除完成后收敛选择与抽屉（筛选条件保持不变）。
    private func reconcile(after result: BatchActionResult) {
        let removed = Set(result.items.filter { $0.status != .failed }.map(\.id))
        selectedIDs.subtract(removed)
        if let id = drawerID, removed.contains(id) {
            drawerID = nil
            drawerShown = false
        }
        // 筛选状态全是本视图 @State：删除只刷新数据，不重置筛选。
    }

    // MARK: - 状态映射

    private func stateKind(_ item: LaunchItem) -> SBStatusKind {
        switch item.state {
        case .running: return .success
        case .loaded: return .neutral
        case .orphaned: return .warning
        case .disabled, .notLoaded, .unknown: return .neutral
        }
    }

    private func stateSymbol(_ item: LaunchItem) -> String {
        switch item.state {
        case .running: return "circle.fill"
        case .loaded: return "circle.lefthalf.filled"
        case .disabled: return "slash.circle"
        case .orphaned: return "exclamationmark.triangle.fill"
        case .notLoaded: return "circle"
        case .unknown: return "questionmark.circle"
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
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

    private var scopeShortName: String {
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
