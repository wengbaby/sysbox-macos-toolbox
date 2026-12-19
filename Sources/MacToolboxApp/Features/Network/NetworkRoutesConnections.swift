// NetworkRoutesConnections.swift — 网络 · 路由（NW-04）与连接（NW-05）

import SwiftUI
import MacToolboxCore

// MARK: - 路由

enum SBRouteVersion: String, CaseIterable, Hashable, Identifiable {
    case all = "全部"
    case v4 = "IPv4"
    case v6 = "IPv6"
    var id: String { rawValue }
}

struct NetworkRoutesTab: View {
    @EnvironmentObject private var store: ToolboxStore
    @State private var search = ""
    @State private var version: SBRouteVersion = .all
    @State private var didRequest = false

    private var filtered: [RouteEntry] {
        var list = store.routes
        switch version {
        case .all: break
        case .v4: list = list.filter { !$0.isIPv6 }
        case .v6: list = list.filter { $0.isIPv6 }
        }
        let q = search.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !q.isEmpty {
            list = list.filter {
                $0.destination.lowercased().contains(q) || $0.gateway.lowercased().contains(q) || $0.interfaceName.lowercased().contains(q) || $0.flags.lowercased().contains(q)
            }
        }
        // 默认路由置顶
        return list.sorted { lhs, rhs in
            if lhs.isDefault != rhs.isDefault { return lhs.isDefault }
            return lhs.destination.localizedCaseInsensitiveCompare(rhs.destination) == .orderedAscending
        }
    }

