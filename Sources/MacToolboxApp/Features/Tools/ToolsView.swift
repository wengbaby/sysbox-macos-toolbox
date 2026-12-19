// ToolsView.swift — 系统工具（⌘7）：快捷工具 / 磁盘 / 电池 / 传感器（DESIGN-SYSTEM §8.7）
// 快捷动作为白名单封闭集（无任意命令输入）；需管理员的动作走预确认 + 系统授权；失败由核心层返回，不乐观显示成功。

import SwiftUI
import AppKit
import MacToolboxCore

struct ToolsView: View {
    @EnvironmentObject private var store: ToolboxStore
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var didLoad = false

    private var tabBinding: Binding<ToolsTab> {
        Binding(get: { app.toolsTab }, set: { app.toolsTab = $0 })
    }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            Group {
                switch app.toolsTab {
                case .quick: QuickActionsTab()
                case .disk: DiskToolsTab()
                case .battery: BatteryToolsTab()
                case .sensors: SensorsToolsTab()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .background(SBColor.bg.canvas)
        .task {
            guard !didLoad else { return }
            didLoad = true
            if let pending = app.pendingToolsTab {
                app.toolsTab = pending
                app.pendingToolsTab = nil
            }
            await store.refreshSystem()
            await store.refreshQuickActionStates()
        }
        .onChange(of: app.pendingToolsTab) { _, newValue in
            if let newValue {
                app.toolsTab = newValue
                app.pendingToolsTab = nil
            }
        }
        .onChange(of: app.refreshToken) { _, _ in
            sbRun {
                await store.refreshSystem()
                await store.refreshQuickActionStates()
            }
        }
    }

    private var topBar: some View {
        HStack(spacing: SBSpace.s3) {
            VStack(alignment: .leading, spacing: 2) {
                Text("系统工具 · \(app.toolsTab.rawValue)")
                    .font(SBFont.section)
                    .foregroundStyle(SBColor.text.primary)
                Text("白名单动作封闭集 · 每个动作执行后写入本地审计")
                    .font(SBFont.caption)
                    .foregroundStyle(SBColor.text.tertiary)
            }
            Spacer(minLength: SBSpace.s2)
            SBSegmentedTabs(options: ToolsTab.allCases.map { SBSegmentedOption(id: $0, title: $0.rawValue, systemImage: $0.symbol) }, selection: tabBinding)
            SBIconButton(systemImage: "arrow.clockwise", label: "刷新系统工具数据", help: "重新读取磁盘、电池、系统信息与动作状态（⌘R）") {
                sbRun {
                    await store.refreshSystem()
                    await store.refreshQuickActionStates()
                }
            }
        }
        .padding(.horizontal, SBSpace.s6)
        .padding(.top, SBSpace.s4)
        .padding(.bottom, SBSpace.s3)
    }
}

// MARK: - 快捷工具

struct QuickActionsTab: View {
    @EnvironmentObject private var store: ToolboxStore
    @Environment(SBToastCenter.self) private var toasts
    @State private var confirm: SBConfirmRequest? = nil
    @State private var running: QuickActionKind? = nil
    @State private var preview: SBPreviewPayload? = nil

    private let columns = [GridItem(.adaptive(minimum: 260), spacing: SBSpace.s4)]

    private struct ActionGroup: Identifiable {
        let id: String
        let title: String
        let actions: [QuickActionKind]
    }

    /// 按风险分组：查看 / 状态开关 / 进程重启与缓存 / 系统级维护。
    private var groups: [ActionGroup] {
        [
            ActionGroup(id: "open", title: "查看与打开", actions: [.openLaunchAgentsFolder, .openLaunchDaemonsFolder, .openHostsFile, .openNetworkSettings, .showMemoryPressure]),
            ActionGroup(id: "state", title: "状态开关", actions: [.toggleHiddenFiles, .toggleSleepInhibit]),
            ActionGroup(id: "restart", title: "进程重启与缓存", actions: [.restartFinder, .restartDock, .restartSystemUIServer, .flushQuickLookCache]),
            ActionGroup(id: "system", title: "系统级维护（需管理员）", actions: [.flushDNSCache])
        ]
    }

