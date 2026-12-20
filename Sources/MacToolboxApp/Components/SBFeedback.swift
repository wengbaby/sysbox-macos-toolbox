// Feedback.swift — 内联横幅 / 空状态 / 骨架屏（DESIGN-SYSTEM §6.11–§6.14）

import SwiftUI

// MARK: - 内联横幅

struct SBInlineBanner<Actions: View>: View {
    let kind: SBStatusKind
    let title: String
    var message: String? = nil
    @ViewBuilder var actions: () -> Actions

    init(kind: SBStatusKind, title: String, message: String? = nil, @ViewBuilder actions: @escaping () -> Actions) {
        self.kind = kind
        self.title = title
        self.message = message
        self.actions = actions
    }

    var body: some View {
        HStack(alignment: .top, spacing: SBSpace.s2_5) {
            Image(systemName: iconName)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(kind.text)
                .frame(width: 18, height: 18)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(SBFont.bodyStrong)
                    .foregroundStyle(kind.text)
                    .fixedSize(horizontal: false, vertical: true)
                if let message, !message.isEmpty {
                    Text(message)
                        .font(SBFont.callout)
                        .foregroundStyle(SBColor.text.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
            }
            Spacer(minLength: SBSpace.s2)
            HStack(spacing: SBSpace.s2) { actions() }
                .fixedSize()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, SBSpace.s2_5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(kind.bg.opacity(0.92), in: RoundedRectangle(cornerRadius: SBRadius.lg, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: SBRadius.lg, style: .continuous)
                .strokeBorder(kind.border, lineWidth: 1)
        }
        .accessibilityElement(children: .contain)
    }

    private var iconName: String {
        switch kind {
        case .success: return "checkmark.circle.fill"
        case .info, .neutral: return "info.circle.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .danger: return "xmark.octagon.fill"
        case .accent: return "lock.shield.fill"
        }
    }
}

extension SBInlineBanner where Actions == EmptyView {
    init(kind: SBStatusKind, title: String, message: String? = nil) {
        self.init(kind: kind, title: title, message: message) { EmptyView() }
    }
}

// MARK: - 空状态（线稿 + 点阵）

enum SBEmptyKind {
    case noData, noResults, permission, hardware, failure
}

struct SBEmptyIllustration: View {
    let kind: SBEmptyKind
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false

    var body: some View {
        ZStack {
            DotGridBackground()
                .frame(width: 96, height: 72)
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(SBColor.text.tertiary.opacity(0.75), style: StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                .frame(width: 80, height: 56)
            Image(systemName: symbol)
                .font(.system(size: 24, weight: .regular))
                .foregroundStyle(kind == .permission ? SBColor.status.warning.text : SBColor.text.tertiary)
            Circle()
                .fill(SBColor.accent.fill)
                .frame(width: 6, height: 6)
                .offset(x: 30, y: -18)
                .opacity(appeared ? 1 : 0)
        }
        .accessibilityHidden(true)
        .onAppear {
            if reduceMotion { appeared = true }
            else { withAnimation(SBMotion.reduceFade.delay(0.08)) { appeared = true } }
        }
    }

    private var symbol: String {
        switch kind {
        case .noData: return "waveform.path"
        case .noResults: return "magnifyingglass"
        case .permission: return "lock.shield"
        case .hardware: return "desktopcomputer"
        case .failure: return "exclamationmark.triangle"
        }
    }
}

struct DotGridBackground: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        Canvas { context, size in
            let spacing: CGFloat = 8
            let color = scheme == .dark ? Color(sbHex: 0xF2F0EA, opacity: 0.06) : Color(sbHex: 0x191B1D, opacity: 0.08)
            var y: CGFloat = 4
            while y < size.height {
                var x: CGFloat = 4
                while x < size.width {
                    context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 1.4, height: 1.4)), with: .color(color))
                    x += spacing
                }
                y += spacing
            }
        }
    }
}

struct SBEmptyState: View {
    let kind: SBEmptyKind
    let title: String
    let message: String
    var primaryTitle: String? = nil
    var primaryImage: String? = nil
    var primaryAction: (() -> Void)? = nil
    var secondaryTitle: String? = nil
    var secondaryAction: (() -> Void)? = nil
    var maxMessageWidth: CGFloat = 340

    var body: some View {
        VStack(spacing: 0) {
            SBEmptyIllustration(kind: kind)
            Text(title)
                .font(SBFont.section)
                .foregroundStyle(SBColor.text.primary)
                .multilineTextAlignment(.center)
                .padding(.top, SBSpace.s4)
            Text(message)
                .font(SBFont.callout)
                .foregroundStyle(SBColor.text.secondary)
                .multilineTextAlignment(.center)
                .lineSpacing(2)
                .frame(maxWidth: maxMessageWidth)
                .padding(.top, SBSpace.s1_5)
                .fixedSize(horizontal: false, vertical: true)
            if let primaryTitle, let primaryAction {
                SBButton(title: primaryTitle, systemImage: primaryImage, kind: .secondary, size: .regular, action: primaryAction)
                    .padding(.top, SBSpace.s4)
            }
            if let secondaryTitle, let secondaryAction {
                SBLinkButton(title: secondaryTitle, action: secondaryAction)
                    .padding(.top, SBSpace.s2)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, SBSpace.s8)
        .padding(.horizontal, SBSpace.s6)
    }
}

// MARK: - 骨架屏

struct SBSkeletonBlock: View {
    var height: CGFloat = 16
    var cornerRadius: CGFloat = 6
    var width: CGFloat? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.sbWindowActive) private var windowActive
    @State private var phase: CGFloat = -1

    var body: some View {
        GeometryReader { geo in
            let w = width ?? geo.size.width
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).fill(SBColor.bg.sunken)
                if !reduceMotion && windowActive {
                    LinearGradient(colors: [.clear, SBColor.bg.surface.opacity(0.6), .clear],
                                   startPoint: .leading, endPoint: .trailing)
                        .frame(width: max(40, w * 0.45))
                        .offset(x: phase * w)
                }
            }
            .frame(width: w, height: height)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        }
        .frame(width: width, height: height)
        .onAppear { restartShimmerIfNeeded() }
        .onChange(of: windowActive) { _, _ in restartShimmerIfNeeded() }
        .onChange(of: reduceMotion) { _, _ in restartShimmerIfNeeded() }
        .accessibilityHidden(true)
    }

    /// 只在「窗口活跃 + 允许动效」时跑微光：窗口被遮挡 / App 隐藏时不再驱动动画（审计 P1）。
    private func restartShimmerIfNeeded() {
        guard !reduceMotion, windowActive else { return }
        phase = -0.5
        withAnimation(SBMotion.shimmer) { phase = 1.1 }
    }
}

struct SBMetricCardSkeleton: View {
    var body: some View {
        VStack(alignment: .leading, spacing: SBSpace.s3) {
            SBSkeletonBlock(height: 10, width: 64)
            SBSkeletonBlock(height: 34, width: 140)
            SBSkeletonBlock(height: 28)
            SBSkeletonBlock(height: 10, width: 120)
        }
        .padding(SBSpace.s5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(SBColor.bg.surface, in: RoundedRectangle(cornerRadius: SBRadius.lg, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: SBRadius.lg, style: .continuous).strokeBorder(SBColor.border.hairline, lineWidth: 1))
    }
}
