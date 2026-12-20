// ProcessesView.swift — 进程（⌘2）：实时表格 + 筛选排序 + 检查器 + 安全终止（DESIGN-SYSTEM §8.2）
// 评审要求：每进程网络吞吐不可用时显示「—」并在状态条说明原因；受保护进程禁用终止入口；写操作回读为准。

import SwiftUI
import MacToolboxCore

struct ProcessesView: View {
    @EnvironmentObject var store: ToolboxStore
    @Environment(AppModel.self) var app
    @Environment(SBToastCenter.self) var toasts
    @Environment(\.accessibilityReduceMotion) var reduceMotion

    @State var highCPUOnly = false
    @State var selectedPID: Int32? = nil
    @State var inspectorShown = false
    @State var confirm: SBConfirmRequest? = nil
    @State var cpuHistory: [Int32: [Double]] = [:]
    @State var focusSearchFlag = false
    @State var highlightPID: Int32? = nil
    /// 选中进程退出后仍保留最后一次快照（A.7：检查器给「进程已退出」只读视图，列表不跳）。
    @State var lastSelectedSnapshot: ProcessSample? = nil
    @State private var didInitialNetworkSample = false
    @State var isSamplingNetwork = false
    @State var tableWidth: CGFloat = 900
    @State var rows: [ProcessSample] = []
    @State private var highCPUCount: Int = 0
    @State private var didRestorePageState = false
    /// 分页（默认 50 条/页；表格只渲染当前页切片）。
    @State var pager = SBPager()
    @State var scrollTopToken = 0
    /// ⌘G 聚焦页码框（R3.8）。
    @State var pageFocusToken = 0
    /// 跨页跳转（命令面板 / 端口详情）时把页码跟到目标进程所在页。
    @State private var pendingRevealPID: Int32?
    /// 外部跳转专用的滚动请求：与 `selectedPID` 彻底分开——点击行只选中，绝不滚列表（v0.8 验收 A.1）。
    @State var reveal: RevealRequest?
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

    var highCPUChipTitle: String {
        store.cpuBasis == .perCore ? "高 CPU ≥ 20%" : "高 CPU ≥ \(String(format: "%.1f", highCPUThreshold))%"
    }

    func displayedCPU(_ sample: ProcessSample) -> Double {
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

    var selected: ProcessSample? {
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


    @Environment(\.colorScheme) var colorScheme

    // MARK: - 动作

    // MARK: - AppKit 表数据

    /// SwiftUI → AppKit 的行快照：所有文案在这里算好，单元格只负责画（排序/分页仍由 rows 驱动）。
    func tableRows(_ pageRows: [ProcessSample]) -> [SBDataTableRow] {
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
    func handleTableMenu(_ action: SBDataTableMenuAction, pid: Int32) {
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

    func select(_ sample: ProcessSample, showInspector: Bool) {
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

    func copyWithToast(_ text: String, what: String) {
        sbCopyToPasteboard(text)
        toasts.show(kind: .info, title: "已复制\(what)", message: text, mergeKey: "copy-process")
    }

}

struct RevealRequest: Equatable {
    let token = UUID()
    let pid: Int32
}
