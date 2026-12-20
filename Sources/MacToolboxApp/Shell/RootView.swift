// RootView.swift — 应用壳层：自定义侧栏（232 pt 文字 / 64 pt 图标 rail）+ 52 pt 页头 + 页宿 + Toast/命令面板
//
// v0.7 结构变更：不再用 NavigationSplitView——它的收起态会让侧栏整列消失，无法显示 64 pt rail。
// 现在是 HStack：侧栏（展开 232 / 收起 64，⌘⌥S 或页头按钮切换）+ 内容区（52 pt 自绘页头 + 当前页）。
// 交通灯由隐藏标题栏的窗口保留，侧栏顶部留 28 pt 安全区避让。
//
// 性能约束（QA D-01）：
// ① 仅在渲染「当前页」，不再把所有访问过的页面以 opacity 0 保留在视图树中——否则每 2 s 的
//    store.processes（1000+ 条）发布会让每个隐藏页面都重新求值 / 布局，形成布局风暴。
// ② RootView 不再直接 @EnvironmentObject 观察整个 ToolboxStore；只订阅少量低频发布
//    （权限 / 演示模式 / 设置 / 启动项 / Toast）到 @State 镜像，避免进程 tick 驱动整窗重算。
// ③ 工具栏不再放置任何连续循环动画（呼吸点改为静态圆点）。

import SwiftUI
import AppKit
import os
import MacToolboxCore

struct RootView: View {
    @Environment(AppModel.self) private var app
    @Environment(SBToastCenter.self) private var toasts
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var store: ToolboxStore { ToolboxStore.shared }

    @State private var didBootstrap = false

