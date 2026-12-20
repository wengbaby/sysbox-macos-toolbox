// NetworkDNSTab.swift — 网络 · DNS（NW-03）：系统 DNS 服务器 + 分域解析器 + 编辑 DNS / 恢复 DHCP（L2 预确认）

import SwiftUI
import MacToolboxCore

struct NetworkDNSTab: View {
    @EnvironmentObject private var store: ToolboxStore
    @Environment(SBToastCenter.self) private var toasts
    @State private var editorShown = false
    @State private var confirm: SBConfirmRequest? = nil
    /// 编辑 Sheet 收起后再弹确认框：等 onDismiss 真正结束，而不是靠 0.35 s 猜（会吞确认框）。
    @State private var pendingApply: (servers: [String], services: Set<String>)? = nil

    private var enabledServices: [NetworkService] { store.proxyServices.filter { $0.isEnabled } }

    var body: some View {
        SBPageScroll(spacing: SBSpace.s4) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 380), spacing: SBSpace.s4)], spacing: SBSpace.s4) {
                systemDNSCard
                resolverCard
            }
            SBInlineBanner(kind: .info, title: "DNS 修改需要管理员授权",
                           message: "写入经提权预确认与系统授权对话框；写入前自动保存快照，回读不一致时尝试恢复。企业 VPN 分域解析优先，修改全局 DNS 不影响被 VPN 接管的域。")
        }
        .sheet(isPresented: $editorShown, onDismiss: {
            guard let pending = pendingApply else { return }
            pendingApply = nil
            askApplyDNS(servers: pending.servers, services: pending.services)
        }) {
            DNSEditSheet(services: enabledServices, currentServers: currentServersByService) { servers, services in
                pendingApply = (servers, services)
                editorShown = false
            }
            .environmentObject(store)
        }
        .sheet(item: $confirm) { request in SBConfirmSheet(request: request) }
    }

    private var currentServersByService: [String: [String]] {
        var map: [String: [String]] = [:]
        for service in enabledServices {
            map[service.name] = store.dnsServiceServers[service.name] ?? []
        }
        return map
    }

    // MARK: - 系统 DNS 卡

    private var systemDNSCard: some View {
        SBCard(overline: "系统 DNS 服务器", padding: SBSpace.s5, spacing: SBSpace.s3) {
            HStack {
                SBOverlineText(text: "按已启用网络服务")
                Spacer()
                SBButton(title: "编辑 DNS…", systemImage: "square.and.pencil", kind: .secondary, size: .small,
                         isEnabled: !enabledServices.isEmpty,
                         help: enabledServices.isEmpty ? "没有已启用的网络服务" : "修改所选网络服务的 DNS 服务器（需管理员授权）") {
                    editorShown = true
                }
                SBButton(title: "恢复 DHCP", systemImage: "arrow.uturn.backward", kind: .ghost, size: .small,
                         isEnabled: !enabledServices.isEmpty,
                         help: "把所有已启用服务的 DNS 清空并恢复为 DHCP 自动获取（需管理员授权）") {
                    askResetDHCP()
                }
            }
            if enabledServices.isEmpty {
                Text("未读取到已启用的网络服务；请先确认系统网络设置或重新刷新。")
                    .font(SBFont.callout).foregroundStyle(SBColor.text.tertiary)
            } else {
                VStack(alignment: .leading, spacing: SBSpace.s3) {
                    ForEach(enabledServices) { service in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: SBSpace.s2) {
                                Text(service.name)
                                    .font(SBFont.bodyStrong)
                                    .foregroundStyle(SBColor.text.primary)
                                    .lineLimit(1)
                                SBStatusBadge(text: "已启用", kind: .success, compact: true)
                                Spacer()
                            }
                            let servers = store.dnsServiceServers[service.name] ?? []
                            if servers.isEmpty {
                                Text("自动（DHCP）· 或尚未读取到 DNS 服务器")
                                    .font(SBFont.monoM)
                                    .foregroundStyle(SBColor.text.secondary)
                            } else {
                                FlowText(items: servers) { server in
                                    Text(server)
                                        .font(SBFont.monoM)
                                        .foregroundStyle(SBColor.text.primary)
                                        .padding(.horizontal, SBSpace.s2_5)
                                        .frame(height: 26)
                                        .background(SBColor.bg.sunken, in: RoundedRectangle(cornerRadius: SBRadius.sm, style: .continuous))
                                        .overlay(RoundedRectangle(cornerRadius: SBRadius.sm, style: .continuous).strokeBorder(SBColor.border.hairline, lineWidth: 1))
                                        .textSelection(.enabled)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - 分域解析器卡

    private var resolverCard: some View {
        SBCard(overline: "分域解析器（scutil --dns）", padding: SBSpace.s5, spacing: SBSpace.s3) {
            if store.dnsResolvers.isEmpty {
                Text(store.networkLoaded ? "未读取到解析器信息（scutil --dns 无输出或不可用）。" : "正在读取解析器…")
                    .font(SBFont.callout).foregroundStyle(SBColor.text.tertiary)
            } else {
                VStack(alignment: .leading, spacing: SBSpace.s2) {
                    ForEach(store.dnsResolvers) { resolver in
                        HStack(alignment: .top, spacing: SBSpace.s2) {
                            Text(resolver.domain ?? "默认解析器")
                                .font(SBFont.monoM)
                                .foregroundStyle(SBColor.text.primary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .frame(width: 150, alignment: .leading)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(resolver.servers.isEmpty ? "—" : resolver.servers.joined(separator: "  "))
                                    .font(SBFont.monoS)
                                    .foregroundStyle(SBColor.text.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                if let flags = resolver.flagsDescription, !flags.isEmpty {
                                    Text(flags).font(SBFont.caption).foregroundStyle(SBColor.text.tertiary).lineLimit(1)
                                }
                            }
                            Spacer(minLength: SBSpace.s2)
                            if resolver.domain != nil && resolver.isScoped {
                                SBStatusBadge(text: "分域 / VPN 接管", kind: .info, systemImage: "lock.shield.fill", compact: true)
                            }
                        }
                        .frame(minHeight: 26)
                        if resolver.id != store.dnsResolvers.last?.id {
                            SBDivider()
                        }
                    }
                }
            }
            Text("分域解析器（如 *.corp.internal）优先于全局 DNS；被 VPN / 企业策略接管的域会在列表中标注「分域 / VPN 接管」，编辑全局 DNS 不会覆盖这些域。")
                .font(SBFont.caption)
                .foregroundStyle(SBColor.text.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - 动作

    private func askApplyDNS(servers: [String], services: Set<String>) {
        let targets = services.sorted()
        guard !targets.isEmpty else { return }
        let currentLines = targets.map { name in "\(name)：\((store.dnsServiceServers[name] ?? []).isEmpty ? "自动（DHCP）" : (store.dnsServiceServers[name] ?? []).joined(separator: ", "))" }.joined(separator: "；")
        let newText = servers.isEmpty ? "清空（恢复 DHCP 自动获取）" : servers.joined(separator: "、")
        let resetting = servers.isEmpty
        confirm = SBConfirmRequest(
            kind: .warning,
            systemImage: "globe",
            title: resetting ? "恢复 DHCP 自动 DNS？" : "修改 DNS 服务器？",
            message: resetting
                ? "将清空所选网络服务的自定义 DNS 服务器，恢复为 DHCP / 系统自动获取。"
                : "将把所选网络服务的 DNS 服务器设置为新的列表。写入前自动保存修改前配置；写入后回读校验，不一致时尝试恢复。若存在 VPN 分域解析，VPN 仍优先。",
            impacts: [
                SBImpactItem(label: "目标服务", value: targets.joined(separator: "、")),
                SBImpactItem(label: "当前 DNS", value: currentLines),
                SBImpactItem(label: "新 DNS", value: newText),
                SBImpactItem(label: "可逆性", value: "是；修改前自动快照，可恢复 DHCP 或原服务器"),
                SBImpactItem(label: "权限级别", value: "管理员授权（networksetup 受控通道）")
            ],
            requiresAdmin: true,
            confirmTitle: resetting ? "授权并恢复 DHCP" : "授权并设置 DNS",
            onConfirm: { [store] in
                let result: ActionResult
                if resetting {
                    result = await store.resetDNSToDHCP(for: targets, confirmed: true)
                } else {
                    result = await store.setDNSServers(servers, for: targets, confirmed: true)
                }
                if result.success { return nil }
                if result.message.contains("取消") { return nil }
                return result.message
            })
    }

    private func askResetDHCP() {
        let targets = enabledServices.map(\.name)
        guard !targets.isEmpty else { return }
        askApplyDNS(servers: [], services: Set(targets))
    }
}

// MARK: - 简单流式布局（DNS 服务器胶囊）

struct FlowText<Item: Hashable, Content: View>: View {
    let items: [Item]
    @ViewBuilder var content: (Item) -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(0..<rows.count, id: \.self) { r in
                HStack(spacing: 6) {
                    ForEach(rows[r], id: \.self) { item in
                        content(item)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
    }

    private var rows: [[Item]] {
        stride(from: 0, to: items.count, by: 3).map { start in
            Array(items[start..<min(start + 3, items.count)])
        }
    }
}

// MARK: - DNS 编辑 Sheet

struct DNSEditSheet: View {
    let services: [NetworkService]
    let currentServers: [String: [String]]
    let onSubmit: ([String], Set<String>) -> Void

    @EnvironmentObject private var store: ToolboxStore
    @Environment(\.dismiss) private var dismiss
    @State private var selected: Set<String> = []
    @State private var serversText: String = ""
    @State private var errorText: String? = nil
    @State private var mixedHint: String? = nil

    private let presets: [(name: String, servers: [String])] = [
        ("自动（DHCP）", []),
        ("Cloudflare", ["1.1.1.1", "1.0.0.1"]),
        ("Google", ["8.8.8.8", "8.8.4.4"]),
        ("Quad9", ["9.9.9.9", "149.112.112.112"])
    ]

    private var parsedServers: [String] {
        serversText.split(whereSeparator: { $0 == "," || $0 == " " || $0 == "\n" || $0 == "\t" || $0 == "，" || $0 == "、" })
            .map { String($0).trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    private var validationError: String? {
        if parsedServers.count > 8 { return "DNS 服务器最多 8 个。" }
        for s in parsedServers where !InputValidator.isValidDNSServer(s) {
            return "DNS 服务器地址不合法：\(s)（需为 IPv4 / IPv6 字面量）"
        }
        return nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: SBSpace.s4) {
            HStack(alignment: .top, spacing: SBSpace.s2_5) {
                Image(systemName: "globe").font(.system(size: 18, weight: .semibold)).foregroundStyle(SBColor.accent.text).frame(width: 24, height: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text("编辑 DNS 服务器").font(SBFont.dialogTitle).foregroundStyle(SBColor.text.primary)
                    Text("选择要修改的网络服务，并输入新的 DNS 服务器；提交后会展示影响清单并需要管理员授权。")
                        .font(SBFont.caption).foregroundStyle(SBColor.text.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("目标服务").font(SBFont.caption).foregroundStyle(SBColor.text.secondary)
                if services.isEmpty {
                    Text("没有已启用的网络服务").font(SBFont.callout).foregroundStyle(SBColor.text.tertiary)
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 8, alignment: .leading)], alignment: .leading, spacing: 6) {
                        ForEach(services) { service in
                            SBCheckbox(title: service.name, isOn: selected.contains(service.name)) { isOn in
                                if isOn { selected.insert(service.name) } else { selected.remove(service.name) }
                            }
                        }
                    }
                    Text("默认只选择 1 个网络服务，避免误覆盖其他网卡 / VPN 的 DNS；需要统一修改时再手动勾选。")
                        .font(SBFont.caption).foregroundStyle(SBColor.text.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("预设模板").font(SBFont.caption).foregroundStyle(SBColor.text.secondary)
                HStack(spacing: SBSpace.s2) {
                    ForEach(presets, id: \.name) { preset in
                        SBChip(title: preset.name, isSelected: parsedServers == preset.servers) {
                            serversText = preset.servers.joined(separator: ", ")
                            errorText = nil
                        }
                    }
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("DNS 服务器（逗号或空格分隔；留空 = 恢复 DHCP）").font(SBFont.caption).foregroundStyle(SBColor.text.secondary)
                TextField("例如 1.1.1.1, 1.0.0.1", text: $serversText)
                    .textFieldStyle(.plain)
                    .font(SBFont.monoM)
                    .foregroundStyle(SBColor.text.primary)
                    .padding(.horizontal, SBSpace.s2_5)
                    .frame(height: 32)
                    .background(SBColor.bg.sunken, in: RoundedRectangle(cornerRadius: SBRadius.md, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: SBRadius.md, style: .continuous).strokeBorder(effectiveError != nil ? SBColor.status.danger.fill : SBColor.border.control, lineWidth: effectiveError != nil ? 1.5 : 1))
                if let effectiveError {
                    Label(effectiveError, systemImage: "exclamationmark.circle.fill").font(SBFont.caption).foregroundStyle(SBColor.status.danger.text)
                }
                if let mixedHint {
                    Label(mixedHint, systemImage: "exclamationmark.triangle.fill")
                        .font(SBFont.caption).foregroundStyle(SBColor.status.warning.text)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            HStack(spacing: SBSpace.s2) {
                Spacer()
                SBButton(title: "取消", kind: .secondary) { dismiss() }.keyboardShortcut(.cancelAction)
                SBButton(title: parsedServers.isEmpty ? "恢复为 DHCP…" : "继续…", kind: .primary, isEnabled: !selected.isEmpty) {
                    guard let err = validationErrorForSubmit else {
                        onSubmit(parsedServers, selected)
                        return
                    }
                    errorText = err
                }
                .disabled(selected.isEmpty)
                .help(selected.isEmpty ? "至少选择一个网络服务" : "下一步展示影响清单并请求管理员授权")
            }
        }
        .padding(SBSpace.s6)
        .frame(width: 540)
        .background(SBColor.bg.elevated)
        .onAppear {
            // 默认仅勾选默认路由接口对应的服务（Wi-Fi 优先）；无法映射时选第一个已配置 DNS 的服务。
            let preferred = preferredService
            selected = preferred.map { [$0.name] } ?? []
            serversText = preferred.map { (currentServers[$0.name] ?? []).joined(separator: ", ") } ?? ""
            mixedHint = nil
        }
        .onChange(of: selected) { _, newValue in
            guard !newValue.isEmpty else {
                serversText = ""
                mixedHint = nil
                return
            }
            let configs = newValue.map { (currentServers[$0] ?? []).joined(separator: ",") }
            if Set(configs).count > 1 {
                serversText = ""
                mixedHint = "所选网络服务的 DNS 配置不一致，输入框已清空；提交后将统一设为同一组服务器。"
            } else {
                mixedHint = nil
                if serversText.isEmpty, let name = newValue.sorted().first {
                    serversText = (currentServers[name] ?? []).joined(separator: ", ")
                }
            }
        }
        .onChange(of: serversText) { _, _ in errorText = nil }
    }

    /// 默认路由是 Wi-Fi 接口时优先「Wi-Fi」服务；否则选已有自定义 DNS 的服务，再次第一个。
    private var preferredService: NetworkService? {
        if let route = store.defaultRoute,
           let wifiInterface = store.wifi.current?.interfaceName,
           route.interfaceName == wifiInterface,
           let wifi = services.first(where: { $0.name.localizedCaseInsensitiveContains("wi-fi") }) {
            return wifi
        }
        if let configured = services.first(where: { !(currentServers[$0.name] ?? []).isEmpty }) {
            return configured
        }
        return services.first
    }

    private var effectiveError: String? {
        errorText ?? validationError
    }

    private var validationErrorForSubmit: String? {
        if let validationError { return validationError }
        if selected.isEmpty { return "至少选择一个网络服务。" }
        return nil
    }
}
