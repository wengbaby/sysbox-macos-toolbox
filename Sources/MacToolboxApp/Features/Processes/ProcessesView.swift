// ProcessesView.swift — 进程（⌘2）：实时表格 + 筛选排序 + 检查器 + 安全终止（DESIGN-SYSTEM §8.2）
// 评审要求：每进程网络吞吐不可用时显示「—」并在状态条说明原因；受保护进程禁用终止入口；写操作回读为准。

import SwiftUI
import MacToolboxCore

struct ProcessesView: View {
    @EnvironmentObject private var store: ToolboxStore
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var highCPUOnly = false
    @State private var selectedPID: Int32? = nil
    @State private var inspectorShown = false
    @State private var confirm: SBConfirmRequest? = nil
    @State private var cpuHistory: [Int32: [Double]] = [:]
    @State private var focusSearchFlag = false
    @State private var highlightPID: Int32? = nil
    @State private var didInitialNetworkSample = false

    private var filtered: [ProcessSample] {
        var list = store.visibleProcesses
        if highCPUOnly { list = list.filter { $0.cpuPercent >= 20 } }
        return list
    }

    private var selected: ProcessSample? {
        guard let selectedPID else { return nil }
        return store.processes.first(where: { $0.pid == selectedPID })
    }

    private var ownedCount: Int { store.processes.filter { $0.isOwnedByCurrentUser }.count }
    private var highCPUCount: Int { store.processes.filter { $0.cpuPercent >= 20 }.count }
    private var rollEnabled: Bool { store.settings.refreshInterval >= 1.0 }

    private var searchBinding: Binding<String> {
        Binding(get: { store.processSearchText }, set: { store.processSearchText = $0 })
    }

