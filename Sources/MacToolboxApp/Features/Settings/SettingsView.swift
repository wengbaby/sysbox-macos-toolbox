// SettingsView.swift — 设置窗口（⌘,）：左侧标签 + 右侧分组表单（DESIGN-SYSTEM §8.8）
// 所有偏好即时生效并写入本地 UserDefaults；危险项（清除审计、重置设置）走确认 Sheet。

import SwiftUI
import AppKit
import MacToolboxCore

enum SBSettingsTab: String, CaseIterable, Identifiable, Hashable {
    case general = "通用"
    case appearance = "外观"
    case menuBar = "菜单栏"
    case sampling = "采样与性能"
    case permissions = "权限"
    case notifications = "通知"
    case data = "数据与隐私"
    case about = "关于"

    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .general: return "slider.horizontal.3"
        case .appearance: return "paintbrush"
        case .menuBar: return "menubar.rectangle"
        case .sampling: return "waveform.path.ecg"
        case .permissions: return "lock.shield"
        case .notifications: return "bell"
        case .data: return "internaldrive"
        case .about: return "info.circle"
        }
    }
}

struct SettingsView: View {
    // 性能：不 @EnvironmentObject 整个 ToolboxStore；只镜像设置/权限/演示模式/审计等低频属性，
    // 避免每 2 s 的进程/吞吐发布把设置窗口整树重算（QA D-01 / Gemini 第 2 步）。
    private var store: ToolboxStore { ToolboxStore.shared }
    @State private var settings = AppSettings()
    @State private var permissions = PermissionSnapshot()
    @State private var isDemoMode = false
    @State private var auditEntries: [AuditEntry] = []
    @State private var loginItemStatus: LoginItemRegistrationState = .unknown
    @Environment(AppModel.self) private var app
    @Environment(SBToastCenter.self) private var toasts
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @State private var tab: SBSettingsTab = .general
    @State private var confirm: SBConfirmRequest? = nil
    @State private var preview: SBPreviewPayload? = nil
    @Namespace private var railNS

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Rectangle().fill(SBColor.border.hairline).frame(width: 1)
            ScrollView {
                VStack(alignment: .leading, spacing: SBSpace.s5) {
                    Text(tab.rawValue)
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(SBColor.text.primary)
                    content
                }
                .padding(.horizontal, SBSpace.s6)
                .padding(.vertical, SBSpace.s5)
                .frame(maxWidth: 560, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(SBColor.bg.canvas)
        }
        .frame(minWidth: 680, minHeight: 480)
        .background(SBColor.bg.canvas)
        .preferredColorScheme(preferredScheme)
        .sheet(item: $confirm) { request in SBConfirmSheet(request: request) }
        .sheet(item: $preview) { payload in
            SBTextPreviewSheet(title: payload.title, subtitle: payload.subtitle, systemImage: payload.systemImage, text: payload.text)
        }
        .onAppear {
            seedMirrors()
            loginItemStatus = LaunchItemService().loginItemStatus()
            store.refreshPermissionsAsync()
        }
        .onReceive(store.settingsStore.$settings) { settings = $0 }
        .onReceive(store.$permissions) { permissions = $0 }
        .onReceive(store.$isDemoMode) { isDemoMode = $0 }
        .onReceive(store.auditLogger.$entries) { auditEntries = $0 }
    }

    private func seedMirrors() {
        settings = store.settings
        permissions = store.permissions
        isDemoMode = store.isDemoMode
        auditEntries = store.auditEntries
    }

    private var preferredScheme: ColorScheme? {
        switch settings.theme {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    // MARK: - 侧栏

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(SBSettingsTab.allCases) { item in
                settingsTabRow(item)
            }
            Spacer(minLength: 0)
            Text("SysBox 设置仅保存在本机")
                .font(SBFont.caption)
                .foregroundStyle(SBColor.text.tertiary)
                .padding(.horizontal, SBSpace.s3)
                .padding(.bottom, SBSpace.s3)
        }
        .padding(.horizontal, SBSpace.s2)
        .padding(.top, SBSpace.s4)
        .frame(width: 180)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(reduceTransparency ? SBColor.bg.sidebarFallback : SBColor.bg.surface)
    }

