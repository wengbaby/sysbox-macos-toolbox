// SBToast.swift — Toast 中心 / 宿主 / 视图（DESIGN-SYSTEM §6.9；MOTION-SPEC §4.8）
// 规则：最多 3 条；成功/信息 4 s，警告与带动作 8 s；错误不自动消失；hover 暂停计时；同 key 合并更新；不抢焦点。

import SwiftUI
import Observation
import AppKit

/// Toast 自动消失时长（文案与实现共用，避免再次漂移）。
enum SBToastTiming {
    static let success: TimeInterval = 4
    static let warning: TimeInterval = 8
}

enum SBToastKind {
    case success, info, warning, error

    var iconName: String {
        switch self {
        case .success: return "checkmark.circle.fill"
        case .info: return "info.circle.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .error: return "xmark.octagon.fill"
        }
    }
    var iconColor: Color {
        switch self {
        case .success: return SBColor.status.success.text
        case .info: return SBColor.status.info.text
        case .warning: return SBColor.status.warning.text
        case .error: return SBColor.status.danger.text
        }
    }
    var isUrgent: Bool { self == .error || self == .warning }
}

struct SBToastItem: Identifiable {
    let id: UUID
    var kind: SBToastKind
    var title: String
    var message: String?
    var actionTitle: String?
    var onAction: (() -> Void)?
    var duration: TimeInterval?
    var mergeKey: String?
}

@MainActor
@Observable
final class SBToastCenter {
    private(set) var toasts: [SBToastItem] = []
    /// 当前限时 Toast 的截止时间（供进度条读取）
    private(set) var deadlines: [UUID: Date] = [:]
    private(set) var totals: [UUID: TimeInterval] = [:]

    @ObservationIgnored private var tasks: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private(set) var remaining: [UUID: TimeInterval] = [:]

    /// 展示 Toast；返回 id。duration 为 nil 时按类型取默认值（错误 = 持久）。
    @discardableResult
    func show(kind: SBToastKind,
              title: String,
              message: String? = nil,
              actionTitle: String? = nil,
              onAction: (() -> Void)? = nil,
              duration: TimeInterval? = nil,
              mergeKey: String? = nil) -> UUID {
        let resolvedDuration: TimeInterval?
        if let duration { resolvedDuration = duration }
        else if kind == .error { resolvedDuration = nil }
        else if actionTitle != nil { resolvedDuration = SBToastTiming.warning }
        else if kind == .warning { resolvedDuration = SBToastTiming.warning }
        else { resolvedDuration = SBToastTiming.success }

        if let mergeKey, let idx = toasts.firstIndex(where: { $0.mergeKey == mergeKey }) {
            let id = toasts[idx].id
            tasks[id]?.cancel()
            let updated = SBToastItem(id: id, kind: kind, title: title, message: message, actionTitle: actionTitle,
                                      onAction: onAction, duration: resolvedDuration, mergeKey: mergeKey)
            withAnimation(SBMotion.reduceFade) { toasts[idx] = updated }
            schedule(id: id, duration: resolvedDuration)
            announce(updated)
            return id
        }

        let item = SBToastItem(id: UUID(), kind: kind, title: title, message: message, actionTitle: actionTitle,
                               onAction: onAction, duration: resolvedDuration, mergeKey: mergeKey)
        // 已满 3 条：最旧的立即退出
        while toasts.count >= 3, let oldest = toasts.first {
            tasks[oldest.id]?.cancel()
            tasks[oldest.id] = nil
            deadlines[oldest.id] = nil
            totals[oldest.id] = nil
            remaining[oldest.id] = nil
            toasts.removeAll { $0.id == oldest.id }
        }
        withAnimation(SBMotion.toastStack) {
            toasts.append(item)
        }
        schedule(id: item.id, duration: resolvedDuration)
        announce(item)
        return item.id
    }

    func dismiss(_ id: UUID) {
        tasks[id]?.cancel()
        tasks[id] = nil
        deadlines[id] = nil
        totals[id] = nil
        remaining[id] = nil
        withAnimation(SBMotion.toastOut) {
            toasts.removeAll { $0.id == id }
        }
    }

    func dismissAll() {
        for id in toasts.map(\.id) { tasks[id]?.cancel() }
        tasks.removeAll(); deadlines.removeAll(); totals.removeAll(); remaining.removeAll()
        withAnimation(SBMotion.toastOut) { toasts.removeAll() }
    }

    /// hover 进入：暂停自动消失，记录剩余时间。
    func pause(_ id: UUID) {
        guard let deadline = deadlines[id] else { return }
        let rem = max(0, deadline.timeIntervalSinceNow)
        remaining[id] = rem
        tasks[id]?.cancel()
        tasks[id] = nil
        deadlines[id] = nil
    }

    /// hover 离开：从剩余时间继续。
    func resume(_ id: UUID) {
        guard let item = toasts.first(where: { $0.id == id }), item.duration != nil else { return }
        guard let rem = remaining[id], deadlines[id] == nil else { return }
        remaining[id] = nil
        tasks[id]?.cancel()
        deadlines[id] = Date().addingTimeInterval(rem)
        tasks[id] = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(rem))
            guard !Task.isCancelled else { return }
            self?.dismiss(id)
        }
    }

    private func schedule(id: UUID, duration: TimeInterval?) {
        tasks[id]?.cancel()
        tasks[id] = nil
        deadlines[id] = nil
        totals[id] = nil
        remaining[id] = nil
        guard let duration, duration > 0 else { return }
        totals[id] = duration
        deadlines[id] = Date().addingTimeInterval(duration)
        tasks[id] = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(duration))
            guard !Task.isCancelled else { return }
            self?.dismiss(id)
        }
    }

    private func announce(_ item: SBToastItem) {
        let message = [item.title, item.message].compactMap { $0 }.joined(separator: "，")
        NSAccessibility.post(
            element: NSApp as Any,
            notification: .announcementRequested,
            userInfo: [
                .announcement: message,
                .priority: (item.kind.isUrgent ? NSAccessibilityPriorityLevel.high : .medium).rawValue
            ]
        )
    }
}

