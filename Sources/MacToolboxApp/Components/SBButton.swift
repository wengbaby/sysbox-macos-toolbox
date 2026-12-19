// Buttons.swift — 按钮组件（DESIGN-SYSTEM §6.1 / MOTION-SPEC §4.4）

import SwiftUI

enum SBButtonKind {
    case primary, secondary, ghost, destructive, destructiveGhost, link
}

enum SBButtonSize {
    case small, regular, large

    var height: CGFloat {
        switch self { case .small: return 28; case .regular: return 32; case .large: return 36 }
    }
    var hPadding: CGFloat {
        switch self { case .small: return 10; case .regular: return 14; case .large: return 16 }
    }
    var font: Font {
        switch self { case .small: return SBFont.button; case .regular: return SBFont.button; case .large: return SBFont.buttonStrong }
    }
}

struct SBButtonStyle: ButtonStyle {
    var kind: SBButtonKind = .primary
    var size: SBButtonSize = .regular
    var iconOnly: Bool = false
    var fillWidth: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        SBButtonStyleBody(configuration: configuration, kind: kind, size: size, iconOnly: iconOnly, fillWidth: fillWidth)
    }
}

private struct SBButtonStyleBody: View {
    let configuration: ButtonStyleConfiguration
    let kind: SBButtonKind
    let size: SBButtonSize
    let iconOnly: Bool
    let fillWidth: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var hovering = false

    var body: some View {
        configuration.label
            .font(size.font)
            .foregroundStyle(foreground)
            .lineLimit(1)
            .padding(.horizontal, iconOnly ? 0 : (kind == .ghost ? 8 : size.hPadding))
            .frame(minWidth: iconOnly ? 28 : nil, minHeight: iconOnly ? 28 : size.height)
            .frame(maxWidth: fillWidth ? .infinity : nil)
            .background { backgroundView }
            .overlay { strokeView }
            .contentShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .opacity(isEnabled ? (isLoadingLike ? 1 : 1) : (kind == .primary || kind == .destructive ? 0.45 : 0.45))
            .scaleEffect(pressScale, anchor: .center)
            .animation(reduceMotion ? SBMotion.reduceFade
                                    : (configuration.isPressed ? .easeOut(duration: SBMotion.Duration.micro) : SBMotion.press),
                       value: configuration.isPressed)
            .onHover { inside in
                hovering = inside && isEnabled
            }
            .animation(reduceMotion ? nil : SBMotion.hoverOut, value: hovering)
            .accessibilityAddTraits(.isButton)
    }

    private var isLoadingLike: Bool { !isEnabled }

    private var cornerRadius: CGFloat { kind == .link ? 4 : SBRadius.md }

    private var pressScale: CGFloat {
        guard configuration.isPressed, isEnabled, !reduceMotion, kind != .link else { return 1 }
        return iconOnly ? 0.94 : 0.97
    }

    private var foreground: Color {
        switch kind {
        case .primary: return SBColor.text.onAccent
        case .secondary, .ghost: return (hovering || configuration.isPressed) ? SBColor.text.primary : SBColor.text.secondary
        case .destructive: return SBColor.text.inverse
        case .destructiveGhost: return SBColor.status.danger.text
        case .link: return SBColor.accent.text
        }
    }

    @ViewBuilder private var backgroundView: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        switch kind {
        case .primary:
            shape.fill(configuration.isPressed ? SBColor.accent.pressed
                                               : (hovering ? SBColor.accent.hover : SBColor.accent.fill))
        case .secondary:
            shape.fill(configuration.isPressed ? SBColor.bg.pressed
                                               : (hovering ? SBColor.bg.hover : SBColor.bg.surface))
        case .ghost, .link:
            shape.fill(configuration.isPressed ? SBColor.bg.pressed
                                               : (hovering ? SBColor.bg.hover : Color.clear))
        case .destructive:
            ZStack {
                shape.fill(SBColor.status.danger.fill)
                shape.fill(Color.black.opacity(configuration.isPressed ? 0.14 : (hovering ? 0.06 : 0)))
            }
        case .destructiveGhost:
            shape.fill(configuration.isPressed ? SBColor.status.danger.bg
                                               : (hovering ? SBColor.status.danger.bg.opacity(0.6) : Color.clear))
        }
    }

    @ViewBuilder private var strokeView: some View {
        if kind == .secondary {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(SBColor.border.control, lineWidth: contrast == .increased ? 1.5 : 1)
        }
    }
}

/// 带文字 / 图标 / 加载态的语义按钮。用于独立动作；开关、输入框、列表行不使用 press 缩放。
struct SBButton: View {
    let title: String
    var systemImage: String? = nil
    var kind: SBButtonKind = .primary
    var size: SBButtonSize = .regular
    var isLoading: Bool = false
    var isEnabled: Bool = true
    var help: String? = nil
    var fillWidth: Bool = false
    let action: () -> Void

    var body: some View {
        Button {
            action()
        } label: {
            HStack(spacing: SBSpace.s1_5) {
                if isLoading {
                    ProgressView().controlSize(.small).scaleEffect(0.62).frame(width: 14, height: 14)
                } else if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: 13, weight: .medium))
                        .frame(width: 14, height: 14)
                }
                Text(title)
            }
        }
        .buttonStyle(SBButtonStyle(kind: kind, size: size, iconOnly: false, fillWidth: fillWidth))
        .disabled(!isEnabled || isLoading)
        .help(help ?? "")
        .accessibilityLabel(title)
    }
}

/// 28×28 图标按钮（必须带 accessibilityLabel 与 help）。
struct SBIconButton: View {
    let systemImage: String
    let label: String
    var size: SBButtonSize = .small
    var help: String? = nil
    var isEnabled: Bool = true
    var tint: Color? = nil
    let action: () -> Void
    @State private var hovering = false
    @FocusState private var focused: Bool

    var body: some View {
        Button {
            action()
        } label: {
            Image(systemName: systemImage)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(tint ?? ((hovering ? SBColor.text.primary : SBColor.text.secondary)))
                .frame(width: 28, height: 28)
                .background(hovering ? SBColor.bg.hover : Color.clear,
                            in: RoundedRectangle(cornerRadius: SBRadius.sm, style: .continuous))
        }
        .buttonStyle(SBButtonStyle(kind: .ghost, size: .small, iconOnly: true))
        .disabled(!isEnabled)
        .focused($focused)
        .sbFocusRing(focused && isEnabled, radius: SBRadius.sm)
        .onHover { hovering = $0 && isEnabled }
        .help(help ?? label)
        .accessibilityLabel(label)
    }
}

/// 行内文字链接（accent.text；hover 下划线）。
struct SBLinkButton: View {
    let title: String
    var systemImage: String? = nil
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(title)
                if let systemImage {
                    Image(systemName: systemImage).font(.system(size: 10, weight: .semibold))
                }
            }
            .font(SBFont.callout.weight(.medium))
            .foregroundStyle(SBColor.accent.text)
            .underline(hovering)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityLabel(title)
    }
}