    private func settingsTabRow(_ item: SBSettingsTab) -> some View {
        let selected = tab == item
        return Button {
            withAnimation(SBMotion.resolve(SBMotion.snappy, reduceMotion: reduceMotion)) { tab = item }
        } label: {
            HStack(spacing: SBSpace.s2) {
                if selected {
                    Capsule().fill(SBColor.accent.text).frame(width: 3, height: 16)
                        .matchedGeometryEffect(id: reduceMotion ? "set-rail-\(item.rawValue)" : "settingsRail", in: railNS)
                } else {
                    Color.clear.frame(width: 3, height: 16)
                }
                Image(systemName: item.symbol)
                    .font(.system(size: 13, weight: .medium))
                    .frame(width: 16, height: 16)
                    .foregroundStyle(selected ? SBColor.accent.text : SBColor.text.secondary)
                Text(item.rawValue)
                    .font(.system(size: 13, weight: selected ? .semibold : .medium))
                    .foregroundStyle(selected ? SBColor.text.primary : SBColor.text.secondary)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, SBSpace.s2)
            .frame(height: 30)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: SBRadius.md, style: .continuous)
                        .fill(SBColor.accent.selection(for: scheme))
                        .matchedGeometryEffect(id: reduceMotion ? "set-sel-\(item.rawValue)" : "settingsSel", in: railNS)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.rawValue)
        .accessibilityValue(selected ? "已选中" : "未选中")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: - 内容

    @ViewBuilder private var content: some View {
        switch tab {
        case .general: generalTab
        case .appearance: appearanceTab
        case .menuBar: menuBarTab
        case .sampling: samplingTab
        case .permissions: permissionsTab
        case .notifications: notificationsTab
        case .data: dataTab
        case .about: aboutTab
        }
    }

    // MARK: 通用

