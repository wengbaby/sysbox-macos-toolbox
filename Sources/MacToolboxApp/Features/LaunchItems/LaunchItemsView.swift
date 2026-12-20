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
struct LaunchCounts {
    var thirdParty = 0
    var orphaned = 0
    var running = 0
    var recent = 0
    var orphans = 0
    var locked = 0
}

struct LaunchItemsView: View {
    @EnvironmentObject var store: ToolboxStore
    @Environment(AppModel.self) var app
    @Environment(SBToastCenter.self) var toasts
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @Environment(\.colorScheme) var colorScheme

    // 筛选
    @State private var scopeFilter: LaunchItemScope? = nil
    @State var searchText = ""
    @State var thirdPartyOnly = false
    @State var orphanedOnly = false
    @State var runningOnly = false
    @State var recentOnly = false

    // 表格 / 分页 / 选择 / 抽屉
    @State var selectedIDs: Set<String> = []
    @State var drawerID: String? = nil
    @State var drawerShown = false
    @State var pager = SBPager()
    @State var scrollTopToken = 0
    @State var pageFocusToken = 0
    @State var tableWidth: CGFloat = 900
    /// 筛选 + 排序后的快照：只在数据或筛选条件变化时求值一次，body 不遍历 940+ 行（R3.3 / R3.7）。
    @State var rows: [LaunchItem] = []
    /// chip 计数（一次遍历算出，替代 body 里 4 次全量 filter）。
    @State var counts = LaunchCounts()
    /// 页面内容宽度：决定 6 来源分段是否降级为紧凑下拉（P2-1，960 最小窗放不下 6 个标签）。
    @State private var pageWidth: CGFloat = 0

    // 弹层
    @State var confirm: SBConfirmRequest? = nil
    @State private var preview: SBPreviewPayload? = nil
    @State var signatureCache: [String: String] = [:]
    @State var focusSearchFlag = false
    @State private var didLoad = false
    @State private var didRestorePageState = false
    /// 搜索防抖：输入停止 150 ms 后才重排 950 行（排序 + 筛选仍立即作用于其余筛选条件）。
    @State private var searchDebounce: Task<Void, Never>?

    private static let topID = "launch-table-top"

    // MARK: - 派生数据

    /// 只渲染当前页切片（R3.3）。
    var pageItems: [LaunchItem] { Array(pager.slice(rows)) }
    var selectedItems: [LaunchItem] { store.launchItems.filter { selectedIDs.contains($0.id) } }
    private var drawerItem: LaunchItem? { drawerID.flatMap { id in store.launchItems.first { $0.id == id } } }
    var orphanItems: [LaunchItem] { store.launchItems.filter { $0.isOrphaned || $0.state == .orphaned } }
    var anyFilterActive: Bool {
        scopeFilter != nil || thirdPartyOnly || orphanedOnly || runningOnly || recentOnly || !searchText.isEmpty
    }
    var isScanning: Bool { !store.launchItemsLoaded }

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
    enum Col {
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

    func closeDrawer() {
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

    func scopeShortName(_ scope: LaunchItemScope) -> String {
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


    // MARK: - 选择

    func toggleSelectPage() {
        let ids = pageItems.map(\.id)
        if pageSelection == .all {
            selectedIDs.subtract(ids)
        } else {
            selectedIDs.formUnion(ids)
        }
    }


    // MARK: - 行动作

    func handle(_ action: LaunchRowAction, item: LaunchItem) {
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

    func toggle(_ item: LaunchItem, enabled: Bool) {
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

    func previewLogTail(_ item: LaunchItem, path: String) {
        Task {
            if let text = await sbReadLogTailAsync(path: path), !text.isEmpty {
                preview = SBPreviewPayload(title: "日志末尾 · \(item.displayName)",
                                           subtitle: path, systemImage: "doc.text", text: text)
            } else {
                toasts.show(kind: .info, title: "日志不可读或为空", message: path, mergeKey: "log-tail")
            }
        }
    }


    // MARK: - 状态映射

    func stateKind(_ item: LaunchItem) -> SBStatusKind {
        switch item.state {
        case .running: return .success
        case .loaded: return .neutral
        case .orphaned: return .warning
        case .disabled, .notLoaded, .unknown: return .neutral
        }
    }

    func stateSymbol(_ item: LaunchItem) -> String {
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