    var body: some View {
        SBPageScroll(spacing: SBSpace.s4) {
            HStack(spacing: SBSpace.s2) {
                SBSegmentedTabs(options: SBRouteVersion.allCases.map { SBSegmentedOption(id: $0, title: $0.rawValue) }, selection: $version)
                SBSearchField(placeholder: "搜索目标网段 / 网关 / 接口", text: $search, width: 260)
                Spacer(minLength: SBSpace.s2)
                SBButton(title: "刷新路由", systemImage: "arrow.clockwise", kind: .secondary, size: .small) {
                    sbRun { await store.refreshRoutes() }
                }
            }
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    Text("目标网段").frame(maxWidth: .infinity, alignment: .leading)
                    Text("网关").frame(width: 170, alignment: .leading)
                    Text("接口").frame(width: 90, alignment: .leading)
                    Text("标志").frame(width: 70, alignment: .leading)
                    Text("说明").frame(width: 170, alignment: .leading)
                }
                .font(SBFont.captionMedium)
                .foregroundStyle(SBColor.text.secondary)
                .padding(.horizontal, SBSpace.s3)
                .frame(height: 28)
                Rectangle().fill(SBColor.border.strong).frame(height: 1)
                if filtered.isEmpty {
                    if store.routes.isEmpty && !store.networkLoaded {
                        SBSkeletonBlock(height: 14).padding(SBSpace.s4)
                    } else {
                        SBEmptyState(kind: search.isEmpty && version == .all ? .noData : .noResults,
                                     title: search.isEmpty ? "未读取到路由表" : "未找到匹配的路由",
                                     message: search.isEmpty ? "netstat -rn 无输出或需要权限；请稍后重试。" : "当前筛选：\(version.rawValue)\(search.isEmpty ? "" : " · 「\(search)」")。试着清除筛选。",
                                     primaryTitle: "清除筛选", primaryImage: "xmark.circle",
                                     primaryAction: { search = ""; version = .all })
                    }
                } else {
                    ScrollViewReader { _ in
                        LazyVStack(spacing: 0) {
                            ForEach(Array(filtered.enumerated()), id: \.element.id) { index, route in
                                routeRow(route)
                                if index < filtered.count - 1 {
                                    Rectangle().fill(SBColor.border.hairline).frame(height: 1).padding(.leading, 22)
                                }
                            }
                        }
                    }
                }
            }
            .background(SBColor.bg.surface)
            .clipShape(RoundedRectangle(cornerRadius: SBRadius.lg, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: SBRadius.lg, style: .continuous).strokeBorder(SBColor.border.hairline, lineWidth: 1))
            .sbShadow(SBShadow.l1(colorScheme))
            .overlay(alignment: .bottomLeading) {
                EmptyView()
            }
            Text("默认路由以琥珀行高亮；utun* / VPN 出口行标注「VPN 隧道」。共 \(store.routes.count) 条，显示 \(filtered.count) 条 · IPv4 与 IPv6 可选。")
                .font(SBFont.caption)
                .foregroundStyle(SBColor.text.tertiary)
        }
        .onAppear {
            guard !didRequest else { return }
            didRequest = true
            if store.routes.isEmpty { sbRun { await store.refreshRoutes() } }
        }
    }

    @Environment(\.colorScheme) private var colorScheme

    private func routeRow(_ route: RouteEntry) -> some View {
        HStack(spacing: 0) {
            HStack(spacing: 6) {
                if route.isDefault {
                    Capsule().fill(SBColor.accent.text).frame(width: 3, height: 16)
                } else {
                    Color.clear.frame(width: 3, height: 16)
                }
                Text(route.destination)
                    .font(route.isDefault ? SBFont.monoBadge : SBFont.monoM)
                    .foregroundStyle(SBColor.text.primary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(route.destination)
                if route.isDefault {
                    SBStatusBadge(text: "默认路由", kind: .accent, compact: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(route.gateway)
                .font(SBFont.monoS)
                .foregroundStyle(SBColor.text.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(width: 170, alignment: .leading)
            Text(route.interfaceName)
                .font(SBFont.monoS)
                .foregroundStyle(SBColor.text.primary)
                .lineLimit(1)
                .frame(width: 90, alignment: .leading)
            Text(route.flags)
                .font(SBFont.monoS)
                .foregroundStyle(SBColor.text.tertiary)
                .lineLimit(1)
                .frame(width: 70, alignment: .leading)
            HStack(spacing: 4) {
                if route.isVPNTunnel {
                    SBStatusBadge(text: "VPN 隧道", kind: .info, compact: true)
                } else if route.isDefault {
                    Text("高亮行 · 默认出口").font(SBFont.caption).foregroundStyle(SBColor.text.tertiary).lineLimit(1)
                }
            }
            .frame(width: 170, alignment: .leading)
        }
        .padding(.horizontal, SBSpace.s3)
        .frame(height: 32)
        .background(route.isDefault ? SBColor.accent.selection(for: colorScheme) : Color.clear)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("路由 \(route.destination)，网关 \(route.gateway)，接口 \(route.interfaceName)\(route.isVPNTunnel ? "，VPN 隧道" : "")\(route.isDefault ? "，默认路由" : "")")
    }
}

// MARK: - 连接

struct NetworkConnectionsTab: View {
    @EnvironmentObject private var store: ToolboxStore
    @Environment(AppModel.self) private var app
    @State private var portText = ""
    @State private var processText = ""
    @State private var onlyListening = false
    @State private var didRequest = false
    @State private var showAll = true

    private var filtered: [PortBinding] {
        var list = store.portBindings
        if onlyListening { list = list.filter { $0.isListening } }
        let p = portText.trimmingCharacters(in: .whitespaces)
        if !p.isEmpty { list = list.filter { String($0.port).contains(p) } }
        let q = processText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !q.isEmpty {
            list = list.filter { $0.command.lowercased().contains(q) || "\($0.pid)".contains(q) }
        }
        return list.sorted { $0.port < $1.port }
    }

    var body: some View {
        SBPageScroll(spacing: SBSpace.s4) {
            HStack(spacing: SBSpace.s2) {
                SBChip(title: "全部", count: store.portBindings.count, isSelected: !onlyListening && portText.isEmpty && processText.isEmpty) {
                    onlyListening = false; portText = ""; processText = ""
                }
                SBChip(title: "仅监听", count: store.portBindings.filter { $0.isListening }.count, isSelected: onlyListening) { onlyListening.toggle() }
                Text("端口").font(SBFont.caption).foregroundStyle(SBColor.text.tertiary)
                SBTextField(nil, placeholder: "如 8080", text: $portText, mono: true, width: 92)
                SBSearchField(placeholder: "搜索进程名 / PID", text: $processText, width: 200)
                Spacer(minLength: SBSpace.s2)
                SBButton(title: "刷新端口", systemImage: "arrow.clockwise", kind: .secondary, size: .small, isLoading: store.isRefreshing) {
                    sbRun { await store.refreshPorts() }
                }
            }
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    Text("协议").frame(width: 56, alignment: .leading)
                    Text("本地地址").frame(maxWidth: .infinity, alignment: .leading)
                    Text("端口").frame(width: 70, alignment: .trailing)
                    Text("状态").frame(width: 76, alignment: .leading)
                    Text("进程（PID）").frame(maxWidth: .infinity, alignment: .leading)
                    Text("用户").frame(width: 84, alignment: .leading)
                    Text("操作").frame(width: 88, alignment: .trailing)
                }
                .font(SBFont.captionMedium)
                .foregroundStyle(SBColor.text.secondary)
                .padding(.horizontal, SBSpace.s3)
                .frame(height: 28)
                Rectangle().fill(SBColor.border.strong).frame(height: 1)
                if filtered.isEmpty {
                    SBEmptyState(kind: store.portBindings.isEmpty ? .noData : .noResults,
                                 title: store.portBindings.isEmpty ? "未读取到监听端口" : "没有符合条件的端口",
                                 message: store.portBindings.isEmpty ? "lsof 仅能列出当前用户可见的监听端口；系统级或其他用户进程可能不可见。" : "调整端口、进程名或清除筛选后重试。",
                                 primaryTitle: store.portBindings.isEmpty ? "重新读取" : "清除筛选",
                                 primaryImage: store.portBindings.isEmpty ? "arrow.clockwise" : "xmark.circle",
                                 primaryAction: {
                                     if store.portBindings.isEmpty { sbRun { await store.refreshPorts() } }
                                     else { portText = ""; processText = ""; onlyListening = false }
                                 })
                } else {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(filtered.enumerated()), id: \.element.id) { index, binding in
                            bindingRow(binding)
                            if index < filtered.count - 1 {
                                Rectangle().fill(SBColor.border.hairline).frame(height: 1).padding(.leading, SBSpace.s3)
                            }
                        }
                    }
                }
            }
            .background(SBColor.bg.surface)
            .clipShape(RoundedRectangle(cornerRadius: SBRadius.lg, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: SBRadius.lg, style: .continuous).strokeBorder(SBColor.border.hairline, lineWidth: 1))
            .sbShadow(SBShadow.l1(colorScheme))
            Text("数据来自受控只读命令 lsof（监听端口，-nP）；活跃外连与更完整的 socket 归属需要更高权限，此处不伪造。点击「跳转进程」将打开进程页并选中对应 PID。共 \(store.portBindings.count) 条，显示 \(filtered.count) 条。")
                .font(SBFont.caption)
                .foregroundStyle(SBColor.text.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .onAppear {
            if !didRequest {
                didRequest = true
                if let pendingPort = app.pendingNetworkPortFilter {
                    portText = pendingPort
                    app.pendingNetworkPortFilter = nil
                }
                if store.portBindings.isEmpty { sbRun { await store.refreshPorts() } }
            }
        }
        .onChange(of: app.pendingNetworkPortFilter) { _, newValue in
            if let newValue {
                portText = newValue
                app.pendingNetworkPortFilter = nil
            }
        }
    }

    @Environment(\.colorScheme) private var colorScheme

    private func bindingRow(_ binding: PortBinding) -> some View {
        HStack(spacing: 0) {
            Text(binding.protocolName.uppercased())
                .font(SBFont.monoS)
                .foregroundStyle(SBColor.text.secondary)
                .frame(width: 56, alignment: .leading)
            Text(binding.address)
                .font(SBFont.monoM)
                .foregroundStyle(SBColor.text.primary)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .leading)
                .help(binding.address)
            Text(verbatim: "\(binding.port)")
                .font(SBFont.monoBadge)
                .foregroundStyle(SBColor.text.primary)
                .monospacedDigit()
                .frame(width: 70, alignment: .trailing)
            Group {
                if binding.isListening {
                    SBStatusBadge(text: "LISTEN", kind: .info, systemImage: "dot.radiowaves.left.and.right", compact: true)
                } else {
                    Text("—").font(SBFont.monoS).foregroundStyle(SBColor.text.tertiary)
                }
            }
            .frame(width: 76, alignment: .leading)
            Text(verbatim: "\(binding.command) (\(binding.pid))")
                .font(SBFont.body)
                .foregroundStyle(SBColor.text.primary)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
                .help("\(binding.command) · PID \(binding.pid)")
            Text(binding.user)
                .font(SBFont.monoS)
                .foregroundStyle(SBColor.text.secondary)
                .lineLimit(1)
                .frame(width: 84, alignment: .leading)
            Group {
                if binding.pid > 0 {
                    SBButton(title: "跳转进程", kind: .ghost, size: .small) {
                        app.openProcess(pid: binding.pid)
                    }
                } else {
                    Text("—").font(SBFont.monoS).foregroundStyle(SBColor.text.tertiary)
                }
            }
            .frame(width: 88, alignment: .trailing)
        }
        .padding(.horizontal, SBSpace.s3)
        .frame(height: 32)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(binding.protocolName + " " + binding.address + ":" + String(binding.port)
                            + "，" + binding.command + "，PID " + String(binding.pid) + "，用户 " + binding.user)
    }
}
