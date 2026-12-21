// ToolsView.swift — 系统工具（⌘7）：快捷工具 / 磁盘 / 电池 / 传感器（DESIGN-SYSTEM §8.7）
// 快捷动作为白名单封闭集（无任意命令输入）；需管理员的动作走预确认 + 系统授权；失败由核心层返回，不乐观显示成功。

import SwiftUI
import AppKit
import MacToolboxCore

struct ToolsView: View {
    @EnvironmentObject private var store: ToolboxStore
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var didLoad = false

    private var tabBinding: Binding<ToolsTab> {
        Binding(get: { app.toolsTab }, set: { app.toolsTab = $0 })
    }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            Group {
                switch app.toolsTab {
                case .quick: QuickActionsTab()
                case .disk: DiskToolsTab()
                case .battery: BatteryToolsTab()
                case .sensors: SensorsToolsTab()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .background(SBColor.bg.canvas)
        .task {
            guard !didLoad else { return }
            didLoad = true
            if let pending = app.pendingToolsTab {
                app.toolsTab = pending
                app.pendingToolsTab = nil
            }
            await store.refreshSystem()
            await store.refreshQuickActionStates()
        }
        .onChange(of: app.pendingToolsTab) { _, newValue in
            if let newValue {
                app.toolsTab = newValue
                app.pendingToolsTab = nil
            }
        }
        .onChange(of: app.refreshToken) { _, _ in
            sbRun {
                await store.refreshSystem()
                await store.refreshQuickActionStates()
            }
        }
    }

    /// 二级头（44 pt，R2.2）：左侧白名单说明，右侧 4 个分段 + 刷新（统一组件 SBPageSubheader）。
    private var topBar: some View {
        SBPageSubheader {
            SBSubheaderText(text: "白名单动作封闭集 · 每个动作执行后写入本地审计")
        } right: {
            // 960 宽下图标+四段文字会挤压成「快捷…」；页内分段统一纯文字，与网络页一致。
            SBSegmentedTabs(options: ToolsTab.allCases.map { SBSegmentedOption(id: $0, title: $0.rawValue) }, selection: tabBinding)
            SBIconButton(systemImage: "arrow.clockwise", label: "刷新系统工具数据", help: "重新读取磁盘、电池、系统信息与动作状态（⌘R）") {
                sbRun {
                    await store.refreshSystem()
                    await store.refreshQuickActionStates()
                }
            }
        }
    }
}
