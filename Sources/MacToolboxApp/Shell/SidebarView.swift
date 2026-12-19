// SidebarView.swift — 侧栏 Signal Rail + 品牌头 + 底部采样胶囊（DESIGN-SYSTEM §5.2；MOTION-SPEC §4.2）

import SwiftUI
import AppKit
import MacToolboxCore

/// 品牌脉冲标：圆角方框 + 脉冲折线 + 琥珀端点（DESIGN-SYSTEM §7.4）。
struct SBPulseMark: View {
    var size: CGFloat = 20
    var boxColor: Color = SBColor.text.primary
    var accent: Color = SBColor.accent.fill

    var body: some View {
        Canvas { context, canvasSize in
            let s = min(canvasSize.width, canvasSize.height) / 24
            let lw = (size <= 20 ? 1.25 : 1.5) * s
            let frameRect = CGRect(x: 1.5 * s, y: 1.5 * s, width: 21 * s, height: 21 * s).insetBy(dx: lw / 2, dy: lw / 2)
            let box = Path(roundedRect: frameRect, cornerRadius: 6 * s, style: .continuous)
            context.stroke(box, with: .color(boxColor), lineWidth: lw)

            var pulse = Path()
            let pts: [(CGFloat, CGFloat)] = [(4, 12), (8, 12), (10.5, 7), (13.5, 17), (16, 12), (19.2, 12)]
            pulse.move(to: CGPoint(x: pts[0].0 * s, y: pts[0].1 * s))
            for p in pts.dropFirst() { pulse.addLine(to: CGPoint(x: p.0 * s, y: p.1 * s)) }
            context.stroke(pulse, with: .color(boxColor), style: StrokeStyle(lineWidth: lw, lineCap: .round, lineJoin: .round))

            let dotR = max(1.8, 2.0 * s)
            context.fill(Path(ellipseIn: CGRect(x: 20 * s - dotR, y: 12 * s - dotR, width: dotR * 2, height: dotR * 2)), with: .color(accent))
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// 采样状态胶囊（侧栏底部 / 工具栏共用）。
/// 性能约束：不做任何连续循环动画（QA D-01：工具栏内呼吸动画会触发 SwiftUI/AppKit 布局风暴）；
/// 运行态用静态实心圆表示，暂停 / 演示态用空心圆与文字区分。
struct SBSamplingCapsule: View {
    var isDemoMode: Bool
    var autoRefreshEnabled: Bool
    var refreshInterval: Double
    var compact: Bool = false
    var onToggle: (() -> Void)? = nil

    private var isRunning: Bool {
        isDemoMode || (autoRefreshEnabled && refreshInterval > 0)
    }

    private var title: String {
        if isDemoMode { return "演示 · 示例数据" }
        if !autoRefreshEnabled { return "已暂停" }
        return "采样中 · \(SBFormat.interval(refreshInterval))"
    }

    var body: some View {
        Button {
            onToggle?()
        } label: {
            HStack(spacing: SBSpace.s2) {
                if isRunning {
                    Circle().fill(SBColor.status.success.fill).frame(width: 7, height: 7)
                } else {
                    Circle().strokeBorder(SBColor.text.tertiary, lineWidth: 1.5).frame(width: 7, height: 7)
                }
                Text(title)
                    .font(SBFont.captionMedium)
                    .foregroundStyle(isRunning ? SBColor.text.secondary : SBColor.text.tertiary)
                    .lineLimit(1)
                if !compact && !isDemoMode {
                    Spacer(minLength: 0)
                    Image(systemName: autoRefreshEnabled ? "pause.fill" : "play.fill")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(SBColor.text.tertiary)
                }
            }
            .padding(.horizontal, SBSpace.s2_5)
            .frame(height: 28)
            .frame(maxWidth: compact ? nil : .infinity, alignment: .leading)
            .background(SBColor.bg.sunken, in: Capsule(style: .continuous))
            .overlay(Capsule(style: .continuous).strokeBorder(SBColor.border.hairline, lineWidth: 0.5))
            .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(onToggle == nil)
        .help(isDemoMode ? "演示模式仅展示示例数据，不读取真实系统" : (autoRefreshEnabled ? "点击暂停自动采样" : "点击恢复自动采样"))
        .accessibilityLabel("采样状态")
        .accessibilityValue(title)
    }
}

struct SidebarView: View {
    // 数据由 RootView 以「轻量镜像」传入，避免每 2 s 的进程发布驱动侧栏重算（QA D-01）。
    var isDemoMode: Bool = false
    var autoRefreshEnabled: Bool = true
    var refreshInterval: Double = 2
    var launchBadge: Int = 0
    var accessBadge: Int = 0
    var onToggleSampling: (() -> Void)? = nil
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.openSettings) private var openSettings
    @Namespace private var railNS
    @State private var settingsHover = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // 窗口标题栏已隐藏：侧栏顶部让出 28 pt，避开红黄绿交通灯。
            brandHeader.padding(.top, 28)
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(SBModuleGroup.all) { group in
                        groupHeader(group)
                        ForEach(group.modules) { module in
                            SidebarRailRow(module: module,
                                           isSelected: app.selection == module,
                                           badge: badge(for: module),
                                           railNS: railNS,
                                           action: {
                                               guard app.selection != module else { return }
                                               app.select(module)
                                           })
                        }
                    }
                }
                .padding(.horizontal, SBSpace.s2)
                .padding(.bottom, SBSpace.s3)
            }
            // 选中变化（点击 / ⌘1–8 / 命令面板 / 跨页跳转）统一由隐式动画驱动 Signal Rail 的 matchedGeometry 滑动；
            // 减少动态效果时按行独立 id + 无动画 → 纯淡入 / 瞬时高亮。
            .animation(reduceMotion ? nil : SBMotion.snappy, value: app.selection)
            Spacer(minLength: 0)
            bottomArea
        }
        .background {
            if reduceTransparency {
                SBColor.bg.sidebarFallback.ignoresSafeArea()
            }
        }
    }

    private var brandHeader: some View {
        HStack(spacing: SBSpace.s2) {
            SBPulseMark(size: 20)
            HStack(spacing: 0) {
                Text("Sys").foregroundStyle(SBColor.text.primary)
                Text("Box").foregroundStyle(SBColor.accent.text)
            }
            .font(.system(size: 15, weight: .semibold))
            .tracking(-0.2)
            Spacer(minLength: 0)
            Text(sbAppVersionText)
                .font(SBFont.overline)
                .foregroundStyle(SBColor.text.tertiary)
                .padding(.horizontal, 5)
                .frame(height: 16)
                .background(SBColor.bg.sunken, in: RoundedRectangle(cornerRadius: SBRadius.xs, style: .continuous))
        }
        .padding(.horizontal, SBSpace.s4)
        .frame(height: 44)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("SysBox，系统匣，\(sbAppVersionText)")
    }

    private func groupHeader(_ group: SBModuleGroup) -> some View {
        HStack(spacing: 6) {
            HStack(spacing: 2) {
                ForEach(0..<3, id: \.self) { _ in
                    Rectangle().fill(SBColor.text.tertiary.opacity(0.6)).frame(width: 1, height: 6)
                }
            }
            Text(group.title)
                .font(SBFont.overline)
                .textCase(.uppercase)
                .tracking(0.8)
                .foregroundStyle(SBColor.text.tertiary)
        }
        .padding(.horizontal, SBSpace.s2)
        .padding(.top, group.id == "monitor" ? SBSpace.s2 : SBSpace.s4)
        .padding(.bottom, SBSpace.s1)
        .accessibilityHidden(true)
    }

    private func badge(for module: SBModule) -> Int? {
        switch module {
        case .launch:
            return launchBadge > 0 ? launchBadge : nil
        case .access:
            return accessBadge > 0 ? accessBadge : nil
        default:
            return nil
        }
    }

    private var bottomArea: some View {
        VStack(spacing: SBSpace.s1_5) {
            SBSamplingCapsule(isDemoMode: isDemoMode, autoRefreshEnabled: autoRefreshEnabled, refreshInterval: refreshInterval, onToggle: onToggleSampling)
                .padding(.horizontal, SBSpace.s3)
            Button {
                openSettings()
            } label: {
                HStack(spacing: SBSpace.s2_5) {
                    Image(systemName: "gearshape")
                        .font(.system(size: 14, weight: .medium))
                        .frame(width: 18, height: 18)
                        .foregroundStyle(settingsHover ? SBColor.text.primary : SBColor.text.secondary)
                    Text("设置")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(settingsHover ? SBColor.text.primary : SBColor.text.secondary)
                    Spacer(minLength: 0)
                    Text("⌘,")
                        .font(SBFont.caption)
                        .foregroundStyle(SBColor.text.tertiary)
                }
                .padding(.horizontal, SBSpace.s2_5)
                .frame(height: 32)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(settingsHover ? SBColor.bg.hover : Color.clear,
                            in: RoundedRectangle(cornerRadius: SBRadius.md, style: .continuous))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { settingsHover = $0 }
            .animation(SBMotion.hoverOut, value: settingsHover)
            .padding(.horizontal, SBSpace.s2)
            .accessibilityLabel("设置")
            .accessibilityHint("打开设置窗口，快捷键 ⌘,")
        }
        .padding(.bottom, SBSpace.s3)
        .overlay(alignment: .top) {
            Rectangle().fill(SBColor.border.hairline.opacity(0.6)).frame(height: 1).padding(.horizontal, SBSpace.s3)
        }
    }
}

