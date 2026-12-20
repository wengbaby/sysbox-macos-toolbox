// SBPageHeader.swift — 内容区自定义 52 pt 页头 + 滚动探测（UI-REDESIGN §1）
//
// 背景：macOS 26 会给 NSToolbar 的 principal 项自动注入 Liquid Glass 胶囊、动态高光，
// 滚动时还会出现与标题脱节的随机横线。这里彻底移除 SwiftUI `.toolbar`，改由内容区自绘页头：
// 左标题（+ 上下文徽章）、右搜索/刷新/权限；默认无横线，仅在内容区滚动离开顶部时显示 1 pt 分隔线。

import SwiftUI
import AppKit
import MacToolboxCore

/// 页头右侧权限徽章的展示数据。
struct SBHeaderPermission {
    var text: String
    var kind: SBStatusKind
    var symbol: String
    var help: String
}

/// 52 pt 页头（与窗口交通灯垂直居中对齐）。
struct SBPageHeader: View {
    let title: String
    var badge: (text: String, kind: SBStatusKind, symbol: String?)?
    var scrolled: Bool = false
    var showsRefresh: Bool = false
    let permission: SBHeaderPermission
    var onToggleSidebar: (() -> Void)? = nil
    let onSearch: () -> Void
    let onRefresh: () -> Void
    let onPermission: () -> Void

    var body: some View {
        HStack(spacing: SBSpace.s2) {
            // 左区：标题 + 上下文徽章；整块作为窗口拖动区（窗口已隐藏标题栏）。
            HStack(spacing: SBSpace.s2) {
                if let onToggleSidebar {
                    // 系统 toolbar 已移除，侧栏折叠入口移到页头。
                    Button(action: onToggleSidebar) {
                        Image(systemName: "sidebar.left")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(SBColor.text.secondary)
                            .frame(width: 22, height: 22)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("展开 / 收起侧栏")
                    .accessibilityLabel("展开或收起侧栏")
                }
                Text(title)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(SBColor.text.primary)
                    .lineLimit(1)
                if let badge {
                    SBStatusBadge(text: badge.text, kind: badge.kind, systemImage: badge.symbol, compact: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(WindowDragArea())

            // 右区：28×28 纯平图标按钮 + 权限徽章。
            SBIconButton(systemImage: "magnifyingglass", label: "命令面板",
                         help: "搜索进程、端口、动作…（⌘K）", action: onSearch)
            if showsRefresh {
                SBIconButton(systemImage: "arrow.clockwise", label: "刷新",
                             help: "重新读取当前页数据（⌘R）", action: onRefresh)
            }
            Button(action: onPermission) {
                SBStatusBadge(text: permission.text, kind: permission.kind, systemImage: permission.symbol)
            }
            .buttonStyle(.plain)
            .help(permission.help)
            .accessibilityLabel(permission.text)
        }
        .padding(.horizontal, SBSpace.s4)
        .frame(height: 52)
        .overlay(alignment: .bottom) {
            // 仅滚动时出现 1 pt 分隔线；scrollOffset == 0 时完全透明（不出现随机横线）。
            Rectangle()
                .fill(SBColor.border.hairline)
                .frame(height: 1)
                .opacity(scrolled ? 1 : 0)
                .animation(.easeOut(duration: 0.12), value: scrolled)
        }
    }
}

/// 二级头（44 pt，验收矩阵 R2.2–R2.6）：左侧页面说明 / 路径，右侧页面级操作（分段、筛选、刷新）。
/// 5 个有二级操作行的页面共用这一个组件，保证高度、左右 24 pt 内边距与控件基线完全一致。
struct SBPageSubheader<Left: View, Right: View>: View {
    @ViewBuilder var left: () -> Left
    @ViewBuilder var right: () -> Right

    var body: some View {
        HStack(spacing: SBSpace.s2) {
            left()
            Spacer(minLength: SBSpace.s2)
            right()
        }
        .padding(.horizontal, SBSpace.s6)
        .frame(height: 44)
    }
}

/// 二级头左侧的页面说明文案（11 pt tertiary，单行截断）。
struct SBSubheaderText: View {
    let text: String

    var body: some View {
        Text(text)
            .font(SBFont.caption)
            .foregroundStyle(SBColor.text.tertiary)
            .lineLimit(1)
            .truncationMode(.tail)
    }
}

/// 窗口拖动区：隐藏标题栏后，页头空白区域仍可拖动窗口（mouseDownCanMoveWindow）。
struct WindowDragArea: NSViewRepresentable {    func makeNSView(context: Context) -> NSView { DragView() }
    func updateNSView(_ nsView: NSView, context: Context) {}

    private final class DragView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }
    }
}

/// 内容区滚动探测：SwiftUI ScrollView 由 NSScrollView 支撑，页头位于页面之外，
/// 无法用页面内的滚动 API 直接读取；因此从窗口视图树里取面积最大的 NSScrollView
/// （内容区主滚动容器），监听其 clipView 边界变化。探测失败时页头不显示分隔线（无副作用降级）。
struct SBContentScrollMonitor: NSViewRepresentable {
    /// 页面标识：页面切换时重新绑定（旧滚动视图已随页面销毁）。
    var pageKey: String
    let onChange: (Bool) -> Void
    /// 每次滚动/缩放活动（含 AXScrollBar 步进）回传 true；静默 180ms 后回传 false。
    var onActivity: ((Bool) -> Void)? = nil

    func makeNSView(context: Context) -> NSView {
        let view = ProbeView()
        view.onChange = onChange
        view.onActivity = onActivity
        view.rebind(pageKey: pageKey)
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        guard let probe = nsView as? ProbeView else { return }
        probe.onChange = onChange
        probe.onActivity = onActivity
        probe.rebind(pageKey: pageKey)
    }

    final class ProbeView: NSView {
        var onChange: ((Bool) -> Void)?
        var onActivity: ((Bool) -> Void)?
        private var pageKey: String?
        private var activityReset: DispatchWorkItem?
        private weak var clip: NSClipView?
        private var observer: NSObjectProtocol?
        private var resizeObservers: [NSObjectProtocol] = []
        private var lastValue = false

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            rebind(pageKey: pageKey)
            for o in resizeObservers { NotificationCenter.default.removeObserver(o) }
            resizeObservers = []
            guard let window else { return }
            resizeObservers.append(NotificationCenter.default.addObserver(
                forName: NSWindow.willStartLiveResizeNotification, object: window, queue: .main
            ) { [weak self] _ in self?.onActivity?(true) })
            resizeObservers.append(NotificationCenter.default.addObserver(
                forName: NSWindow.didEndLiveResizeNotification, object: window, queue: .main
            ) { [weak self] _ in self?.emitActivityEnd() })
        }

        deinit {
            if let observer { NotificationCenter.default.removeObserver(observer) }
            for o in resizeObservers { NotificationCenter.default.removeObserver(o) }
        }

        func rebind(pageKey: String?) {
            let keyChanged = pageKey != self.pageKey
            self.pageKey = pageKey
            guard keyChanged || clip == nil || clip?.window == nil else { return }
            attach()
            // 新页面的 NSScrollView 通常在首帧之后才挂进窗口：下一个运行循环补一次。
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in self?.attach() }
        }

        private func attach() {
            guard let root = window?.contentView,
                  let target = Self.largestScrollView(in: root)?.contentView else {
                detach()
                return
            }
            guard target !== clip else { return }
            detach()
            clip = target
            target.postsBoundsChangedNotifications = true
            observer = NotificationCenter.default.addObserver(
                forName: NSView.boundsDidChangeNotification, object: target, queue: .main
            ) { [weak self, weak target] _ in
                guard let self, let target else { return }
                self.emit(Self.isScrolled(target))
                self.emitActivity()
            }
            emit(Self.isScrolled(target))
        }

        private func emitActivity() {
            activityReset?.cancel()
            onActivity?(true)
            let item = DispatchWorkItem { [weak self] in self?.onActivity?(false) }
            activityReset = item
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18, execute: item)
        }

