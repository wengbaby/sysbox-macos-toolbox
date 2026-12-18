// AppModule.swift — 侧栏模块与图标映射（DESIGN-SYSTEM §5.1 / §7.2）

import SwiftUI
import AppKit

enum SBModule: String, CaseIterable, Identifiable, Hashable {
    case overview, processes, launch, proxy, wifi, network, tools, access

    var id: String { rawValue }

    var title: String {
        switch self {
        case .overview: return "总览"
        case .processes: return "进程"
        case .launch: return "启动项"
        case .proxy: return "代理"
        case .wifi: return "Wi-Fi"
        case .network: return "网络"
        case .tools: return "系统工具"
        case .access: return "权限与审计"
        }
    }

    var symbol: String {
        switch self {
        case .overview: return "gauge.with.dots.needle.33percent"
        case .processes: return "list.bullet.rectangle"
        case .launch: return "gearshape.2"
        case .proxy: return "arrow.triangle.swap"
        case .wifi: return "wifi"
        case .network: return "network"
        case .tools: return "wrench.and.screwdriver"
        case .access: return "checkmark.shield"
        }
    }

    var shortcut: String {
        switch self {
        case .overview: return "⌘1"
        case .processes: return "⌘2"
        case .launch: return "⌘3"
        case .proxy: return "⌘4"
        case .wifi: return "⌘5"
        case .network: return "⌘6"
        case .tools: return "⌘7"
        case .access: return "⌘8"
        }
    }

    var keyCharacter: KeyEquivalent {
        switch self {
        case .overview: return "1"
        case .processes: return "2"
        case .launch: return "3"
        case .proxy: return "4"
        case .wifi: return "5"
        case .network: return "6"
        case .tools: return "7"
        case .access: return "8"
        }
    }

    /// 总览卡片点击跳转时附带的上下文。
    var topPrompt: String {
        switch self {
        case .overview: return "这台 Mac 现在怎么样"
        case .processes: return "实时进程、资源与处置"
        case .launch: return "六类来源与启停治理"
        case .proxy: return "系统代理方案与快照回滚"
        case .wifi: return "当前无线连接与信道"
        case .network: return "接口、流量、DNS、路由与诊断"
        case .tools: return "白名单快捷动作与硬件只读"
        case .access: return "授权状态与本地审计"
        }
    }
}

struct SBModuleGroup: Identifiable {
    let id: String
    let title: String
    let modules: [SBModule]

    static let all: [SBModuleGroup] = [
        SBModuleGroup(id: "monitor", title: "监测 · Monitor", modules: [.overview, .processes, .launch]),
        SBModuleGroup(id: "network", title: "网络 · Network", modules: [.proxy, .wifi, .network]),
        SBModuleGroup(id: "system", title: "系统 · System", modules: [.tools, .access])
    ]
}

/// 菜单栏模板图标（Pulse Mark）：方框 + 脉冲折线 + 琥珀端点；isTemplate 供系统自动反色。
enum SBBrandAssets {
    @MainActor
    static func menuBarImage() -> NSImage {
        if let image = NSImage(named: "MenuBarIcon") {
            image.isTemplate = true
            return image
        }
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            let box = NSBezierPath(roundedRect: NSRect(x: 1.5, y: 2.0, width: 15, height: 14), xRadius: 3.5, yRadius: 3.5)
            box.lineWidth = 1.4
            NSColor.black.setStroke()
            box.stroke()
            let pulse = NSBezierPath()
            pulse.lineWidth = 1.4
            pulse.lineCapStyle = .round
            pulse.lineJoinStyle = .round
            pulse.move(to: NSPoint(x: 4, y: 9))
            pulse.line(to: NSPoint(x: 7, y: 9))
            pulse.line(to: NSPoint(x: 8.5, y: 12.5))
            pulse.line(to: NSPoint(x: 10.5, y: 5.5))
            pulse.line(to: NSPoint(x: 12, y: 9))
            pulse.line(to: NSPoint(x: 14.5, y: 9))
            NSColor.black.setStroke()
            pulse.stroke()
            return true
        }
        image.isTemplate = true
        return image
    }
}
