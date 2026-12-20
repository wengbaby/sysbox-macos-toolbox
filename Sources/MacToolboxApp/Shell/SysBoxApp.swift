// SysBoxApp.swift — 应用入口：主窗口 + 独立设置场景 + 菜单栏常驻 + 全局快捷键。

import SwiftUI
import AppKit
import MacToolboxCore

@main
struct SysBoxApp: App {
    @NSApplicationDelegateAdaptor(SysBoxAppDelegate.self) private var appDelegate
    @StateObject private var store = ToolboxStore.shared
    @State private var app = AppModel()
    @State private var toasts = SBToastCenter()

    var body: some Scene {
        WindowGroup(id: "main") {
            RootView()
                .environmentObject(store)
                .environment(app)
                .environment(toasts)
        }
        .defaultSize(width: 1440, height: 900)
        // 隐藏系统标题栏：页头由内容区自绘 52 pt Header（UI-REDESIGN §1），
        // 避免 macOS 26 给 NSToolbar 注入玻璃胶囊与滚动横线。
        .windowStyle(.hiddenTitleBar)
        .commands {
            SysBoxCommands(app: app, store: store)
        }

        Settings {
            SettingsView()
                .environmentObject(store)
                .environment(app)
                .environment(toasts)
        }
        .defaultSize(width: 760, height: 540)

        MenuBarExtra("SysBox", systemImage: "gauge.with.dots.needle.33percent", isInserted: Binding(get: { app.menuBarEnabled }, set: { app.menuBarEnabled = $0 })) {
            MenuBarPanel()
                .environmentObject(store)
                .environment(app)
                .environment(toasts)
        }
        .menuBarExtraStyle(.window)
    }
}

/// 读取应用层偏好决定「关闭最后一个窗口后是否退出」；默认驻留菜单栏。
final class SysBoxAppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        UserDefaults.standard.string(forKey: "sysbox.closeBehavior") == SBWindowCloseBehavior.quit.rawValue
    }
}

struct SysBoxCommands: Commands {
    let app: AppModel
    let store: ToolboxStore

    var body: some Commands {
        // 不提供「新建窗口」——单主窗口应用
        CommandGroup(replacing: .newItem) { }

        CommandMenu("导航") {
            ForEach(SBModule.allCases) { module in
                Button(module.title) { app.select(module) }
                    .keyboardShortcut(module.keyCharacter, modifiers: .command)
            }
            Divider()
            Button("命令面板…") { app.openCommandPalette() }
                .keyboardShortcut("k", modifiers: .command)
            Button("页内搜索") { app.searchFocusToken &+= 1 }
                .keyboardShortcut("f", modifiers: .command)
            // 注意：Commands 里不得读取会变化的 *可观察状态*（selection / sidebarExpanded）——
            // 那会让 SwiftUI 重建整个菜单并丢掉 ⌘1–⌘8 的键等价物；动作内部读写即可。
            Button("跳转页码…") { NotificationCenter.default.post(name: .sbPagerFocus, object: nil) }
                .keyboardShortcut("g", modifiers: .command)
            Button("展开 / 收起侧栏（图标栏）") { app.sidebarExpanded.toggle() }
                .keyboardShortcut("s", modifiers: [.command, .option])
            Divider()
            Button("上一页") { NotificationCenter.default.post(name: .sbPagerPrev, object: nil) }
                .keyboardShortcut(.leftArrow, modifiers: .option)
            Button("下一页") { NotificationCenter.default.post(name: .sbPagerNext, object: nil) }
                .keyboardShortcut(.rightArrow, modifiers: .option)
            // AU-14：⌘R 只通知当前页刷新（各页 onChange(of: refreshToken) 自理），
            // 全局刷新挪到 ⇧⌘R，避免每次刷新都串行跑完 12 个域。
            Button("刷新当前页") { app.refreshToken &+= 1 }
                .keyboardShortcut("r", modifiers: .command)
            Button("全部刷新") {
                app.refreshToken &+= 1
                Task {
                    await store.refreshAll()
                    await store.refreshQuickActionStates()
                }
            }
            .keyboardShortcut("r", modifiers: [.command, .shift])
        }
    }
}