struct SidebarRailRow: View {
    let module: SBModule
    let isSelected: Bool
    let badge: Int?
    let railNS: Namespace.ID
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    @State private var hovering = false
    @FocusState private var focused: Bool

    var body: some View {
        Button(action: action) {
            HStack(spacing: SBSpace.s2_5) {
                rail
                Image(systemName: module.symbol)
                    .font(.system(size: 14, weight: isSelected ? .semibold : .medium))
                    .frame(width: 18, height: 18)
                    .foregroundStyle(isSelected ? SBColor.accent.text : (hovering ? SBColor.text.primary : SBColor.text.secondary))
                Text(module.title)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? SBColor.text.primary : (hovering ? SBColor.text.primary : SBColor.text.secondary))
                    .lineLimit(1)
                Spacer(minLength: SBSpace.s1)
                if let badge, badge > 0 {
                    Text("\(badge)")
                        .font(SBFont.monoBadge)
                        .foregroundStyle(SBColor.status.warning.text)
                        .padding(.horizontal, 6)
                        .frame(height: 18)
                        .background(SBColor.status.warning.bg, in: Capsule(style: .continuous))
                } else if hovering || focused {
                    Text(module.shortcut)
                        .font(SBFont.caption)
                        .foregroundStyle(SBColor.text.tertiary)
                        .transition(.opacity)
                }
            }
            .padding(.horizontal, SBSpace.s2_5)
            .frame(height: 32)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: SBRadius.md, style: .continuous)
                        .fill(SBColor.accent.selection(for: scheme))
                        .matchedGeometryEffect(id: reduceMotion ? "sel-\(module.rawValue)" : "selectionFill", in: railNS)
                } else if hovering {
                    RoundedRectangle(cornerRadius: SBRadius.md, style: .continuous)
                        .fill(SBColor.bg.hover)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: SBRadius.md, style: .continuous))
        }
        .buttonStyle(.plain)
        .focused($focused)
        .sbFocusRing(focused, radius: SBRadius.md)
        .onHover { inside in
            hovering = inside
        }
        .animation(reduceMotion ? nil : SBMotion.hoverOut, value: hovering)
        .accessibilityLabel(module.title)
        .accessibilityValue(isSelected ? "已选中" : "未选中")
        .accessibilityHint("切换到\(module.title)，快捷键 \(module.shortcut)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder private var rail: some View {
        if isSelected {
            Capsule(style: .continuous)
                .fill(SBColor.accent.text)
                .frame(width: 3, height: 18)
                .matchedGeometryEffect(id: reduceMotion ? "rail-\(module.rawValue)" : "signalRail", in: railNS)
        } else {
            Color.clear.frame(width: 3, height: 18)
        }
    }
}

