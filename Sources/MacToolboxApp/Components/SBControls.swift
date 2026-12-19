// Controls.swift — 分段控件 / Chip / 状态徽章 / 开关 / 输入框（DESIGN-SYSTEM §6.2–§6.8；MOTION-SPEC §4.5、§4.10）

import SwiftUI

// MARK: - 状态徽章（形状 + 颜色 + 文字）

enum SBStatusKind {
    case success, info, warning, danger, neutral, accent

    var text: Color {
        switch self {
        case .success: return SBColor.status.success.text
        case .info: return SBColor.status.info.text
        case .warning: return SBColor.status.warning.text
        case .danger: return SBColor.status.danger.text
        case .neutral: return SBColor.text.secondary
        case .accent: return SBColor.accent.text
        }
    }
    var bg: Color {
        switch self {
        case .success: return SBColor.status.success.bg
        case .info: return SBColor.status.info.bg
        case .warning: return SBColor.status.warning.bg
        case .danger: return SBColor.status.danger.bg
        case .neutral: return SBColor.bg.sunken
        case .accent: return SBColor.accent.selection(for: .light).opacity(0.6)
        }
    }
    var border: Color {
        switch self {
        case .success: return SBColor.status.success.border
        case .info: return SBColor.status.info.border
        case .warning: return SBColor.status.warning.border
        case .danger: return SBColor.status.danger.border
        case .neutral: return SBColor.border.hairline
        case .accent: return SBColor.accent.border
        }
    }
}

struct SBStatusBadge: View {
    let text: String
    var kind: SBStatusKind = .neutral
    var systemImage: String? = nil
    var compact: Bool = false

    var body: some View {
        HStack(spacing: 4) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: compact ? 9 : 10, weight: .semibold))
                    .frame(width: compact ? 10 : 11, height: compact ? 10 : 11)
            }
            Text(text)
                .font(SBFont.badge)
                .lineLimit(1)
        }
        .foregroundStyle(kind.text)
        .padding(.horizontal, compact ? 6 : 8)
        .frame(height: compact ? 18 : 22)
        .background(kind.bg, in: Capsule(style: .continuous))
        .overlay {
            Capsule(style: .continuous).strokeBorder(kind.border, lineWidth: kind == .neutral ? 0 : 1)
        }
        .accessibilityElement(children: .combine)
    }
}

/// 纯文字计数（无底）。
struct SBCountBadge: View {
    let count: Int
    var warning: Bool = false
    var body: some View {
        Text("\(count)")
            .font(SBFont.monoBadge)
            .foregroundStyle(warning ? SBColor.status.warning.text : SBColor.text.tertiary)
            .padding(.horizontal, warning ? 6 : 0)
            .frame(height: warning ? 18 : nil)
            .background(warning ? SBColor.status.warning.bg : Color.clear, in: Capsule(style: .continuous))
            .monospacedDigit()
    }
}

// MARK: - 分段控件

struct SBSegmentedOption<Value: Hashable>: Identifiable {
    let id: Value
    var title: String
    var systemImage: String? = nil
    var isEnabled: Bool = true
}

struct SBSegmentedTabs<Value: Hashable>: View {
    let options: [SBSegmentedOption<Value>]
    @Binding var selection: Value
    var fillWidth: Bool = false
    @Namespace private var segNS
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(options.enumerated()), id: \.element.id) { index, option in
                let isSelected = option.id == selection
                Button {
                    guard !isSelected, option.isEnabled else { return }
                    withAnimation(SBMotion.resolve(SBMotion.snappy, reduceMotion: reduceMotion)) {
                        selection = option.id
                    }
                } label: {
                    HStack(spacing: 4) {
                        if let symbol = option.systemImage {
                            Image(systemName: symbol).font(.system(size: 12, weight: .medium))
                        }
                        Text(option.title)
                            .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                    }
                    .foregroundStyle(isSelected ? SBColor.text.primary : (option.isEnabled ? SBColor.text.secondary : SBColor.text.disabled))
                    .padding(.horizontal, SBSpace.s3)
                    .frame(height: 26)
                    .frame(maxWidth: fillWidth ? .infinity : nil)
                    .background {
                        if isSelected {
                            RoundedRectangle(cornerRadius: SBRadius.sm, style: .continuous)
                                .fill(SBColor.bg.elevated)
                                .overlay(RoundedRectangle(cornerRadius: SBRadius.sm, style: .continuous)
                                    .strokeBorder(SBColor.border.hairline, lineWidth: 1))
                                .shadow(color: Color.black.opacity(0.06), radius: 2, x: 0, y: 1)
                                .matchedGeometryEffect(id: reduceMotion ? "seg-\(index)" : "segment", in: segNS)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!option.isEnabled)
                .accessibilityLabel(option.title)
                .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
                .help(option.isEnabled ? option.title : "\(option.title)（不可用）")
            }
        }
        .padding(2)
        .background(SBColor.bg.sunken, in: RoundedRectangle(cornerRadius: SBRadius.md, style: .continuous))
    }
}

// MARK: - Filter Chip

