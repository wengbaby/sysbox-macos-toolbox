// RootView.swift — 应用壳层：NavigationSplitView + 自定义侧栏 + 工具栏 + 页宿 + Toast/命令面板（DESIGN-SYSTEM §5）

import SwiftUI
import AppKit
import MacToolboxCore

struct RootView: View {
    @EnvironmentObject private var store: ToolboxStore
    @Environment(AppModel.self) private var app
    @Environment(SBToastCenter.self) private var toasts
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
    @State private var columnVisibility: NavigationSplitViewVisibility = .all
    @State private var didBootstrap = false
    @FocusState private var rootFocused: Bool

    var body: some View {
        @Bindable var app = app
        NavigationSplitView(columnVisibility: $columnVisibility) {
            SidebarView()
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
            store.startAutoRefresh()
            await store.refreshAll()
            await store.refreshQuickActionStates()
            if !store.isDemoMode {
                await store.refreshPerProcessNetwork()
            }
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

    private var preferredScheme: ColorScheme? {
        switch store.settings.theme {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    // MARK: - 详情区

    private var detailContent: some View {
        ZStack {
            SBColor.bg.canvas.ignoresSafeArea()

            ZStack {
                ForEach(Array(app.visited).sorted(by: { $0.rawValue < $1.rawValue }), id: \.self) { module in
                    pageView(module)
                        .opacity(app.selection == module ? 1 : 0)
                        .offset(y: app.selection == module ? 0 : 6)
                        .allowsHitTesting(app.selection == module)
                        .accessibilityHidden(app.selection != module)
                        .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 6)))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(reduceMotion ? SBMotion.reduceFade : SBMotion.page, value: app.selection)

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
        .animation(reduceMotion ? SBMotion.reduceFade : SBMotion.standard, value: app.commandPaletteVisible)
    }

    @ViewBuilder private func pageView(_ module: SBModule) -> some View {
        switch module {
        case .overview: OverviewView()
        case .processes: ProcessesView()
        case .launch: LaunchItemsView()
        case .proxy: ProxyView()
        case .wifi: WiFiView()
        case .network: NetworkView()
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
            Button {
                app.openCommandPalette()
            } label: {
                HStack(spacing: SBSpace.s1_5) {
                    Image(systemName: "magnifyingglass").font(.system(size: 12, weight: .medium)).foregroundStyle(SBColor.text.tertiary)
                    Text("搜索进程、端口、动作…").font(SBFont.callout).foregroundStyle(SBColor.text.tertiary).lineLimit(1)
                    Spacer(minLength: SBSpace.s1)
                    Text("⌘K").font(SBFont.overline).foregroundStyle(SBColor.text.tertiary)
                }
                .padding(.horizontal, SBSpace.s2_5)
                .frame(width: 220, height: 28)
                .background(SBColor.bg.sunken, in: RoundedRectangle(cornerRadius: SBRadius.md, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: SBRadius.md, style: .continuous).strokeBorder(SBColor.border.control.opacity(0.6), lineWidth: 1))
                .contentShape(RoundedRectangle(cornerRadius: SBRadius.md, style: .continuous))
            }
            .buttonStyle(.plain)
            .help("打开命令面板（⌘K）")
            .accessibilityLabel("打开命令面板")

            SBIconButton(systemImage: "arrow.clockwise", label: "刷新", help: "重新读取当前页数据（⌘R）") {
                refreshCurrent()
            }

            SBSamplingCapsule(breathes: true, compact: true)
                .fixedSize()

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
        if store.isDemoMode { return ("演示", .info, "sparkles") }
        switch app.selection {
        case .launch: return ("系统级只读", .neutral, "lock.fill")
        case .wifi:
            if store.permissions.locationAuthorization != .authorized {
                return ("定位未授权", .warning, "location.slash.fill")
            }
            return nil
        case .access: return ("本地审计", .neutral, "checkmark.shield")
        default: return nil
        }
    }

    private var needsAttention: Bool {
        if store.isDemoMode { return false }
        let locBad = store.permissions.locationAuthorization != .authorized && store.permissions.locationAuthorization != .unknown
        let fdaBad = store.permissions.fullDiskAccess == .likelyDenied
        return locBad || fdaBad
    }

    private var permissionChip: some View {
        Group {
            if store.isDemoMode {
                SBStatusBadge(text: "演示数据", kind: .info, systemImage: "sparkles", compact: true)
            } else if needsAttention {
                SBStatusBadge(text: "需授权", kind: .warning, systemImage: "lock.shield", compact: true)
            } else {
                SBStatusBadge(text: "权限正常", kind: .success, systemImage: "checkmark.shield", compact: true)
            }
        }
    }

    private var permissionHelp: String {
        if store.isDemoMode { return "演示模式：仅展示示例数据" }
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
