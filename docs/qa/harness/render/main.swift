// render/main.swift — QA 离屏渲染 harness（v2）
// 背景：QA 会话处于「锁屏」状态（CGSSessionScreenIsLocked=1），系统级 screencapture 只能得到黑图，
//       且 NavigationSplitView 的侧栏列在离屏窗口中不参与布局（侧栏区为空白）。
// 方案：分别用真实视图代码离屏渲染「侧栏」与「内容页」，再水平拼接为整窗效果图（标注为 composite）；
//       浮层（Toast / 命令面板）在与 RootView 相同的 ZStack 结构中渲染，保证与运行时层级一致。
// 本文件为 QA 工具，不属于产品代码。
import SwiftUI
import AppKit
import Foundation
import MacToolboxCore

// MARK: - 基础设施

func pump(_ seconds: TimeInterval) {
    let end = Date().addingTimeInterval(seconds)
    while Date() < end { RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.01)) }
}

func cpuSeconds() -> Double {
    var ru = rusage()
    getrusage(RUSAGE_SELF, &ru)
    return Double(ru.ru_utime.tv_sec) + Double(ru.ru_utime.tv_usec) / 1_000_000
        + Double(ru.ru_stime.tv_sec) + Double(ru.ru_stime.tv_usec) / 1_000_000
}

var report: [String] = []
let outDir = "docs/qa/shots"

@MainActor
func renderPNG<V: View>(_ view: V, size: CGSize, settle: TimeInterval = 0.9) -> NSBitmapImageRep? {
    let host = NSHostingView(rootView: AnyView(view.frame(width: size.width, height: size.height)))
    host.frame = CGRect(origin: .zero, size: size)
    let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = host
    window.orderBack(nil)
    host.layoutSubtreeIfNeeded()
    pump(settle)
    host.layoutSubtreeIfNeeded()
    defer { window.orderOut(nil); window.contentView = nil; window.close() }
    guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return nil }
    host.cacheDisplay(in: host.bounds, to: rep)
    return rep
}

func writePNG(_ rep: NSBitmapImageRep, _ name: String) -> String? {
    guard let data = rep.representation(using: .png, properties: [:]) else { return nil }
    let path = "\(outDir)/\(name).png"
    try? data.write(to: URL(fileURLWithPath: path))
    return path
}

/// 水平拼接：左图放左侧 (0,0)，右图放右侧，返回拼接结果
func compose(left: NSBitmapImageRep, right: NSBitmapImageRep, gap: Int = 1) -> NSBitmapImageRep? {
    let w = left.pixelsWide + gap + right.pixelsWide
    let h = max(left.pixelsHigh, right.pixelsHigh)
    guard let out = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h,
                                     bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                     colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: out)
    NSColor(calibratedRed: 0.90, green: 0.89, blue: 0.87, alpha: 1).setFill()
    NSRect(x: 0, y: 0, width: w, height: h).fill()
    left.draw(in: NSRect(x: 0, y: h - left.pixelsHigh, width: left.pixelsWide, height: left.pixelsHigh))
    right.draw(in: NSRect(x: left.pixelsWide + gap, y: h - right.pixelsHigh, width: right.pixelsWide, height: right.pixelsHigh))
    NSGraphicsContext.restoreGraphicsState()
    return out
}

func nonTransparentRatio(_ rep: NSBitmapImageRep) -> Double {
    guard let cg = rep.cgImage, let provider = cg.dataProvider, let ptr = provider.data else { return 0 }
    let bytes = CFDataGetBytePtr(ptr)!
    let len = CFDataGetLength(ptr)
    let total = cg.width * cg.height
    let bpp = max(1, len / max(1, total))
    var count = 0
    var i = 0
    while i < len {
        if bpp >= 4 { if bytes[i + 3] > 8 { count += 1 } } else if bytes[i] > 8 { count += 1 }
        i += bpp
    }
    return total > 0 ? Double(count) / Double(total) : 0
}

// MARK: - 主流程