struct SBChip: View {
    let title: String
    var count: Int? = nil
    var systemImage: String? = nil
    var isSelected: Bool = false
    var tint: SBStatusKind? = nil
    var isEnabled: Bool = true
    var help: String? = nil
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if isSelected {
                    Image(systemName: "checkmark").font(.system(size: 9, weight: .bold))
                } else if let systemImage {
                    Image(systemName: systemImage).font(.system(size: 10, weight: .medium))
                }
                Text(title).font(.system(size: 12, weight: isSelected ? .semibold : .regular)).lineLimit(1)
                if let count {
                    Text("\(count)").font(SBFont.monoS).monospacedDigit().opacity(0.8)
                }
            }
            .foregroundStyle(isSelected ? SBColor.accent.text : (tint?.text ?? (hovering ? SBColor.text.primary : SBColor.text.secondary)))
            .padding(.horizontal, SBSpace.s2_5)
            .frame(height: 26)
            .background {
                Capsule(style: .continuous)
                    .fill(isSelected ? SBColor.accent.selection(for: scheme)
                          : (tint != nil ? tint!.bg.opacity(0.55) : (hovering ? SBColor.bg.hover : Color.clear)))
            }
            .overlay {
                Capsule(style: .continuous)
                    .strokeBorder(isSelected ? SBColor.accent.border : (tint != nil ? tint!.border : SBColor.border.control), lineWidth: 1)
            }
            .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.45)
        .onHover { hovering = $0 && isEnabled }
        .animation(SBMotion.hoverOut, value: hovering)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityLabel(count.map { "\(title)，\($0)" } ?? title)
        .help(help ?? "")
    }
}

// MARK: - 原生开关 + 一次性脉冲环；不乐观翻转（onChange 只上报目标值）

struct SBToggle: View {
    let title: String
    let isOn: Bool
    var help: String? = nil
    var isEnabled: Bool = true
    var showLabel: Bool = true
    let onChange: (Bool) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulse = false
    @State private var pulseTask: Task<Void, Never>?

    var body: some View {
        HStack(spacing: SBSpace.s3) {
            if showLabel {
                Text(title)
                    .font(SBFont.body)
                    .foregroundStyle(isEnabled ? SBColor.text.primary : SBColor.text.disabled)
                    .lineLimit(1)
            }
            Spacer(minLength: SBSpace.s2)
            Toggle("", isOn: Binding(get: { isOn }, set: { newValue in
                guard newValue != isOn else { return }
                onChange(newValue)
            }))
            .labelsHidden()
            .toggleStyle(.switch)
            .tint(SBColor.accent.switchTint)
            .disabled(!isEnabled)
            .opacity(isEnabled ? 1 : 0.45)
            .overlay {
                if !reduceMotion && pulse {
                    Capsule(style: .continuous)
                        .stroke(SBColor.accent.fill.opacity(0.45), lineWidth: 3)
                        .scaleEffect(pulse ? 1.16 : 1.0)
                        .opacity(pulse ? 0 : 1)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .fixedSize()
            .accessibilityLabel(title)
            .accessibilityValue(isOn ? "开" : "关")
        }
        .frame(minHeight: 30)
        .help(help ?? "")
        .onChange(of: isOn) { _, _ in
            guard !reduceMotion else { return }
            pulseTask?.cancel()
            withAnimation(nil) { pulse = true }
            withAnimation(SBMotion.pulse) { pulse.toggle() }
            pulseTask = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(360))
                guard !Task.isCancelled else { return }
                var t = Transaction(); t.disablesAnimations = true
                withTransaction(t) { pulse = false }
            }
        }
        .onDisappear { pulseTask?.cancel() }
    }
}

// MARK: - 复选框

