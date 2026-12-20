// ProcessesView.swift — 进程（⌘2）：实时表格 + 筛选排序 + 检查器 + 安全终止（DESIGN-SYSTEM §8.2）
// 评审要求：每进程网络吞吐不可用时显示「—」并在状态条说明原因；受保护进程禁用终止入口；写操作回读为准。

import SwiftUI
import MacToolboxCore

struct ProcessesView: View {
    @EnvironmentObject private var store: ToolboxStore
    @Environment(AppModel.self) private var app
    @Environment(SBToastCenter.self) private var toasts
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var highCPUOnly = false
    @State private var selectedPID: Int32? = nil
    @State private var inspectorShown = false
    @State private var confirm: SBConfirmRequest? = nil
    @State private var cpuHistory: [Int32: [Double]] = [:]
    @State private var focusSearchFlag = false
    @State private var highlightPID: Int32? = nil
    /// 选中进程退出后仍保留最后一次快照（A.7：检查器给「进程已退出」只读视图，列表不跳）。
    @State private var lastSelectedSnapshot: ProcessSample? = nil
    @State private var didInitialNetworkSample = false
    @State private var isSamplingNetwork = false
    @State private var tableWidth: CGFloat = 900
    @State private var rows: [ProcessSample] = []
    @State private var highCPUCount: Int = 0
    @State private var didRestorePageState = false
    /// 分页（默认 50 条/页；表格只渲染当前页切片）。
    @State private var pager = SBPager()
    @State private var scrollTopToken = 0
    /// ⌘G 聚焦页码框（R3.8）。
    @State private var pageFocusToken = 0
    /// 跨页跳转（命令面板 / 端口详情）时把页码跟到目标进程所在页。
    @State private var pendingRevealPID: Int32?
    /// 外部跳转专用的滚动请求：与 `selectedPID` 彻底分开——点击行只选中，绝不滚列表（v0.8 验收 A.1）。
    @State private var reveal: RevealRequest?
    /// 搜索草稿：输入只改本地草稿，150 ms 后才写 store 触发筛选（避免每个按键全量 filter/sort + 整表重建）。
    @State private var searchDraft = ""
    @State private var searchDebounce: Task<Void, Never>?
    /// 后台筛选代次：晚到的旧结果不得覆盖新结果。
    @State private var refreshGeneration = 0
    @State private var filterTask: Task<Void, Never>?

    private static let tableTopID = "process-table-top"

    private var highCPUThreshold: Double {
        if store.cpuBasis == .perCore { return 20 }
        return 20.0 / Double(max(1, store.logicalCPUCount))
    }

    private var highCPUChipTitle: String {
        store.cpuBasis == .perCore ? "高 CPU ≥ 20%" : "高 CPU ≥ \(String(format: "%.1f", highCPUThreshold))%"
    }

    private func displayedCPU(_ sample: ProcessSample) -> Double {
        sample.cpuPercent(basis: store.cpuBasis, logicalCPUCount: store.logicalCPUCount)
    }

    private var rosettaCount: Int {
        store.processSummary.architectureCounts[ProcessArchitecture.x86_64.rawValue] ?? 0
    }

    /// 缓存过滤/排序结果：仅在进程数组或筛选条件变化时求值一次，避免同一采样周期内多次 body 反复排序 1000+ 行。
    /// 传入回调参数：`@Published` 在 willSet 阶段发通知，此时直接读 store.processes 会落后一拍（Ponytail P1-5）。
    /// 除首帧外都放到后台线程求值（1,200 行 CPU 排序 ~2ms / 名称 ~4ms，主线程只接收最终数组）。
    private func refreshRows(from samples: [ProcessSample]? = nil, immediate: Bool = false) {
        let source = samples ?? store.processes
        let filter = ProcessFilter(
            searchText: store.processSearchText,
            sortKey: store.processSort,
            ascending: store.processSortAscending,
            user: store.processUserFilter,
            onlyOwnedByCurrentUser: store.processOnlyOwned,
            architecture: store.processArchitectureFilter
        )
        let basis = store.cpuBasis
        let cores = store.logicalCPUCount
        let threshold = highCPUThreshold
        let highOnly = highCPUOnly
        // 这里只取快照、不清空：`$processes` 是 willSet 通知，本轮快照可能还不含目标 PID，
        // 提前清空会把外部跳转请求吃掉（审计 P0）。真正的消费在 apply 命中目标之后。
        let revealPID = pendingRevealPID
        refreshGeneration &+= 1
        let generation = refreshGeneration
        filterTask?.cancel()
        if immediate {
            let result = Self.filtered(source, filter: filter, basis: basis,
                                       cores: cores, threshold: threshold, highOnly: highOnly)
            apply(result.rows, highCount: result.highCount, reveal: revealPID)
            return
        }
        // shortcut: 取消不能中断已开始的同步排序（单轮 ≤4ms，连续切筛选最多浪费几毫秒），结果由代次校验丢弃。
        filterTask = Task { @MainActor in
            let result = await Task.detached(priority: .userInitiated) {
                Self.filtered(source, filter: filter, basis: basis,
                              cores: cores, threshold: threshold, highOnly: highOnly)
            }.value
            guard generation == refreshGeneration else { return }
            apply(result.rows, highCount: result.highCount, reveal: revealPID)
        }
    }

