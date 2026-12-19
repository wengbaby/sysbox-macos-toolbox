// MenuBarPanel.swift — 菜单栏常驻面板（DESIGN-SYSTEM §5.5）：宽 320，四格迷你读数 + 快捷动作。

import SwiftUI
import AppKit
import MacToolboxCore

struct MenuBarPanel: View {
    @EnvironmentObject private var store: ToolboxStore
    @Environment(AppModel.self) private var app
    @Environment(SBToastCenter.self) private var toasts
    @Environment(\.openWindow) private var openWindow
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorScheme) private var scheme

    // 菜单栏面板只读核心层轻量摘要，不做 1000+ 行全量遍历（QA D-01 / Gemini 第 2 步）。
    private var cpuPercent: Double {
        let cores = max(1, store.logicalCPUCount)
        return store.processSummary.totalCPUPercent / Double(cores)
    }

    private var memoryUsed: UInt64 {
        store.processSummary.totalMemoryBytes
    }

    private var memoryTotal: UInt64 {
        store.systemInfo?.memoryBytes ?? ProcessInfo.processInfo.physicalMemory
    }

    private var activeConfiguration: ProxyConfiguration? {
        let active = store.proxyServices.first(where: { $0.isEnabled })
        return active.flatMap { store.proxyConfigurations[$0.name] }
    }

    private var proxyRowTitle: String {
        guard let config = activeConfiguration, !config.isDirect else { return "代理：直连（未启用）" }
        let protocols = config.activeProtocolNames.count
        return protocols > 0 ? "代理已启用（\(protocols) 个协议）" : "代理已启用"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: SBSpace.s3) {
            header
            metricsGrid
            Rectangle().fill(SBColor.border.hairline).frame(height: 1)
            actions
            Rectangle().fill(SBColor.border.hairline).frame(height: 1)
            footer
        }
        .padding(SBSpace.s3)
        .frame(width: 320)
        .onAppear {
            // 主窗口遮挡时打开菜单栏面板：立即恢复一次轻量采样（关闭后若主窗仍不可见则再次暂停）。
            store.resumeSampling()
        }
        .onDisappear {
            if !MainWindowVisibility.isVisible {
                store.pauseSampling()
            }
        }
        .background(reduceTransparency ? SBColor.bg.elevated : SBColor.bg.elevated.opacity(0.98))
        .preferredColorScheme(store.settings.theme == .system ? nil : (store.settings.theme == .light ? .light : .dark))
    }

    private var header: some View {
        HStack(spacing: SBSpace.s2) {
            SBPulseMark(size: 16)
            Text("SysBox").font(.system(size: 13, weight: .semibold)).foregroundStyle(SBColor.text.primary)
            if store.isDemoMode {
                SBStatusBadge(text: "演示", kind: .info, compact: true)
            }
            Spacer()
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                Text(SBFormat.time(ctx.date)).font(SBFont.monoS).foregroundStyle(SBColor.text.tertiary)
            }
        }
    }

    private var metricsGrid: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: SBSpace.s2), GridItem(.flexible(), spacing: SBSpace.s2)], spacing: SBSpace.s2) {
            miniTile(label: "CPU", value: String(format: "%.1f", cpuPercent), unit: "%")
            miniTile(label: "内存",
                     value: String(format: "%.1f", Double(memoryUsed) / 1_073_741_824),
                     unit: "/ \(String(format: "%.1f", Double(memoryTotal) / 1_073_741_824)) GB")
            miniTile(label: "网速", value: "↓ \(SBFormat.rate(store.latestThroughput.rxBytesPerSecond))", unit: "↑ \(SBFormat.rate(store.latestThroughput.txBytesPerSecond))")
            if let battery = store.battery, battery.hasBattery {
                miniTile(label: "电池", value: "\(battery.currentCapacityPercent ?? 0)", unit: "%")
            } else {
                miniTile(label: "电池", value: "—", unit: "交流供电")
            }
        }
    }

    private func miniTile(label: String, value: String, unit: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(SBFont.overline).foregroundStyle(SBColor.text.tertiary)
            // 数字与「%」「GB」同基线，不再被挤到第二行（Gemini 第二轮视觉评审）。
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value)
                    .font(.system(size: 15, weight: .semibold).monospacedDigit())
                    .foregroundStyle(SBColor.text.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(unit)
                    .font(SBFont.caption)
                    .foregroundStyle(SBColor.text.tertiary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
        .padding(.horizontal, SBSpace.s2_5)
        .padding(.vertical, SBSpace.s2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(SBColor.bg.sunken, in: RoundedRectangle(cornerRadius: SBRadius.md, style: .continuous))
    }

    private var actions: some View {
        VStack(spacing: 2) {
            // 只打开代理页，不在菜单栏直接写入系统配置（预确认与影响清单在主窗口完成）。
            panelRow(symbol: "arrow.triangle.swap", title: proxyRowTitle, value: "管理 ›", enabled: true) {
                openMain(.proxy)
            }
            panelRow(symbol: "cup.and.saucer", title: store.sleepInhibitState.active ? "结束防休眠" : "防休眠 \(store.settings.sleepInhibitMinutes) 分钟",
                     value: store.sleepInhibitState.active ? "已启用" : "未启用", enabled: true) {
                Task { _ = await store.performQuickAction(.toggleSleepInhibit) }
            }
            panelRow(symbol: "arrow.triangle.2.circlepath", title: "刷新 DNS 缓存", value: "需管理员", enabled: true) {
                openMain(.tools, toolsTab: .quick)
            }
            panelRow(symbol: "arrow.clockwise", title: "立即刷新采样", value: "", enabled: true) {
                Task {
                    await store.refreshProcesses()
                    await store.refreshThroughput()
                    await store.refreshWiFi()
                }
            }
        }
    }

    private func panelRow(symbol: String, title: String, value: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: SBSpace.s2) {
                Image(systemName: symbol).font(.system(size: 12, weight: .medium)).foregroundStyle(SBColor.text.secondary).frame(width: 16)
                Text(title).font(SBFont.body).foregroundStyle(enabled ? SBColor.text.primary : SBColor.text.disabled).lineLimit(1)
                Spacer(minLength: 4)
                if !value.isEmpty {
                    Text(value).font(SBFont.caption).foregroundStyle(SBColor.text.tertiary).lineLimit(1)
                }
            }
            .padding(.horizontal, SBSpace.s2)
            .frame(height: 28)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(title)
    }

    private var footer: some View {
        HStack {
            Button {
                openWindow(id: "main")
                NSApp.activate(ignoringOtherApps: true)
            } label: {
                Label("打开 SysBox", systemImage: "macwindow").font(SBFont.button).foregroundStyle(SBColor.accent.text)
            }
            .buttonStyle(.plain)
            Spacer()
            SettingsLink {
                Label("设置…", systemImage: "gearshape")
                    .font(SBFont.button)
                    .foregroundStyle(SBColor.text.secondary)
            }
            .buttonStyle(.plain)
            .help("打开 SysBox 设置（⌘,）")
            Spacer()
            Button {
                NSApp.terminate(nil)
            } label: {
                Text("退出").font(SBFont.button).foregroundStyle(SBColor.text.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, SBSpace.s1)
    }

    private func openMain(_ module: SBModule, toolsTab: ToolsTab? = nil) {
        if let toolsTab { app.openTools(tab: toolsTab) } else { app.select(module) }
        openWindow(id: "main")
        NSApp.activate(ignoringOtherApps: true)
    }
}


/// 主窗口可见性（用于菜单栏面板关闭后恢复遮挡暂停）。
enum MainWindowVisibility {
    @MainActor
    static var isVisible: Bool {
        NSApp.windows.contains { window in
            !(window is NSPanel) && window.isVisible && !window.isMiniaturized && window.occlusionState.contains(.visible)
        }
    }
}