@MainActor
func main() async {
    try? FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)
    try? FileManager.default.createDirectory(atPath: "docs/qa/data", withIntermediateDirectories: true)

    NSApplication.shared.setActivationPolicy(.accessory)
    let activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled], reason: "QA render harness")
    defer { ProcessInfo.processInfo.endActivity(activity) }

    let store = ToolboxStore.shared
    let model = AppModel()
    let toasts = SBToastCenter()

    report.append("# QA 可视化走查报告（离屏渲染 composite）")
    report.append("")
    report.append("生成时间（UTC）：`\(ISO8601DateFormatter().string(from: Date()))`")
    report.append("")
    report.append("> 采集方式说明：本次 QA 会话全程处于 **macOS 锁屏状态**（`CGSessionCopyCurrentDictionary().CGSSessionScreenIsLocked = 1`），")
    report.append("> `screencapture` 只能得到全黑图、`CGWindowListCreateImage` 在 macOS 26 已废弃、`ScreenCaptureKit` 在锁屏下无有效帧。")
    report.append("> 因此改用**离屏渲染**：以真实视图代码（`SidebarView` / 各页面视图 / `SBToastHost` / `CommandPaletteOverlay`）")
    report.append("> 通过 `NSHostingView` + `bitmapImageRepForCachingDisplay` 逐帧渲染，再把侧栏与内容区水平拼接为整窗效果图。")
    report.append("> 拼接图文件名前缀 `shell-`；单页图前缀 `page-`；两者都来自产品源码真实渲染，非手工绘制。")
    report.append("")

    let t0 = Date()
    await store.refreshAll()
    await store.refreshQuickActionStates()
    store.stopAutoRefresh()
    report.append("- 数据加载：`refreshAll()` \(String(format: "%.2f", Date().timeIntervalSince(t0))) s；进程 \(store.processes.count)、启动项 \(store.launchItems.count)、接口 \(store.interfaces.count)、Resolver \(store.dnsResolvers.count)")
    report.append("- 已停止自动刷新，避免采样线程干扰渲染计时")
    report.append("")

    let SIDEBAR: CGFloat = 240
    let DETAIL: CGFloat = 940
    let H: CGFloat = 760

    // 侧栏（一次渲染，用于所有 composite）
    let sidebarRep = renderPNG(SidebarView()
        .environmentObject(store).environment(model).environment(toasts)
        .background(SBColor.bg.sidebarFallback)
        .environment(\.colorScheme, .light), size: CGSize(width: SIDEBAR, height: H))
    if let rep = sidebarRep, let p = writePNG(rep, "shell-sidebar-light") {
        report.append("## 0. 侧栏（Signal Rail）")
        report.append("")
        report.append("- ✅ `\(p)`（\(rep.pixelsWide)×\(rep.pixelsHigh)，非透明 \(String(format: "%.1f", nonTransparentRatio(rep) * 100))%）")
        report.append("- 含品牌头（Pulse Mark + SysBox + v0.5.0）、三组模块（监测/网络/系统）、选中态琥珀 Signal Rail、启动项徽章、采样胶囊、设置入口")
        report.append("")
    }
    let sidebarDark = renderPNG(SidebarView()
        .environmentObject(store).environment(model).environment(toasts)
        .background(SBColor.bg.sidebarFallback)
        .environment(\.colorScheme, .dark), size: CGSize(width: SIDEBAR, height: H))
    if let rep = sidebarDark, let p = writePNG(rep, "shell-sidebar-dark") {
        report.append("- ✅ 深色侧栏 `\(p)`")
        report.append("")
    }

    // 逐页：单页 + composite
    report.append("## 1. 八个模块页（单页 + 整窗 composite）")
    report.append("")
    let modules: [SBModule] = [.overview, .processes, .launch, .proxy, .wifi, .network, .tools, .access]
    for m in modules {
        model.visited.insert(m)
        model.select(m)
        let pageView = Group {
            switch m {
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
        let detailView = pageView
            .environmentObject(store).environment(model).environment(toasts)
            .environment(\.colorScheme, .light)
            .background(SBColor.bg.canvas)

        guard let detailRep = renderPNG(detailView, size: CGSize(width: DETAIL, height: H)) else {
            report.append("- ❌ \(m.title)：渲染失败")
            continue
        }
        var line = "- **\(m.title)**（rawValue=`\(m.rawValue)`，快捷键 \(m.shortcut)）"
        if let p = writePNG(detailRep, "page-\(m.rawValue)") { line += " · 单页 `\(p)`" }
        if let sb = sidebarRep, let shell = compose(left: sb, right: detailRep) {
            if let p = writePNG(shell, "shell-\(m.rawValue)") { line += " · 整窗 `\(p)`" }
        }
        line += " · 非透明 \(String(format: "%.1f", nonTransparentRatio(detailRep) * 100))%"
        report.append(line)
    }
    report.append("")

    // 深色模式
    report.append("## 2. 深色模式（阳极氧化石墨）")
    report.append("")
    for m in [SBModule.overview, .processes] {
        model.select(m)
        let v = Group {
            switch m {
            case .overview: OverviewView()
            default: ProcessesView()
            }
        }
        .environmentObject(store).environment(model).environment(toasts)
        .environment(\.colorScheme, .dark)
        .background(SBColor.bg.canvas)
        if let rep = renderPNG(v, size: CGSize(width: DETAIL, height: H)) {
            if let p = writePNG(rep, "page-\(m.rawValue)-dark") { report.append("- ✅ `\(p)`") }
            if let sb = sidebarDark, let shell = compose(left: sb, right: rep), let p = writePNG(shell, "shell-\(m.rawValue)-dark") {
                report.append("- ✅ 深色整窗 `\(p)`")
            }
        }
    }
    report.append("")

    // Wi-Fi 页面完整高度（验证信道拥塞图被窗口裁切的现象）
    report.append("## 3. Wi-Fi 页面完整高度（1400 pt，用于核对信道拥塞图）")
    report.append("")
    model.select(.wifi)
    if let rep = renderPNG(WiFiView()
        .environmentObject(store).environment(model).environment(toasts)
        .environment(\.colorScheme, .light)
        .background(SBColor.bg.canvas), size: CGSize(width: DETAIL, height: 1400), settle: 1.2) {
        if let p = writePNG(rep, "page-wifi-tall") { report.append("- ✅ `\(p)`（940×1400）") }
    }
    report.append("")

    // 浮层：Toast 堆叠 + 命令面板（与 RootView 相同 ZStack 层级）
    report.append("## 4. 浮层")
    report.append("")
    toasts.dismissAll()
    toasts.show(kind: .success, title: "已刷新 DNS 缓存", message: "耗时 0.82 s")
    toasts.show(kind: .warning, title: "检测到外部代理变更", message: "系统代理已被其它工具改写：HTTP 127.0.0.1:7890 → 127.0.0.1:10808", duration: 600)
    toasts.show(kind: .error, title: "结束进程失败", message: "目标进程需要管理员权限", duration: nil)
    model.select(.overview)
    let toastView = ZStack {
        OverviewView()
        SBToastHost().zIndex(20)
    }
    .environmentObject(store).environment(model).environment(toasts)
    .environment(\.colorScheme, .light)
    .background(SBColor.bg.canvas)
    if let rep = renderPNG(toastView, size: CGSize(width: DETAIL, height: H), settle: 1.1) {
        if let p = writePNG(rep, "overlay-toast-stack") { report.append("- ✅ Toast 三级堆叠（成功/警告/错误）`\(p)`") }
        if let sb = sidebarRep, let shell = compose(left: sb, right: rep), let p = writePNG(shell, "shell-overlay-toast") {
            report.append("- ✅ 整窗 `\(p)`")
        }
    }
    model.openCommandPalette()
    let paletteView = ZStack {
        OverviewView()
        CommandPaletteOverlay().zIndex(50)
    }
    .environmentObject(store).environment(model).environment(toasts)
    .environment(\.colorScheme, .light)
    .background(SBColor.bg.canvas)
    if let rep = renderPNG(paletteView, size: CGSize(width: DETAIL, height: H), settle: 1.0) {
        if let p = writePNG(rep, "overlay-command-palette") { report.append("- ✅ 命令面板（⌘K）`\(p)`") }
    }
    model.closeCommandPalette()
    report.append("")

    // 提权预确认 Sheet（AC-11 / 安全 6.3 第 2 条）
    report.append("## 4.1 提权预确认面板（SBConfirmSheet）")
    report.append("")
    let confirmRequest = SBConfirmRequest(
        kind: .warning,
        systemImage: "lock.shield.fill",
        title: "刷新 DNS 缓存",
        message: "将清空 DNS 解析缓存（dscacheutil -flushcache + mDNSResponder HUP），并重启 mDNSResponder。该动作需要管理员权限。",
        impacts: [
            SBImpactItem(label: "待执行动作", value: "刷新 DNS 缓存（/usr/sbin/dscacheutil + mDNSResponder SIGHUP）"),
            SBImpactItem(label: "受影响对象", value: "本机 DNS 解析缓存（不含 DNS 配置本身）"),
            SBImpactItem(label: "可逆性", value: "可逆：缓存会按需重建，不修改任何配置文件"),
            SBImpactItem(label: "权限等级", value: "L2 · 管理员（系统授权对话框）")
        ],
        requiresAdmin: true,
        confirmCheckTitle: "我了解该动作会让正在进行的域名解析短暂重试",
        confirmTitle: "授权并刷新",
        footnote: "命令以参数数组经受控通道执行；不经过交互式 Shell，不保存密码。"
    )
    if let rep = renderPNG(SBConfirmSheet(request: confirmRequest)
        .environmentObject(store).environment(model).environment(toasts)
        .environment(\.colorScheme, .light)
        .background(SBColor.bg.surface), size: CGSize(width: 560, height: 540), settle: 0.8) {
        if let p = writePNG(rep, "sheet-confirm-admin") { report.append("- ✅ 提权预确认 `\(p)`（动作/对象/可逆性/权限等级四要素 + 管理员说明 + 二次勾选）") }
    }
    report.append("")

    // 设置页 + 菜单栏面板
    report.append("## 5. 设置与菜单栏")
    report.append("")
    if let rep = renderPNG(SettingsView()
        .environmentObject(store).environment(model).environment(toasts)
        .environment(\.colorScheme, .light)
        .background(SBColor.bg.canvas), size: CGSize(width: 780, height: 640)) {
        if let p = writePNG(rep, "page-settings") { report.append("- ✅ 设置场景 `\(p)`") }
    }
    if let rep = renderPNG(MenuBarPanel()
        .environmentObject(store).environment(model).environment(toasts)
        .environment(\.colorScheme, .light), size: CGSize(width: 360, height: 480), settle: 1.1) {
        if let p = writePNG(rep, "panel-menubar") { report.append("- ✅ 菜单栏面板 `\(p)`（非透明 \(String(format: "%.1f", nonTransparentRatio(rep) * 100))%）") }
    }
    report.append("")

    // 渲染耗时（不作为性能门禁用例，仅参考）
    report.append("## 6. 单页渲染 CPU（离屏，不含采样线程；仅参考）")
    report.append("")
    report.append("| 页面 | CPU% |")
    report.append("| --- | ---: |")
    for m in modules {
        model.visited = [m]
        model.select(m)
        let v = Group {
            switch m {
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
        .environmentObject(store).environment(model).environment(toasts)
        .environment(\.colorScheme, .light)
        .background(SBColor.bg.canvas)
        let host = NSHostingView(rootView: AnyView(v.frame(width: DETAIL, height: H)))
        host.frame = CGRect(x: 0, y: 0, width: DETAIL, height: H)
        let w = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.contentView = host
        w.orderBack(nil)
        pump(0.8)
        let c0 = cpuSeconds(); let wall0 = Date()
        pump(2.0)
        let cpu = (cpuSeconds() - c0) / Date().timeIntervalSince(wall0) * 100
        w.orderOut(nil); w.contentView = nil; w.close()
        pump(0.15)
        report.append("| \(m.title) | \(String(format: "%.1f", cpu)) |")
    }
    report.append("")

    let text = report.joined(separator: "\n")
    try? text.write(toFile: "docs/qa/data/render-report.md", atomically: true, encoding: .utf8)
    print(text)
}

await main()
