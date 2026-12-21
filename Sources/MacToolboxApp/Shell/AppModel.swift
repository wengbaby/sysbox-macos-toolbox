// AppModel.swift — 前端 UI 状态（导航、命令面板、跨页跳转上下文）；业务状态在核心层 ToolboxStore。

import SwiftUI
import Observation
import MacToolboxCore

enum NetworkTab: String, CaseIterable, Hashable, Identifiable {
    case interfaces = "接口"
    case traffic = "流量"
    case dns = "DNS"
    case routes = "路由"
    case connections = "连接"
    case diagnostics = "诊断"
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .interfaces: return "network"
        case .traffic: return "chart.xyaxis.line"
        case .dns: return "globe"
        case .routes: return "point.topleft.down.to.point.bottomright.curvepath"
        case .connections: return "antenna.radiowaves.left.and.right"
        case .diagnostics: return "stethoscope"
        }
    }
}

enum ToolsTab: String, CaseIterable, Hashable, Identifiable {
    case quick = "快捷工具"
    case disk = "磁盘"
    case battery = "电池"
    case sensors = "传感器"
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .quick: return "bolt"
        case .disk: return "internaldrive"
        case .battery: return "battery.75"
        case .sensors: return "thermometer"
        }
    }
}

/// 关闭主窗口后的生命周期（应用层偏好；不涉及核心层系统配置）。
enum SBWindowCloseBehavior: String, CaseIterable, Identifiable {
    case keepMenuBar
    case quit

    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .keepMenuBar: return "驻留菜单栏（推荐）"
        case .quit: return "退出 SysBox"
        }
    }
    var help: String {
        switch self {
        case .keepMenuBar: return "关闭主窗口后继续在菜单栏采样，可随时从菜单栏重新打开"
        case .quit: return "关闭主窗口即退出应用，停止采样并结束防休眠断言"
        }
    }
}

@MainActor
@Observable
final class AppModel {
    /// 当前选中模块
    var selection: SBModule = .overview
    /// 已访问过的模块（保持页面状态：筛选、选中、滚动不丢失）
    var visited: Set<SBModule> = [.overview]

    // 命令面板
    var commandPaletteVisible = false
    var commandQuery = ""

    /// 侧栏形态：true = 232 pt 文字侧栏，false = 64 pt 图标 rail（⌘⌥S 或页头按钮切换）。
    var sidebarExpanded = true

    // 跨页跳转上下文
    var pendingProcessPID: Int32? = nil
    var networkTab: NetworkTab = .interfaces
    var toolsTab: ToolsTab = .quick
    var pendingNetworkTab: NetworkTab? = nil
    /// 诊断页内要落到的分段（快捷工具「网络诊断与修复…」= .repair）。
    var pendingDiagnosticsTab: SBDiagTab? = nil
    var pendingNetworkPortFilter: String? = nil
    var pendingToolsTab: ToolsTab? = nil

    // DR-22：切换模块时页面被销毁，仅保留这些轻量上下文；不恢复隐藏页常驻。
    var processHighCPUOnly = false
    var processSelectedPID: Int32? = nil
    var processInspectorShown = false

    var launchScopeFilter: LaunchItemScope? = nil
    var launchSearchText = ""
    var launchThirdPartyOnly = false
    var launchOrphanedOnly = false
    var launchRunningOnly = false
    var launchRecentOnly = false
    var launchSelectedID: String? = nil
    var launchInspectorShown = false

    var wifiBand: SBWiFiBand = .ghz5
    var wifiSearchText = ""

    var accessSearchText = ""
    var accessModuleFilter = "全部模块"
    var accessResultFilter = "全部结果"

    /// 菜单栏常驻开关（UserDefaults 持久化；由 MenuBarExtra isInserted 绑定）。
    var menuBarEnabled: Bool = (UserDefaults.standard.object(forKey: "sysbox.menuBarEnabled") as? Bool) ?? true {
        didSet { UserDefaults.standard.set(menuBarEnabled, forKey: "sysbox.menuBarEnabled") }
    }

    /// 关闭主窗口后的行为（UserDefaults 持久化；由 AppDelegate 读取）。
    var closeBehavior: SBWindowCloseBehavior = SBWindowCloseBehavior(
        rawValue: UserDefaults.standard.string(forKey: "sysbox.closeBehavior") ?? ""
    ) ?? .keepMenuBar {
        didSet { UserDefaults.standard.set(closeBehavior.rawValue, forKey: "sysbox.closeBehavior") }
    }

    /// 递增后当前页面把键盘焦点移到页内搜索框（⌘F）。
    var searchFocusToken: Int = 0
    /// 切页计数：页头/页面用它显式重置滚动与焦点（不恢复旧页滚动；配合去 `.id`）。
    var pageResetToken: Int = 0
    /// 全局刷新计数（⌘R 触发）。
    var refreshToken: Int = 0

    func select(_ module: SBModule) {
        visited.insert(module)
        if selection != module { selection = module }
    }

    func openProcess(pid: Int32?) {
        pendingProcessPID = pid
        select(.processes)
    }

    /// 快捷工具入口：直达「网络 → 诊断」，可选落到「网络修复」分段。
    func openNetworkDiagnostics(repair: Bool = false) {
        pendingDiagnosticsTab = repair ? .repair : nil
        openNetwork(tab: .diagnostics)
    }

    func openNetwork(tab: NetworkTab, portFilter: String? = nil) {
        networkTab = tab
        pendingNetworkTab = tab
        pendingNetworkPortFilter = portFilter
        select(.network)
    }

    func openTools(tab: ToolsTab) {
        toolsTab = tab
        pendingToolsTab = tab
        select(.tools)
    }

    func openCommandPalette() {
        commandQuery = ""
        commandPaletteVisible = true
    }

    func closeCommandPalette() {
        commandPaletteVisible = false
    }

    func cycleModule(by offset: Int) {
        let all = SBModule.allCases
        guard let idx = all.firstIndex(of: selection) else { return }
        let next = (idx + offset + all.count) % all.count
        select(all[next])
    }
}