    var body: some View {
        VStack(spacing: 0) {
            filterBar
            tableContainer
                .padding(.horizontal, SBSpace.s6)
                .padding(.bottom, SBSpace.s5)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(SBColor.bg.canvas)
        .inspector(isPresented: $inspectorShown) {
            inspector
                .inspectorColumnWidth(min: 320, ideal: 360, max: 380)
        }
        .onAppear {
            handlePendingPID()
            if !didInitialNetworkSample {
                didInitialNetworkSample = true
                sbRun { await store.refreshPerProcessNetwork() }
            }
        }
        .onReceive(store.$processes) { samples in
            recordHistory(samples)
            // 进程退出后不自动收起检查器：selected 会变为 nil，检查器显示已退出提示
        }
        .onChange(of: app.searchFocusToken) { _, _ in focusSearchFlag = true }
        .onChange(of: app.pendingProcessPID) { _, _ in handlePendingPID() }
        .onChange(of: app.refreshToken) { _, _ in
            sbRun {
                await store.refreshProcesses()
                await store.refreshPerProcessNetwork()
            }
        }
        .sheet(item: $confirm) { request in
            SBConfirmSheet(request: request)
        }
    }

    // MARK: - 筛选条

    private var filterBar: some View {
        HStack(spacing: SBSpace.s2) {
            SBChip(title: "全部", count: store.processes.count, isSelected: !store.processOnlyOwned && !highCPUOnly) {
                store.processOnlyOwned = false
                highCPUOnly = false
            }
            SBChip(title: "仅我的", count: ownedCount, isSelected: store.processOnlyOwned) {
                store.processOnlyOwned.toggle()
                if store.processOnlyOwned && highCPUOnly { highCPUOnly = false }
            }
            SBChip(title: "高 CPU ≥ 20%", count: highCPUCount, isSelected: highCPUOnly) {
                highCPUOnly.toggle()
                if highCPUOnly { store.processOnlyOwned = false }
            }
            Spacer(minLength: SBSpace.s2)
            SBSearchField(placeholder: "搜索进程名 / PID / 用户…", text: searchBinding, width: 240, focusTrigger: focusSearchFlag) {
                focusSearchFlag = false
            }
            SBIconButton(systemImage: "arrow.clockwise", label: "刷新进程", help: "重新采样进程列表（⌘R）") {
                sbRun {
                    await store.refreshProcesses()
                    await store.refreshPerProcessNetwork()
                }
            }
        }
        .padding(.horizontal, SBSpace.s6)
        .padding(.top, SBSpace.s4)
        .padding(.bottom, SBSpace.s3)
    }

    // MARK: - 表格

    private var tableContainer: some View {
        VStack(spacing: 0) {
            headerRow
            Rectangle().fill(SBColor.border.strong).frame(height: 1)
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(filtered.enumerated()), id: \.element.id) { index, sample in
                            ProcessRow(
                                sample: sample,
                                isSelected: selectedPID == sample.pid,
                                isSuspended: store.suspendedPIDs.contains(sample.pid),
                                networkRate: networkRate(for: sample.pid),
                                networkAvailable: store.perProcessNetwork.isAvailable,
                                highlighted: highlightPID == sample.pid,
                                showsDivider: index < filtered.count - 1,
                                compact: compactColumns
                            ) {
                                select(sample, showInspector: true)
                            }
                            .id(sample.pid)
                        }
                        if filtered.isEmpty {
                            emptyState
                        }
                    }
                    .padding(.vertical, 2)
                }
                .onChange(of: selectedPID) { _, pid in
                    guard let pid else { return }
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
                        proxy.scrollTo(pid, anchor: .center)
                    }
                }
                .onChange(of: highlightPID) { _, pid in
                    guard let pid else { return }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { highlightPID = nil }
                }
            }
            Rectangle().fill(SBColor.border.hairline).frame(height: 1)
            statusBar
        }
        .background(SBColor.bg.surface)
        .clipShape(RoundedRectangle(cornerRadius: SBRadius.lg, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: SBRadius.lg, style: .continuous).strokeBorder(SBColor.border.hairline, lineWidth: 1))
        .sbShadow(SBShadow.l1(colorScheme))
    }

    @Environment(\.colorScheme) private var colorScheme

    private func networkRate(for pid: Int32) -> ProcessNetworkRate? {
        store.processNetworkRates[pid]
    }

    /// 检查器打开时隐藏「用户」列并压缩固定列宽，保证名称列仍可读（内容区变窄时的回流）。
    private var compactColumns: Bool { inspectorShown }

    private var headerRow: some View {
        HStack(spacing: 0) {
            sortHeader("名称", key: .name, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            sortHeader("PID", key: .pid, alignment: .trailing).frame(width: 56)
            sortHeader("CPU %", key: .cpu, alignment: .trailing).frame(width: 84)
            sortHeader("内存", key: .memory, alignment: .trailing).frame(width: 88)
            Text("网络")
                .font(SBFont.captionMedium)
                .foregroundStyle(SBColor.text.secondary)
                .frame(width: compactColumns ? 112 : 124, alignment: .trailing)
            if !compactColumns {
                sortHeader("用户", key: .user, alignment: .trailing).frame(width: 84)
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
                store.processSortAscending = (key == .name || key == .pid || key == .user)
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
            if store.processes.isEmpty {
                SBEmptyState(kind: .noData, title: "还没有可显示的进程",
                             message: "采样将在 \(String(format: "%.1f", store.settings.refreshInterval)) 秒后自动刷新；若持续为空请检查 ps 是否可用。",
                             primaryTitle: "立即刷新", primaryImage: "arrow.clockwise",
                             primaryAction: { sbRun { await store.refreshProcesses() } })
            } else {
                SBEmptyState(kind: .noResults,
                             title: "没有匹配「\(store.processSearchText.isEmpty ? (highCPUOnly ? "高 CPU ≥ 20%" : "当前筛选") : store.processSearchText)」的进程",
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

    private var statusBar: some View {
        HStack(spacing: SBSpace.s2) {
            Text("\(store.processes.count) 个进程 · 已显示 \(filtered.count) · 采样 \(String(format: "%.1f", store.settings.refreshInterval)) s · 上次更新 \(store.lastRefreshAt.map { SBFormat.time($0) } ?? "—")")
                .font(SBFont.caption)
                .foregroundStyle(SBColor.text.tertiary)
                .monospacedDigit()
            Spacer(minLength: SBSpace.s2)
            if store.perProcessNetwork.isAvailable {
                Label("每进程网速：当前用户可见范围", systemImage: "info.circle")
                    .font(SBFont.caption)
                    .foregroundStyle(SBColor.text.tertiary)
                    .help("nettop 仅能读取当前用户可见的 socket；其余进程显示「—」，不填 0。")
            } else {
                Label("每进程网速不可用：\(store.perProcessNetwork.unavailableReason ?? "原因未知")", systemImage: "info.circle")
                    .font(SBFont.caption)
                    .foregroundStyle(SBColor.status.warning.text)
                    .lineLimit(1)
                    .help("每进程网速来自 nettop，非 root 下数据不完整或不可用；系统总吞吐（getifaddrs）不受影响。")
                    .onTapGesture { sbRun { await store.refreshPerProcessNetwork() } }
            }
        }
        .padding(.horizontal, SBSpace.s3)
        .frame(height: 28)
    }

    // MARK: - 检查器

    @ViewBuilder private var inspector: some View {
        VStack(spacing: 0) {
            if let sample = selected {
                inspectorHeader(sample)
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
                actionsSection(sample)
            } else {
                SBEmptyState(kind: .noData, title: "选择一个进程查看详情",
                             message: selectedPID != nil ? "该进程已退出，列表会在下次采样时更新。" : "点击左侧任意行，查看身份、启动路径、端口与可执行的处置动作。")
                    .frame(maxHeight: .infinity)
            }
        }
        .background(SBColor.bg.surface)
    }

    private func inspectorHeader(_ sample: ProcessSample) -> some View {
        HStack(alignment: .top, spacing: SBSpace.s2_5) {
            Image(systemName: sbProcessSymbol(for: sample.name))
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
                    Text("PID \(sample.pid)")
                        .font(SBFont.monoS)
                        .foregroundStyle(SBColor.text.secondary)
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
            SBKVRow(label: "线程数", value: sample.threadCount.map { "\($0)" } ?? "—（无权限读取）")
            SBKVRow(label: "启动时间", value: sample.startTime.map { SBFormat.time($0) } ?? "—（无权限读取）")
            SBKVRow(label: "常驻内存", value: SBFormat.bytes(Double(sample.memoryBytes)))
            SBKVRow(label: "Footprint", value: sample.footprintBytes.map { SBFormat.bytes(Double($0)) } ?? "—（不可读）")
            SBKVRow(label: "CPU", value: "\(SBFormat.percent(sample.cpuPercent))（单核基准）")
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
            SBSparkline(values: history, height: 36)
            HStack {
                Text("CPU \(SBFormat.percent(sample.cpuPercent)) · 采样 \(history.count) 点")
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
                        Text("\(port.protocolName) :\(port.port)")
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

    private func actionsSection(_ sample: ProcessSample) -> some View {
        let protected = sample.isProtected
        let helpText = sample.protectionReason ?? "受系统保护，无法终止或挂起"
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
                        sbRun { _ = await store.suspendProcess(sample) }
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
                Text("该进程属于其他用户 / root：执行前将调用系统授权（L2），每次授权，不缓存凭据。")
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

    private func select(_ sample: ProcessSample, showInspector: Bool) {
        selectedPID = sample.pid
        if showInspector { inspectorShown = true }
    }

    private func handlePendingPID() {
        guard let pid = app.pendingProcessPID else { return }
        app.pendingProcessPID = nil
        if let sample = store.processes.first(where: { $0.pid == pid }) {
            selectedPID = pid
            inspectorShown = true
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
            sbRun { await store.refreshProcesses() }
        }
    }

    private func recordHistory(_ samples: [ProcessSample]) {
        guard app.selection == .processes else { return }
        var updated = cpuHistory
        var seen = Set<Int32>()
        for s in samples {
            seen.insert(s.pid)
            var arr = updated[s.pid] ?? []
            arr.append(s.cpuPercent)
            if arr.count > 30 { arr.removeFirst(arr.count - 30) }
            updated[s.pid] = arr
        }
        // 清理大量已退出 PID，防止字典无限增长
        if updated.count > samples.count + 80 {
            updated = updated.filter { seen.contains($0.key) }
        }
        cpuHistory = updated
    }

    private func copyWithToast(_ text: String, what: String) {
        sbCopyToPasteboard(text)
        // 轻量反馈：不打断操作
    }

    private func askTerminate(_ sample: ProcessSample, force: Bool) {
        let signal = force ? "SIGKILL" : "SIGTERM"
        let requiresAdmin = !sample.isOwnedByCurrentUser
        var impacts: [SBImpactItem] = [
            SBImpactItem(label: "目标进程", value: "\(sample.name)（PID \(sample.pid)，\(sample.user)）"),
            SBImpactItem(label: "可执行文件", value: sample.commandPath.isEmpty ? "—" : sample.commandPath),
            SBImpactItem(label: "发送信号", value: "\(signal)（\(force ? "强制退出，不可被捕获" : "温和终止，可被捕获")）"),
            SBImpactItem(label: "权限级别", value: requiresAdmin ? "L2 管理员授权（每次认证）" : "L1 当前用户自有进程")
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

// MARK: - 进程行

struct ProcessRow: View {
    let sample: ProcessSample
    let isSelected: Bool
    let isSuspended: Bool
    let networkRate: ProcessNetworkRate?
    let networkAvailable: Bool
    let highlighted: Bool
    let showsDivider: Bool
    var compact: Bool = false
    let action: () -> Void

    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false
    @State private var highlightOpacity: Double = 0

    var body: some View {
        Button(action: action) {
            HStack(spacing: 0) {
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
                    Image(systemName: sbProcessSymbol(for: sample.name))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(SBColor.text.secondary)
                        .frame(width: 16, height: 16)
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
                Text("\(sample.pid)")
                    .font(SBFont.monoS)
                    .foregroundStyle(SBColor.text.secondary)
                    .frame(width: 56, alignment: .trailing)

                // CPU%：mini 条形背景 + 等宽数字
                ZStack(alignment: .trailing) {
                    GeometryReader { geo in
                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                            .fill(SBColor.trace.primary.opacity(0.14))
                            .frame(width: max(1, geo.size.width * CGFloat(min(1, sample.cpuPercent / 100.0))), height: 14)
                            .frame(maxHeight: .infinity)
                    }
                    Text(SBFormat.percent(sample.cpuPercent))
                        .font(SBFont.monoBadge)
                        .foregroundStyle(SBColor.text.primary)
                        .monospacedDigit()
                        .padding(.trailing, 4)
                }
                .frame(width: 84, height: 20)

                // 内存
                Text(SBFormat.bytes(Double(sample.memoryBytes)))
                    .font(SBFont.monoS)
                    .foregroundStyle(SBColor.text.primary)
                    .monospacedDigit()
                    .frame(width: 88, alignment: .trailing)

                // 网络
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
                .frame(width: compact ? 112 : 124, alignment: .trailing)

                // 用户（检查器打开时隐藏）
                if !compact {
                    Text(sample.user)
                        .font(SBFont.monoS)
                        .foregroundStyle(SBColor.text.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(width: 84, alignment: .trailing)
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
        .accessibilityLabel("\(sample.name)，PID \(sample.pid)")
        .accessibilityValue(accessibilitySummary)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    private var accessibilitySummary: String {
        var parts = ["CPU \(SBFormat.percent(sample.cpuPercent))", "内存 \(SBFormat.bytes(Double(sample.memoryBytes)))"]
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
        "当前不可用（原因见底部状态条）"
    }
}