struct SBCheckbox: View {
    let title: String
    let isOn: Bool
    var help: String? = nil
    var isEnabled: Bool = true
    /// 表格里的复选框只画方框；`title` 仍作为无障碍标签。
    var showLabel: Bool = true
    let onChange: (Bool) -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Button {
            guard isEnabled else { return }
            onChange(!isOn)
        } label: {
            HStack(spacing: SBSpace.s2) {
                ZStack {
                    RoundedRectangle(cornerRadius: SBRadius.xs, style: .continuous)
                        .fill(isOn ? SBColor.accent.fill : SBColor.bg.sunken)
                    RoundedRectangle(cornerRadius: SBRadius.xs, style: .continuous)
                        .strokeBorder(isOn ? SBColor.accent.fill : SBColor.border.control, lineWidth: 1)
                    if isOn {
                        Image(systemName: "checkmark")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(SBColor.text.onAccent)
                    }
                }
                .frame(width: 16, height: 16)
                if showLabel {
                    Text(title)
                        .font(SBFont.body)
                        .foregroundStyle(isEnabled ? SBColor.text.primary : SBColor.text.disabled)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .accessibilityLabel(title)
        .accessibilityValue(isOn ? "已勾选" : "未勾选")
        .accessibilityAddTraits(.isButton)
        .help(help ?? "")
    }
}

// MARK: - 输入框

struct SBTextField: View {
    let label: String?
    let placeholder: String
    @Binding var text: String
    var mono: Bool = false
    var error: String? = nil
    var help: String? = nil
    var isEnabled: Bool = true
    var width: CGFloat? = nil
    var onSubmit: (() -> Void)? = nil

    @FocusState private var focused: Bool
    @Environment(\.colorSchemeContrast) private var contrast

    init(_ label: String? = nil, placeholder: String = "", text: Binding<String>, mono: Bool = false, error: String? = nil, help: String? = nil, isEnabled: Bool = true, width: CGFloat? = nil, onSubmit: (() -> Void)? = nil) {
        self.label = label
        self.placeholder = placeholder
        self._text = text
        self.mono = mono
        self.error = error
        self.help = help
        self.isEnabled = isEnabled
        self.width = width
        self.onSubmit = onSubmit
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let label {
                Text(label).font(SBFont.caption).foregroundStyle(SBColor.text.secondary)
            }
            TextField(placeholder, text: $text)
                .textFieldStyle(.plain)
                .font(mono ? SBFont.monoM : SBFont.body)
                .foregroundStyle(isEnabled ? SBColor.text.primary : SBColor.text.disabled)
                .focused($focused)
                .onSubmit { onSubmit?() }
                .padding(.horizontal, SBSpace.s2_5)
                .frame(height: 30)
                .frame(width: width)
                .background(SBColor.bg.sunken, in: RoundedRectangle(cornerRadius: SBRadius.md, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: SBRadius.md, style: .continuous)
                        .strokeBorder(fieldBorder, lineWidth: (error != nil || focused) ? 1.5 : (contrast == .increased ? 1.5 : 1))
                }
                .sbFocusRing(focused && error == nil)
                .disabled(!isEnabled)
                .opacity(isEnabled ? 1 : 0.55)
            if let error, !error.isEmpty {
                Label(error, systemImage: "exclamationmark.circle.fill")
                    .font(SBFont.caption)
                    .foregroundStyle(SBColor.status.danger.text)
                    .lineLimit(2)
            }
        }
        .help(help ?? "")
        .accessibilityLabel(label ?? placeholder)
    }

    private var fieldBorder: Color {
        if let error, !error.isEmpty { return SBColor.status.danger.fill }
        if focused { return SBColor.accent.fill }
        return SBColor.border.control
    }
}

struct SBSecureField: View {
    let label: String?
    let placeholder: String
    @Binding var text: String
    var error: String? = nil
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let label {
                Text(label).font(SBFont.caption).foregroundStyle(SBColor.text.secondary)
            }
            SecureField(placeholder, text: $text)
                .textFieldStyle(.plain)
                .font(SBFont.body)
                .foregroundStyle(SBColor.text.primary)
                .focused($focused)
                .padding(.horizontal, SBSpace.s2_5)
                .frame(height: 30)
                .background(SBColor.bg.sunken, in: RoundedRectangle(cornerRadius: SBRadius.md, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: SBRadius.md, style: .continuous)
                        .strokeBorder(error != nil ? SBColor.status.danger.fill : (focused ? SBColor.accent.fill : SBColor.border.control), lineWidth: (error != nil || focused) ? 1.5 : 1)
                }
            if let error, !error.isEmpty {
                Label(error, systemImage: "exclamationmark.circle.fill")
                    .font(SBFont.caption).foregroundStyle(SBColor.status.danger.text)
            }
        }
        .accessibilityLabel(label ?? placeholder)
    }
}

/// 页内搜索框（⌘F 聚焦；带清除按钮）。
struct SBSearchField: View {
    let placeholder: String
    @Binding var text: String
    var width: CGFloat? = nil
    var focusTrigger: Bool = false
    var onFocusConsumed: (() -> Void)? = nil
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: SBSpace.s1_5) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(SBColor.text.tertiary)
            TextField(placeholder, text: $text)
                .textFieldStyle(.plain)
                .font(SBFont.body)
                .foregroundStyle(SBColor.text.primary)
                .focused($focused)
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(SBColor.text.tertiary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("清除搜索")
            }
        }
        .padding(.horizontal, SBSpace.s2_5)
        .frame(height: 30)
        .frame(width: width)
        .background(SBColor.bg.sunken, in: RoundedRectangle(cornerRadius: SBRadius.md, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: SBRadius.md, style: .continuous)
                .strokeBorder(focused ? SBColor.accent.fill : SBColor.border.control, lineWidth: focused ? 1.5 : 1)
        }
        .sbFocusRing(focused)
        .onAppear {
            if focusTrigger {
                DispatchQueue.main.async { focused = true; onFocusConsumed?() }
            }
        }
        .onChange(of: focusTrigger) { _, newValue in
            if newValue {
                focused = true
                onFocusConsumed?()
            }
        }
    }
}

extension SBCheckbox {
    /// 便捷：直接绑定 Binding<Bool>（仍走 onChange 上报，不改变外观逻辑）。
    init(title: String, isOn: Binding<Bool>, help: String? = nil, isEnabled: Bool = true) {
        self.init(title: title, isOn: isOn.wrappedValue, help: help, isEnabled: isEnabled, onChange: { isOn.wrappedValue = $0 })
    }
}
