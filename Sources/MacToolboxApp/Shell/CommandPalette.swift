// CommandPalette.swift — ⌘K 命令面板（DESIGN-SYSTEM §5.6；MOTION-SPEC §4.12.3）

import SwiftUI
import AppKit
import MacToolboxCore

struct PaletteResult: Identifiable {
    let id: String
    let title: String
    let subtitle: String?
    let symbol: String
    let kindLabel: String
    let group: String
    var requiresAdmin: Bool = false
    let perform: () -> Void
}

struct CommandPaletteOverlay: View {
    @EnvironmentObject private var store: ToolboxStore
    @Environment(AppModel.self) private var app
    @Environment(SBToastCenter.self) private var toasts
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @FocusState private var searchFocused: Bool
    @State private var query = ""
    @State private var selectedIndex = 0
    @State private var headerHeight: CGFloat = 22
    /// 当前可视窗口的首行下标（只有键盘越界时才滚动，H.4）。
    @State private var firstVisibleIndex = 0

    private var results: [PaletteResult] { buildResults(query: query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()) }

    var body: some View {
        ZStack(alignment: .top) {
            SBColor.bg.scrim.ignoresSafeArea()
                .onTapGesture { app.closeCommandPalette() }
                .accessibilityHidden(true)

            panel
                .padding(.top, 96)
                .padding(.horizontal, SBSpace.s6)
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.97, anchor: .top)).combined(with: .offset(y: -8)))
        }
        .onAppear {
            query = app.commandQuery
            selectedIndex = 0
            DispatchQueue.main.async { searchFocused = true }
        }
        .onChange(of: query) { _, _ in
            selectedIndex = 0
            firstVisibleIndex = 0
        }
    }

    private var panel: some View {
        VStack(spacing: 0) {
            // 搜索行
            HStack(spacing: SBSpace.s2_5) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(SBColor.text.tertiary)
                TextField("", text: $query,
                          prompt: Text("搜索模块、进程、端口、动作或方案…")
                            .foregroundStyle(SBColor.text.tertiary))
                    .textFieldStyle(.plain)
                    .font(.system(size: 15, weight: .regular))
                    .foregroundStyle(SBColor.text.primary)
                    .focused($searchFocused)
                    .onSubmit { executeSelected() }
                    // H.6：中文候选态（hasMarkedText）时方向键 / 回车 / esc 交回输入法，不误触面板。
                    .onKeyPress(.downArrow) { guard !imeComposing else { return .ignored }; move(1); return .handled }
                    .onKeyPress(.upArrow) { guard !imeComposing else { return .ignored }; move(-1); return .handled }
                    .onKeyPress(.escape) { guard !imeComposing else { return .ignored }; app.closeCommandPalette(); return .handled }
            }
            .padding(.horizontal, SBSpace.s4)
            .frame(height: 48)

            Rectangle().fill(SBColor.border.hairline).frame(height: 1)

            // 结果
            if results.isEmpty {
                VStack(spacing: SBSpace.s1_5) {
                    Text("没有匹配「\(query)」的结果")
                        .font(SBFont.bodyStrong)
                        .foregroundStyle(SBColor.text.primary)
                    Text("试试进程名、PID、端口号或「代理」「DNS」等关键词。")
                        .font(SBFont.callout)
                        .foregroundStyle(SBColor.text.secondary)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 160)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(Array(results.enumerated()), id: \.element.id) { index, item in
                                if index == 0 || results[index - 1].group != item.group {
                                    groupHeader(item.group)
                                }
                                paletteRow(item, index: index)
                                    .id(item.id)
                            }
                        }
                        .padding(.vertical, SBSpace.s1_5)
                        .padding(.horizontal, SBSpace.s2)
                    }
                    // H.3：本机系统偏好是「始终显示滚动条」，`.hidden` 仍会画出 overlay 滚动条，必须用 `.never`。
                    .scrollIndicators(.never)
                    // 视口按「整行 + 实际分组头高度」精确计算，不再露出半行。
                    .frame(height: viewportHeight)
                    .overlay(alignment: .bottom) {
                        if results.count > 8 {
                            LinearGradient(colors: [Color.clear, SBColor.bg.elevated.opacity(0.92)],
                                           startPoint: .top, endPoint: .bottom)
                                .frame(height: 18)
                                .allowsHitTesting(false)
                        }
                    }
                    .onChange(of: selectedIndex) { _, newValue in
                        revealSelection(newValue, proxy: proxy)
                    }
                }
            }

            Rectangle().fill(SBColor.border.hairline).frame(height: 1)

            HStack(spacing: SBSpace.s4) {
                hint("↑↓", "选择（仅键盘）")
                hint("↵", "执行")
                hint("esc", "关闭")
                Spacer()
                Text("\(results.count) 个结果")
                    .font(SBFont.caption)
                    .foregroundStyle(SBColor.text.tertiary)
            }
            .padding(.horizontal, SBSpace.s4)
            .frame(height: 34)
        }
        .frame(width: 560)
        .background {
            if reduceTransparency {
                RoundedRectangle(cornerRadius: SBRadius.xl, style: .continuous).fill(SBColor.bg.elevated)
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: SBRadius.xl, style: .continuous).fill(.regularMaterial)
                    RoundedRectangle(cornerRadius: SBRadius.xl, style: .continuous).fill(SBColor.bg.elevated.opacity(0.88))
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: SBRadius.xl, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: SBRadius.xl, style: .continuous).strokeBorder(SBColor.border.hairline, lineWidth: 1))
        .sbShadow(SBShadow.l3(scheme))
        // H.1/H.2：面板存在期间吞掉本窗口的全部滚轮 / 双指滑事件（列表与背后页面都不动，且不穿透）。
        .background { ScrollWheelBlocker(isActive: true) }
        .onPreferenceChange(PaletteHeaderHeightKey.self) { headerHeight = $0 }
        .accessibilityAddTraits(.isModal)
        .accessibilityLabel("命令面板")
    }

    private func hint(_ key: String, _ label: String) -> some View {
        HStack(spacing: 4) {
            Text(key).font(SBFont.overline).foregroundStyle(SBColor.text.secondary)
                .padding(.horizontal, 4).frame(height: 16)
                .background(SBColor.bg.sunken, in: RoundedRectangle(cornerRadius: 3, style: .continuous))
            Text(label).font(SBFont.caption).foregroundStyle(SBColor.text.tertiary)
        }
    }

    private func groupHeader(_ title: String) -> some View {
        HStack(spacing: SBSpace.s2) {
            Text(title)
                .font(SBFont.overline)
                .textCase(.uppercase)
                .tracking(0.8)
                .foregroundStyle(SBColor.text.tertiary)
            Rectangle().fill(SBColor.border.hairline).frame(height: 1)
        }
        .padding(.horizontal, SBSpace.s2_5)
        .padding(.top, 6)
        .padding(.bottom, 2)
        .background {
            GeometryReader { geo in
                Color.clear.preference(key: PaletteHeaderHeightKey.self, value: geo.size.height)
            }
        }
        .accessibilityHidden(true)
    }

    /// 8 行整行 + 这些行之间出现的分组头高度 + 上下 6 pt 内边距。
    private var viewportHeight: CGFloat {
        let visible = min(results.count, 8)
        guard visible > 0 else { return 8 * 36 + 12 }
        var headers = 0
        for index in 0..<visible where index == 0 || results[index].group != results[index - 1].group {
            headers += 1
        }
        return CGFloat(visible) * 36 + CGFloat(headers) * headerHeight + 12
    }

    private func paletteRow(_ item: PaletteResult, index: Int) -> some View {
        let selected = index == selectedIndex
        return Button {
            selectedIndex = index
            execute(item)
        } label: {
            HStack(spacing: SBSpace.s2_5) {
                if selected {
                    Capsule().fill(SBColor.accent.text).frame(width: 2, height: 16)
                } else {
                    Color.clear.frame(width: 2, height: 16)
                }
                Image(systemName: item.symbol)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(selected ? SBColor.accent.text : SBColor.text.secondary)
                    .frame(width: 18, height: 18)
                VStack(alignment: .leading, spacing: 0) {
                    Text(item.title)
                        .font(selected ? SBFont.bodyStrong : SBFont.body)
                        .foregroundStyle(SBColor.text.primary)
                        .lineLimit(1)
                    if let subtitle = item.subtitle, !subtitle.isEmpty {
                        Text(subtitle).font(SBFont.caption).foregroundStyle(SBColor.text.tertiary).lineLimit(1)
                    }
                }
                Spacer(minLength: SBSpace.s2)
                if item.requiresAdmin {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(SBColor.status.warning.text)
                        .help("需要管理员授权")
                } else if !item.kindLabel.isEmpty {
                    Text(item.kindLabel)
                        .font(SBFont.caption)
                        .foregroundStyle(SBColor.text.tertiary)
                }
            }
            .padding(.horizontal, SBSpace.s2_5)
            .frame(height: 36)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: SBRadius.md, style: .continuous).fill(SBColor.accent.selection(for: scheme))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { inside in if inside { selectedIndex = index } }
        .accessibilityLabel("\(item.kindLabel)：\(item.title)")
    }

    private func move(_ offset: Int) {
        let count = results.count
        guard count > 0 else { return }
        selectedIndex = (selectedIndex + offset + count) % count
    }

    /// 只有选中行越出可视窗口才滚动（H.4）：可视区内移动零滚动，零多余重绘。
    private func revealSelection(_ index: Int, proxy: ScrollViewProxy) {
        guard index >= 0, index < results.count else { return }
        let id = results[index].id
        if index < firstVisibleIndex {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.14)) { proxy.scrollTo(id, anchor: .top) }
            firstVisibleIndex = index
        } else if index >= firstVisibleIndex + Self.visibleRows {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.14)) { proxy.scrollTo(id, anchor: .bottom) }
            firstVisibleIndex = max(0, index - Self.visibleRows + 1)
        }
    }

    /// 一次可见的行数：行高 36 pt、视口按 8 行算，取 7 保证分组头也吃进去后选中行仍完整可见。
    private static let visibleRows = 7

    /// 中文输入法候选态：第一响应者是 field editor（NSTextView）且有未上屏的候选词。
    private var imeComposing: Bool {
        (NSApp.keyWindow?.firstResponder as? NSTextView)?.hasMarkedText() ?? false
    }

    private func executeSelected() {
        guard selectedIndex >= 0, selectedIndex < results.count else { return }
        execute(results[selectedIndex])
    }

    private func execute(_ item: PaletteResult) {
        app.closeCommandPalette()
        item.perform()
    }

    // MARK: 结果构造

    private func buildResults(query q: String) -> [PaletteResult] {
        var out: [PaletteResult] = []
        func matches(_ s: String) -> Bool { q.isEmpty || s.lowercased().contains(q) }

        // 模块
        for module in SBModule.allCases where matches(module.title) || matches(module.topPrompt) {
            out.append(PaletteResult(id: "module-\(module.rawValue)", title: module.title, subtitle: module.topPrompt, symbol: module.symbol,
                                     kindLabel: module.shortcut, group: "导航模块") { [app] in
                app.select(module)
            })
        }

        // 快捷动作
        for action in QuickActionKind.allCases where matches(action.title) || matches(action.effectDescription) {
            let isAdmin = action.requiresAdminAuthorization
            out.append(PaletteResult(id: "action-\(action.rawValue)", title: sbQuickActionTitle(action),
                                     subtitle: isAdmin ? "\(action.effectDescription) · 需管理员授权" : action.effectDescription,
                                     symbol: action.symbolName, kindLabel: "", group: "快捷动作",
                                     requiresAdmin: isAdmin) { [app, store] in
                app.openTools(tab: .quick)
                if !isAdmin {
                    Task { await store.performQuickAction(action) }
                }
            })
        }

        // 代理方案
        for profile in store.proxyProfiles where matches(profile.name) || matches(profile.configuration.summary) {
            out.append(PaletteResult(id: "profile-\(profile.id.uuidString)", title: profile.name, subtitle: profile.configuration.summary,
                                     symbol: "arrow.triangle.swap", kindLabel: "方案", group: "代理方案") { [app] in
                app.select(.proxy)
            })
        }

        // 端口
        let nonEmptyQuery = !q.isEmpty
        if nonEmptyQuery {
            for binding in store.portBindings where "\(binding.port)".contains(q) || binding.command.lowercased().contains(q) || binding.protocolName.lowercased().contains(q) {
                out.append(PaletteResult(id: "port-\(binding.id)", title: ":\(binding.port) · \(binding.command)",
                                         subtitle: "\(binding.protocolName) · \(binding.address) · PID \(binding.pid)",
                                         symbol: "number", kindLabel: "端口", group: "进程与端口") { [app] in
                    app.openNetwork(tab: .connections, portFilter: "\(binding.port)")
                })
                if out.filter({ $0.kindLabel == "端口" }).count >= 6 { break }
            }
        }

        // 进程
        if nonEmptyQuery {
            let matched = store.processes.filter { sample in
                sample.name.lowercased().contains(q) || String(sample.pid).contains(q) || sample.commandPath.lowercased().contains(q)
            }
            .sorted { lhs, rhs in
                let l = lhs.name.lowercased().hasPrefix(q), r = rhs.name.lowercased().hasPrefix(q)
                if l != r { return l }
                return lhs.cpuPercent > rhs.cpuPercent
            }
            .prefix(8)
            for sample in matched {
                out.append(PaletteResult(id: "proc-\(sample.pid)-\(sample.name)", title: sample.name,
                                         subtitle: "PID \(sample.pid) · \(sample.user) · CPU \(SBFormat.percent(sample.cpuPercent))",
                                         symbol: "app", kindLabel: "进程", group: "进程与端口") { [app, toasts, store] in
                    // H.9：回车瞬间进程可能已退出——提示并刷新结果，不做无效跳转。
                    guard store.processes.contains(where: { $0.pid == sample.pid }) else {
                        toasts.show(kind: .warning, title: "目标进程已退出",
                                    message: "PID \(sample.pid) 已不在当前进程列表中，正在刷新结果。",
                                    mergeKey: "palette-process-gone")
                        sbRun { await store.refreshProcesses() }
                        return
                    }
                    app.openProcess(pid: sample.pid)
                })
            }
        }
        return out
    }
}

private struct PaletteHeaderHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 22
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

// MARK: - 滚轮拦截（H.1 / H.2 / H.7）

/// 命令面板打开期间，把本窗口的 `.scrollWheel` 事件直接吞掉：列表不滚、背后页面也不穿透滚动。
/// 只在面板视图存在时注册（面板关闭 → 视图销毁 → `removeMonitor`），因此不影响其它窗口与弹窗。
private struct ScrollWheelBlocker: NSViewRepresentable {
    var isActive: Bool

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        context.coordinator.hostView = view
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.hostView = nsView
        context.coordinator.setActive(isActive)
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator {
        weak var hostView: NSView?
        private var monitor: Any?

        func setActive(_ active: Bool) {
            if active, monitor == nil {
                monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                    guard let window = self?.hostView?.window, event.window === window else { return event }
                    return nil   // 吞掉：既不滚面板列表，也不穿透到背后页面
                }
            } else if !active, let monitor {
                NSEvent.removeMonitor(monitor)
                self.monitor = nil
            }
        }

        deinit {
            if let monitor { NSEvent.removeMonitor(monitor) }
        }
    }
}