struct SBToastHost: View {
    @Environment(SBToastCenter.self) private var center
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .trailing, spacing: SBSpace.s2_5) {
            ForEach(center.toasts) { toast in
                SBToastView(toast: toast)
                    .transition(transition)
            }
        }
        .padding(SBSpace.s4)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        .allowsHitTesting(!center.toasts.isEmpty)
        .animation(reduceMotion ? SBMotion.reduceFade : SBMotion.toastStack, value: center.toasts.map(\.id))
    }

    private var transition: AnyTransition {
        if reduceMotion { return .opacity }
        return .asymmetric(
            insertion: .opacity
                .combined(with: .offset(x: 0, y: 16))
                .combined(with: .scale(scale: 0.96, anchor: .bottomTrailing)),
            removal: .opacity.combined(with: .offset(x: 0, y: 8))
        )
    }
}

struct SBToastView: View {
    let toast: SBToastItem
    @Environment(SBToastCenter.self) private var center
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var hovering = false

    var body: some View {
        HStack(alignment: .top, spacing: SBSpace.s2_5) {
            Image(systemName: toast.kind.iconName)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(toast.kind.iconColor)
                .frame(width: 18, height: 18)
            VStack(alignment: .leading, spacing: 2) {
                Text(toast.title)
                    .font(SBFont.bodyStrong)
                    .foregroundStyle(SBColor.text.primary)
                    .fixedSize(horizontal: false, vertical: true)
                if let message = toast.message, !message.isEmpty {
                    Text(message)
                        .font(SBFont.callout)
                        .foregroundStyle(SBColor.text.secondary)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: SBSpace.s2)
            if let actionTitle = toast.actionTitle {
                Button(actionTitle) {
                    toast.onAction?()
                    center.dismiss(toast.id)
                }
                .buttonStyle(.plain)
                .font(SBFont.button)
                .foregroundStyle(SBColor.accent.text)
                .accessibilityLabel(actionTitle)
            }
            Button {
                center.dismiss(toast.id)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(hovering ? SBColor.text.primary : SBColor.text.tertiary)
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("关闭通知")
        }
        .padding(.leading, 17)
        .padding(.trailing, 14)
        .padding(.vertical, SBSpace.s3)
        .frame(width: 340, alignment: .leading)
        .background {
            ZStack {
                if reduceTransparency {
                    RoundedRectangle(cornerRadius: SBRadius.lg, style: .continuous).fill(SBColor.bg.elevated)
                } else {
                    ZStack {
                        RoundedRectangle(cornerRadius: SBRadius.lg, style: .continuous).fill(.regularMaterial)
                        RoundedRectangle(cornerRadius: SBRadius.lg, style: .continuous).fill(SBColor.bg.elevated.opacity(0.86))
                    }
                }
                // 语义底色 4% 淡染，让绿 / 琥珀 / 红在余光里也能分辨。
                RoundedRectangle(cornerRadius: SBRadius.lg, style: .continuous)
                    .fill(toast.kind.iconColor.opacity(0.04))
            }
        }
        .overlay(RoundedRectangle(cornerRadius: SBRadius.lg, style: .continuous)
            .strokeBorder(SBColor.border.hairline, lineWidth: 1))
        .overlay(alignment: .leading) {
            // 3 pt 左侧语义条（成功 / 信息 / 警告 / 错误）
            Rectangle()
                .fill(toast.kind.iconColor)
                .frame(width: 3)
                .padding(.vertical, 6)
        }
        .sbShadow(SBShadow.l3(scheme))
        .overlay(alignment: .bottomLeading) {
            if toast.duration != nil {
                ToastProgressBar(toastID: toast.id)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: SBRadius.lg, style: .continuous))
        .onHover { inside in
            hovering = inside
            if inside { center.pause(toast.id) } else { center.resume(toast.id) }
        }
        .onDisappear { if hovering { center.resume(toast.id) } }
        .accessibilityElement(children: .contain)
    }
}

/// 带动作 Toast 底部 2 pt 线性进度条；hover 暂停时进度冻结。
private struct ToastProgressBar: View {
    let toastID: UUID
    @Environment(SBToastCenter.self) private var center

    var body: some View {
        // 只有倒计时在跑时才需要 10 Hz 刷新；悬停暂停（deadline == nil）画一帧静态进度即可，
        // 否则每条被悬停的 Toast 都会继续每秒重建 10 次视图（审计 P1）。
        if let deadline = center.deadlines[toastID] {
            TimelineView(.periodic(from: .now, by: 0.1)) { ctx in
                bar(fraction: fraction(remaining: max(0, deadline.timeIntervalSince(ctx.date))))
            }
            .frame(height: 2)
            .accessibilityHidden(true)
        } else {
            bar(fraction: fraction(remaining: center.remaining[toastID] ?? 0))
                .frame(height: 2)
                .accessibilityHidden(true)
        }
    }

    private func fraction(remaining: TimeInterval) -> Double {
        let total = center.totals[toastID] ?? 1
        return max(0, min(1, remaining / total))
    }

    private func bar(fraction: Double) -> some View {
        GeometryReader { geo in
            Rectangle()
                .fill(SBColor.accent.fill.opacity(0.4))
                .frame(width: geo.size.width * fraction, height: 2)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
