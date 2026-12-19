// RootView.swift — 应用壳层：NavigationSplitView + 自定义侧栏 + 工具栏 + 页宿 + Toast/命令面板（DESIGN-SYSTEM §5）
//
// 性能约束（QA D-01）：
// ① 仅在渲染「当前页」，不再把所有访问过的页面以 opacity 0 保留在视图树中——否则每 2 s 的
//    store.processes（1000+ 条）发布会让每个隐藏页面都重新求值 / 布局，形成布局风暴。
// ② RootView 不再直接 @EnvironmentObject 观察整个 ToolboxStore；只订阅少量低频发布
//    （权限 / 演示模式 / 设置 / 启动项 / Toast）到 @State 镜像，避免进程 tick 驱动整窗重算。
// ③ 工具栏不再放置任何连续循环动画（呼吸点改为静态圆点）。

import SwiftUI
import AppKit
import MacToolboxCore

struct RootView: View {
    @Environment(AppModel.self) private var app
    @Environment(SBToastCenter.self) private var toasts
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private var store: ToolboxStore { ToolboxStore.shared }

    @State private var columnVisibility: NavigationSplitViewVisibility = .all
    @State private var didBootstrap = false

    // 低频镜像（避免观察整个 ToolboxStore）
    @State private var permissions = PermissionSnapshot()
    @State private var isDemoMode = false
    @State private var settings = AppSettings()
    @State private var launchOrphans = 0
    @State private var activityMonitor = WindowActivityMonitor()