    /// 纯计算（可在后台线程）：过滤 + 排序 + 高 CPU 计数。`displayedCPU` 的口径由参数传入，不读 store。
    nonisolated private static func filtered(_ source: [ProcessSample], filter: ProcessFilter,
                                             basis: CPUBasis, cores: Int,
                                             threshold: Double, highOnly: Bool) -> (rows: [ProcessSample], highCount: Int) {
        let base = filter.apply(to: source)
        var highCount = 0
        for sample in base where sample.cpuPercent(basis: basis, logicalCPUCount: cores) >= threshold {
            highCount += 1
        }
        let rows = highOnly ? base.filter { $0.cpuPercent(basis: basis, logicalCPUCount: cores) >= threshold } : base
        return (rows, highCount)
    }

    private func apply(_ newRows: [ProcessSample], highCount: Int, reveal revealPID: Int32?) {
        highCPUCount = highCount
        rows = newRows
        pager = pager.clamped(total: rows.count)
        guard let revealPID, let index = rows.firstIndex(where: { $0.pid == revealPID }) else {
            // 没匹配到就保留请求，等下一次采样（进程刚启动 / 旧快照缺行都不会丢跳转）。
            return
        }
        pendingRevealPID = nil
        // 外部跳转：先切到目标页，再由 AppKit 表在下一帧 scrollRowToVisible（列表点击走不到这里）。
        pager.page = index / max(1, pager.pageSize) + 1
        reveal = RevealRequest(pid: revealPID)
    }

    /// 当前页切片：分页后表格只渲染这些行。
    private var pageRows: [ProcessSample] { Array(pager.slice(rows)) }

    /// 搜索 / 筛选 / 排序变化：回到第 1 页并滚回表格顶部。
    private func resetPaging() {
        pager.page = 1
        scrollTopToken &+= 1
    }

    private func goPage(_ target: Int) {
        // 用 copy 改 page：直接 new SBPager(pageSize:page:) 会把 pageSizes（12/24/全部 等）冲回默认档。
        var next = pager
        next.page = target
        pager = next.clamped(total: rows.count)
    }

    private var selected: ProcessSample? {
        guard let selectedPID else { return nil }
        return store.processes.first(where: { $0.pid == selectedPID })
    }