    var body: some View {
        SBPageScroll(spacing: SBSpace.s4) {
            HStack(spacing: SBSpace.s2) {
                SBOverlineText(text: "快捷工具")
                Text("\(QuickActionKind.allCases.count) 个白名单动作 · 不支持任意命令输入")
                    .font(SBFont.caption).foregroundStyle(SBColor.text.tertiary)
                Spacer()
                if store.sleepInhibitState.active, let expires = store.sleepInhibitState.expiresAt {
                    SBStatusBadge(text: "防休眠至 \(SBFormat.shortTime(expires))", kind: .accent, systemImage: "cup.and.saucer.fill", compact: true)
                }
                if store.isDemoMode {
                    SBStatusBadge(text: "演示模式：不执行真实操作", kind: .info, systemImage: "sparkles", compact: true)
                }
            }
            ForEach(groups) { group in
                VStack(alignment: .leading, spacing: SBSpace.s2) {
                    SBOverlineText(text: group.title)
                        .padding(.leading, SBSpace.s1)
                    LazyVGrid(columns: columns, spacing: SBSpace.s4) {
                        ForEach(group.actions) { action in
                            actionCard(action)
                        }
                    }
                }
            }
            Text("快捷动作只读 / 用户级写入不弹管理员授权；「刷新 DNS 缓存」需要管理员授权，将先展示影响清单并调用系统授权对话框。SysBox 不在应用内收集或缓存管理员密码。")
                .font(SBFont.caption)
                .foregroundStyle(SBColor.text.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .sheet(item: $confirm) { request in SBConfirmSheet(request: request) }
        .sheet(item: $preview) { payload in
            SBTextPreviewSheet(title: payload.title, subtitle: payload.subtitle, systemImage: payload.systemImage, text: payload.text)
        }
    }

    private func lastEntry(for action: QuickActionKind) -> AuditEntry? {
        store.auditEntries.last(where: { $0.module.contains("D6") && $0.action == action.title })
    }

    private var isSleepActive: Bool { store.sleepInhibitState.active }

    private func actionCard(_ action: QuickActionKind) -> some View {
        let isRunning = running == action
        let highlighted = action == .toggleSleepInhibit && isSleepActive
        return VStack(alignment: .leading, spacing: SBSpace.s2_5) {
            HStack(alignment: .center, spacing: SBSpace.s2_5) {
                Image(systemName: action.symbolName)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(SBColor.accent.text)
                    .frame(width: 32, height: 32)
                    .background(SBColor.bg.sunken, in: RoundedRectangle(cornerRadius: SBRadius.md, style: .continuous))
                Spacer()
                if action.requiresAdminAuthorization {
                    SBStatusBadge(text: "需管理员", kind: .warning, systemImage: "lock.shield", compact: true)
                } else {
                    Text("无需权限").font(SBFont.caption).foregroundStyle(SBColor.text.tertiary)
                }
            }
            Text(displayTitle(for: action))
                .font(SBFont.bodyStrong)
                .foregroundStyle(SBColor.text.primary)
                .lineLimit(1)
            Text(action.effectDescription)
                .font(SBFont.callout)
                .foregroundStyle(SBColor.text.secondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            metaLine(for: action)
            Spacer(minLength: 2)
            HStack(spacing: SBSpace.s2) {
                SBButton(title: buttonTitle(for: action), systemImage: buttonSymbol(for: action), kind: primaryKind(for: action), size: .regular,
                         isLoading: isRunning, isEnabled: !store.isDemoMode || demoHintAllowed,
                         help: helpText(for: action)) {
                    trigger(action)
                }
                Spacer(minLength: 0)
                Button {
                    preview = SBPreviewPayload(title: "执行命令 · \(displayTitle(for: action))",
                                               subtitle: action.title,
                                               systemImage: "terminal",
                                               text: action.underlyingOperation)
                } label: {
                    HStack(spacing: 4) {
                        Text(action.underlyingOperation)
                            .font(SBFont.caption)
                            .foregroundStyle(SBColor.text.tertiary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .font(.system(size: 8, weight: .semibold))
                            .foregroundStyle(SBColor.text.tertiary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("点击查看完整命令")
            }
        }
        .padding(SBSpace.s4)
        .frame(maxWidth: .infinity, minHeight: 152, alignment: .topLeading)
        // 可交互卡片：hover 仅描边 / 底色 / 轻光晕（无缩放无位移，见 Gemini 评审）；激活态（防休眠）常亮 accent 描边。
        .sbInteractiveCard(radius: SBRadius.lg, selected: highlighted)
        .accessibilityElement(children: .contain)
    }

    @Environment(\.colorScheme) private var colorScheme

    private var demoHintAllowed: Bool { true }

    @ViewBuilder private func metaLine(for action: QuickActionKind) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if action == .toggleHiddenFiles {
                Text("当前：隐藏文件\(store.hiddenFilesShown ? "可见" : "不可见")")
                    .font(SBFont.caption).foregroundStyle(SBColor.text.secondary)
            } else if action == .toggleSleepInhibit {
                if let expires = store.sleepInhibitState.expiresAt, isSleepActive {
                    Text("生效中 · 至 \(SBFormat.shortTime(expires))（\(store.settings.sleepInhibitMinutes) 分钟断言）")
                        .font(SBFont.caption).foregroundStyle(SBColor.status.success.text)
                } else {
                    Text("当前：未启用 · 时长 \(store.settings.sleepInhibitMinutes) 分钟")
                        .font(SBFont.caption).foregroundStyle(SBColor.text.secondary)
                }
            }
            if let entry = lastEntry(for: action) {
                HStack(spacing: 4) {
                    Image(systemName: auditSymbol(entry.result))
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(auditColor(entry.result))
                    Text("上次 \(SBFormat.shortTime(entry.timestamp)) · \(entry.result.displayName)")
                        .font(SBFont.caption)
                        .foregroundStyle(SBColor.text.tertiary)
                }
            }
        }
    }

    private func auditSymbol(_ result: AuditResult) -> String {
        switch result {
        case .success, .rolledBack: return "checkmark.circle.fill"
        case .failure: return "xmark.octagon.fill"
        case .partial, .degraded: return "exclamationmark.triangle.fill"
        case .cancelled: return "minus.circle"
        }
    }

    private func auditColor(_ result: AuditResult) -> Color {
        switch result {
        case .success, .rolledBack: return SBColor.status.success.text
        case .failure: return SBColor.status.danger.text
        case .partial, .degraded: return SBColor.status.warning.text
        case .cancelled: return SBColor.text.tertiary
        }
    }

    private func buttonTitle(for action: QuickActionKind) -> String {
        if action.requiresAdminAuthorization { return "执行（需授权）…" }
        switch action {
        case .toggleHiddenFiles: return store.hiddenFilesShown ? "切换为隐藏" : "切换为显示"
        case .toggleSleepInhibit: return isSleepActive ? "结束防休眠" : "开启防休眠"
        case .showMemoryPressure: return "读取内存压力"
        case .flushDNSCache: return "刷新 DNS…"
        default: return "执行"
        }
    }

    private func buttonSymbol(for action: QuickActionKind) -> String {
        switch action {
        case .toggleHiddenFiles: return store.hiddenFilesShown ? "eye.slash" : "eye"
        case .toggleSleepInhibit: return isSleepActive ? "stop.fill" : "cup.and.saucer"
        case .showMemoryPressure: return "memorychip"
        default: return action.symbolName
        }
    }

    private func primaryKind(for action: QuickActionKind) -> SBButtonKind {
        // 风险动作不再使用实心琥珀主按钮；统一中性 Secondary，提权由系统对话框承担。
        .secondary
    }

    private func helpText(for action: QuickActionKind) -> String {
        if store.isDemoMode { return "演示模式仅展示示例数据，动作不会修改真实系统（点击仅提示）" }
        if action.requiresAdminAuthorization { return "需要管理员授权：先展示影响清单，再调用系统授权对话框" }
        return action.effectDescription
    }

    private func trigger(_ action: QuickActionKind) {
        if action.requiresAdminAuthorization && !store.isDemoMode {
            askAdminAction(action)
            return
        }
        run(action, confirmed: true)
    }

    private func displayTitle(for action: QuickActionKind) -> String {
        sbQuickActionTitle(action)
    }

    private func run(_ action: QuickActionKind, confirmed: Bool) {
        guard running == nil else { return }
        running = action
        Task {
            _ = await store.performQuickAction(action)
            running = nil
        }
    }

    private func askAdminAction(_ action: QuickActionKind) {
        confirm = SBConfirmRequest(
            kind: .warning,
            systemImage: action.symbolName,
            title: "\(action.title)？",
            message: "\(action.effectDescription)。将调用 macOS 管理员认证（Touch ID 或管理员密码），每次授权、不缓存密码；命令以参数数组经受控通道执行，不经过交互式 Shell。",
            impacts: [
                SBImpactItem(label: "待执行动作", value: "\(action.title)（\(action.underlyingOperation)）"),
                SBImpactItem(label: "影响范围", value: action == .flushDNSCache ? "本机 DNS 解析缓存（缓存将按需自动重建）" : "系统状态"),
                SBImpactItem(label: "可逆性", value: action == .flushDNSCache ? "不可撤销；不修改持久化配置" : "视动作而定"),
                SBImpactItem(label: "权限级别", value: "管理员授权（每次认证）")
            ],
            requiresAdmin: true,
            confirmTitle: "授权并\(action.title == "刷新 DNS 缓存" ? "刷新" : "执行")",
            onConfirm: { [store] in
                let result = await store.performQuickAction(action)
                if result.success { return nil }
                if result.message.contains("取消") { return nil }
                return result.message
            })
    }
}

// MARK: - 磁盘

struct LargeFileItem: Identifiable, Hashable {
    let id: String
    let url: URL
    let bytes: Int64
}

enum SBDiskScanState: Equatable {
    case idle
    case scanning(scanned: Int)
    case done(files: [LargeFileItem], scanned: Int, skipped: Int)
    case failed(String)
}

struct DiskToolsTab: View {
    @EnvironmentObject private var store: ToolboxStore
    @Environment(SBToastCenter.self) private var toasts
    @State private var scanState: SBDiskScanState = .idle
    @State private var scanTask: Task<Void, Never>? = nil

    private var primary: DiskVolumeInfo? {
        store.diskVolumes.first(where: { $0.mountPath == "/" }) ?? store.diskVolumes.first(where: { $0.isInternal }) ?? store.diskVolumes.first
    }

    private var others: [DiskVolumeInfo] {
        store.diskVolumes.filter { $0.id != primary?.id }
    }

    var body: some View {
        SBPageScroll(spacing: SBSpace.s4) {
            if let disk = primary {
                storageCard(disk)
            } else {
                SBEmptyState(kind: .noData, title: "尚未读取到磁盘卷信息",
                             message: "卷容量来自 URLResourceValues；请点击刷新重试。",
                             primaryTitle: "重新读取", primaryImage: "arrow.clockwise",
                             primaryAction: { sbRun { await store.refreshSystem() } })
            }
            if !others.isEmpty {
                SBCard(overline: "其他卷", title: "\(others.count) 个卷", padding: SBSpace.s4, spacing: SBSpace.s2_5) {
                    VStack(spacing: 0) {
                        ForEach(Array(others.enumerated()), id: \.element.id) { index, vol in
                            HStack(spacing: SBSpace.s2) {
                                Image(systemName: vol.isRemovable ? "externaldrive" : "internaldrive")
                                    .font(.system(size: 12, weight: .medium)).foregroundStyle(SBColor.text.secondary).frame(width: 16)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(vol.name).font(SBFont.bodyMedium).foregroundStyle(SBColor.text.primary).lineLimit(1)
                                    Text(vol.mountPath).font(SBFont.monoS).foregroundStyle(SBColor.text.tertiary).lineLimit(1).truncationMode(.middle)
                                }
                                Spacer(minLength: SBSpace.s2)
                                Text("\(SBFormat.bytesInt(vol.usedBytes)) / \(SBFormat.bytesInt(vol.totalBytes))")
                                    .font(SBFont.monoS).foregroundStyle(SBColor.text.secondary)
                                if vol.isRemovable { SBStatusBadge(text: "可移除", kind: .neutral, compact: true) }
                                if vol.isEncrypted == true { SBStatusBadge(text: "已加密", kind: .info, systemImage: "lock.fill", compact: true) }
                            }
                            .frame(height: 36)
                            if index < others.count - 1 { SBDivider() }
                        }
                    }
                }
            }
            largeFileCard
            cacheHintCard
            SBInlineBanner(kind: .info, title: "清理边界（不静默删除）",
                           message: "SysBox 不会在后台静默删除文件，也不提供通用 shell 清理；受保护目录的读取受「完全磁盘访问」授权约束，未授权时扫描会跳过并说明。")
        }
        .onDisappear {
            scanTask?.cancel()
            scanTask = nil
        }
    }

    private func storageCard(_ disk: DiskVolumeInfo) -> some View {
        let total = Double(max(1, disk.totalBytes))
        let used = Double(disk.usedBytes)
        let purgeable = Double(disk.purgeableBytes)
        let usedPct = used / total * 100
        return SBCard(overline: "存储概览 · \(disk.name)", title: "\(disk.mountPath) · \(disk.fileSystemName ?? "—")", padding: SBSpace.s5, spacing: SBSpace.s3) {
            SBStorageBar(usedFraction: used / total, purgeableFraction: purgeable / total, height: 14)
            HStack(spacing: SBSpace.s4) {
                legendDot(SBColor.trace.primary, "已用", SBFormat.bytesInt(disk.usedBytes))
                legendDot(SBColor.trace.primary.opacity(0.40), "可清除（估算）", SBFormat.bytesInt(disk.purgeableBytes))
                legendDot(SBColor.bg.sunken, "立即可用", SBFormat.bytesInt(disk.availableBytes))
                legendDot(SBColor.bg.sunken.opacity(0.6), "总容量", SBFormat.bytesInt(disk.totalBytes))
                Spacer(minLength: 0)
            }
            HStack(spacing: SBSpace.s4) {
                SBReadout(value: SBFormat.bytesInt(disk.usedBytes), unit: "/ \(SBFormat.bytesInt(disk.totalBytes))", size: .m)
                SBStatusBadge(text: "已用 \(SBFormat.percent(usedPct))",
                              kind: usedPct >= 92 ? .danger : (usedPct >= 85 ? .warning : .neutral),
                              compact: true)
                if let snapshots = disk.snapshotCount {
                    SBStatusBadge(text: "本地快照 \(snapshots) 个", kind: .neutral, systemImage: "clock.arrow.circlepath", compact: true)
                }
                if disk.isEncrypted == true {
                    SBStatusBadge(text: "已加密", kind: .info, systemImage: "lock.fill", compact: true)
                }
                Spacer(minLength: 0)
            }
            Text("口径：实际已用 = 总容量 − 立即可用；「可清除」来自系统 volumeAvailableCapacityForImportantUsageKey（含可清除估算）。APFS 快照占用未单独统计。可清除为估算值，释放量以系统回收结果为准。")
                .font(SBFont.caption)
                .foregroundStyle(SBColor.text.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func legendDot(_ color: Color, _ name: String, _ value: String) -> some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 1.5).fill(color).frame(width: 10, height: 8)
                .overlay(RoundedRectangle(cornerRadius: 1.5).strokeBorder(SBColor.border.hairline, lineWidth: 0.5))
            Text(name).font(SBFont.caption).foregroundStyle(SBColor.text.secondary)
            Text(value).font(SBFont.monoBadge).foregroundStyle(SBColor.text.primary)
        }
    }

    // MARK: 大文件扫描（只读）

    private var downloadsURL: URL {
        FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Downloads")
    }

    private var largeFileCard: some View {
        SBCard(overline: "大文件扫描（只读）", title: "扫描 ~/Downloads 中 ≥ 50 MB 的文件", padding: SBSpace.s5, spacing: SBSpace.s3) {
            HStack(spacing: SBSpace.s2) {
                switch scanState {
                case .idle:
                    Text("只读枚举文件大小，不移动、不删除任何文件；受保护目录自动跳过。")
                        .font(SBFont.caption).foregroundStyle(SBColor.text.secondary)
                    Spacer()
                    SBButton(title: "开始扫描", systemImage: "magnifyingglass", kind: .secondary, size: .small) { startScan() }
                case .scanning(let scanned):
                    ProgressView().controlSize(.small)
                    Text("扫描中… 已检查 \(scanned) 个文件")
                        .font(SBFont.caption).foregroundStyle(SBColor.text.secondary).monospacedDigit()
                    Spacer()
                    SBButton(title: "取消", kind: .secondary, size: .small) { cancelScan() }
                case .done(let files, let scanned, let skipped):
                    VStack(alignment: .leading, spacing: 1) {
                        Text("扫描完成：\(files.count) 个 ≥ 50 MB · 共检查 \(scanned) 个文件" + (skipped > 0 ? " · 跳过 \(skipped) 个无权限目录" : ""))
                            .font(SBFont.captionMedium).foregroundStyle(SBColor.text.secondary)
                        Text("仅列出最大的前 20 个；点击「显示」在 Finder 中定位。")
                            .font(SBFont.caption).foregroundStyle(SBColor.text.tertiary)
                    }
                    Spacer()
                    SBButton(title: "重新扫描", systemImage: "arrow.clockwise", kind: .secondary, size: .small) { startScan() }
                case .failed(let message):
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(SBColor.status.warning.fill)
                    Text(message).font(SBFont.caption).foregroundStyle(SBColor.text.secondary).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    SBButton(title: "重试", kind: .secondary, size: .small) { startScan() }
                }
            }
            if case .done(let files, _, _) = scanState {
                if files.isEmpty {
                    Text("在 ~/Downloads 中未发现 ≥ 50 MB 的文件。")
                        .font(SBFont.callout).foregroundStyle(SBColor.text.tertiary)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, SBSpace.s2)
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(files.enumerated()), id: \.element.id) { index, item in
                            HStack(spacing: SBSpace.s2) {
                                Text(item.url.lastPathComponent)
                                    .font(SBFont.body).foregroundStyle(SBColor.text.primary).lineLimit(1).truncationMode(.middle)
                                Spacer(minLength: SBSpace.s2)
                                Text(SBFormat.bytesInt(item.bytes))
                                    .font(SBFont.monoBadge).foregroundStyle(SBColor.text.primary).monospacedDigit()
                                SBButton(title: "显示", systemImage: "folder", kind: .ghost, size: .small) {
                                    NSWorkspace.shared.activateFileViewerSelecting([item.url])
                                }
                            }
                            .frame(height: 30)
                            if index < files.count - 1 { SBDivider() }
                        }
                    }
                }
            }
        }
    }

    private func startScan() {
        cancelScan()
        let root = downloadsURL
        scanState = .scanning(scanned: 0)
        scanTask = Task {
            let outcome = await SBDiskScanner.scan(root: root, minBytes: 50 * 1024 * 1024, limit: 20) { scanned in
                Task { @MainActor in
                    if case .scanning = scanState { scanState = .scanning(scanned: scanned) }
                }
            }
            guard !Task.isCancelled else { return }
            await MainActor.run {
                switch outcome {
                case .success(let result):
                    scanState = .done(files: result.files, scanned: result.scanned, skipped: result.skippedDirectories)
                case .failure(let error):
                    scanState = .failed(error.localizedDescription)
                }
            }
        }
    }

    private func cancelScan() {
        scanTask?.cancel()
        scanTask = nil
        if case .scanning = scanState { scanState = .idle }
    }

    private var cacheHintCard: some View {
        SBCard(overline: "常见可清理位置（只读提示）", title: "由你在 Finder 中决定是否清理", padding: SBSpace.s5, spacing: SBSpace.s2_5) {
            VStack(alignment: .leading, spacing: SBSpace.s2) {
                cacheRow("用户缓存目录", "~/Library/Caches", "应用可重建的缓存；部分应用运行中可能占用文件")
                cacheRow("Xcode DerivedData", "~/Library/Developer/Xcode/DerivedData", "开发构建中间产物；删除后需重新编译")
                cacheRow("下载目录", "~/Downloads", "旧安装包与大文件；建议人工复核后移入废纸篓")
                cacheRow("废纸篓", "~/.Trash", "确认无误后可清空；清空后不可恢复")
            }
            Text("本版本不提供自动「移入废纸篓」删除；请在 Finder 中人工确认。系统显示可用空间包含可清除估算，不代表可立即写入的容量。")
                .font(SBFont.caption).foregroundStyle(SBColor.text.tertiary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func cacheRow(_ title: String, _ path: String, _ note: String) -> some View {
        let expanded = NSString(string: path).expandingTildeInPath
        return HStack(spacing: SBSpace.s2_5) {
            Image(systemName: "folder").font(.system(size: 12, weight: .medium)).foregroundStyle(SBColor.text.secondary).frame(width: 16)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(SBFont.bodyMedium).foregroundStyle(SBColor.text.primary)
                Text("\(path) · \(note)").font(SBFont.monoS).foregroundStyle(SBColor.text.tertiary).lineLimit(1).truncationMode(.middle)
            }
            Spacer(minLength: SBSpace.s2)
            SBButton(title: "在 Finder 中打开", systemImage: "arrow.up.right.square", kind: .ghost, size: .small,
                     isEnabled: FileManager.default.fileExists(atPath: expanded),
                     help: FileManager.default.fileExists(atPath: expanded) ? "在 Finder 中打开该目录" : "目录不存在或不可访问") {
                NSWorkspace.shared.open(URL(fileURLWithPath: expanded))
            }
        }
        .frame(minHeight: 36)
    }
}

/// 只读大文件扫描器（Task.detached 后台枚举；可取消；跳过不可读条目并计数）。
enum SBDiskScanner {
    struct Result {
        let files: [LargeFileItem]
        let scanned: Int
        let skippedDirectories: Int
    }

    static func scan(root: URL, minBytes: Int64, limit: Int, progress: @escaping @Sendable (Int) -> Void) async -> Swift.Result<Result, Error> {
        await Task.detached(priority: .utility) {
            enumerateSynchronously(root: root, minBytes: minBytes, limit: limit, progress: progress)
        }.value
    }

    /// 同步枚举实现（在 detached task 中运行；不含 await，避免在异步上下文使用同步迭代器）。
    private static func enumerateSynchronously(root: URL, minBytes: Int64, limit: Int, progress: @Sendable (Int) -> Void) -> Swift.Result<Result, Error> {
        guard FileManager.default.fileExists(atPath: root.path) else {
            return .failure(NSError(domain: "SysBox.DiskScan", code: 1, userInfo: [NSLocalizedDescriptionKey: "目录不存在：\(root.path)"]))
        }
        let keys: [URLResourceKey] = [.isRegularFileKey, .fileSizeKey, .isDirectoryKey, .totalFileAllocatedSizeKey]
        guard let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles, .skipsPackageDescendants], errorHandler: { _, _ in true }) else {
            return .failure(NSError(domain: "SysBox.DiskScan", code: 2, userInfo: [NSLocalizedDescriptionKey: "无法创建目录枚举器（权限不足）"]))
        }
        var scanned = 0
        var skipped = 0
        var found: [LargeFileItem] = []
        var lastReport = 0
        while let object = enumerator.nextObject() {
            if Task.isCancelled { break }
            guard let url = object as? URL else { continue }
            do {
                let values = try url.resourceValues(forKeys: Set(keys))
                if values.isDirectory == true { continue }
                if values.isRegularFile == true {
                    scanned += 1
                    let size = Int64(values.totalFileAllocatedSize ?? values.fileSize ?? 0)
                    if size >= minBytes {
                        found.append(LargeFileItem(id: url.path, url: url, bytes: size))
                    }
                    if scanned - lastReport >= 200 {
                        lastReport = scanned
                        progress(scanned)
                    }
                }
            } catch {
                skipped += 1
            }
        }
        if Task.isCancelled { return .failure(CancellationError()) }
        progress(scanned)
        let top = found.sorted { $0.bytes > $1.bytes }.prefix(limit)
        return .success(Result(files: Array(top), scanned: scanned, skippedDirectories: skipped))
    }
}

// MARK: - 电池

struct BatteryToolsTab: View {
    @EnvironmentObject private var store: ToolboxStore