    var body: some View {
        @Bindable var app = app
        NavigationSplitView(columnVisibility: $columnVisibility) {
            SidebarView(isDemoMode: isDemoMode,
                        autoRefreshEnabled: settings.autoRefreshEnabled,
                        refreshInterval: settings.refreshInterval,
                        launchBadge: launchOrphans,
                        accessBadge: accessBadge,
                        onToggleSampling: toggleSampling)
                .navigationSplitViewColumnWidth(min: 200, ideal: 232, max: 280)
        } detail: {
            detailContent
        }
        .navigationSplitViewStyle(.balanced)
        .frame(minWidth: 960, minHeight: 640)
        .background(SBColor.bg.canvas)
        .preferredColorScheme(preferredScheme)
        .environment(\.sbWindowActive, scenePhase == .active)
        .task {
            guard !didBootstrap else { return }
            didBootstrap = true
            seedMirrors()
            store.startAutoRefresh()
            await store.refreshAll()
            await store.refreshQuickActionStates()
            store.setProcessListPublishingEnabled(app.selection == .processes)
            seedMirrors()
            // 每进程网络吞吐（nettop 两次采样）延迟到首次进入「进程」页再触发，减少启动期开销。
        }
        .onReceive(store.$permissions) { permissions = $0 }
        .onReceive(store.$isDemoMode) { isDemoMode = $0 }
        .onReceive(store.settingsStore.$settings) { settings = $0 }
        .onReceive(store.$launchItems) { items in
            launchOrphans = items.filter { $0.isOrphaned }.count
        }
        .background(WindowAccessor { window in
            activityMonitor.attach(window)
        })
        .onChange(of: app.selection) { _, module in
            // 进程页不可见时不发布 1000+ 行数组（核心层只更新 processSummary），避免布局风暴。
            store.setProcessListPublishingEnabled(module == .processes)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task {
                    await store.refreshPermissions()
                    await store.refreshQuickActionStates()
                }
            }
        }
        .onReceive(store.$toast) { message in
            guard let message else { return }
            let kind: SBToastKind
            switch message.style {
            case .success: kind = .success
            case .warning: kind = .warning
            case .error: kind = .error
            case .info: kind = .info
            }
            toasts.show(kind: kind, title: message.title, message: message.detail, mergeKey: "store-toast")
            store.dismissToast()
        }
    }

    private func seedMirrors() {
        permissions = store.permissions
        isDemoMode = store.isDemoMode
        settings = store.settings
        launchOrphans = store.launchItems.filter { $0.isOrphaned }.count
    }

    private var accessBadge: Int {
        guard !isDemoMode else { return 0 }
        let loc = permissions.locationAuthorization
        let needsLocation = loc != .authorized && loc != .unknown
        let needsFDA = permissions.fullDiskAccess != .likelyGranted
        return (needsLocation || needsFDA) ? 1 : 0
    }

    private var preferredScheme: ColorScheme? {
        switch settings.theme {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    private func toggleSampling() {
        guard !isDemoMode else { return }
        store.settingsStore.update { $0.autoRefreshEnabled.toggle() }
    }

    // MARK: - 详情区（仅渲染当前页）

    private var detailContent: some View {
        ZStack {
            SBColor.bg.canvas.ignoresSafeArea()

            pageView(app.selection)
                .id(app.selection)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 6)))

            SBToastHost()
                .zIndex(20)

            if app.commandPaletteVisible {
                CommandPaletteOverlay()
                    .zIndex(50)
                    .transition(reduceMotion ? .opacity : .opacity)
            }
        }
        .background(SBColor.bg.canvas)
        .toolbar { toolbarContent }
        .animation(reduceMotion ? SBMotion.reduceFade : SBMotion.page, value: app.selection)
        .animation(reduceMotion ? SBMotion.reduceFade : SBMotion.standard, value: app.commandPaletteVisible)
    }

    @ViewBuilder private func pageView(_ module: SBModule) -> some View {
        switch module {
        case .overview: OverviewView()
        case .processes: ProcessesView()
        case .launch: LaunchItemsView()
        case .proxy: ProxyView()
        case .wifi: WiFiView()
        case .network: NetworkPageView()
        case .tools: ToolsView()
        case .access: AccessAuditView()
        }
    }

    // MARK: - 工具栏

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .principal) {
            HStack(spacing: SBSpace.s2) {
                Text(app.selection.title)
                    .font(SBFont.pageTitle)
                    .foregroundStyle(SBColor.text.primary)
                    .lineLimit(1)
                if let chip = contextChip {
                    SBStatusBadge(text: chip.text, kind: chip.kind, systemImage: chip.symbol, compact: true)
                }
            }
        }
        ToolbarItemGroup(placement: .primaryAction) {
            // 命令面板：图标按钮（220 pt 搜索框在 macOS 26 工具栏中会被系统压缩隐藏）
            SBIconButton(systemImage: "magnifyingglass", label: "命令面板",
                         help: "搜索进程、端口、动作…（⌘K）") {
                app.openCommandPalette()
            }

            // 页内已有上下文刷新按钮的模块不再重复放全局刷新（保留 ⌘R 菜单快捷键）；
            // 采样状态全站只保留侧栏底部一处，工具栏不再重复「采样中 · 2s」。
            if showsGlobalRefresh {
                SBIconButton(systemImage: "arrow.clockwise", label: "刷新", help: "重新读取当前页数据（⌘R）") {
                    refreshCurrent()
                }
            }

            Button {
                app.select(.access)
            } label: {
                permissionChip
            }
            .buttonStyle(.plain)
            .help(permissionHelp)
        }
    }

    private var contextChip: (text: String, kind: SBStatusKind, symbol: String?)? {
        if isDemoMode { return ("演示", .info, "sparkles") }
        switch app.selection {
        case .launch: return ("系统级只读", .neutral, "lock.fill")
        case .wifi:
            if permissions.locationAuthorization != .authorized {
                return ("定位未授权", .warning, "location.slash.fill")
            }
            return nil
        case .access: return ("本地审计", .neutral, "checkmark.shield")
        default: return nil
        }
    }

    /// 总览 / 启动项 / 代理没有页内刷新入口，保留工具栏刷新；其余页面用页内按钮（避免同屏两个 ↻）。
    private var showsGlobalRefresh: Bool {
        switch app.selection {
        case .overview, .launch, .proxy: return true
        default: return false
        }
    }

    private var needsAttention: Bool {
        if isDemoMode { return false }
        let locBad = permissions.locationAuthorization != .authorized && permissions.locationAuthorization != .unknown
        let fdaBad = permissions.fullDiskAccess == .likelyDenied
        return locBad || fdaBad
    }

    private var permissionChip: some View {
        Group {
            if isDemoMode {
                SBStatusBadge(text: "演示数据", kind: .info, systemImage: "sparkles", compact: true)
            } else if needsAttention {
                SBStatusBadge(text: "需授权", kind: .warning, systemImage: "lock.shield", compact: true)
            } else {
                SBStatusBadge(text: "权限正常", kind: .success, systemImage: "checkmark.shield", compact: true)
            }
        }
    }

    private var permissionHelp: String {
        if isDemoMode { return "演示模式：仅展示示例数据" }
        if needsAttention { return "部分权限未授予，点击查看权限与审计" }
        return "权限状态正常，点击查看权限与审计"
    }

    private func refreshCurrent() {
        app.refreshToken &+= 1
        Task {
            switch app.selection {
            case .overview, .processes:
                await store.refreshProcesses()
                await store.refreshThroughput()
            case .launch:
                await store.refreshLaunchItems()
            case .proxy:
                await store.refreshProxy()
            case .wifi:
                await store.refreshWiFi()
            case .network:
                await store.refreshNetwork()
                await store.refreshRoutes()
            case .tools:
                await store.refreshSystem()
                await store.refreshQuickActionStates()
            case .access:
                await store.refreshPermissions()
            }
        }
    }
}