        private func emitActivityEnd() {
            activityReset?.cancel()
            onActivity?(false)
        }

        private func detach() {
            if let observer { NotificationCenter.default.removeObserver(observer) }
            observer = nil
            clip = nil
            emit(false)
        }

        /// 表格的 NSScrollView 静止时 clip 原点约为 2 pt（滚动指示条内边距），阈值留 4 pt 容差，
        /// 否则「未滚动」会被误判成已滚动，页头多出一条横线。
        static func isScrolled(_ clip: NSClipView) -> Bool {
            clip.bounds.origin.y > 4
        }

        /// 去重后异步回传：避免在 updateNSView（视图更新中）同步写 SwiftUI 状态。
        private func emit(_ scrolled: Bool) {
            guard scrolled != lastValue else { return }
            lastValue = scrolled
            let change = onChange
            DispatchQueue.main.async { change?(scrolled) }
        }

        static func largestScrollView(in root: NSView) -> NSScrollView? {
            var best: (view: NSScrollView, area: CGFloat)?
            var stack = [root]
            while let view = stack.popLast() {
                if let scroll = view as? NSScrollView {
                    let area = scroll.frame.width * scroll.frame.height
                    if area > (best?.area ?? 0) { best = (scroll, area) }
                }
                stack.append(contentsOf: view.subviews)
            }
            return best?.view
        }
    }
}
