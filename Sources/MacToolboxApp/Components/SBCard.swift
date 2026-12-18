// Cards.swift — 卡片容器与可交互卡片（DESIGN-SYSTEM §6.3；评审修订：hover 以描边/底色光学反馈为主，避免整卡缩放）

import SwiftUI

/// 标题区：Overline 通道编号 + 可选 Section 标题 + 右侧动作。
struct SBCardHeader<Trailing: View>: View {
    let overline: String?
    let title: String?
    @ViewBuilder var trailing: () -> Trailing

    init(overline: String? = nil, title: String? = nil, @ViewBuilder trailing: @escaping () -> Trailing) {
        self.overline = overline
        self.title = title
        self.trailing = trailing
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: SBSpace.s2) {
            VStack(alignment: .leading, spacing: 4) {
                if let overline {
                    SBOverlineText(text: overline)
                }
                if let title {
                    Text(title).font(SBFont.section).foregroundStyle(SBColor.text.primary).lineLimit(1)
                }
            }
            Spacer(minLength: SBSpace.s2)
            trailing()
        }
    }
}

extension SBCardHeader where Trailing == EmptyView {
    init(overline: String? = nil, title: String? = nil) {
        self.init(overline: overline, title: title) { EmptyView() }
    }
}

/// 内容卡片：surface 实色 + radius 12 + hairline + E1；不叠材质，不做悬停抬升。
struct SBCard<Content: View>: View {
    var overline: String? = nil
    var title: String? = nil
    var padding: CGFloat = SBSpace.s4
    var spacing: CGFloat = SBSpace.s3
    var fillsHeight: Bool = false
    @ViewBuilder var content: () -> Content

    init(overline: String? = nil,
         title: String? = nil,
         padding: CGFloat = SBSpace.s4,
         spacing: CGFloat = SBSpace.s3,
         fillsHeight: Bool = false,
         @ViewBuilder content: @escaping () -> Content) {
        self.overline = overline
        self.title = title
        self.padding = padding
        self.spacing = spacing
        self.fillsHeight = fillsHeight
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            if overline != nil || title != nil {
                SBCardHeader(overline: overline, title: title)
            }
            content()
        }
        .frame(maxWidth: .infinity, maxHeight: fillsHeight ? .infinity : nil, alignment: .topLeading)
        .sbCardSurface(padding: padding)
    }
}

/// 内嵌分组块（Well）：bg.sunken，radius 8，内边距 12，无阴影。
struct SBWell<Content: View>: View {
    var padding: CGFloat = SBSpace.s3
    var radius: CGFloat = SBRadius.md
    @ViewBuilder var content: () -> Content
    var body: some View {
        content()
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(SBColor.bg.sunken, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(SBColor.border.hairline, lineWidth: 0.5)
            }
    }
}

/// 可交互卡片光学反馈（无缩放、无位移）：hover 时描边切 accent.border、底色叠一阶琥珀、E2 阴影。
/// 同一时刻指针只会悬停一张卡，因此最多一张处于 E2。
struct SBInteractiveCardModifier: ViewModifier {
    var radius: CGFloat = SBRadius.lg
    var selected: Bool = false
    var enabled: Bool = true
    var showsGlow: Bool = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var hovering = false

    func body(content: Content) -> some View {
        let active = hovering && enabled
        content
            .background {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(SBColor.bg.surface)
                if selected {
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .fill(SBColor.accent.selection(for: scheme))
                }
                if active && !selected {
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .fill(SBColor.accent.tintBg)
                }
            }
            .overlay {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(borderColor(active: active), lineWidth: (contrast == .increased || selected) ? 1.5 : 1)
            }
            .shadow(color: shadowColor(active: active), radius: active ? (scheme == .dark ? 18 : 14) : 3, x: 0, y: active ? (scheme == .dark ? 8 : 6) : 1)
            .shadow(color: (active && showsGlow && contrast != .increased) ? SBColor.accent.glow(for: scheme) : .clear,
                    radius: 18, x: 0, y: 0)
            .contentShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .onHover { inside in hovering = inside }
            .animation(reduceMotion ? nil : (hovering ? SBMotion.hover : SBMotion.hoverOut), value: hovering)
    }

    private func borderColor(active: Bool) -> Color {
        if active { return SBColor.accent.border }
        if selected { return SBColor.accent.border }
        return SBColor.border.hairline
    }

    private func shadowColor(active: Bool) -> Color {
        if scheme == .dark { return Color.black.opacity(active ? 0.45 : 0.28) }
        return Color(sbHex: 0x1A1C1E, opacity: active ? 0.09 : 0.05)
    }
}

extension View {
    /// 仅用于可点击卡片（动作卡 / 方案卡 / 接口卡 / AP 行卡）。静态数据卡不加此修饰。
    func sbInteractiveCard(radius: CGFloat = SBRadius.lg, selected: Bool = false, enabled: Bool = true, showsGlow: Bool = true) -> some View {
        modifier(SBInteractiveCardModifier(radius: radius, selected: selected, enabled: enabled, showsGlow: showsGlow))
    }
}

/// 静态卡片（数据卡）：hover 仅描边加深（border.strong），不缩放、不上移、不发光。
struct SBStaticCardHoverModifier: ViewModifier {
    var radius: CGFloat = SBRadius.lg
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false

    func body(content: Content) -> some View {
        content
            .background(SBColor.bg.surface, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(hovering ? SBColor.border.strong : SBColor.border.hairline,
                                  lineWidth: contrast == .increased ? 1.5 : 1)
            }
            .sbShadow(SBShadow.l1(scheme))
            .contentShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .onHover { inside in hovering = inside }
            .animation(reduceMotion ? nil : SBMotion.hoverOut, value: hovering)
    }
}

extension View {
    func sbStaticCardHover(radius: CGFloat = SBRadius.lg) -> some View {
        modifier(SBStaticCardHoverModifier(radius: radius))
    }
}

/// 内嵌分割线（左右缩进可选）。
struct SBDivider: View {
    var inset: CGFloat = 0
    var body: some View {
        Rectangle().fill(SBColor.border.hairline).frame(height: 1).padding(.horizontal, inset)
    }
}