// MARK: - 收起态：64 pt 图标 rail（PRD v0.7 §3.6 / R7）

/// 版本铭牌（展开态品牌头与 rail 底部共用）。
var sbAppVersionText: String {
    "v" + (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.6.0")
}

/// 收起态侧栏：64 pt 纯图标 rail。
/// 只有 8 个模块图标（tooltip 显示名称，选中态为 3 pt 左侧 accent 条 + 浅底）、
/// 顶部 28 pt 交通灯安全区与展开按钮、底部采样状态与设置入口；无文字、无分组标题。
struct SidebarRailView: View {
    var isDemoMode: Bool = false
    var autoRefreshEnabled: Bool = true
    var refreshInterval: Double = 2
    var launchBadge: Int = 0
    var accessBadge: Int = 0
    var onToggleSampling: (() -> Void)? = nil
    @Environment(AppModel.self) private var app
    @Environment(\.openSettings) private var openSettings

    private var isRunning: Bool {
        isDemoMode || (autoRefreshEnabled && refreshInterval > 0)
    }

    var body: some View {
        VStack(spacing: SBSpace.s1) {
            Color.clear.frame(height: 28)      // 交通灯安全区
            railButton(symbol: "sidebar.right", label: "展开侧栏", help: "展开侧栏（⌘⌥S）") {
                app.sidebarExpanded = true
            }
            .padding(.bottom, SBSpace.s1)

            ForEach(SBModule.allCases) { module in
                SidebarRailButton(module: module,
                                  isSelected: app.selection == module,
                                  badge: badge(for: module),
                                  action: {
                                      guard app.selection != module else { return }
                                      app.select(module)
                                  })
            }

            Spacer(minLength: 0)

            railButton(symbol: isRunning ? "pause.circle" : "play.circle",
                       label: "采样状态",
                       help: isDemoMode ? "演示模式 · 示例数据"
                             : (autoRefreshEnabled ? "采样中 · \(SBFormat.interval(refreshInterval))（点击暂停）" : "已暂停（点击恢复采样）"),
                       tint: isRunning ? SBColor.status.success.fill : SBColor.text.tertiary) {
                onToggleSampling?()
            }
            railButton(symbol: "gearshape", label: "设置", help: "打开设置（⌘,）") {
                openSettings()
            }
            Text(sbAppVersionText)
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(SBColor.text.tertiary)
                .padding(.bottom, SBSpace.s2)
        }
        .frame(maxHeight: .infinity)
        .padding(.top, 0)
        .accessibilityElement(children: .contain)
    }

    private func badge(for module: SBModule) -> Int? {
        switch module {
        case .launch: return launchBadge > 0 ? launchBadge : nil
        case .access: return accessBadge > 0 ? accessBadge : nil
        default: return nil
        }
    }

    /// rail 上的普通图标按钮（展开 / 采样 / 设置）：40×32，图标居中。
    private func railButton(symbol: String, label: String, help: String,
                            tint: Color = SBColor.text.secondary,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(tint)
                .frame(width: 40, height: 32)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(label)
    }
}

/// rail 模块按钮：选中态 = 3 pt 左侧 accent 条 + 浅底；badge 退化为右上角圆点。
struct SidebarRailButton: View {
    let module: SBModule
    let isSelected: Bool
    let badge: Int?
    let action: () -> Void

    @Environment(\.colorScheme) private var scheme
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: SBRadius.md, style: .continuous)
                    .fill(isSelected ? SBColor.accent.selection(for: scheme)
                          : (hovering ? SBColor.bg.hover : Color.clear))
                if isSelected {
                    Capsule(style: .continuous)
                        .fill(SBColor.accent.text)
                        .frame(width: 3, height: 18)
                        .padding(.leading, 2)
                }
                Image(systemName: module.symbol)
                    .font(.system(size: 15, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? SBColor.accent.text
                                     : (hovering ? SBColor.text.primary : SBColor.text.secondary))
                    .frame(maxWidth: .infinity, alignment: .center)
            }
            .frame(width: 40, height: 32)
            .overlay(alignment: .topTrailing) {
                if let badge, badge > 0 {
                    Circle()
                        .fill(SBColor.status.warning.fill)
                        .frame(width: 5, height: 5)
                        .padding(.top, 5)
                        .padding(.trailing, 4)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(module.title)
        .accessibilityLabel(module.title)
        .accessibilityValue(isSelected ? "已选中" : "未选中")
        .accessibilityHint("切换到\(module.title)，快捷键 \(module.shortcut)")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}