    var body: some View {
        SBPageScroll(spacing: SBSpace.s4) {
            if let battery = store.battery {
                if battery.hasBattery {
                    batteryContent(battery)
                } else {
                    SBEmptyState(kind: .hardware, title: "未检测到内置电池",
                                 message: battery.note ?? "当前为交流供电模式，电池信息不可用。",
                                 primaryTitle: "重新读取", primaryImage: "arrow.clockwise",
                                 primaryAction: { sbRun { await store.refreshSystem() } })
                }
            } else {
                VStack(alignment: .leading, spacing: SBSpace.s3) {
                    SBSkeletonBlock(height: 22, width: 160)
                    SBSkeletonBlock(height: 120)
                    SBSkeletonBlock(height: 14, width: 240)
                }
                .sbCardSurface(padding: SBSpace.s5)
                .accessibilityLabel("正在读取电池信息")
            }
        }
    }

    private func tempText(_ celsius: Double?) -> String {
        guard let celsius else { return "—" }
        if store.settings.temperatureUnit == .fahrenheit {
            return String(format: "%.1f °F", celsius * 9 / 5 + 32)
        }
        return String(format: "%.1f °C", celsius)
    }

    private func batteryContent(_ b: BatteryInfo) -> some View {
        let health = b.healthPercent ?? 0
        let healthColor: Color = health >= 80 ? SBColor.trace.primary : (health >= 60 ? SBColor.status.warning.fill : SBColor.status.danger.fill)
        return Group {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 380), spacing: SBSpace.s4)], spacing: SBSpace.s4) {
                SBCard(overline: "电池健康", padding: SBSpace.s5, spacing: SBSpace.s3) {
                    HStack(alignment: .center, spacing: SBSpace.s5) {
                        SBGaugeRing(progress: health / 100, valueText: "\(Int(health.rounded()))", unit: "%",
                                    caption: "健康度（最大容量 / 设计容量）", size: 132, color: healthColor)
                        VStack(alignment: .leading, spacing: SBSpace.s2) {
                            HStack(spacing: SBSpace.s2) {
                                Text("当前电量").font(SBFont.caption).foregroundStyle(SBColor.text.tertiary)
                                Spacer()
                            }
                            SBReadout(value: "\(b.currentCapacityPercent ?? 0)", unit: "%", size: .xl)
                            HStack(spacing: SBSpace.s1_5) {
                                SBStatusBadge(text: b.isCharging ? "充电中" : (b.isPluggedIn ? "已接电" : "电池供电"),
                                              kind: b.isCharging ? .success : .neutral,
                                              systemImage: b.isCharging ? "bolt.fill" : (b.isPluggedIn ? "powerplug.fill" : "battery.50"), compact: true)
                                SBStatusBadge(text: "状态 \(b.condition)", kind: .neutral, compact: true)
                            }
                            Text("\(b.powerFlowDescription) · 电源来源 \(b.powerSource)")
                                .font(SBFont.caption).foregroundStyle(SBColor.text.secondary)
                        }
                    }
                    if let note = b.note, !note.isEmpty {
                        Text(note).font(SBFont.caption).foregroundStyle(SBColor.text.tertiary).fixedSize(horizontal: false, vertical: true)
                    }
                }
                SBCard(overline: "电池详情 · 只读", padding: SBSpace.s5, spacing: SBSpace.s2_5) {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: SBSpace.s3), GridItem(.flexible(), spacing: SBSpace.s3)], alignment: .leading, spacing: SBSpace.s2_5) {
                        batteryFact("设计容量", b.designCapacitymAh.map { "\($0) mAh" } ?? "—")
                        batteryFact("最大容量", b.maxCapacitymAh.map { "\($0) mAh" } ?? "—")
                        batteryFact("循环次数", b.cycleCount.map { "\($0) 次" } ?? "—")
                        batteryFact("温度", tempText(b.temperatureCelsius))
                        batteryFact("系统 Condition", b.systemCondition ?? "—")
                        batteryFact("电压", b.voltageMillivolts.map { String(format: "%.2f V", Double($0) / 1000) } ?? "—")
                        batteryFact("电流", b.amperageMilliamps.map { "\($0) mA" } ?? "—")
                        batteryFact("功率", b.powerWatts.map { String(format: "%.1f W", $0) } ?? "—")
                        batteryFact("采样时间", SBFormat.time(b.sampledAt))
                    }
                    Text("电池数据来自 IOKit / pmset 只读接口；健康度口径为「标称最大容量 ÷ 设计容量」（与系统「最大容量」一致），状态直接采用系统 Condition，不再用 80% 阈值自造结论。本应用不提供充电阈值、SMC 或风扇写入（禁止项）；2 小时趋势图需核心层历史采样支持，当前仅展示实时读数。")
                        .font(SBFont.caption).foregroundStyle(SBColor.text.tertiary).fixedSize(horizontal: false, vertical: true)
                }
            }
            SBInlineBanner(kind: .info, title: "只读与降级说明",
                           message: "健康度、循环次数与温度由系统电源接口提供，缺项显示「—」而不是 0；无内置电池的机型改为显示交流供电说明。")
        }
    }

    private func batteryFact(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(SBFont.overline).foregroundStyle(SBColor.text.tertiary)
            Text(value).font(SBFont.monoM).foregroundStyle(SBColor.text.primary).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - 传感器（真实读数；不可用必须给原因，绝不填 0）

struct SensorsToolsTab: View {
    @EnvironmentObject private var store: ToolboxStore

    private var snapshot: SensorSnapshot { store.sensors }

    var body: some View {
        SBPageScroll(spacing: SBSpace.s4) {
            headerCard
            temperatureCard
            fanCard
            if let note = snapshot.note, !note.isEmpty {
                SBInlineBanner(kind: .info, title: "采样说明", message: note)
            }
            if let info = store.systemInfo {
                machineCard(info)
            }
        }
        .task { await store.refreshSensors() }
    }

    // MARK: 概览

    private var headerCard: some View {
        SBCard(overline: "传感器 · IOHID 温度 + AppleSMC 风扇", title: "真实读数，不可用即标注原因",
               padding: SBSpace.s4, spacing: SBSpace.s2_5) {
            HStack(alignment: .firstTextBaseline, spacing: SBSpace.s2) {
                SBStatusBadge(text: snapshot.isAnyAvailable ? "有可用读数" : "当前不可用",
                              kind: snapshot.isAnyAvailable ? .success : .warning,
                              systemImage: snapshot.isAnyAvailable ? "thermometer.medium" : "exclamationmark.triangle.fill",
                              compact: true)
                Text("采样时间 \(SBFormat.time(snapshot.sampledAt))")
                    .font(SBFont.monoS)
                    .foregroundStyle(SBColor.text.tertiary)
                Spacer(minLength: SBSpace.s2)
                SBButton(title: "重新采样", systemImage: "arrow.clockwise", kind: .secondary, size: .small,
                         help: "重新读取温度与风扇（HID + SMC，只读）") {
                    sbRun { await store.refreshSensors() }
                }
            }
        }
    }

    // MARK: 温度

    private var temperatureCard: some View {
        SBCard(overline: "01 · 温度", title: "SoC / GPU / 电池（按通道聚合）", padding: SBSpace.s5, spacing: SBSpace.s3) {
            sensorRow("CPU 温度", symbol: "cpu", reading: snapshot.cpuTemperature, aggregation: "最高")
            Rectangle().fill(SBColor.border.hairline).frame(height: 1)
            sensorRow("GPU 温度", symbol: "rectangle.on.rectangle", reading: snapshot.gpuTemperature, aggregation: "最高")
            Rectangle().fill(SBColor.border.hairline).frame(height: 1)
            sensorRow("电池温度", symbol: "battery.75", reading: snapshot.batteryTemperature)
            if !snapshot.cpuTemperature.isAvailable || !snapshot.gpuTemperature.isAvailable {
                Text("温度来自 IOKit HID 私有事件系统（IOHIDEventSystemClient）；该接口未导出或机型未暴露对应传感器时读取不到，界面显示「—」与具体原因，不填 0。")
                    .font(SBFont.caption)
                    .foregroundStyle(SBColor.text.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: 风扇

    private var fanCard: some View {
        let fan = snapshot.fanRPM
        return SBCard(overline: "02 · 风扇", title: snapshot.fanCount > 1 ? "\(snapshot.fanCount) 个风扇 · 转速区间" : "风扇转速",
                      padding: SBSpace.s5, spacing: SBSpace.s3) {
            sensorRow("当前转速", symbol: "fan", reading: fan)
            if fan.isAvailable, let low = snapshot.fanMinimumRPM, let high = snapshot.fanMaximumRPM {
                SBKVRow(label: "转速区间", value: "\(Int(low.rounded()))–\(Int(high.rounded())) RPM")
            }
            if snapshot.fanCount > 1 {
                SBKVRow(label: "风扇数量", value: "\(snapshot.fanCount)")
            }
            if !fan.isAvailable {
                Text(fan.reason ?? "AppleSMC 未暴露风扇转速")
                    .font(SBFont.caption)
                    .foregroundStyle(SBColor.status.warning.text)
                    .fixedSize(horizontal: false, vertical: true)
            } else if let value = fan.value, value < 1 {
                Text("风扇已停转（硬件上报 0 RPM，非占位值）")
                    .font(SBFont.caption)
                    .foregroundStyle(SBColor.text.tertiary)
            }
        }
    }

    // MARK: 单行读数

    private func sensorRow(_ title: String, symbol: String, reading: SensorReading, aggregation: String = "平均") -> some View {
        HStack(alignment: .firstTextBaseline, spacing: SBSpace.s2) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(SBColor.text.tertiary)
                .frame(width: 18, alignment: .leading)
            Text(title)
                .font(SBFont.body)
                .foregroundStyle(SBColor.text.primary)
            Spacer(minLength: SBSpace.s2)
            if reading.isAvailable {
                Text(reading.displayText)
                    .font(SBFont.monoM)
                    .foregroundStyle(SBColor.text.primary)
                    .monospacedDigit()
                if reading.sourceCount > 1 {
                    Text("\(aggregation) \(reading.sourceCount) 路")
                        .font(SBFont.caption)
                        .foregroundStyle(SBColor.text.tertiary)
                }
            } else {
                Text("—")
                    .font(SBFont.monoM)
                    .foregroundStyle(SBColor.text.disabled)
                Text(reading.reason ?? reading.availability.displayName)
                    .font(SBFont.caption)
                    .foregroundStyle(SBColor.status.warning.text)
                    .lineLimit(2)
                    .multilineTextAlignment(.trailing)
            }
        }
        .frame(minHeight: 24)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(title)
        .accessibilityValue(reading.isAvailable ? reading.displayText : "不可用，\(reading.reason ?? "原因未知")")
    }

    // MARK: 本机信息

    private func machineCard(_ info: SystemInfo) -> some View {
        SBCard(overline: "本机信息 · 传感器适配参考", title: "\(info.chipName) · \(info.modelIdentifier)",
               padding: SBSpace.s5, spacing: SBSpace.s2_5) {
            SBKVRow(label: "系统版本", value: "\(info.osVersion)（\(info.osBuild)）")
            SBKVRow(label: "架构", value: info.architecture)
            SBKVRow(label: "逻辑核心", value: "\(info.logicalCPUCount)")
            SBKVRow(label: "物理内存", value: SBFormat.bytes(Double(info.memoryBytes)))
            SBKVRow(label: "主机名", value: info.hostName)
            SBKVRow(label: "运行时长", value: SBFormat.duration(info.uptimeSeconds))
        }
    }
}
