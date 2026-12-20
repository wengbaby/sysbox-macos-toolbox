// ProxyBatchSheet.swift — 代理方案（预设）网格与批量应用/切换/停用的提权确认（AU-19b：从 ProxyView.swift 按职责拆出）
// 行为与视觉零变化：仅移动实现，方法体、文案、布局与确认面板内容未改；存储状态仍由 ProxyView 持有。

import SwiftUI
import AppKit
import MacToolboxCore

extension ProxyView {

    // MARK: - 方案列表

    /// G.1–G.4：内容宽 728/900 → 2 列；1068/1160 → 3 列；≥1300（1920 窗）→ 4 列，封顶 4（不得出现 5 列）。
    var profileColumnCount: Int {
        if pageWidth >= 1400 { return 4 }   // 1640 内容宽 → 4 列；再窄会跌破 320pt 单卡宽
        if pageWidth >= 1040 { return 3 }   // 1180 收起（1068）→ 3 列
        return 2
    }

    var profileColumns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: SBSpace.s3), count: profileColumnCount)
    }

    /// 方案区：网格直接吃满卡片区宽度（960 卡片区 680 → 2 列 ≥320 pt），不再套一层卡片内边距；
    /// 空态仍保留引导卡（P2 非目标：不改空态引导卡）。
    var profilesSection: some View {
        VStack(alignment: .leading, spacing: SBSpace.s3) {
            HStack(alignment: .firstTextBaseline, spacing: SBSpace.s3) {
                SBOverlineText(text: "方案 PROFILES")
                Text("命名方案 · \(store.proxyProfiles.count) 个")
                    .font(SBFont.section)
                    .foregroundStyle(SBColor.text.primary)
                Spacer(minLength: SBSpace.s2)
                if !store.proxyProfiles.isEmpty {
                    SBButton(title: "新建方案", systemImage: "plus", kind: .secondary, size: .small) { newProfile() }
                    SBButton(title: "导出（不含凭据）", systemImage: "square.and.arrow.up", kind: .ghost, size: .small) {
                        exportProfiles()
                    }
                }
            }
            if store.proxyProfiles.isEmpty {
                SBCard(padding: SBSpace.s5, spacing: SBSpace.s3) {
                    SBEmptyState(kind: .noData, title: "还没有代理方案",
                                 message: "新建一个方案来快速切换系统代理；例如本地抓包 127.0.0.1:8888 或公司内网代理。",
                                 primaryTitle: "新建方案", primaryImage: "plus",
                                 primaryAction: { newProfile() })
                }
            } else {
                LazyVGrid(columns: profileColumns, alignment: .leading, spacing: SBSpace.s3) {
                    ForEach(store.proxyProfiles) { profile in
                        profileTile(profile)
                    }
                }
            }
            Text("当前版本不支持需要用户名/密码的代理认证：方案不包含凭据字段，也不会写入系统钥匙串。需要认证的代理请在「系统设置 → 网络 → 代理」中配置；本页导出的 JSON 不含任何凭据。")
                .font(SBFont.caption)
                .foregroundStyle(SBColor.text.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    func profileTile(_ profile: ProxyProfile) -> some View {
        let isSelected = selectedProfileID == profile.id
        let isActiveProfile = activeProfile?.id == profile.id
        return VStack(alignment: .leading, spacing: SBSpace.s2) {
            HStack(spacing: SBSpace.s2) {
                Circle()
                    .fill(isActiveProfile ? SBColor.accent.fill : SBColor.border.control)
                    .frame(width: 7, height: 7)
                    .accessibilityHidden(true)
                Text(profile.name)
                    .font(isSelected ? SBFont.bodyStrong : SBFont.bodyMedium)
                    .foregroundStyle(SBColor.text.primary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 0)
                if isActiveProfile {
                    SBStatusBadge(text: "当前生效", kind: .accent, systemImage: "checkmark.circle.fill", compact: true)
                }
            }
            Text(configSummaryLine(profile.configuration))
                .font(SBFont.monoS)
                .foregroundStyle(SBColor.text.secondary)
                .lineLimit(2)
                .truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: SBSpace.s2) {
                SBButton(title: "编辑", kind: .secondary, size: .small) { loadIntoEditor(profile) }
                if !isActiveProfile {
                    SBButton(title: "切换", kind: .ghost, size: .small, help: "切换前自动保存快照；写入需管理员授权") {
                        askSwitch(profile)
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .padding(SBSpace.s3)
        .frame(maxWidth: .infinity, minHeight: 96, alignment: .topLeading)
        .background(isSelected ? SBColor.accent.selection(for: colorScheme) : SBColor.bg.sunken,
                    in: RoundedRectangle(cornerRadius: SBRadius.md, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: SBRadius.md, style: .continuous)
            .strokeBorder(isSelected ? SBColor.accent.border : SBColor.border.hairline, lineWidth: 1))
        .contentShape(RoundedRectangle(cornerRadius: SBRadius.md, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("方案 \(profile.name)")
        .accessibilityValue(isActiveProfile ? "当前生效" : (isSelected ? "正在编辑" : "未选中"))
    }


    func configSummaryLine(_ config: ProxyConfiguration) -> String {
        if config.isDirect {
            return config.bypassDomains.isEmpty ? "直连 · 无忽略列表" : "直连 · 忽略 \(config.bypassDomains.count) 项"
        }
        var parts: [String] = []
        if config.http.enabled { parts.append("HTTP \(config.http.host):\(config.http.port)") }
        if config.https.enabled {
            if config.http.enabled, config.https.host == config.http.host, config.https.port == config.http.port {
                parts.append("HTTPS 同 HTTP")
            } else { parts.append("HTTPS \(config.https.host):\(config.https.port)") }
        }
        if config.socks.enabled { parts.append("SOCKS \(config.socks.host):\(config.socks.port)") }
        if config.pacEnabled { parts.append("PAC \(config.pacURL)") }
        if config.autoDiscoveryEnabled { parts.append("WPAD") }
        if !config.bypassDomains.isEmpty { parts.append("忽略 \(config.bypassDomains.count) 项") }
        return parts.joined(separator: " · ")
    }

    func exportProfiles() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(store.proxyProfiles), let text = String(data: data, encoding: .utf8) else {
            toasts.show(kind: .error, title: "导出代理方案失败", message: "无法编码方案列表。", mergeKey: "export-fail")
            return
        }
        preview = SBPreviewPayload(title: "导出代理方案（不含凭据）", subtitle: "\(store.proxyProfiles.count) 个方案 · JSON · 已剔除任何密码字段", systemImage: "square.and.arrow.up", text: text)
    }

    // MARK: - 编辑动作

    func loadIntoEditor(_ profile: ProxyProfile) {
        selectedProfileID = profile.id
        editorActive = true
        draftName = profile.name
        draft = profile.configuration
        let c = profile.configuration
        httpsSameAsHttp = c.https.enabled && c.http.enabled ? (c.https.host == c.http.host && c.https.port == c.http.port) : false
        let bound = profile.services ?? []
        draftServices = Set(bound.isEmpty ? enabledServices.map(\.name) : bound.filter { name in store.proxyServices.contains(where: { $0.name == name && $0.isEnabled }) })
        editorError = nil
        editorNote = nil
        probeResult = nil
        scheduleProbe()
    }

    func newProfile() {
        selectedProfileID = nil
        editorActive = true
        draftName = ""
        draft = ProxyConfiguration()
        httpsSameAsHttp = true
        draftServices = Set(enabledServices.map(\.name))
        editorError = nil
        editorNote = nil
        probeResult = nil
    }

    /// 把当前系统代理配置载入编辑区（不写系统），用于「未匹配命名方案」时一键存为可复用方案。
    func captureCurrentConfig() {
        guard !currentConfig.isDirect else {
            toasts.show(kind: .info, title: "当前为直连", message: "没有可保存的代理配置；请先在编辑区填写并应用。", mergeKey: "capture-direct")
            return
        }
        selectedProfileID = nil
        editorActive = true
        draftName = "当前配置 \(SBFormat.shortTime(Date()))"
        draft = currentConfig
        httpsSameAsHttp = currentConfig.https.enabled && currentConfig.http.enabled
            && currentConfig.https.host == currentConfig.http.host
            && currentConfig.https.port == currentConfig.http.port
        draftServices = Set(enabledServices.map(\.name))
        editorError = nil
        editorNote = "已读取当前系统代理配置，确认后点「保存方案」即可复用。"
        probeResult = nil
    }

    /// 停用系统代理：写入直连配置（.direct），保留快照可回滚。
    func askDisableProxy() {
        let targets = enabledServices.map(\.name)
        guard !targets.isEmpty else {
            toasts.show(kind: .warning, title: "没有可停用的网络服务", message: "系统网络服务均未启用。", mergeKey: "no-service")
            return
        }
        confirm = SBConfirmRequest(
            kind: .warning,
            systemImage: "power",
            title: "停用系统代理？",
            message: "将把所有已启用的网络服务恢复为直连（关闭 HTTP / HTTPS / SOCKS / PAC / WPAD 与忽略列表）。写入前自动保存快照，可一键回滚。",
            impacts: [
                SBImpactItem(label: "目标服务", value: targets.joined(separator: "、")),
                SBImpactItem(label: "当前配置", value: configSummaryLine(currentConfig)),
                SBImpactItem(label: "新配置", value: "直连（系统无代理）"),
                SBImpactItem(label: "可逆性", value: "是，写入前自动保存快照"),
                SBImpactItem(label: "权限级别", value: "管理员授权（每次认证）")
            ],
            requiresAdmin: true,
            confirmTitle: "授权并停用",
            onConfirm: { [store] in
                let result = await store.applyProxy(.direct, to: targets, confirmed: true, reason: "停用系统代理")
                return proxyConfirmOutcome(result)
            })
    }

    func cancelEditing() {
        editorError = nil
        editorNote = nil
        if let id = selectedProfileID, let profile = store.proxyProfiles.first(where: { $0.id == id }) {
            loadIntoEditor(profile)
        } else if let first = store.proxyProfiles.first {
            loadIntoEditor(first)
        } else {
            editorActive = false
            draftName = ""
            draft = ProxyConfiguration()
        }
    }

    func saveProfile() {
        let config = finalConfiguration()
        if let error = validateConfig(config, requireName: true) {
            editorError = error
            editorNote = nil
            return
        }
        editorError = nil
        let name = draftName.trimmingCharacters(in: .whitespacesAndNewlines)
        let services = Array(draftServices)
        let savedConfiguration = config
        Task {
            let result = await store.saveProxyProfile(name: name, configuration: savedConfiguration, services: services.isEmpty ? nil : services)
            if result.success {
                editorNote = "已保存方案「\(name)」（本机偏好；应用代理需另行确认并授权）。"
                if let profile = store.proxyProfiles.first(where: { $0.name == name }) {
                    await MainActor.run {
                        selectedProfileID = profile.id
                        draft = profile.configuration
                    }
                }
            } else {
                editorError = result.message
            }
        }
    }

    func askApplyDraft() {
        let config = finalConfiguration()
        if let error = validateConfig(config, requireName: false) {
            editorError = error
            return
        }
        editorError = nil
        let services = draftServices.filter { name in enabledServices.contains(where: { $0.name == name }) }
        guard !services.isEmpty else {
            editorError = "至少选择一个已启用的网络服务。"
            return
        }
        let name = draftName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "未命名方案" : draftName.trimmingCharacters(in: .whitespacesAndNewlines)
        let diffLines: [String]
        if let first = services.first, let before = store.proxyConfigurations[first] {
            diffLines = config.differences(from: before)
        } else { diffLines = [] }
        var impacts: [SBImpactItem] = [
            SBImpactItem(label: "目标服务", value: services.sorted().joined(separator: "、")),
            SBImpactItem(label: "写入配置", value: config.summary + " · " + configSummaryLine(config)),
            SBImpactItem(label: "前后差异", value: diffLines.isEmpty ? "无变化（配置与当前一致）" : diffLines.joined(separator: "；")),
            SBImpactItem(label: "修改前快照", value: "自动保存，可通过「恢复上一快照」回滚"),
            SBImpactItem(label: "可逆性", value: "是，回滚同样回读校验并写审计")
        ]
        if let probe = probeResult, !probe.isReachable {
            // 追加而不是覆盖第 3 项「前后差异」：端口不通时最需要核对配置差异（Ponytail P1-4）。
            impacts.append(SBImpactItem(label: "端口预检", value: "目标端口无响应（\(probe.summary)）；仍可启用"))
        }
        confirm = SBConfirmRequest(
            kind: .warning,
            systemImage: "arrow.triangle.swap",
            title: "应用代理方案「\(name)」到 \(services.count) 个服务？",
            message: "写入系统网络服务的代理配置（HTTP / HTTPS / SOCKS / PAC / 忽略列表）。SysBox 会在写入前自动保存当前配置快照，写入后回读校验。",
            impacts: impacts,
            requiresAdmin: true,
            confirmTitle: "授权并应用",
            onConfirm: { [store] in
                let result = await store.applyProxy(config, to: services.sorted(), confirmed: true, reason: "应用方案「\(name)」")
                return proxyConfirmOutcome(result)
            })
    }

    func askSwitch(_ profile: ProxyProfile) {
        let targets = (profile.services?.filter { name in enabledServices.contains(where: { $0.name == name }) } ?? [])
        let services = targets.isEmpty ? enabledServices.map(\.name) : targets
        guard !services.isEmpty else {
            toasts.show(kind: .warning, title: "没有可应用方案的网络服务", message: "请先确认系统网络服务处于启用状态。", mergeKey: "no-service")
            return
        }
        let diffLines: [String]
        if let first = services.first, let before = store.proxyConfigurations[first] {
            diffLines = profile.configuration.differences(from: before)
        } else { diffLines = [] }
        confirm = SBConfirmRequest(
            kind: .warning,
            systemImage: "arrow.triangle.swap",
            title: "切换到代理方案「\(profile.name)」？",
            message: "将把该方案写入所选网络服务，覆盖当前系统代理配置。切换前自动保存修改前快照，可随时回滚。",
            impacts: [
                SBImpactItem(label: "目标服务", value: services.joined(separator: "、")),
                SBImpactItem(label: "目标配置", value: configSummaryLine(profile.configuration)),
                SBImpactItem(label: "前后差异", value: diffLines.isEmpty ? "无变化（配置与当前一致）" : diffLines.joined(separator: "；")),
                SBImpactItem(label: "修改前快照", value: "自动保存，可一键回滚")
            ],
            requiresAdmin: true,
            confirmTitle: "授权并切换",
            onConfirm: { [store] in
                let result = await store.applyProxy(profile.configuration, to: services, confirmed: true, reason: "切换代理方案「\(profile.name)」")
                return proxyConfirmOutcome(result)
            })
    }

    /// 失败则返回错误文案并保留确认面板；用户取消系统授权视为已结束（关闭 Sheet，不改配置）。
    func proxyConfirmOutcome(_ result: ActionResult) -> String? {
        if result.success { return nil }
        if result.message.contains("取消") { return nil }
        return result.message
    }
}
