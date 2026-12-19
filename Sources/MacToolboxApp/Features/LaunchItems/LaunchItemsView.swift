// LaunchItemsView.swift — 启动项（⌘3）：来源分段 + 状态筛选 + 列表 + 检查器 + 三种动作（DESIGN-SYSTEM §8.3）
// 评审边界：只有当前用户可写的 ~/Library/LaunchAgents（L1）可启停/删除；系统级与 SIP 项只读。

import SwiftUI
import AppKit
import MacToolboxCore

struct LaunchItemsView: View {
    @EnvironmentObject private var store: ToolboxStore
    @Environment(AppModel.self) private var app
    @Environment(SBToastCenter.self) private var toasts
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var scopeFilter: LaunchItemScope? = nil
    @State private var searchText = ""
    @State private var thirdPartyOnly = false
    @State private var orphanedOnly = false
    @State private var runningOnly = false
    @State private var recentOnly = false
    @State private var selectedID: String? = nil
    @State private var inspectorShown = false
    @State private var confirm: SBConfirmRequest? = nil
    @State private var preview: SBPreviewPayload? = nil
    @State private var signatureCache: [String: String] = [:]
    @State private var focusSearchFlag = false
    @State private var didLoad = false
    @State private var didRestorePageState = false
    /// 分页（默认 50 条/页；列表只渲染当前页切片）。
    @State private var pager = SBPager()
    @State private var scrollTopToken = 0

    private static let topID = "launch-list-top"

    private var filtered: [LaunchItem] {
        var list = store.launchItems
        if let scopeFilter { list = list.filter { $0.scope == scopeFilter } }
        if thirdPartyOnly { list = list.filter { $0.isThirdParty } }
        if orphanedOnly { list = list.filter { $0.isOrphaned || $0.state == .orphaned } }
        if runningOnly { list = list.filter { $0.state == .running } }
        if recentOnly {
            let cutoff = Date().addingTimeInterval(-7 * 86_400)
            list = list.filter { ($0.plistModifiedAt ?? .distantPast) >= cutoff }
        }
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !q.isEmpty {
            list = list.filter {
                $0.label.lowercased().contains(q) || $0.plistPath.lowercased().contains(q)
                || ($0.programPath ?? "").lowercased().contains(q) || ($0.signingStatus ?? "").lowercased().contains(q)
            }
        }
        let order = Dictionary(uniqueKeysWithValues: LaunchItemScope.allCases.enumerated().map { ($1, $0) })
        return list.sorted { lhs, rhs in
            let lo = order[lhs.scope] ?? 0, ro = order[rhs.scope] ?? 0
            if lo != ro { return lo < ro }
            return lhs.label.localizedCaseInsensitiveCompare(rhs.label) == .orderedAscending
        }
    }

    private var selectedItem: LaunchItem? {
        guard let selectedID else { return nil }
        return store.launchItems.first(where: { $0.id == selectedID })
    }

    /// 当前页切片。
    private var pageItems: [LaunchItem] { Array(pager.slice(filtered)) }

    /// 搜索 / 筛选变化：回到第 1 页并滚回顶部。
    private func resetPaging() {
        pager.page = 1
        scrollTopToken &+= 1
    }

    private func goPage(_ target: Int) {
        pager = SBPager(pageSize: pager.pageSize, page: target).clamped(total: filtered.count)
    }

    private var anyFilterActive: Bool {
        thirdPartyOnly || orphanedOnly || runningOnly || recentOnly || !searchText.isEmpty
    }

    private var isScanning: Bool { !store.launchItemsLoaded }