    private var searchBinding: Binding<String> {
        Binding(get: { searchDraft }, set: { newValue in
            searchDraft = newValue
            searchDebounce?.cancel()
            searchDebounce = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(150))
                guard !Task.isCancelled, searchDraft != store.processSearchText else { return }
                store.processSearchText = searchDraft
            }
        })
    }

    var body: some View {
        let owned = store.processSummary.currentUserCount
        return VStack(spacing: 0) {
            subheader(ownedCount: owned, highCount: highCPUCount)
            // 抽屉是覆盖层：不参与宽度分配、不挤压主表（UI-REDESIGN §4 / 设计复核 P1-01）。
            ZStack(alignment: .topTrailing) {
                tableContainer(rows: pageRows)
                if inspectorShown {
                    // 轻遮罩：只拦截点击关闭，不做视觉压暗（与启动项页一致）。
                    Color.black.opacity(0.08)
                        .onTapGesture { inspectorShown = false }
                        .transition(.opacity)
                    inspectorColumn
                        .padding(8)
                        .transition(reduceMotion ? .opacity : .move(edge: .trailing).combined(with: .opacity))
                        .zIndex(2)
                }
            }
            .padding(.top, SBSpace.s2_5)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: inspectorShown)
            .padding(.horizontal, SBSpace.s6)
            .padding(.bottom, SBSpace.s3)
            Text("当前为扁平进程列表；按应用分组聚合将在后续版本提供。")
                .font(SBFont.caption)
                .foregroundStyle(SBColor.text.tertiary)
                .padding(.horizontal, SBSpace.s6)
                .padding(.bottom, SBSpace.s4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(SBColor.bg.canvas)
        .onAppear { handlePageAppear() }
        .onDisappear {
            savePageState()
            // 进程页不可见：停止发布 1000+ 行全量数组，只保留核心层轻量摘要（QA D-01）。
            store.setProcessListPublishingEnabled(false)
        }
        .onReceive(store.$processes) { samples in
            refreshRows(from: samples)
            recordHistory(samples)
            // 进程退出后不自动收起检查器：selected 会变为 nil，检查器显示已退出提示
        }
        // 摘要只更新 chip 计数（body 直接读 store.processSummary）；不再重复触发一次全量 filter/sort。
        .onChange(of: store.processSearchText) { _, newValue in
            if searchDraft != newValue { searchDraft = newValue }
            refreshRows(); resetPaging()
        }
        .onChange(of: store.processSort) { _, _ in refreshRows(); resetPaging() }
        .onChange(of: store.processSortAscending) { _, _ in refreshRows(); resetPaging() }
        .onChange(of: store.processOnlyOwned) { _, _ in refreshRows(); resetPaging() }
        .onChange(of: store.processArchitectureFilter) { _, _ in refreshRows(); resetPaging() }
        .onChange(of: store.cpuBasis) { _, _ in refreshRows(); resetPaging() }
        .onChange(of: highCPUOnly) { _, _ in refreshRows(); resetPaging() }
        .onChange(of: pager.page) { _, _ in
            // 外部跳转自带定位，不再先回顶（否则两次 scrollTo 会互相打断）。
            if reveal == nil { scrollTopToken &+= 1 }
            SBPagerSignpost.pageChangeBegin(pager, total: rows.count)
        }
        .onChange(of: app.searchFocusToken) { _, _ in focusSearchFlag = true }
        .onChange(of: app.pendingProcessPID) { _, _ in handlePendingPID() }
        // AppKit 表消费完 reveal / flash 后复位（点击行不触发这两条）。
        .onChange(of: reveal) { _, request in
            guard request != nil else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { reveal = nil }
        }
        .onChange(of: highlightPID) { _, value in
            guard value != nil else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { highlightPID = nil }
        }
        .onChange(of: app.refreshToken) { _, _ in
            sbRun {
                await store.refreshProcesses()
                await store.refreshPerProcessNetwork()
            }
        }
        .sheet(item: $confirm) { request in
            SBConfirmSheet(request: request)
        }
        .onReceive(NotificationCenter.default.publisher(for: .sbPagerPrev)) { _ in goPage(pager.page - 1) }
        .onReceive(NotificationCenter.default.publisher(for: .sbPagerNext)) { _ in goPage(pager.page + 1) }
        .onReceive(NotificationCenter.default.publisher(for: .sbPagerFocus)) { _ in pageFocusToken &+= 1 }
    }

    private func handlePageAppear() {
        if !didRestorePageState {
            didRestorePageState = true
            highCPUOnly = app.processHighCPUOnly
            selectedPID = app.processSelectedPID
            inspectorShown = app.processInspectorShown
        }
        searchDraft = store.processSearchText
        store.setProcessListPublishingEnabled(true)
        // 首帧同步出表，避免异步结果到达前闪一帧空态；之后走后台。
        refreshRows(immediate: true)
        Task { await store.refreshProcesses() }
        handlePendingPID()
        if !didInitialNetworkSample {
            didInitialNetworkSample = true
            samplePerProcessNetwork()
        }
    }

    /// DR-22：把页内上下文存入 AppModel，返回时恢复（不恢复隐藏页常驻）。
    private func savePageState() {
        app.processHighCPUOnly = highCPUOnly
        app.processSelectedPID = selectedPID
        app.processInspectorShown = inspectorShown
    }

    // MARK: - 筛选条

    /// 二级头（44 pt）：左侧筛选 chips，右侧 CPU 口径 + 搜索 + 刷新（统一组件 SBPageSubheader）。
    /// 960 窗 chips 区只有约 350 pt（右侧口径选择器 + 搜索 + 刷新占 ~322 pt）：窄表隐藏计数，
    /// 保住「全部 / 仅我的 / 高 CPU / Rosetta」标题不被截成「…」（P2-3 的连带清账）。
    private func chipCount(_ value: Int) -> Int? { tableWidth >= 800 ? value : nil }

    private func subheader(ownedCount: Int, highCount: Int) -> some View {
        SBPageSubheader {
            SBChip(title: "全部", count: chipCount(store.processSummary.totalCount), isSelected: !store.processOnlyOwned && !highCPUOnly && store.processArchitectureFilter == nil) {
                store.processOnlyOwned = false
                highCPUOnly = false
                store.processArchitectureFilter = nil
            }
            SBChip(title: "仅我的", count: chipCount(ownedCount), isSelected: store.processOnlyOwned) {
                store.processOnlyOwned.toggle()
                if store.processOnlyOwned && highCPUOnly { highCPUOnly = false }
            }
            SBChip(title: "高 CPU", count: chipCount(highCount), isSelected: highCPUOnly,
                   help: "\(highCPUChipTitle)：阈值按当前 CPU 口径换算，单核基准 20% = 整机 \(String(format: "%.1f", 20.0 / Double(max(1, store.logicalCPUCount))))%") {
                highCPUOnly.toggle()
                if highCPUOnly { store.processOnlyOwned = false }
            }
            SBChip(title: "Rosetta", count: chipCount(rosettaCount), isSelected: store.processArchitectureFilter == .x86_64,
                   help: "仅显示在 Apple Silicon 上以 Rosetta 2 运行的 x86_64 进程（核心层按实际运行架构识别）") {
                store.processArchitectureFilter = (store.processArchitectureFilter == .x86_64) ? nil : .x86_64
            }
        } right: {
            Picker("CPU 口径", selection: Binding(get: { store.cpuBasis }, set: { store.cpuBasis = $0 })) {
                ForEach(CPUBasis.allCases, id: \.self) { Text($0.displayName).tag($0) }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .frame(width: 104)
            .help("CPU 口径：单核基准 100% = 占满 1 个核心（可超 100%）；整机归一化 0–100%（除以 \(max(1, store.logicalCPUCount)) 个逻辑核心）")
            SBSearchField(placeholder: "搜索名称 / PID / 用户", text: searchBinding, width: 190, focusTrigger: focusSearchFlag) {
                focusSearchFlag = false
            }
            networkSamplingStatus
            SBIconButton(systemImage: "arrow.clockwise", label: "刷新进程", help: "重新采样进程列表（⌘R）") {
                sbRun {
                    await store.refreshProcesses()
                }
                samplePerProcessNetwork()
            }
        }
    }

    // MARK: - 表格

    private func tableContainer(rows pageRows: [ProcessSample]) -> some View {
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

    @Environment(\.colorScheme) private var colorScheme

    private func networkRate(for pid: Int32) -> ProcessNetworkRate? {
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
    @ViewBuilder private var networkSamplingStatus: some View {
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

    private func samplePerProcessNetwork() {
        guard !isSamplingNetwork else { return }
        isSamplingNetwork = true
        Task {
            await store.refreshPerProcessNetwork()
            isSamplingNetwork = false
        }
    }

    // MARK: - 检查器

    private var inspectorColumn: some View {
        inspector
            .frame(width: 344)
            .frame(maxHeight: .infinity, alignment: .top)
            .background(SBColor.bg.surface)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(SBColor.border.hairline, lineWidth: 1))
            .shadow(color: Color.black.opacity(0.18), radius: 24, x: -6, y: 0)
    }

    @ViewBuilder private var inspector: some View {
        VStack(spacing: 0) {
            if let sample = inspectorSample {
                inspectorHeader(sample, exited: isStaleSelection)
                Rectangle().fill(SBColor.border.hairline).frame(height: 1)
                ScrollView {
                    VStack(alignment: .leading, spacing: SBSpace.s4) {
                        identitySection(sample)
                        Rectangle().fill(SBColor.border.hairline).frame(height: 1)
                        historySection(sample)
                        Rectangle().fill(SBColor.border.hairline).frame(height: 1)
                        networkSection(sample)
                        Rectangle().fill(SBColor.border.hairline).frame(height: 1)
                        pathSection(sample)
                    }
                    .padding(SBSpace.s5)
                }
                Rectangle().fill(SBColor.border.hairline).frame(height: 1)
                actionsSection(sample, exited: isStaleSelection)
            } else {
                SBEmptyState(kind: .noData, title: "选择一个进程查看详情",
                             message: selectedPID != nil ? "该进程已退出，列表会在下次采样时更新。" : "点击左侧任意行，查看身份、启动路径、端口与可执行的处置动作。")
                    .frame(maxHeight: .infinity)
            }
        }
        .background(SBColor.bg.surface)
    }

    /// 选中进程已退出时保留最后一次快照只读展示（A.7）：列表不跳，处置按钮禁用。
    private var inspectorSample: ProcessSample? {
        if let selected { return selected }
        return selectedPID == nil ? nil : lastSelectedSnapshot
    }

    private var isStaleSelection: Bool { selectedPID != nil && selected == nil }

    private func inspectorHeader(_ sample: ProcessSample, exited: Bool) -> some View {
        HStack(alignment: .top, spacing: SBSpace.s2_5) {
            Image(systemName: sbProcessSymbol(for: sample.name, hasBundle: sample.appBundlePath != nil))
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(SBColor.text.secondary)
                .frame(width: 28, height: 28)
                .background(SBColor.bg.sunken, in: RoundedRectangle(cornerRadius: SBRadius.sm, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(sample.name)
                    .font(SBFont.section)
                    .foregroundStyle(SBColor.text.primary)
                    .lineLimit(2)
                    .truncationMode(.tail)
                HStack(spacing: SBSpace.s1_5) {
                    Text(verbatim: "PID \(sample.pid)")
                        .font(SBFont.monoS)
                        .foregroundStyle(SBColor.text.secondary)
                    if exited {
                        SBStatusBadge(text: "进程已退出（PID \(sample.pid)）", kind: .warning,
                                      systemImage: "exclamationmark.triangle.fill", compact: true)
                        Text("以下为最后一次快照，只读")
                            .font(SBFont.caption)
                            .foregroundStyle(SBColor.text.tertiary)
                    }
                    if store.suspendedPIDs.contains(sample.pid) {
                        SBStatusBadge(text: "已挂起", kind: .info, systemImage: "pause.fill", compact: true)
                    }
                    if sample.isProtected {
                        SBStatusBadge(text: "受保护", kind: .neutral, systemImage: "lock.fill", compact: true)
                    } else if !sample.isOwnedByCurrentUser {
                        SBStatusBadge(text: "他用户 / root", kind: .warning, systemImage: "exclamationmark.triangle.fill", compact: true)
                    }
                }
            }
            Spacer(minLength: SBSpace.s2)
            Button {
                inspectorShown = false
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(SBColor.text.secondary)
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.cancelAction)   // Esc 关闭（与启动项抽屉一致）
            .help("关闭（Esc）")
            .accessibilityLabel("关闭检查器")
        }
        .padding(SBSpace.s5)
    }

    private func sectionTitle(_ index: String, _ title: String) -> some View {
        SBOverlineText(text: "\(index) · \(title)")
    }

    private func identitySection(_ sample: ProcessSample) -> some View {
        VStack(alignment: .leading, spacing: SBSpace.s2_5) {
            sectionTitle("01", "身份")
            SBKVRow(label: "父进程", value: "PID \(sample.parentPID)")
            SBKVRow(label: "用户", value: "\(sample.user)（UID \(sample.uid)）")
            SBKVRow(label: "属主", value: sample.isOwnedByCurrentUser ? "当前用户" : "其他用户 / root")
            SBKVRow(label: "架构", value: sample.architectureSummary)
            SBKVRow(label: "CPU 口径", value: "\(store.cpuBasis.displayName)：\(SBFormat.percent(displayedCPU(sample)))")
            SBKVRow(label: "线程数", value: sample.threadCount.map { "\($0)" } ?? "—（无权限读取）")
            SBKVRow(label: "启动时间", value: sample.startTime.map { SBFormat.time($0) } ?? "—（无权限读取）")
            SBKVRow(label: "常驻内存", value: SBFormat.bytes(Double(sample.memoryBytes)))
            SBKVRow(label: "Footprint", value: sample.footprintBytes.map { SBFormat.bytes(Double($0)) } ?? "—（不可读）")
            if sample.isProtected, let reason = sample.protectionReason {
                Label(reason, systemImage: "lock.fill")
                    .font(SBFont.caption)
                    .foregroundStyle(SBColor.text.tertiary)
                    .padding(.top, 2)
            }
        }
    }

    private func historySection(_ sample: ProcessSample) -> some View {
        let history = cpuHistory[sample.pid] ?? []
        return VStack(alignment: .leading, spacing: SBSpace.s2_5) {
            sectionTitle("02", "近 60 秒")
            if history.count >= 2 {
                // 固定纵轴（0 到至少 100%）并保留 30 个采样槽：少量点靠右排列，避免 min-max 拉伸成断崖。
                SBSparkline(values: history, height: 36, valueRange: 0...historyCeiling(history), capacity: 30)
            } else {
                Text("等待至少 2 次采样后绘制曲线。")
                    .font(SBFont.caption)
                    .foregroundStyle(SBColor.text.tertiary)
                    .frame(height: 36, alignment: .center)
            }
            HStack {
                Text("CPU \(SBFormat.percent(displayedCPU(sample))) · 采样 \(history.count) 点" + (history.count < 4 ? " · 采样不足，暂不判断趋势" : ""))
                    .font(SBFont.caption)
                    .foregroundStyle(SBColor.text.tertiary)
                    .monospacedDigit()
                Spacer()
                Text("内存 \(SBFormat.bytes(Double(sample.memoryBytes)))")
                    .font(SBFont.caption)
                    .foregroundStyle(SBColor.text.tertiary)
                    .monospacedDigit()
            }
        }
    }

    private func historyCeiling(_ history: [Double]) -> Double {
        let peak = history.max() ?? 0
        guard peak > 100 else { return 100 }
        return ceil(peak / 10) * 10
    }

    private func networkSection(_ sample: ProcessSample) -> some View {
        let ports = store.portBindings.filter { $0.pid == sample.pid }
        return VStack(alignment: .leading, spacing: SBSpace.s2_5) {
            sectionTitle("03", "网络与端口")
            if let rate = store.processNetworkRates[sample.pid] {
                SBKVRow(label: "实时吞吐", value: "↓ \(SBFormat.rate(rate.bytesInPerSecond)) · ↑ \(SBFormat.rate(rate.bytesOutPerSecond))")
            } else if let reason = store.perProcessNetwork.unavailableReason {
                SBKVRow(label: "实时吞吐", value: "—（\(reason)）", valueColor: SBColor.text.tertiary)
            } else {
                SBKVRow(label: "实时吞吐", value: "—（当前用户不可见或暂无活动）", valueColor: SBColor.text.tertiary)
            }
            if ports.isEmpty {
                Text("未发现该进程的监听端口（lsof 仅当前可见范围）。")
                    .font(SBFont.caption)
                    .foregroundStyle(SBColor.text.tertiary)
            } else {
                ForEach(ports) { port in
                    HStack(spacing: SBSpace.s2) {
                        Text(verbatim: "\(port.protocolName) :\(port.port)")
                            .font(SBFont.monoM)
                            .foregroundStyle(SBColor.text.primary)
                        Text(port.address)
                            .font(SBFont.caption)
                            .foregroundStyle(SBColor.text.tertiary)
                            .lineLimit(1)
                        Spacer()
                        SBLinkButton(title: "网络页 →") {
                            app.openNetwork(tab: .connections, portFilter: "\(port.port)")
                        }
                    }
                    .frame(height: 24)
                }
            }
        }
    }

    private func pathSection(_ sample: ProcessSample) -> some View {
        VStack(alignment: .leading, spacing: SBSpace.s2_5) {
            HStack {
                sectionTitle("04", "可执行文件")
                Spacer()
                SBLinkButton(title: "复制路径") { copyWithToast(sample.commandPath, what: "路径") }
            }
            SBWell {
                Text(sample.commandPath.isEmpty ? "—" : sample.commandPath)
                    .font(SBFont.monoM)
                    .foregroundStyle(SBColor.text.primary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Text("核心层仅提供可执行文件路径；不读取环境变量明文。")
                .font(SBFont.caption)
                .foregroundStyle(SBColor.text.tertiary)
        }
    }

    private func actionsSection(_ sample: ProcessSample, exited: Bool) -> some View {
        let protected = sample.isProtected || exited
        let helpText = exited ? "进程已退出（PID \(sample.pid)），以下快照只读" : (sample.protectionReason ?? "受系统保护，无法终止或挂起")
        let suspended = store.suspendedPIDs.contains(sample.pid)
        return VStack(alignment: .leading, spacing: SBSpace.s2_5) {
            HStack(spacing: SBSpace.s2) {
                SBButton(title: suspended ? "恢复" : "挂起",
                         systemImage: suspended ? "play.fill" : "pause.fill",
                         kind: .secondary, size: .small,
                         isEnabled: !protected,
                         help: protected ? helpText : (suspended ? "发送 SIGCONT 恢复进程（可逆）" : "发送 SIGSTOP 暂停进程（可恢复）")) {
                    if suspended {
                        sbRun { _ = await store.resumeProcess(sample) }
                    } else {
                        askSuspend(sample)
                    }
                }
                SBButton(title: "在 Finder 中显示", systemImage: "folder", kind: .ghost, size: .small) {
                    store.revealProcessInFinder(sample)
                }
                SBButton(title: "复制 PID", systemImage: "doc.on.doc", kind: .ghost, size: .small) {
                    copyWithToast("\(sample.pid)", what: "PID")
                }
            }
            Rectangle().fill(SBColor.status.danger.border).frame(height: 1).padding(.top, SBSpace.s1)
            SBOverlineText(text: "危险操作", color: SBColor.status.danger.text)
            HStack(spacing: SBSpace.s2) {
                SBButton(title: "终止（SIGTERM）", systemImage: "stop.fill", kind: .secondary, size: .small,
                         isEnabled: !protected, help: protected ? helpText : "发送 SIGTERM，允许进程保存数据后退出") {
                    askTerminate(sample, force: false)
                }
                SBButton(title: "强制退出…", systemImage: "xmark.octagon.fill", kind: .destructiveGhost, size: .small,
                         isEnabled: !protected, help: protected ? helpText : "发送 SIGKILL，未保存的数据将丢失（需二次确认）") {
                    askTerminate(sample, force: true)
                }
                Spacer(minLength: 0)
            }
            if protected {
                Text("\(helpText)。仅允许查看与复制信息。")
                    .font(SBFont.caption)
                    .foregroundStyle(SBColor.text.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            } else if !sample.isOwnedByCurrentUser {
                Text("该进程属于其他用户 / root：执行前将调用系统授权，每次授权，不缓存凭据。")
                    .font(SBFont.caption)
                    .foregroundStyle(SBColor.text.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(SBSpace.s5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(SBColor.bg.surface)
    }

    // MARK: - 动作

    // MARK: - AppKit 表数据

    /// SwiftUI → AppKit 的行快照：所有文案在这里算好，单元格只负责画（排序/分页仍由 rows 驱动）。
    private func tableRows(_ pageRows: [ProcessSample]) -> [SBDataTableRow] {
        pageRows.map { sample in
            let cpu = sample.cpuPercent(basis: store.cpuBasis, logicalCPUCount: store.logicalCPUCount)
            let rate = networkRate(for: sample.pid)
            let networkText: String? = store.perProcessNetwork.isAvailable
                ? rate.map { "↓\(SBFormat.rate($0.bytesInPerSecond)) ↑\(SBFormat.rate($0.bytesOutPerSecond))" }
                : nil
            return SBDataTableRow(
                id: sample.pid,
                appBundlePath: sample.appBundlePath,
                appName: sample.appDisplayName,
                name: sample.name,
                symbol: sbProcessSymbol(for: sample.name, hasBundle: sample.appBundlePath != nil),
                pidText: "\(sample.pid)",
                cpuPercent: cpu,
                cpuText: SBFormat.percent(cpu),
                memoryText: SBFormat.bytes(Double(sample.memoryBytes)),
                archText: sample.architectureSummary,
                archTint: sample.isTranslated ? .warning : (sample.architecture == .unknown ? .tertiary : .secondary),
                networkText: networkText,
                networkTint: .primary,
                userText: sample.user,
                isProtected: sample.isProtected,
                isSuspended: store.suspendedPIDs.contains(sample.pid),
                appTip: "应用：\(sample.appDisplayName)\n可执行：\(sample.name)",
                nameTip: sample.isProtected ? (sample.protectionReason ?? "受系统保护") : nil,
                archTip: sample.isTranslated ? "在 Apple Silicon 上以 Rosetta 2 翻译运行（x86_64）" : "进程实际运行架构：\(sample.architecture.displayName)",
                networkTip: store.perProcessNetwork.isAvailable
                    ? (rate == nil ? "该进程暂无可见网络吞吐数据（不显示为 0）" : nil)
                    : "每进程网速不可用（见二级头状态提示）",
                userTip: sample.user,
                executablePath: sample.commandPath.isEmpty ? nil : sample.commandPath
            )
        }
    }

    /// 右键菜单：只读动作 + 打开检查器；终止/挂起等破坏性动作仍走检查器（保持单一入口）。
    private func handleTableMenu(_ action: SBDataTableMenuAction, pid: Int32) {
        guard let sample = store.processes.first(where: { $0.pid == pid })
                ?? pageRows.first(where: { $0.pid == pid }) else { return }
        switch action {
        case .details:
            select(sample, showInspector: true)
        case .copyPID:
            sbCopyToPasteboard("\(pid)")
            toasts.show(kind: .info, title: "已复制 PID", message: "\(pid)", mergeKey: "copy-pid")
        case .copyName:
            sbCopyToPasteboard(sample.name)
            toasts.show(kind: .info, title: "已复制进程名", message: sample.name, mergeKey: "copy-process-name")
        case .revealInFinder:
            guard !sample.commandPath.isEmpty else { return }
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: sample.commandPath)])
        }
    }

    private func select(_ sample: ProcessSample, showInspector: Bool) {
        selectedPID = sample.pid
        lastSelectedSnapshot = sample
        if showInspector { inspectorShown = true }
    }

    private func handlePendingPID() {
        guard let pid = app.pendingProcessPID else { return }
        app.pendingProcessPID = nil
        if let sample = store.processes.first(where: { $0.pid == pid }) {
            selectedPID = pid
            lastSelectedSnapshot = sample
            inspectorShown = true
            // 目标进程可能不在当前页：把页码跟过去（在 refreshRows 里消费）。
            pendingRevealPID = pid
            refreshRows(immediate: true)
            if app.selection == .processes {
                highlightPID = pid
            }
            _ = sample
        } else {
            // 目标不在当前列表：清空搜索/筛选后重试一次
            store.processSearchText = ""
            store.processOnlyOwned = false
            highCPUOnly = false
            selectedPID = pid
            inspectorShown = true
            pendingRevealPID = pid
            sbRun { await store.refreshProcesses() }
        }
    }

    /// 检查器只需要当前选中进程的 60 秒曲线：仅记录该 PID，避免每 2 s 遍历 1000+ 进程做无用的字典写入。
    private func recordHistory(_ samples: [ProcessSample]) {
        guard app.selection == .processes, let pid = selectedPID else {
            if !cpuHistory.isEmpty, selectedPID == nil { cpuHistory.removeAll() }
            return
        }
        guard let sample = samples.first(where: { $0.pid == pid }) else { return }
        var arr = cpuHistory[pid] ?? []
        // 与标题同一口径（单核基准 / 整机归一化），避免曲线与读数分裂。
        arr.append(sample.cpuPercent(basis: store.cpuBasis, logicalCPUCount: store.logicalCPUCount))
        if arr.count > 30 { arr.removeFirst(arr.count - 30) }
        cpuHistory = [pid: arr]
    }

    private func copyWithToast(_ text: String, what: String) {
        sbCopyToPasteboard(text)
        toasts.show(kind: .info, title: "已复制\(what)", message: text, mergeKey: "copy-process")
    }

    private func askSuspend(_ sample: ProcessSample) {
        let owned = sample.isOwnedByCurrentUser
        confirm = SBConfirmRequest(
            kind: .warning,
            systemImage: "pause.fill",
            title: "挂起 \(sample.name)？",
            message: "将向 PID \(sample.pid) 发送 SIGSTOP 暂停进程；可随时在检查器中「恢复」（SIGCONT）。进程会保留当前内存与状态，但不再响应。",
            impacts: [
                SBImpactItem(label: "目标进程", value: "\(sample.name)（PID \(sample.pid)，\(sample.user)）"),
                SBImpactItem(label: "发送信号", value: "SIGSTOP（暂停，不可被进程忽略）"),
                SBImpactItem(label: "可执行文件", value: sample.commandPath.isEmpty ? "—" : sample.commandPath),
                SBImpactItem(label: "可逆性", value: "是，可发送 SIGCONT 立即恢复运行"),
                SBImpactItem(label: "权限级别", value: owned ? "当前用户自有进程（用户级操作）" : "其他用户 / root 进程：可能被系统拒绝，不会绕过授权")
            ],
            requiresAdmin: false,
            confirmTitle: "挂起 \(sample.name)",
            onConfirm: { [store] in
                let result = await store.suspendProcess(sample)
                return result.success ? nil : result.message
            })
    }

    private func askTerminate(_ sample: ProcessSample, force: Bool) {
        let signal = force ? "SIGKILL" : "SIGTERM"
        let requiresAdmin = !sample.isOwnedByCurrentUser
        var impacts: [SBImpactItem] = [
            SBImpactItem(label: "目标进程", value: "\(sample.name)（PID \(sample.pid)，\(sample.user)）"),
            SBImpactItem(label: "可执行文件", value: sample.commandPath.isEmpty ? "—" : sample.commandPath),
            SBImpactItem(label: "发送信号", value: "\(signal)（\(force ? "强制退出，不可被捕获" : "温和终止，可被捕获")）"),
            SBImpactItem(label: "权限级别", value: requiresAdmin ? "管理员授权（每次认证）" : "当前用户自有进程")
        ]
        let rollbackText = force ? "不可撤销；未保存的数据将丢失" : "不可撤销；进程可选择保存数据后退出"
        impacts.append(SBImpactItem(label: "可逆性", value: rollbackText))
        let request = SBConfirmRequest(
            kind: force ? .danger : .warning,
            systemImage: force ? "xmark.octagon.fill" : "stop.fill",
            title: force ? "强制退出 \(sample.name)？" : "终止进程 \(sample.name)？",
            message: force
                ? "SIGKILL 无法被进程捕获，未保存的数据将丢失；仅在 SIGTERM 无效或进程无响应时使用。"
                : "将向 PID \(sample.pid) 发送 SIGTERM，进程可以保存数据后退出。SIGTERM 不会自动升级为强制退出；若进程未响应，可再次选择「强制退出…」。",
            impacts: impacts,
            requiresAdmin: requiresAdmin,
            confirmCheckTitle: force ? "我已了解，未保存的数据将丢失" : nil,
            confirmTitle: force ? "强制退出 \(sample.name)" : "终止 \(sample.name)",
            destructive: force,
            onConfirm: { [store] in
                let result = await store.terminateProcess(sample, force: force, confirmed: true)
                if result.success { return nil }
                if result.message.contains("取消") { return nil }
                return result.message
            })
        confirm = request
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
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
private struct RevealRequest: Equatable {
    let token = UUID()
    let pid: Int32
}
