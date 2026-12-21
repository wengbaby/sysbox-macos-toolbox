// QuickActionsTab.swift — 系统工具 · 快捷工具（AU2-05 从 ToolsView 拆出，纯移动不改行为）
// 白名单封闭动作网格：读取 / 状态开关 / 进程重启与缓存 / 系统级维护；需管理员的动作走预确认 + 系统授权。

import SwiftUI
import MacToolboxCore

struct QuickActionsTab: View {
    @EnvironmentObject private var store: ToolboxStore
    @Environment(AppModel.self) private var app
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
            jumpCard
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

    /// NR-04.3：不在这里维护第二套修复 UI，只给一个直达「网络 → 诊断 → 网络修复」的入口。
    private var jumpCard: some View {
        SBCard(padding: SBSpace.s4, spacing: SBSpace.s2) {
            HStack(spacing: SBSpace.s3) {
                Image(systemName: "stethoscope").font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(SBColor.accent.text).frame(width: 20)
                VStack(alignment: .leading, spacing: 2) {
                    Text("网络诊断与修复…").font(SBFont.bodyMedium).foregroundStyle(SBColor.text.primary)
                    Text("6 层体检 + L1–L4 分层修复（清理死代理 / TUN 残留 / DNS 缓存 / DHCP / 重启网络服务）")
                        .font(SBFont.caption).foregroundStyle(SBColor.text.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: SBSpace.s2)
                SBButton(title: "打开网络修复", systemImage: "arrow.up.right", kind: .secondary, size: .small) {
                    app.openNetworkDiagnostics(repair: true)
                }
                .accessibilityIdentifier("quick-open-network-repair")
            }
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
