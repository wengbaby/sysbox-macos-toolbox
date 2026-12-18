// CommandPalette.swift — ⌘K 命令面板（DESIGN-SYSTEM §5.6；MOTION-SPEC §4.12.3）

import SwiftUI
import MacToolboxCore

struct PaletteResult: Identifiable {
    let id: String
    let title: String
    let subtitle: String?
    let symbol: String
    let kindLabel: String
    let perform: () -> Void
}

struct CommandPaletteOverlay: View {
    @EnvironmentObject private var store: ToolboxStore
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @FocusState private var searchFocused: Bool
    @State private var query = ""
    @State private var selectedIndex = 0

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
        }
    }

    private var panel: some View {
        VStack(spacing: 0) {
            // 搜索行
            HStack(spacing: SBSpace.s2_5) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(SBColor.text.tertiary)
                TextField("搜索模块、进程、端口、动作或方案…", text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 15))
                    .foregroundStyle(SBColor.text.primary)
                    .focused($searchFocused)
                    .onSubmit { executeSelected() }
                    .onKeyPress(.downArrow) { move(1); return .handled }
                    .onKeyPress(.upArrow) { move(-1); return .handled }
                    .onKeyPress(.escape) { app.closeCommandPalette(); return .handled }
                Text("esc")
                    .font(SBFont.overline)
                    .foregroundStyle(SBColor.text.tertiary)
                    .padding(.horizontal, 5)
                    .frame(height: 18)
                    .background(SBColor.bg.sunken, in: RoundedRectangle(cornerRadius: SBRadius.xs, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: SBRadius.xs, style: .continuous).strokeBorder(SBColor.border.hairline, lineWidth: 1))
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
                                paletteRow(item, index: index)
                                    .id(item.id)
                            }
                        }
                        .padding(.vertical, SBSpace.s1_5)
                        .padding(.horizontal, SBSpace.s2)
                    }
                    .frame(maxHeight: 372)
                    .onChange(of: selectedIndex) { _, newValue in
                        guard newValue >= 0, newValue < results.count else { return }
                        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.14)) {
                            proxy.scrollTo(results[newValue].id, anchor: .center)
                        }
                    }
                }
            }

            Rectangle().fill(SBColor.border.hairline).frame(height: 1)

            HStack(spacing: SBSpace.s4) {
                hint("↑↓", "选择")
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
                Text(item.kindLabel)
                    .font(SBFont.caption)
                    .foregroundStyle(SBColor.text.tertiary)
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
            out.append(PaletteResult(id: "module-\(module.rawValue)", title: module.title, subtitle: module.topPrompt, symbol: module.symbol, kindLabel: "模块") { [app] in
                app.select(module)
            })
        }

        // 快捷动作
        for action in QuickActionKind.allCases where matches(action.title) || matches(action.effectDescription) {
            let isAdmin = action.requiresAdminAuthorization
            out.append(PaletteResult(id: "action-\(action.rawValue)", title: action.title,
                                     subtitle: isAdmin ? "\(action.effectDescription) · 需管理员，前往卡片执行" : action.effectDescription,
                                     symbol: action.symbolName, kindLabel: "动作") { [app, store] in
                app.openTools(tab: .quick)
                if !isAdmin {
                    Task { await store.performQuickAction(action) }
                }
            })
        }

        // 代理方案
        for profile in store.proxyProfiles where matches(profile.name) || matches(profile.configuration.summary) {
            out.append(PaletteResult(id: "profile-\(profile.id.uuidString)", title: profile.name, subtitle: profile.configuration.summary,
                                     symbol: "arrow.triangle.swap", kindLabel: "代理方案") { [app] in
                app.select(.proxy)
            })
        }

        // 端口
        let nonEmptyQuery = !q.isEmpty
        if nonEmptyQuery {
            for binding in store.portBindings where "\(binding.port)".contains(q) || binding.command.lowercased().contains(q) || binding.protocolName.lowercased().contains(q) {
                out.append(PaletteResult(id: "port-\(binding.id)", title: ":\(binding.port) · \(binding.command)",
                                         subtitle: "\(binding.protocolName) · \(binding.address) · PID \(binding.pid)",
                                         symbol: "number", kindLabel: "端口") { [app] in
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
                                         symbol: "app", kindLabel: "进程") { [app] in
                    app.openProcess(pid: sample.pid)
                })
            }
        }
        return out
    }
}
