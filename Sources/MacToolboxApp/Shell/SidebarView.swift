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

/// 采样状态胶囊（侧栏底部 / 工具栏 / 菜单栏面板共用）。
struct SBSamplingCapsule: View {
    @EnvironmentObject private var store: ToolboxStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.sbWindowActive) private var windowActive
    var breathes: Bool = false
    var compact: Bool = false

    private var isRunning: Bool {
        store.isDemoMode || (store.settings.autoRefreshEnabled && store.settings.refreshInterval > 0)
    }

    private var title: String {
        if store.isDemoMode { return "演示 · 示例数据" }
        if !store.settings.autoRefreshEnabled { return "已暂停" }
        let interval = store.settings.refreshInterval
        let text = interval == interval.rounded() ? "\(Int(interval))s" : String(format: "%.1fs", interval)
        return "采样中 · \(text)"
    }

    var body: some View {
        Button {
            guard !store.isDemoMode else { return }
            store.settingsStore.update { $0.autoRefreshEnabled.toggle() }
        } label: {
            HStack(spacing: SBSpace.s2) {
                if isRunning {
                    breathingDot
                } else {
                    Circle().strokeBorder(SBColor.text.tertiary, lineWidth: 1.5).frame(width: 7, height: 7)
                }
                Text(title)
                    .font(SBFont.captionMedium)
                    .foregroundStyle(isRunning ? SBColor.text.secondary : SBColor.text.tertiary)
                    .lineLimit(1)
                if !compact && !store.isDemoMode {
                    Spacer(minLength: 0)
                    Image(systemName: store.settings.autoRefreshEnabled ? "pause.fill" : "play.fill")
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
        .help(store.isDemoMode ? "演示模式仅展示示例数据，不读取真实系统" : (store.settings.autoRefreshEnabled ? "点击暂停自动采样" : "点击恢复自动采样"))
        .accessibilityLabel("采样状态")
        .accessibilityValue(title)
    }

    @ViewBuilder private var breathingDot: some View {
        if breathes && !reduceMotion && windowActive {
            // PhaseAnimator 自身在阶段间循环；动画闭包只给单程 easeInOut（不可再套 repeatForever，否则永不收束会持续重绘）。
            PhaseAnimator([false, true]) { phase in
                Circle().fill(SBColor.status.success.fill).frame(width: 7, height: 7).opacity(phase ? 0.45 : 1.0)
            } animation: { _ in
                Animation.easeInOut(duration: 1.6)
            }
        } else {
            Circle().fill(SBColor.status.success.fill).frame(width: 7, height: 7)
        }
    }
}

struct SidebarView: View {
    @EnvironmentObject private var store: ToolboxStore
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.openSettings) private var openSettings
    @Namespace private var railNS
    @State private var settingsHover = false

    private var versionText: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.5.0"
        return "v\(v)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            brandHeader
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
            Text(versionText)
                .font(SBFont.overline)
                .foregroundStyle(SBColor.text.tertiary)
                .padding(.horizontal, 5)
                .frame(height: 16)
                .background(SBColor.bg.sunken, in: RoundedRectangle(cornerRadius: SBRadius.xs, style: .continuous))
        }
        .padding(.horizontal, SBSpace.s4)
        .frame(height: 44)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("SysBox，系统匣，\(versionText)")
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
            let orphaned = store.launchItems.filter { $0.isOrphaned }.count
            return orphaned > 0 ? orphaned : nil
        case .access:
            let needsLocation = store.permissions.locationAuthorization != .authorized && store.permissions.locationAuthorization != .unknown
            let needsFDA = store.permissions.fullDiskAccess != .likelyGranted
            return (needsLocation || needsFDA) ? 1 : nil
        default:
            return nil
        }
    }

    private var bottomArea: some View {
        VStack(spacing: SBSpace.s1_5) {
            SBSamplingCapsule()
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