    private var generalTab: some View {
        VStack(alignment: .leading, spacing: SBSpace.s5) {
            settingsGroup("启动与窗口") {
                settingsRow(title: "登录时自动启动 SysBox", subtitle: loginItemSubtitle) {
                    SBToggle(title: "登录时自动启动", isOn: loginItemStatus == .enabled, showLabel: false) { newValue in
                        setLoginItem(newValue)
                    }
                    .controlSize(.small)
                    .fixedSize()
                }
                SBDivider(inset: 14)
                settingsRow(title: "关闭主窗口后", subtitle: app.closeBehavior.help) {
                    Picker("关闭主窗口后", selection: Binding(get: { app.closeBehavior }, set: { app.closeBehavior = $0 })) {
                        ForEach(SBWindowCloseBehavior.allCases) { behavior in
                            Text(behavior.displayName).tag(behavior)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .frame(width: 180)
                }
                SBDivider(inset: 14)
                settingsRow(title: "记录本地操作审计日志", subtitle: "写操作留痕到本机 JSONL（不记录密码或环境变量明文）") {
                    SBToggle(title: "记录审计日志", isOn: settings.auditLoggingEnabled, showLabel: false) { newValue in
                        store.settingsStore.update { $0.auditLoggingEnabled = newValue }
                    }
                    .controlSize(.small)
                    .fixedSize()
                }
            }
            settingsGroup("界面") {
                settingsRow(title: "外观与字号", subtitle: "主题、界面字号与温度单位在「外观」标签页调整") {
                    SBLinkButton(title: "前往外观") {
                        withAnimation(SBMotion.resolve(SBMotion.snappy, reduceMotion: reduceMotion)) { tab = .appearance }
                    }
                }
                SBDivider(inset: 14)
                settingsRow(title: "设置存储", subtitle: "偏好保存在本机 UserDefaults（不含凭据、不含网络配置）") {
                    Text("仅本机")
                        .font(SBFont.monoS).foregroundStyle(SBColor.text.secondary)
                }
            }
            if isDemoMode {
                SBInlineBanner(kind: .info, title: "演示模式已开启 · 只读示例数据",
                               message: "所有写操作都会被核心层拒绝并提示，不会读取或修改真实系统；可在「关于」标签页关闭。") {
                    SBLinkButton(title: "前往关于") {
                        withAnimation(SBMotion.resolve(SBMotion.snappy, reduceMotion: reduceMotion)) { tab = .about }
                    }
                }
            }
        }
    }

    private var loginItemSubtitle: String {
        switch loginItemStatus {
        case .enabled: return "已注册为登录项；开机登录后自动启动并驻留菜单栏"
        case .notRegistered: return "未注册；开启后由 macOS 管理，可随时在系统设置中撤销"
        case .requiresApproval: return "等待系统批准：请在「系统设置 → 通用 → 登录项与扩展」中允许"
        case .notFound: return "未找到应用注册信息（请先将 SysBox 移到「应用程序」）"
        case .unknown: return "状态未知；开启时由系统返回真实结果"
        }
    }

    private func setLoginItem(_ enabled: Bool) {
        Task {
            let result = enabled ? await store.registerLoginItem() : await store.unregisterLoginItem()
            loginItemStatus = LaunchItemService().loginItemStatus()
            if !result.success {
                toasts.show(kind: .error, title: "登录项设置失败", message: result.message, mergeKey: "login-item")
            }
        }
    }

    // MARK: 外观

    private var appearanceTab: some View {
        VStack(alignment: .leading, spacing: SBSpace.s5) {
            settingsGroup("主题") {
                settingsRow(title: "外观", subtitle: "浅色 = 暖纸白；深色 = 阳极氧化石墨；强调色固定为校准琥珀 + 磷光青数据轨迹") {
                    Picker("外观", selection: Binding(get: { settings.theme }, set: { v in store.settingsStore.update { $0.theme = v } })) {
                        ForEach(AppTheme.allCases, id: \.self) { Text($0.displayName).tag($0) }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .frame(width: 140)
                }
                SBDivider(inset: 14)
                settingsRow(title: "界面字号", subtitle: "当前为设计基准 100%；文本缩放与动态布局在后续版本接入") {
                    Text("标准 100%").font(SBFont.monoS).foregroundStyle(SBColor.text.secondary)
                }
                SBDivider(inset: 14)
                settingsRow(title: "温度单位", subtitle: "电池温度与后续传感器读数统一使用") {
                    Picker("温度单位", selection: Binding(get: { settings.temperatureUnit }, set: { v in store.settingsStore.update { $0.temperatureUnit = v } })) {
                        ForEach(TemperatureUnit.allCases, id: \.self) { Text($0.displayName).tag($0) }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 120)
                }
            }
            settingsGroup("辅助功能（跟随系统）") {
                hintRow("减少动态效果", "系统开启后：无弹簧位移、无数字滚动、无图表描线、无循环脉冲；仅保留 ≤120 ms 淡入")
                SBDivider(inset: 14)
                hintRow("降低透明度", "侧栏、Toast、命令面板全部切换为实色回退，不使用材质")
                SBDivider(inset: 14)
                hintRow("增强对比度", "描边加粗至 1.5 pt，hover 光晕关闭，保证边缘对比")
            }
        }
    }

    // MARK: 菜单栏

    private var menuBarTab: some View {
        VStack(alignment: .leading, spacing: SBSpace.s5) {
            settingsGroup("常驻菜单栏") {
                settingsRow(title: "在菜单栏显示 SysBox", subtitle: "关闭后菜单栏图标隐藏；主窗口功能不受影响") {
                    SBToggle(title: "在菜单栏显示 SysBox", isOn: app.menuBarEnabled, showLabel: false) { v in
                        app.menuBarEnabled = v
                    }.controlSize(.small).fixedSize()
                }
                SBDivider(inset: 14)
                settingsRow(title: "附加显示 CPU 使用率", subtitle: "在菜单栏图标旁显示 CPU 百分比（单核基准合计 ÷ 逻辑核心数）") {
                    SBToggle(title: "菜单栏显示 CPU", isOn: settings.menuBarShowCPU, showLabel: false) { v in
                        store.settingsStore.update { $0.menuBarShowCPU = v }
                    }.controlSize(.small).fixedSize()
                }
                SBDivider(inset: 14)
                settingsRow(title: "附加显示吞吐", subtitle: "在菜单栏图标旁显示系统实时网络速率") {
                    SBToggle(title: "菜单栏显示吞吐", isOn: settings.menuBarShowThroughput, showLabel: false) { v in
                        store.settingsStore.update { $0.menuBarShowThroughput = v }
                    }.controlSize(.small).fixedSize()
                }
            }
            SBInlineBanner(kind: .info, title: "菜单栏面板",
                           message: "点击菜单栏图标打开 320 pt 快捷面板：CPU / 内存 / 网速 / 电池四格读数与快捷动作（切换代理方案、防休眠、打开主窗口、退出）。")
        }
    }

    // MARK: 采样与性能

    private var samplingTab: some View {
        VStack(alignment: .leading, spacing: SBSpace.s5) {
            settingsGroup("后台采样") {
                settingsRow(title: "自动刷新", subtitle: "关闭后采样暂停；可随时在工具栏采样胶囊恢复") {
                    SBToggle(title: "自动刷新", isOn: settings.autoRefreshEnabled, showLabel: false) { v in
                        store.settingsStore.update { $0.autoRefreshEnabled = v }
                    }.fixedSize()
                }
                SBDivider(inset: 14)
                settingsRow(title: "采样间隔", subtitle: "默认 2 s；0.5 s 仅用于调试（会关闭数字滚动与图表补间以省电）") {
                    Picker("采样间隔", selection: Binding(get: { settings.refreshInterval }, set: { v in store.settingsStore.update { $0.refreshInterval = v } })) {
                        Text("0.5 s · 调试").tag(0.5)
                        Text("1 s").tag(1.0)
                        Text("2 s（默认）").tag(2.0)
                        Text("5 s").tag(5.0)
                        Text("10 s").tag(10.0)
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .frame(width: 150)
                }
                SBDivider(inset: 14)
                settingsRow(title: "防休眠时长", subtitle: "防休眠动作创建的 IOPM 断言持续时长（到期自动释放）") {
                    Picker("防休眠时长", selection: Binding(get: { settings.sleepInhibitMinutes }, set: { v in store.settingsStore.update { $0.sleepInhibitMinutes = v } })) {
                        Text("15 分钟").tag(15)
                        Text("30 分钟").tag(30)
                        Text("60 分钟").tag(60)
                        Text("120 分钟").tag(120)
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .frame(width: 130)
                }
            }
            settingsGroup("历史与数据") {
                settingsRow(title: "历史保留天数", subtitle: "当前版本历史吞吐仅驻留内存（最近 120 点）；SQLite 历史归档在后续版本接入") {
                    Stepper(value: Binding(get: { settings.historyRetentionDays }, set: { v in store.settingsStore.update { $0.historyRetentionDays = v } }), in: 1...30) {
                        Text("\(settings.historyRetentionDays) 天").font(SBFont.monoM).foregroundStyle(SBColor.text.primary)
                    }
                    .fixedSize()
                }
                SBDivider(inset: 14)
                settingsRow(title: "接口页显示全部接口", subtitle: "包含 awdl0 / llw0 / anpi* 等系统内部接口；默认折叠") {
                    SBToggle(title: "显示全部接口", isOn: settings.showInternalInterfaces, showLabel: false) { v in
                        store.settingsStore.update { $0.showInternalInterfaces = v }
                    }.controlSize(.small).fixedSize()
                }
            }
            settingsGroup("页面与性能") {
                hintRow("页面挂载", "切换模块时只挂载当前页以降低前台占用；筛选、选中与标签会保留，滚动位置与代理编辑草稿会重置。")
            }
        }
    }

    // MARK: 权限

    private var permissionsTab: some View {
        VStack(alignment: .leading, spacing: SBSpace.s5) {
            settingsGroup("系统权限与授权") {
                permissionRow(icon: "location", title: "定位服务", value: permissions.locationAuthorization.displayName,
                              granted: permissions.locationAuthorization == .authorized,
                              subtitle: "读取 Wi-Fi 的 SSID / BSSID（macOS 14 要求定位授权）",
                              buttonTitle: "打开定位设置") { store.openLocationSettings() }
                SBDivider(inset: 14)
                permissionRow(icon: "externaldrive.badge.checkmark", title: "完全磁盘访问", value: permissions.fullDiskAccess.displayName,
                              granted: permissions.fullDiskAccess == .likelyGranted,
                              subtitle: "读取受保护的目录；未授权时跳过并说明",
                              buttonTitle: "打开系统设置") { store.openSystemSettings(.fullDiskAccess) }
                SBDivider(inset: 14)
                // 验收 D.8：不要写成「未完成的中间形态」（会让人以为可以安装而没装）。
                // 本构建形态是既定架构：ad-hoc 签名无法建立常驻 Helper 的签名信任锚点。
                permissionRow(icon: "lock.shield", title: "系统权限与授权模式", value: "对话框授权",
                              granted: true,
                              subtitle: "系统授权对话框模式 · 未部署持久化 Helper：当前为 SwiftPM + ad-hoc 本地签名构建（无 Developer ID、未公证），常驻 Helper 无法建立稳定的签名信任锚点，因此代理 / DNS / 系统级启动项等系统级写入每次都由 macOS 弹窗授权、不缓存凭据。取得 Developer ID 并公证后再评估启用常驻 Helper，当前不提供安装入口。",
                              buttonTitle: "无") { }
            }
            SBInlineBanner(kind: .info, title: "隐私授权独立于权限等级",
                           message: "定位与完全磁盘访问只决定对应只读数据是否可读，不赋予管理员权限；未授权时界面显示占位或说明，不显示假数据。")
        }
    }

    // MARK: 通知

    private var notificationsTab: some View {
        VStack(alignment: .leading, spacing: SBSpace.s5) {
            settingsGroup("通知") {
                hintRow("应用内 Toast", "所有动作结果通过应用内 Toast 反馈：成功 \(Int(SBToastTiming.success)) s、带动作 / 警告 \(Int(SBToastTiming.warning)) s、错误不自动消失")
                SBDivider(inset: 14)
                hintRow("系统通知权限", "当前版本不请求系统通知授权，不发送系统级通知")
                SBDivider(inset: 14)
                hintRow("资源阈值提醒", "高 CPU / 高功耗阈值通知将在后续版本提供；当前默认关闭，不发送系统通知")
            }
            SBInlineBanner(kind: .info, title: "零遥测",
                           message: "SysBox 不上报任何使用数据；通知仅来自本机采样与本地动作结果。")
        }
    }

    // MARK: 数据与隐私

    private var dataTab: some View {
        VStack(alignment: .leading, spacing: SBSpace.s5) {
            settingsGroup("本地数据") {
                settingsRow(title: "数据目录", subtitle: LocalDataLocation.applicationSupportDirectory().path) {
                    SBButton(title: "在 Finder 中显示", systemImage: "folder", kind: .ghost, size: .small) {
                        revealDataDirectory()
                    }
                }
                SBDivider(inset: 14)
                settingsRow(title: "审计日志", subtitle: "\(auditEntries.count) 条 / 上限 500 条 · audit-log.jsonl") {
                    HStack(spacing: SBSpace.s2) {
                        SBButton(title: "导出预览", systemImage: "square.and.arrow.up", kind: .secondary, size: .small, isEnabled: !auditEntries.isEmpty) {
                            preview = SBPreviewPayload(title: "导出审计日志（Markdown）", subtitle: "\(auditEntries.count) 条", systemImage: "doc.text", text: store.exportAuditLog())
                        }
                        SBButton(title: "清除日志…", systemImage: "trash", kind: .destructiveGhost, size: .small, isEnabled: !auditEntries.isEmpty) {
                            askClearAudit()
                        }
                    }
                }
                SBDivider(inset: 14)
                settingsRow(title: "重置所有设置", subtitle: "恢复默认偏好（主题跟随系统、采样 2 s、演示模式关闭等）；不会删除审计日志") {
                    SBButton(title: "重置设置…", systemImage: "arrow.counterclockwise", kind: .destructiveGhost, size: .small) {
                        askResetSettings()
                    }
                }
            }
            settingsGroup("隐私承诺") {
                hintRow("零遥测", "0 个遥测 SDK、0 个账号体系、0 个默认外部上报")
                SBDivider(inset: 14)
                hintRow("外部网络请求", "仅两类且都由你主动触发：公网 IP 查询（api.ipify.org）与 Ping / DNS 诊断")
                SBDivider(inset: 14)
                hintRow("凭据", "管理员密码只在 macOS 系统授权对话框输入；应用不收集、不缓存、不记录。代理方案不含密码字段")
            }
        }
    }

    private func revealDataDirectory() {
        let dir = LocalDataLocation.applicationSupportDirectory()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        NSWorkspace.shared.open(dir)
    }

    private func askClearAudit() {
        confirm = SBConfirmRequest(
            kind: .danger, systemImage: "trash",
            title: "清除全部本地审计日志？",
            message: "将删除本机 audit-log.jsonl 与列表中的 \(auditEntries.count) 条记录，不可恢复。",
            impacts: [
                SBImpactItem(label: "影响范围", value: "全部 \(auditEntries.count) 条审计记录"),
                SBImpactItem(label: "存储位置", value: "~/Library/Application Support/SysBox/audit-log.jsonl"),
                SBImpactItem(label: "可逆性", value: "不可恢复；建议先导出 Markdown 备份")
            ],
            requiresAdmin: false,
            confirmCheckTitle: "我已了解，审计记录将被永久清除",
            confirmTitle: "清除日志", destructive: true,
            onConfirm: { [store] in
                await MainActor.run { store.clearAuditLog() }
                return nil
            })
    }

    private func askResetSettings() {
        confirm = SBConfirmRequest(
            kind: .warning, systemImage: "arrow.counterclockwise",
            title: "重置所有设置为默认值？",
            message: "主题、采样间隔、菜单栏选项、防休眠时长等偏好将恢复默认。审计日志与代理方案、快照不会删除。",
            impacts: [
                SBImpactItem(label: "影响范围", value: "本机偏好设置（主题、采样间隔、菜单栏与通知选项）"),
                SBImpactItem(label: "主题", value: "跟随系统"),
                SBImpactItem(label: "采样间隔", value: "2 s · 自动刷新开启"),
                SBImpactItem(label: "可逆性", value: "需重新手动设置；不影响系统配置与审计日志")
            ],
            confirmTitle: "重置设置", destructive: false,
            onConfirm: { [store] in
                await MainActor.run {
                    store.settingsStore.reset()
                    if isDemoMode { store.setDemoMode(false) }
                }
                return nil
            })
    }

    // MARK: 关于

    private var aboutTab: some View {
        VStack(alignment: .leading, spacing: SBSpace.s5) {
            VStack(spacing: SBSpace.s3) {
                Image(nsImage: NSApp.applicationIconImage ?? NSImage())
                    .resizable()
                    .frame(width: 112, height: 112)
                    .accessibilityLabel("SysBox 应用图标")
                Text("SysBox · 系统匣")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(SBColor.text.primary)
                Text("看清系统，再动手。")
                    .font(SBFont.section)
                    .foregroundStyle(SBColor.accent.text)
                Text("Read the machine. Then act.")
                    .font(SBFont.callout)
                    .foregroundStyle(SBColor.text.tertiary)
                Text("版本 \(appVersion)（Build \(appBuild)）· macOS 14.0+ · SwiftUI 原生应用 · 无第三方依赖")
                    .font(SBFont.monoS)
                    .foregroundStyle(SBColor.text.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, SBSpace.s3)
            .background(SBColor.bg.surface, in: RoundedRectangle(cornerRadius: SBRadius.lg, style: .continuous))
            .overlay(alignment: .topTrailing) {
                DotGridBackground().frame(width: 96, height: 72).clipShape(RoundedRectangle(cornerRadius: SBRadius.md)).padding(SBSpace.s3).allowsHitTesting(false)
            }
            .overlay(RoundedRectangle(cornerRadius: SBRadius.lg, style: .continuous).strokeBorder(SBColor.border.hairline, lineWidth: 1))

            // 演示模式贴近首屏：无需滚动即可看到分组标题与开关（R-06）。
            settingsGroup("演示与走查") {
                settingsRow(title: "演示模式（只读示例数据）", subtitle: "展示确定性的示例进程 / 代理方案 / Wi-Fi / 审计数据；不读取、不写入真实系统，所有写操作都会被拒绝并说明。") {
                    SBToggle(title: "演示模式", isOn: isDemoMode, showLabel: false) { newValue in
                        store.setDemoMode(newValue)
                    }
                    .controlSize(.small)
                    .fixedSize()
                }
            }
            if isDemoMode {
                SBInlineBanner(kind: .info, title: "演示模式已开启 · 只读示例数据",
                               message: "当前展示的是示例数据；关闭后立即恢复真实系统读数。") {
                    SBLinkButton(title: "关闭演示模式") { store.setDemoMode(false) }
                }
            }
            settingsGroup("定位与边界") {
                hintRow("只读优先", "所有监控默认只读；纯读取不弹授权、不留痕")
                SBDivider(inset: 14)
                hintRow("可逆写入", "代理/DNS/启动项写操作先展示影响清单与回滚方式；修改前保存快照；成功以独立回读为准")
                SBDivider(inset: 14)
                hintRow("不做的事", "不提供通用 Shell、不静默提权、不写入 SMC/风扇/充电阈值、不做代理测速或 VPN 客户端")
            }
            settingsGroup("许可与致谢") {
                hintRow("界面", "SF Symbols 与系统字体；图表、品牌 Pulse Mark 与空状态线稿均为 SwiftUI 原生绘制")
                SBDivider(inset: 14)
                hintRow("设计语言", "精密仪表台 The Instrument Bench · 暖纸白 / 阳极氧化石墨 / 校准琥珀 / 磷光青")
            }
        }
    }

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.5.0"
    }
    private var appBuild: String {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
    }

    // MARK: - 表单原子

    private func settingsGroup<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: SBSpace.s2) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(SBColor.text.secondary)
                .padding(.leading, SBSpace.s1)
            VStack(spacing: 0) {
                content()
            }
            .background(SBColor.bg.surface, in: RoundedRectangle(cornerRadius: SBRadius.lg, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: SBRadius.lg, style: .continuous).strokeBorder(SBColor.border.hairline, lineWidth: 1))
        }
    }

    private func settingsRow<Trailing: View>(title: String, subtitle: String?, @ViewBuilder trailing: () -> Trailing) -> some View {
        HStack(alignment: .center, spacing: SBSpace.s4) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(SBFont.body).foregroundStyle(SBColor.text.primary)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle).font(SBFont.caption).foregroundStyle(SBColor.text.tertiary).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: SBSpace.s2)
            trailing()
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 44)
        .padding(.vertical, 4)
    }

    private func hintRow(_ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: SBSpace.s3) {
            Text(title).font(SBFont.body).foregroundStyle(SBColor.text.primary).frame(width: 112, alignment: .leading)
            Text(detail).font(SBFont.callout).foregroundStyle(SBColor.text.secondary).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, SBSpace.s2_5)
    }

    private func permissionRow(icon: String, title: String, value: String, granted: Bool, subtitle: String, buttonTitle: String, action: @escaping () -> Void) -> some View {
        HStack(alignment: .center, spacing: SBSpace.s3) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(granted ? SBColor.status.success.text : SBColor.status.warning.text)
                .frame(width: 26, height: 26)
                .background(SBColor.bg.sunken, in: RoundedRectangle(cornerRadius: SBRadius.sm, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: SBSpace.s2) {
                    Text(title).font(SBFont.bodyMedium).foregroundStyle(SBColor.text.primary)
                    SBStatusBadge(text: value, kind: granted ? .success : .warning, compact: true)
                }
                Text(subtitle).font(SBFont.caption).foregroundStyle(SBColor.text.tertiary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: SBSpace.s2)
            if buttonTitle != "无" {
                SBButton(title: buttonTitle, systemImage: "arrow.up.right.square", kind: .secondary, size: .small, action: action)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, SBSpace.s2_5)
    }
}

private extension ToolboxStore {
    func refreshPermissionsAsync() {
        Task { await refreshPermissions() }
    }
}
