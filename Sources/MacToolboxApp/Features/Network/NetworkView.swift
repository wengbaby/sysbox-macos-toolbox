// NetworkView.swift — 网络（⌘6）根视图：接口 / 流量 / DNS / 路由 / 连接 / 诊断（DESIGN-SYSTEM §8.6）

import SwiftUI
import MacToolboxCore

struct NetworkPageView: View {
    @EnvironmentObject private var store: ToolboxStore
    @Environment(AppModel.self) private var app
    @State private var didLoad = false

    private var tabBinding: Binding<NetworkTab> {
        Binding(get: { app.networkTab }, set: { app.networkTab = $0 })
    }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            Group {
                switch app.networkTab {
                case .interfaces: NetworkInterfacesTab()
                case .traffic: NetworkTrafficTab()
                case .dns: NetworkDNSTab()
                case .routes: NetworkRoutesTab()
                case .connections: NetworkConnectionsTab()
                case .diagnostics: NetworkDiagnosticsTab()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .background(SBColor.bg.canvas)
        .task {
            guard !didLoad else { return }
            didLoad = true
            if let pending = app.pendingNetworkTab {
                app.networkTab = pending
                app.pendingNetworkTab = nil
            }
            await store.refreshNetwork()
        }
        .onChange(of: app.pendingNetworkTab) { _, newValue in
            if let newValue {
                app.networkTab = newValue
                app.pendingNetworkTab = nil
            }
        }
        .onChange(of: app.refreshToken) { _, _ in
            sbRun {
                await store.refreshNetwork()
                await store.refreshRoutes()
                await store.refreshPorts()
            }
        }
    }

    private var topBar: some View {
        HStack(spacing: SBSpace.s3) {
            VStack(alignment: .leading, spacing: 2) {
                Text("网络 · \(store.defaultRoute?.interfaceName ?? "—")")
                    .font(SBFont.section)
                    .foregroundStyle(SBColor.text.primary)
                    .lineLimit(1)
                Text("\(store.interfaces.count) 个接口 · \(store.routes.count) 条路由 · 网关 \(store.defaultRoute?.gateway ?? "—")")
                    .font(SBFont.caption)
                    .foregroundStyle(SBColor.text.tertiary)
            }
            Spacer(minLength: SBSpace.s2)
            // 6 个 tab 在 940 pt 内容宽度下会挤掉首项（QA D-06）：去掉图标、只保留短标题。
            SBSegmentedTabs(options: NetworkTab.allCases.map { SBSegmentedOption(id: $0, title: $0.rawValue) }, selection: tabBinding)
            SBIconButton(systemImage: "arrow.clockwise", label: "刷新网络信息", help: "重新读取接口、路由、连接与 DNS（⌘R）") {
                sbRun {
                    await store.refreshNetwork()
                    await store.refreshRoutes()
                    await store.refreshPorts()
                }
            }
        }
        .padding(.horizontal, SBSpace.s6)
        .padding(.top, SBSpace.s4)
        .padding(.bottom, SBSpace.s3)
    }
}