    var body: some View {
        VStack(spacing: 0) {
            controlsBar
            content
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(SBColor.bg.canvas)
        .inspector(isPresented: $inspectorShown) {
            inspector
                .inspectorColumnWidth(min: 320, ideal: 360, max: 380)
        }
        .task {
            guard !didLoad else { return }
            didLoad = true
            await store.refreshLaunchItems()
        }
        .onAppear {
            guard !didRestorePageState else { return }
            didRestorePageState = true
            scopeFilter = app.launchScopeFilter
            searchText = app.launchSearchText
            thirdPartyOnly = app.launchThirdPartyOnly
            orphanedOnly = app.launchOrphanedOnly
            runningOnly = app.launchRunningOnly
            recentOnly = app.launchRecentOnly
            selectedID = app.launchSelectedID
            inspectorShown = app.launchInspectorShown
        }
        .onDisappear {
            app.launchScopeFilter = scopeFilter
            app.launchSearchText = searchText
            app.launchThirdPartyOnly = thirdPartyOnly
            app.launchOrphanedOnly = orphanedOnly
            app.launchRunningOnly = runningOnly
            app.launchRecentOnly = recentOnly
            app.launchSelectedID = selectedID
            app.launchInspectorShown = inspectorShown
        }
        .onChange(of: app.searchFocusToken) { _, _ in focusSearchFlag = true }
        .onChange(of: app.refreshToken) { _, _ in sbRun { await store.refreshLaunchItems() } }
        .onChange(of: searchText) { _, _ in resetPaging() }
        .onChange(of: scopeFilter) { _, _ in resetPaging() }
        .onChange(of: thirdPartyOnly) { _, _ in resetPaging() }
        .onChange(of: orphanedOnly) { _, _ in resetPaging() }
        .onChange(of: runningOnly) { _, _ in resetPaging() }
        .onChange(of: recentOnly) { _, _ in resetPaging() }
        .onChange(of: filtered.count) { _, total in pager = pager.clamped(total: total) }
        .onChange(of: pager.page) { _, _ in scrollTopToken &+= 1 }
        .onReceive(NotificationCenter.default.publisher(for: .sbPagerPrev)) { _ in goPage(pager.page - 1) }
        .onReceive(NotificationCenter.default.publisher(for: .sbPagerNext)) { _ in goPage(pager.page + 1) }
        .sheet(item: $confirm) { request in SBConfirmSheet(request: request) }
        .sheet(item: $preview) { payload in
            SBTextPreviewSheet(title: payload.title, subtitle: payload.subtitle, systemImage: payload.systemImage, text: payload.text)
        }
    }

    // MARK: - 顶部控制区

    private var controlsBar: some View {
        VStack(alignment: .leading, spacing: SBSpace.s2_5) {
            // 设计验收 DR-04：来源分段独占一行、均分宽度并使用短标签；960 pt 最小窗口下
            // 六个来源全部可见，不再依赖横向 ScrollView（旧实现末项被裁且无滚动提示）。
            SBSegmentedTabs(options: scopeOptions,
                            selection: Binding(get: { scopeFilter?.rawValue ?? "all" }, set: { newValue in
                                scopeFilter = LaunchItemScope(rawValue: newValue)
                            }),
                            fillWidth: true)
            HStack(spacing: SBSpace.s2) {
                SBChip(title: "第三方", count: count(thirdParty: true), isSelected: thirdPartyOnly) { thirdPartyOnly.toggle() }
                SBChip(title: "失效项", count: count(orphaned: true), isSelected: orphanedOnly) { orphanedOnly.toggle() }
                SBChip(title: "运行中", count: count(running: true), isSelected: runningOnly) { runningOnly.toggle() }
                SBChip(title: "最近新增", count: count(recent: true), isSelected: recentOnly) { recentOnly.toggle() }
                Spacer(minLength: SBSpace.s2)
                SBSearchField(placeholder: "搜索 label / 路径…", text: $searchText, width: 200, focusTrigger: focusSearchFlag) { focusSearchFlag = false }
                SBIconButton(systemImage: "arrow.clockwise", label: "刷新启动项", help: "重新枚举六类来源（⌘R）") {
                    sbRun { await store.refreshLaunchItems() }
                }
            }
            Text(summaryText)
                .font(SBFont.caption)
                .foregroundStyle(SBColor.text.tertiary)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal, SBSpace.s6)
        .padding(.top, SBSpace.s4)
        .padding(.bottom, SBSpace.s3)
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

    private var summaryText: String {
        let total = store.launchItems.count
        let orphans = store.launchItems.filter { $0.isOrphaned || $0.state == .orphaned }.count
        let locked = store.launchItems.filter { $0.isSystemLocked }.count
        return "共 \(total) 项 · 失效 \(orphans) · 系统锁定 \(locked) · 已显示 \(filtered.count)"
    }

    private func count(thirdParty: Bool = false, orphaned: Bool = false, running: Bool = false, recent: Bool = false) -> Int {
        store.launchItems.filter { item in
            if let scopeFilter, item.scope != scopeFilter { return false }
            if thirdParty && !item.isThirdParty { return false }
            if orphaned && !(item.isOrphaned || item.state == .orphaned) { return false }
            if running && item.state != .running { return false }
            if recent {
                let cutoff = Date().addingTimeInterval(-7 * 86_400)
                if (item.plistModifiedAt ?? .distantPast) < cutoff { return false }
            }
            return true
        }.count
    }

    // MARK: - 内容

    @ViewBuilder private var content: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: SBSpace.s4) {
                    Color.clear.frame(height: 0).id(Self.topID)
                    loginItemCard
                    if store.launchItemsLoaded && store.launchItems.isEmpty {
                        SBEmptyState(kind: .noData, title: "未读取到任何启动项",
                                     message: store.launchItemsError ?? "六个来源目录均不可读或为空。",
                                     primaryTitle: "重新读取", primaryImage: "arrow.clockwise",
                                     primaryAction: { sbRun { await store.refreshLaunchItems() } })
                    } else if filtered.isEmpty && store.launchItemsLoaded {
                        SBEmptyState(kind: .noResults,
                                     title: anyFilterActive ? "没有符合筛选条件的启动项" : "此来源下没有启动项",
                                     message: anyFilterActive ? "当前来源与筛选组合下没有匹配项。可以清除筛选查看全部。" : "该来源目录当前为空。",
                                     primaryTitle: anyFilterActive ? "清除筛选" : nil,
                                     primaryImage: anyFilterActive ? "xmark.circle" : nil,
                                     primaryAction: anyFilterActive ? {
                                         thirdPartyOnly = false; orphanedOnly = false; runningOnly = false; recentOnly = false
                                         searchText = ""
                                     } : nil)
                    } else {
                        listContainer
                    }
                }
                .padding(.horizontal, SBSpace.s6)
                .padding(.bottom, SBSpace.s6)
            }
            .onChange(of: scrollTopToken) { _, _ in
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.15)) {
                    proxy.scrollTo(Self.topID, anchor: .top)
                }
            }
            // 粘性分页栏：固定在视口底部（40 pt），不随列表滚动（UI-REDESIGN §2）。
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if !pageItems.isEmpty {
                    SBPaginationBar(total: filtered.count, pager: pager.clamped(total: filtered.count)) { newPager in
                        pager = newPager.clamped(total: filtered.count)
                    }
                }
            }
        }
        .background(SBColor.bg.canvas)
    }

    private var loginItemCard: some View {
        SBCard(overline: "SysBox 自身登录项 · SMAppService", title: "随登录自动启动 SysBox", padding: SBSpace.s4, spacing: SBSpace.s2_5) {
            HStack(alignment: .center, spacing: SBSpace.s3) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: SBSpace.s2) {
                        SBStatusBadge(text: store.loginItemStatus.displayName, kind: loginKind, systemImage: loginSymbol)
                        Text("仅管理本 App 自身登录项；第三方登录项由系统「登录项与后台项目」管理，无公开写入 API。")
                            .font(SBFont.caption)
                            .foregroundStyle(SBColor.text.tertiary)
                            .lineLimit(2)
                    }
                }
                Spacer(minLength: SBSpace.s2)
                if store.loginItemStatus == .enabled || store.loginItemStatus == .requiresApproval {
                    SBButton(title: "注销登录项", kind: .secondary, size: .small) { sbRun { _ = await store.unregisterLoginItem() } }
                } else {
                    SBButton(title: "注册登录项", systemImage: "plus", kind: .secondary, size: .small) { sbRun { _ = await store.registerLoginItem() } }
                }
                SBButton(title: "登录项设置", systemImage: "arrow.up.right.square", kind: .ghost, size: .small) { store.openLoginItemsSettings() }
            }
        }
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

    private var listContainer: some View {
        VStack(spacing: 0) {
            LazyVStack(spacing: 0) {
                ForEach(Array(pageItems.enumerated()), id: \.element.id) { index, item in
                    LaunchItemRow(
                        item: item,
                        isSelected: selectedID == item.id,
                        onSelect: {
                            selectedID = item.id
                            inspectorShown = true
                        },
                        onToggle: { enabled in
                            toggle(item, enabled: enabled)
                        },
                        onAction: { action in handleRowAction(action, item: item) }
                    )
                    if index < pageItems.count - 1 {
                        Rectangle().fill(SBColor.border.hairline).frame(height: 1).padding(.leading, 40)
                    }
                }
            }
        }
        .background(SBColor.bg.surface)
        .clipShape(RoundedRectangle(cornerRadius: SBRadius.lg, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: SBRadius.lg, style: .continuous).strokeBorder(SBColor.border.hairline, lineWidth: 1))
        .sbShadow(SBShadow.l1(colorScheme))
    }

    @Environment(\.colorScheme) private var colorScheme

    // MARK: - 行动作

    enum RowAction {
        case reveal, copyPath, exportPlist, stopTemporarily, enable, trash
    }

    private func handleRowAction(_ action: RowAction, item: LaunchItem) {
        switch action {
        case .reveal:
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: item.plistPath)])
        case .copyPath:
            sbCopyToPasteboard(item.plistPath)
            toasts.show(kind: .info, title: "已复制 plist 路径", message: item.plistPath, mergeKey: "copy")
        case .exportPlist:
            exportPlist(item)
        case .stopTemporarily:
            toggle(item, enabled: false)
        case .enable:
            toggle(item, enabled: true)
        case .trash:
            askDelete(item)
        }
    }

    private func toggle(_ item: LaunchItem, enabled: Bool) {
        guard item.scope == .userAgent else {
            toasts.show(kind: .warning, title: "系统级启动项只读", message: "过渡态未安装特权助手：仅 ~/Library/LaunchAgents 下的用户级项可启停。", mergeKey: "launch-readonly")
            return
        }
        guard !item.isSystemLocked else { return }
        // 应用内预确认（L1）：先展示影响清单，确认后再调 launchctl，并以回读结果为准。
        let verb = enabled ? "启用" : "禁用并停止"
        confirm = SBConfirmRequest(
            kind: .warning,
            systemImage: enabled ? "play.fill" : "stop.fill",
            title: "\(verb) \(item.label)？",
            message: enabled
                ? "将执行 launchctl enable + bootstrap，重新加载该用户级 LaunchAgent；回读状态一致才算成功。"
                : "将执行 launchctl disable + bootout：本次停止，且重启后不再自启动；可随时再次「启用」恢复。",
            impacts: [
                SBImpactItem(label: "目标启动项", value: item.label),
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

    /// 后台读取 plist 文本（软链 / FIFO / 超限拒绝）；不在主线程做文件 I/O。
    private func exportPlist(_ item: LaunchItem) {
        Task {
            if let text = await sbReadTextFileAsync(path: item.plistPath) {
                preview = SBPreviewPayload(title: "导出 plist 备份 · \(item.label)", subtitle: item.plistPath, text: text)
            } else {
                toasts.show(kind: .error, title: "无法读取 plist",
                            message: "文件不可读、不是普通文本 plist、为符号链接或超过 512 KB：\(item.plistPath)",
                            mergeKey: "plist-read")
            }
        }
    }

    /// 后台读取日志末尾 200 行（仅普通文件）。
    private func previewLogTail(_ item: LaunchItem, path: String) {
        Task {
            if let text = await sbReadLogTailAsync(path: path), !text.isEmpty {
                preview = SBPreviewPayload(title: "日志末尾 · \(item.label)", subtitle: path, systemImage: "doc.text", text: text)
            } else {
                toasts.show(kind: .info, title: "日志不可读或为空", message: path, mergeKey: "log-tail")
            }
        }
    }

    private func askDelete(_ item: LaunchItem) {
        guard item.scope == .userAgent else {
            toasts.show(kind: .warning, title: "系统级启动项只读", message: "仅当前用户 ~/Library/LaunchAgents 下的启动项可移入废纸篓。", mergeKey: "launch-readonly")
            return
        }
        var impacts: [SBImpactItem] = [
            SBImpactItem(label: "plist", value: item.plistPath),
            SBImpactItem(label: "目标可执行", value: item.programPath ?? "—"),
            SBImpactItem(label: "当前状态", value: item.stateSummary),
            SBImpactItem(label: "可逆性", value: "可恢复（移入废纸篓，可从废纸篓放回）")
        ]
        if item.isOrphaned || (item.programPath.map { !FileManager.default.fileExists(atPath: $0) } ?? false) {
            impacts.insert(SBImpactItem(label: "失效原因", value: "Program 指向的可执行文件不存在"), at: 3)
        }
        confirm = SBConfirmRequest(
            kind: .danger,
            systemImage: "trash",
            title: "将 \(item.label) 移入废纸篓？",
            message: "删除的是用户级 LaunchAgent 的 plist 文件。移入废纸篓后可从废纸篓恢复；执行前会先尝试 bootout 并回读确认。",
            impacts: impacts,
            confirmCheckTitle: "我已了解，plist 将移入废纸篓（可从废纸篓恢复）",
            confirmTitle: "移入废纸篓…",
            destructive: true,
            onConfirm: { [store] in
                let result = await store.deleteLaunchItem(item, confirmed: true)
                if result.success {
                    await MainActor.run {
                        if selectedID == item.id { selectedID = nil }
                    }
                    return nil
                }
                return result.message
            })
    }

    // MARK: - 检查器

    @ViewBuilder private var inspector: some View {
        VStack(spacing: 0) {
            if let item = selectedItem {
                inspectorHeader(item)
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
                                           title: item.isSystemLocked ? "系统锁定 · 只读（SIP 保护）" : "系统级启动项 · 过渡态只读",
                                           message: item.isSystemLocked
                                           ? "位于 /System/Library 的启动项受 SIP 保护；SysBox 不提供任何修改入口，仅可查看、复制与导出备份。"
                                           : "位于 /Library 的启动项需要管理员权限；过渡态未安装特权助手，请在系统设置或 launchctl 中管理。")
                        }
                    }
                    .padding(SBSpace.s5)
                }
                Rectangle().fill(SBColor.border.hairline).frame(height: 1)
                inspectorActions(item)
            } else {
                SBEmptyState(kind: .noData, title: "选择一个启动项查看详情",
                             message: selectedID != nil ? "该项目已不在列表中（可能已被移除或禁用）。" : "点击左侧任意条目，查看状态、plist 关键字段、签名与关联文件。")
                    .frame(maxHeight: .infinity)
            }
        }
        .background(SBColor.bg.surface)
    }

    private func inspectorHeader(_ item: LaunchItem) -> some View {
        HStack(alignment: .top, spacing: SBSpace.s2_5) {
            Image(systemName: "gearshape.2")
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(SBColor.text.secondary)
                .frame(width: 28, height: 28)
                .background(SBColor.bg.sunken, in: RoundedRectangle(cornerRadius: SBRadius.sm, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(item.label)
                    .font(SBFont.section)
                    .foregroundStyle(SBColor.text.primary)
                    .lineLimit(2)
                    .truncationMode(.tail)
                HStack(spacing: SBSpace.s1_5) {
                    SBStatusBadge(text: item.stateSummary, kind: stateKind(item), systemImage: stateSymbol(item), compact: true)
                    if item.isSystemLocked {
                        SBStatusBadge(text: "系统锁定 · 只读", kind: .neutral, systemImage: "lock.fill", compact: true)
                    }
                }
            }
            Spacer(minLength: SBSpace.s2)
            Button { inspectorShown = false } label: {
                Image(systemName: "xmark").font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(SBColor.text.secondary).frame(width: 24, height: 24).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("关闭检查器")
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
            SBKVRow(label: "签名", value: signatureText(item), valueColor: signatureIsWarning(item) ? SBColor.status.warning.text : SBColor.text.primary)
            SBKVRow(label: "plist 修改", value: item.plistModifiedAt.map { SBFormat.dateTime($0) } ?? "—")
            if let note = item.note, !note.isEmpty {
                Text(note).font(SBFont.caption).foregroundStyle(SBColor.text.tertiary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func signatureText(_ item: LaunchItem) -> String {
        if let cached = signatureCache[item.id] { return cached }
        return item.signingStatus ?? "待核验（点击下方「核验签名」）"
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
                SBLinkButton(title: "复制 plist 路径") { handleRowAction(.copyPath, item: item) }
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
                SBButton(title: "在 Finder 中显示 plist", systemImage: "folder", kind: .ghost, size: .small) {
                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: item.plistPath)])
                }
                SBButton(title: "核验签名", systemImage: "checkmark.seal", kind: .ghost, size: .small) {
                    sbRun {
                        let status = await store.verifySignature(for: item)
                        await MainActor.run { signatureCache[item.id] = status }
                    }
                }
            }
            if let program = item.programPath, !program.isEmpty, FileManager.default.fileExists(atPath: program) {
                HStack(spacing: SBSpace.s2) {
                    SBLinkButton(title: "在 Finder 中显示可执行文件") {
                        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: program)])
                    }
                    Spacer()
                }
            }
            if let logPath = item.standardOutPath ?? item.standardErrorPath, !logPath.isEmpty {
                SBLinkButton(title: "查看日志末尾 200 行") {
                    previewLogTail(item, path: logPath)
                }
            }
        }
    }

    private func inspectorActions(_ item: LaunchItem) -> some View {
        let userWritable = item.scope == .userAgent && !item.isSystemLocked
        let isActive = item.state == .running || item.state == .loaded
        return VStack(alignment: .leading, spacing: SBSpace.s2_5) {
            HStack(spacing: SBSpace.s2) {
                if userWritable {
                    if isActive {
                        SBButton(title: "禁用并停止", systemImage: "stop.fill", kind: .secondary, size: .small,
                                 help: "执行 launchctl disable + bootout：本次停止且重启后不再自启动；可再次「启用」恢复") {
                            toggle(item, enabled: false)
                        }
                    } else {
                        SBButton(title: "启用（bootstrap）", systemImage: "play.fill", kind: .secondary, size: .small,
                                 help: "重新加载并启用该用户级 LaunchAgent") {
                            toggle(item, enabled: true)
                        }
                    }
                }
                SBButton(title: "导出 plist 备份", systemImage: "square.and.arrow.up", kind: .secondary, size: .small,
                         isEnabled: FileManager.default.isReadableFile(atPath: item.plistPath),
                         help: "以只读预览展示 plist 内容，可复制保存为备份") {
                    handleRowAction(.exportPlist, item: item)
                }
                Spacer(minLength: 0)
            }
            if userWritable {
                Rectangle().fill(SBColor.status.danger.border).frame(height: 1).padding(.top, SBSpace.s1)
                SBOverlineText(text: "危险操作", color: SBColor.status.danger.text)
                HStack(spacing: SBSpace.s2) {
                    SBButton(title: "移入废纸篓…", systemImage: "trash", kind: .destructiveGhost, size: .small,
                             help: "删除用户级 LaunchAgent plist；可从废纸篓恢复") {
                        askDelete(item)
                    }
                    Spacer(minLength: 0)
                }
            } else {
                Text(item.isSystemLocked ? "系统锁定项（SIP 保护）：不提供启停、禁用或删除入口。" : "系统级启动项：过渡态未安装特权助手，只读并引导至系统设置 / launchctl。")
                    .font(SBFont.caption)
                    .foregroundStyle(SBColor.text.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(SBSpace.s5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(SBColor.bg.surface)
    }

    // MARK: - 状态映射

    private func stateKind(_ item: LaunchItem) -> SBStatusKind {
        switch item.state {
        case .running: return .success
        case .loaded: return .neutral
        case .disabled, .notLoaded: return .neutral
        case .orphaned: return .warning
        case .unknown: return .neutral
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

// MARK: - 启动项行

struct LaunchItemRow: View {
    let item: LaunchItem
    let isSelected: Bool
    let onSelect: () -> Void
    let onToggle: (Bool) -> Void
    let onAction: (LaunchItemsView.RowAction) -> Void

    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var hovering = false

    private var isActive: Bool { item.state == .running || item.state == .loaded }
    private var isUserWritable: Bool { item.scope == .userAgent && !item.isSystemLocked }

    var body: some View {
        HStack(alignment: .top, spacing: SBSpace.s2_5) {
            Button(action: onSelect) {
                HStack(alignment: .top, spacing: SBSpace.s2_5) {
                    stateShape
                        .frame(width: 14, height: 18)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: SBSpace.s2) {
                            Text(item.label)
                                .font(SBFont.bodyStrong)
                                .foregroundStyle(SBColor.text.primary)
                                .lineLimit(1)
                                .truncationMode(.tail)
                            SBStatusBadge(text: item.stateSummary, kind: statusKind, systemImage: statusSymbol, compact: true)
                            if item.isSystemLocked {
                                SBStatusBadge(text: "系统锁定", kind: .neutral, systemImage: "lock.fill", compact: true)
                            } else if item.scope != .userAgent {
                                SBStatusBadge(text: "只读", kind: .neutral, compact: true)
                            }
                        }
                        Text(item.plistPath)
                            .font(SBFont.monoS)
                            .foregroundStyle(SBColor.text.tertiary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        HStack(spacing: SBSpace.s1_5) {
                            if item.runAtLoad { metaTag("RunAtLoad") }
                            if item.keepAlive { metaTag("KeepAlive") }
                            if item.isThirdParty { metaTag("第三方") }
                            if let interval = item.startInterval { metaTag("每 \(interval)s") }
                            if item.isOrphaned || item.state == .orphaned {
                                metaTag("目标不存在", warning: true)
                            }
                            if let signing = item.signingStatus, !signing.isEmpty {
                                metaTag(signing, warning: signing.contains("无效") || signing.contains("未签名"))
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(item.label)，\(item.stateSummary)")
            .accessibilityValue("plist \(item.plistPath)，来源 \(item.scope.displayName)")
            .accessibilityHint("按下查看检查器")

            HStack(spacing: SBSpace.s2) {
                if isUserWritable {
                    SBToggle(title: item.label, isOn: isActive, help: "启用 / 禁用 \(item.label)（launchctl enable/disable + bootstrap/bootout，跨重启生效，每次变更回读核对）", showLabel: false) { enabled in
                        onToggle(enabled)
                    }
                    .fixedSize()
                } else {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(SBColor.text.tertiary)
                        .frame(width: 28, height: 28)
                        .help(item.isSystemLocked ? "系统锁定 · 只读（SIP 保护）" : "系统级启动项在过渡态为只读")
                        .accessibilityLabel("只读")
                }
                Menu {
                    Button("查看详情") { onSelect() }
                    Button("在 Finder 中显示") { onAction(.reveal) }
                    Button("复制 plist 路径") { onAction(.copyPath) }
                    Button("导出 plist 备份") { onAction(.exportPlist) }
                    if isUserWritable {
                        Divider()
                        if isActive {
                            Button("禁用并停止（bootout）") { onAction(.stopTemporarily) }
                        } else {
                            Button("启用（bootstrap）") { onAction(.enable) }
                        }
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
                .accessibilityLabel("更多动作")
            }
            .padding(.top, 2)
        }
        .padding(.horizontal, SBSpace.s3)
        .padding(.vertical, SBSpace.s2_5)
        .background {
            ZStack {
                if isSelected {
                    SBColor.accent.selection(for: scheme)
                } else if hovering {
                    SBColor.bg.hover
                }
                if isSelected {
                    HStack { Capsule().fill(SBColor.accent.text).frame(width: 3, height: 24); Spacer() }
                        .padding(.leading, 4)
                }
            }
        }
        .contentShape(Rectangle())
        .onHover { inside in hovering = inside }
        .animation(reduceMotion ? nil : SBMotion.hoverOut, value: hovering)
        .opacity(item.isSystemLocked ? 0.82 : 1)
    }

    @ViewBuilder private var stateShape: some View {
        switch item.state {
        case .running:
            Circle().fill(SBColor.status.success.fill).frame(width: 8, height: 8).padding(.top, 4)
        case .loaded:
            Image(systemName: "circle.lefthalf.filled").font(.system(size: 12, weight: .medium)).foregroundStyle(SBColor.text.secondary)
        case .disabled:
            Image(systemName: "slash.circle").font(.system(size: 12, weight: .medium)).foregroundStyle(SBColor.text.secondary)
        case .orphaned:
            Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 11, weight: .semibold)).foregroundStyle(SBColor.status.warning.text)
        case .notLoaded:
            Image(systemName: "circle").font(.system(size: 11, weight: .medium)).foregroundStyle(SBColor.text.tertiary)
        case .unknown:
            Image(systemName: "questionmark.circle").font(.system(size: 12, weight: .medium)).foregroundStyle(SBColor.text.tertiary)
        }
    }

    private var statusKind: SBStatusKind {
        switch item.state {
        case .running: return .success
        case .orphaned: return .warning
        default: return .neutral
        }
    }

    private var statusSymbol: String? {
        switch item.state {
        case .running: return "circle.fill"
        case .orphaned: return "exclamationmark.triangle.fill"
        case .disabled: return "slash.circle"
        default: return nil
        }
    }

    private func metaTag(_ text: String, warning: Bool = false) -> some View {
        Text(text)
            .font(SBFont.caption)
            .foregroundStyle(warning ? SBColor.status.warning.text : SBColor.text.secondary)
            .lineLimit(1)
            .padding(.horizontal, SBSpace.s1_5)
            .frame(height: 18)
            .background(warning ? SBColor.status.warning.bg : SBColor.bg.sunken,
                        in: RoundedRectangle(cornerRadius: SBRadius.xs, style: .continuous))
    }
}
