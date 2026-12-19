// WindowActivityMonitor.swift — 基于 AppKit 窗口可见性驱动采样退避（QA D-01 / Gemini 性能评审第 3 步）
// scenePhase 在 macOS 上不可靠：切到其他 App、最小化、被遮挡、切 Space 都不触发。这里直接监听
// NSWindow.occlusionState / 最小化 / App 隐藏 / 屏幕休眠，并调用核心层 ToolboxStore.setWindowVisible / pause / resume。

import AppKit
import SwiftUI
import MacToolboxCore

@MainActor
final class WindowActivityMonitor {
    private weak var window: NSWindow?
    private var windowObservers: [NSObjectProtocol] = []
    private var appObservers: [NSObjectProtocol] = []
    private var workspaceObservers: [NSObjectProtocol] = []
    private var pendingTask: Task<Void, Never>?
    private var isAppHidden = false
    private var isScreenAsleep = false

    private var store: ToolboxStore { ToolboxStore.shared }

    init() {
        registerAppObservers()
    }

    deinit {
        pendingTask?.cancel()
        windowObservers.forEach { NotificationCenter.default.removeObserver($0) }
        appObservers.forEach { NotificationCenter.default.removeObserver($0) }
        workspaceObservers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
    }

    /// 由 WindowAccessor 在主窗口出现 / 更新时调用。
    func attach(_ window: NSWindow?) {
        if window === self.window {
            evaluate(immediate: true)
            return
        }
        detachWindowObservers()
        self.window = window
        guard let window else {
            evaluate(immediate: true)
            return
        }
        let nc = NotificationCenter.default
        let names: [Notification.Name] = [
            NSWindow.didChangeOcclusionStateNotification,
            NSWindow.didMiniaturizeNotification,
            NSWindow.didDeminiaturizeNotification,
            NSWindow.didBecomeKeyNotification,
            NSWindow.didResignKeyNotification,
            NSWindow.didChangeScreenNotification
        ]
        for name in names {
            windowObservers.append(nc.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.evaluate(immediate: false) }
            })
        }
        windowObservers.append(nc.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.detachWindowObservers()
                self.window = nil
                self.evaluate(immediate: true)
            }
        })
        evaluate(immediate: true)
    }

    private func detachWindowObservers() {
        windowObservers.forEach { NotificationCenter.default.removeObserver($0) }
        windowObservers.removeAll()
    }

    private func registerAppObservers() {
        let nc = NotificationCenter.default
        appObservers.append(nc.addObserver(forName: NSApplication.didHideNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                self?.isAppHidden = true
                self?.evaluate(immediate: true)
            }
        })
        appObservers.append(nc.addObserver(forName: NSApplication.didUnhideNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                self?.isAppHidden = false
                self?.evaluate(immediate: false)
            }
        })
        let wc = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.screensDidSleepNotification, NSWorkspace.willSleepNotification] {
            workspaceObservers.append(wc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    self?.isScreenAsleep = true
                    self?.store.pauseSampling()
                }
            })
        }
        for name in [NSWorkspace.screensDidWakeNotification, NSWorkspace.didWakeNotification] {
            workspaceObservers.append(wc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    self?.isScreenAsleep = false
                    // pauseSampling() 进入 .paused 后，setWindowVisible 不会覆盖暂停态；唤醒需显式恢复。
                    self?.store.resumeSampling()
                    self?.evaluate(immediate: true)
                }
            })
        }
    }

    /// 主窗口是否真正可见（未被最小化、未被完全遮挡、App 未隐藏、屏幕未休眠）。
    private func evaluate(immediate: Bool) {
        let visible: Bool
        if let window {
            visible = !isAppHidden && !isScreenAsleep && window.isVisible && !window.isMiniaturized && window.occlusionState.contains(.visible)
        } else {
            visible = false
        }
        pendingTask?.cancel()
        pendingTask = nil
        if visible {
            // 恢复必须零延迟：立即回到前台采样（旧数据保留在 store，不闪空）。
            store.resumeSampling()
        } else if immediate {
            // 完全遮挡 / 最小化 / App 隐藏 / 屏幕熄灭：彻底暂停采样（AC-10 遮挡 CPU ≤0.5%）。
            store.pauseSampling()
        } else {
            // 遮挡防抖 1 s，避免切 Space / Mission Control 的瞬时抖动反复启停。
            pendingTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                self?.store.pauseSampling()
            }
        }
    }
}

/// 零尺寸 NSViewRepresentable：拿到 SwiftUI 主窗口的 NSWindow。
/// 回调挂在 `viewDidMoveToWindow` 上——只在视图真正进入窗口后上报一次有效窗口，
/// 不依赖「第一次 update 时窗口是否已就绪」（早期版本因此在根视图换壳后拿不到窗口）。
struct WindowAccessor: NSViewRepresentable {
    let onWindow: (NSWindow?) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = WindowProbeView()
        view.onWindow = onWindow
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        guard let probe = nsView as? WindowProbeView else { return }
        probe.onWindow = onWindow
        probe.report()
    }

    final class WindowProbeView: NSView {
        var onWindow: ((NSWindow?) -> Void)?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            report()
        }

        /// 移动到新窗口的那一刻窗口尺寸可能仍在布局，回调推迟到下一个运行循环。
        func report() {
            guard window != nil else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.onWindow?(self.window)
            }
        }
    }
}