    // 低频镜像（避免观察整个 ToolboxStore）
    @State private var permissions = PermissionSnapshot()
    @State private var isDemoMode = false
    @State private var settings = AppSettings()
    @State private var launchOrphans = 0
    @State private var activityMonitor = WindowActivityMonitor()
    /// 内容区是否已滚动离开顶部：仅此时页头显示 1 pt 分隔线（UI-REDESIGN §1）。
    @State private var headerScrolled = false
    /// 切页序号：signpost 消息里带序号，便于日志侧按 (t0 → t1) 配对取 P50。
    @State private var switchSeq = 0

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            detailContent
        }
        // 内容顶到窗口上沿：页头与交通灯同一水平带（各列自行留 28 pt 安全区）。
        .ignoresSafeArea(.container, edges: .top)
        // 首启内容区 1440×900；窗口最小 960×700（SwiftUI 给内容最小尺寸再叠加 32 pt 标题栏，
        // 因此内容最小写 668 = 700 − 32，拖到最小窗口正好是 960×700）。
        .frame(minWidth: 960, idealWidth: 1440, minHeight: 668, idealHeight: 900)
        .background(SBColor.bg.canvas)
        .preferredColorScheme(preferredScheme)
        .environment(\.sbWindowActive, scenePhase == .active)
        .task {
            // debug 构建会真的求值（release 随 assert 编译掉），口径回归在这里当场炸掉。
            assert(PermissionSummary.selfCheck(), "PermissionSummary 真值表回归（AU-11）")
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
            configureWindow(window)
        })
        .onChange(of: app.selection) { _, module in
            // 进程页不可见时不发布 1000+ 行数组（核心层只更新 processSummary），避免布局风暴。
            store.setProcessListPublishingEnabled(module == .processes)
            // 切页显式重置：页头分隔线归零、页面 token 递增（新页从顶部/无焦点开始，不恢复旧页滚动）。
            headerScrolled = false
            app.pageResetToken &+= 1
            measureTabSwitch(module)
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

    // MARK: - 侧栏（232 / 64）

    private var sidebar: some View {
        Group {
            if app.sidebarExpanded {
                SidebarView(isDemoMode: isDemoMode,
                            autoRefreshEnabled: settings.autoRefreshEnabled,
                            refreshInterval: settings.refreshInterval,
                            launchBadge: launchOrphans,
                            accessBadge: accessBadge,
                            onToggleSampling: toggleSampling)
                    .frame(width: 232)
            } else {
                SidebarRailView(isDemoMode: isDemoMode,
                                autoRefreshEnabled: settings.autoRefreshEnabled,
                                refreshInterval: settings.refreshInterval,
                                launchBadge: launchOrphans,
                                accessBadge: accessBadge,
                                onToggleSampling: toggleSampling)
                    .frame(width: 64)
            }
        }
        .frame(maxHeight: .infinity)
        // 实心侧栏底：不再依赖系统材质（macOS 26 的玻璃会让页头与侧栏出现两种底色）。
        .background(SBColor.bg.sidebarFallback)
        .overlay(alignment: .trailing) {
            Rectangle().fill(SBColor.border.hairline).frame(width: 1)
        }
        .ignoresSafeArea(.container, edges: .top)
    }

    private func seedMirrors() {
        permissions = store.permissions
        isDemoMode = store.isDemoMode
        settings = store.settings
        launchOrphans = store.launchItems.filter { $0.isOrphaned }.count
    }

    /// 窗口外观与首启尺寸（v0.7 PRD §3.3 / 验收矩阵 R5.1）。
    private func configureWindow(_ window: NSWindow?) {
        guard let window else { return }
        activityMonitor.attach(window)
        // 隐藏系统标题：页头改由内容区自绘，避免 macOS 26 工具栏玻璃胶囊与滚动横线。
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.styleMask.insert(.fullSizeContentView)
        // 摘掉自动创建的 NSToolbar（只留标题栏与交通灯），否则它会以不透明带盖住自绘页头。
        window.toolbar = nil
        applyInitialFrameIfNeeded(window)
    }

    /// 首启 1440×900：本壳层的布局理想尺寸等于内容最小尺寸，`WindowGroup.defaultSize` 会被它覆盖，
    /// 因此在第一次拿到窗口时显式设一次；之后窗口尺寸由系统帧记忆保存（用户拖多大就多大）。
    private func applyInitialFrameIfNeeded(_ window: NSWindow) {
        let key = "sysbox.initialWindowFrame.applied"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        let visible = (window.screen ?? NSScreen.main)?.visibleFrame ?? .zero
        guard visible.width > 0, visible.height > 0 else { return }
        let size = NSSize(width: min(1440, visible.width), height: min(900, visible.height))
        window.setContentSize(size)
        window.center()
        // SwiftUI 在首帧布局后还会按内容尺寸再调一次窗口大小，因此补一次延迟应用，
        // 保证首启就是 1440×900（此后由系统帧记忆保存用户尺寸）。
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak window] in
            guard let window else { return }
            window.setContentSize(size)
            window.center()
        }
    }

    private var accessBadge: Int {
        guard !isDemoMode else { return 0 }
        // AU-11：与页头胶囊同源判定，`.unknown` 不告警。
        return PermissionSummary.requiresAttention(permissions) ? 1 : 0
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

    /// t0 = selection 已改（新页 body 尚未求值）；t1 = 下一次主队列回调（新页已出首帧）；
    /// t2 = 随后提交的 CATransaction 完成。区间同时进 Instruments，毫秒数写进消息便于日志取 P50。
    private func measureTabSwitch(_ module: SBModule) {
        switchSeq &+= 1
        let seq = switchSeq
        let started = DispatchTime.now().uptimeNanoseconds
        let signposter = detailContentSignposter
        let id = signposter.makeSignpostID()
        let interval = signposter.beginInterval("TabSwitch", id: id, "\(seq) \(module.rawValue)")
        DispatchQueue.main.async {
            let t1 = Double(DispatchTime.now().uptimeNanoseconds - started) / 1_000_000
            signposter.emitEvent("t1", id: id, "\(seq) \(module.rawValue) t1 \(String(format: "%.2f", t1))ms")
            CATransaction.begin()
            CATransaction.setCompletionBlock {
                let t2 = Double(DispatchTime.now().uptimeNanoseconds - started) / 1_000_000
                signposter.emitEvent("t2", id: id, "\(seq) t2 \(String(format: "%.2f", t2))ms")
                signposter.endInterval("TabSwitch", interval, "\(seq) \(module.rawValue) total \(String(format: "%.2f", t2))ms")
            }
            CATransaction.commit()
        }
    }

    private var detailContentSignposter: OSSignposter { TabSwitchProbe.signposter }

    private func toggleSidebar() {
        withAnimation(reduceMotion ? nil : SBMotion.standard) {
            app.sidebarExpanded.toggle()
        }
    }

    // MARK: - 详情区（仅渲染当前页）

    /// 切页打点（120Hz 基线用）：t0 = selection 已变 / t1 = 下一 main async / t2 = CATransaction 完成。
    /// Instruments 里看 `com.sysbox.perf · TabSwitch` 区间；毫秒数同时写进消息，日志侧可直接取 P50。
    private enum TabSwitchProbe {
        static let signposter = OSSignposter(subsystem: "com.sysbox.perf", category: "TabSwitch")
    }

    private var detailContent: some View {
        ZStack {
            SBColor.bg.canvas.ignoresSafeArea()

            VStack(spacing: 0) {
                SBPageHeader(title: app.selection.title,
                             badge: contextChip,
                             scrolled: headerScrolled,
                             showsRefresh: showsGlobalRefresh,
                             permission: headerPermission,
                             onToggleSidebar: toggleSidebar,
                             onSearch: { app.openCommandPalette() },
                             onRefresh: refreshCurrent,
                             onPermission: { app.select(.access) })

                // 不再 `.id(app.selection)`：模块↔视图类型一一对应，结构身份已经天然隔离；
                // 多余的 `.id` 会在切页时把整棵子树连同步布局一起丢弃重建（120Hz Batch 1）。
                // 页头（52 pt）在切换容器外，保持有序号、不随页面重建。
                pageView(app.selection)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .ignoresSafeArea(.container, edges: .top)

            SBToastHost()
                .zIndex(20)

            if app.commandPaletteVisible {
                CommandPaletteOverlay()
                    .zIndex(50)
                    .transition(reduceMotion ? .opacity : .opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(SBColor.bg.canvas)
        .background(SBContentScrollMonitor(pageKey: app.selection.rawValue,
                                            onChange: { headerScrolled = $0 },
                                            onActivity: { store.setProcessPublishingPaused($0); store.setThroughputPublishingPaused($0) }))
        // 切页不做隐式动画：整页入场动画会把新页首帧布局算进同一个 transaction（120Hz P95 掉帧）。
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

    // MARK: - 页头数据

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
        return PermissionSummary.requiresAttention(permissions)
    }

    private var headerPermission: SBHeaderPermission {
        if isDemoMode {
            return SBHeaderPermission(text: "演示数据", kind: .info, symbol: "sparkles",
                                      help: "演示模式：仅展示示例数据")
        }
        if needsAttention {
            return SBHeaderPermission(text: "需授权", kind: .warning, symbol: "lock.shield",
                                      help: "部分权限未授予，点击查看权限与审计")
        }
        if PermissionSummary.hasUnconfirmed(permissions) {
            return SBHeaderPermission(text: "待确认", kind: .neutral, symbol: "questionmark.circle",
                                      help: "权限状态尚未确认（定位或完全磁盘访问未探测完成），点击查看权限与审计")
        }
        return SBHeaderPermission(text: "权限正常", kind: .success, symbol: "checkmark.shield",
                                  help: "权限状态正常，点击查看权限与审计")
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
                // refreshNetwork() 已含 routes()；不要再追加一次路由读取，否则一次刷新跑两遍 netstat（AU2-03）。
                await store.refreshNetwork()
            case .tools:
                await store.refreshSystem()
                await store.refreshQuickActionStates()
            case .access:
                await store.refreshPermissions()
            }
        }
    }
}
