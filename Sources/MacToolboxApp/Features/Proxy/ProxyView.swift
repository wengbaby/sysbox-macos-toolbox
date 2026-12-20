// ProxyView.swift — 代理（⌘4）：当前生效摘要 + 命名方案 + 编辑 + 端口预检 + 快照回滚 + 外部变更横幅（DESIGN-SYSTEM §8.4）
// 评审边界：写操作经预确认 + 系统授权；失败不乐观翻转，成功以核心层回读为准；成功/失败由 ToolboxStore 回读后写入。

import SwiftUI
import AppKit
import MacToolboxCore

struct ProxyView: View {
    @EnvironmentObject private var store: ToolboxStore
    @Environment(AppModel.self) private var app
    @Environment(SBToastCenter.self) private var toasts
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var selectedProfileID: UUID? = nil
    @State private var editorActive = false
    @State private var draftName = ""
    @State private var draft = ProxyConfiguration()
    @State private var httpsSameAsHttp = true
    @State private var draftServices: Set<String> = []
    @State private var editorError: String? = nil
    @State private var editorNote: String? = nil
    @State private var probeResult: SBPortProbeResult? = nil
    @State private var probing = false
    @State private var probeTask: Task<Void, Never>? = nil
    @State private var confirm: SBConfirmRequest? = nil
    @State private var preview: SBPreviewPayload? = nil
    @State private var rolledBackIDs: Set<UUID> = []
    @State private var didLoad = false
    /// 页面内容宽度（窗宽 − 侧栏）：决定方案网格列数与编辑器单/双栏（v0.8 验收 G.1–G.6）。
    @State private var pageWidth: CGFloat = 0

    // MARK: - 派生状态

    private var enabledServices: [NetworkService] { store.proxyServices.filter { $0.isEnabled } }
    private var activeService: NetworkService? { enabledServices.first }
    private var currentConfig: ProxyConfiguration {
        guard let name = activeService?.name else { return .direct }
        return store.proxyConfigurations[name] ?? ProxyConfiguration()
    }
    private var activeProfile: ProxyProfile? {
        store.proxyProfiles.first(where: { $0.configuration.normalizedEquals(currentConfig) })
    }
    private var sortedSnapshots: [ProxySnapshot] { store.proxySnapshots.reversed() }

    var body: some View {
        SBPageScroll(spacing: SBSpace.s4) {
            if let change = store.externalProxyChange {
                externalChangeBanner(change)
            }
            if let error = store.lastProxyError {
                SBInlineBanner(kind: .danger, title: "无法读取代理配置", message: error) {
                    SBButton(title: "重试", kind: .secondary, size: .small) { sbRun { await store.refreshProxy() } }
                }
            }
            summaryCard
            // 方案网格吃满内容宽（960 → 2 列，1180/1440 → 2–3 列，1920 封顶 4 列）；编辑器单独占满一行。
            profilesSection
            if editorActive { editorCard }
            snapshotsCard
        }
        .sbMeasureWidth(into: $pageWidth)
        .task {
            guard !didLoad else { return }
            didLoad = true
            await store.refreshProxy()
            if !editorActive, let first = store.proxyProfiles.first {
                loadIntoEditor(first)
            }
        }
        .onChange(of: app.refreshToken) { _, _ in sbRun { await store.refreshProxy() } }
        .onChange(of: draft.http) { _, _ in scheduleProbe() }
        .onChange(of: draft.https) { _, _ in scheduleProbe() }
        .onChange(of: draft.socks) { _, _ in scheduleProbe() }
        .onChange(of: draft.http.enabled) { _, enabled in
            // HTTP 关闭时「HTTPS 同 HTTP」没有可复制的端点，强制关闭以免隐藏输入框。
            if !enabled { httpsSameAsHttp = false }
            scheduleProbe()
        }
        .onChange(of: httpsSameAsHttp) { _, _ in scheduleProbe() }
        .onDisappear { probeTask?.cancel() }
        .sheet(item: $confirm) { request in SBConfirmSheet(request: request) }
        .sheet(item: $preview) { payload in
            SBTextPreviewSheet(title: payload.title, subtitle: payload.subtitle, systemImage: payload.systemImage, text: payload.text)
        }
    }

    // MARK: - 外部变更横幅

    private func externalChangeBanner(_ change: ExternalProxyChange) -> some View {
        SBInlineBanner(kind: .warning,
                       title: "检测到外部程序修改了代理设置",
                       message: "\(SBFormat.time(change.detectedAt)) · \(change.differences.joined(separator: "；"))") {
            SBButton(title: "查看差异", kind: .secondary, size: .small) {
                var lines = change.differences.map { "• " + $0 }
                lines.append("")
                lines.append("外部写入后的配置：")
                for (service, config) in change.configurations.sorted(by: { $0.key < $1.key }) {
                    lines.append("  \(service)：\(config.summary)")
                }
                lines.append("")
                lines.append("SysBox 不会自动覆盖外部修改；请选择「以我的方案覆盖」或「仅查看」。")
                preview = SBPreviewPayload(title: "外部代理变更差异", subtitle: SBFormat.time(change.detectedAt), systemImage: "exclamationmark.triangle.fill", text: lines.joined(separator: "\n"))
            }
            SBButton(title: "以我的方案覆盖", kind: .primary, size: .small) { overrideExternalChange(change) }
            SBLinkButton(title: "仅查看") { store.dismissExternalProxyChange() }
        }
    }

   private func overrideExternalChange(_ change: ExternalProxyChange) {
        let targets = enabledServices.map(\.name)
        guard !targets.isEmpty else {
            toasts.show(kind: .warning, title: "没有可应用方案的网络服务", message: "请先确认系统网络服务处于启用状态。", mergeKey: "no-service")
            return
        }
        // 只使用当前选中 / 生效方案，不再盲选第一个方案（Ponytail P2-3）。
        let profile: ProxyProfile? = store.proxyProfiles.first(where: { $0.id == selectedProfileID }) ?? activeProfile
        let config: ProxyConfiguration
        let label: String
        if let profile {
            config = profile.configuration
            label = "方案「\(profile.name)」"
        } else if editorActive, validateConfig(finalConfiguration(), requireName: false) == nil {
            config = finalConfiguration()
            label = draftName.isEmpty ? "编辑中的配置" : "方案「\(draftName)」"
        } else {
            toasts.show(kind: .info, title: "没有可覆盖的本地方案", message: "新建并保存一个代理方案后，再用它覆盖外部修改。", mergeKey: "no-override")
            return
        }
        confirm = SBConfirmRequest(
            kind: .warning,
            systemImage: "arrow.triangle.swap",
            title: "以我的方案覆盖外部代理修改？",
            message: "将把 \(label) 写到 \(targets.joined(separator: "、"))，覆盖第三方工具刚刚写入的配置。写入前会自动保存修改前快照，可随时回滚。",
            impacts: [
                SBImpactItem(label: "目标服务", value: targets.joined(separator: "、")),
                SBImpactItem(label: "写入配置", value: config.summary + " · " + configSummaryLine(config)),
                SBImpactItem(label: "外部差异", value: change.differences.joined(separator: "；")),
                SBImpactItem(label: "可逆性", value: "是，写入前自动保存快照，可一键回滚")
            ],
            requiresAdmin: true,
            confirmTitle: "覆盖并应用",
            onConfirm: { [store] in
                let result = await store.applyProxy(config, to: targets, confirmed: true, reason: "覆盖外部代理变更（\(label)）")
                if result.success { store.dismissExternalProxyChange() }
                return proxyConfirmOutcome(result)
            })
    }

    // MARK: - 生效摘要

    private var summaryCard: some View {
        let serviceNames = enabledServices.map(\.name)
        let title: String
        if serviceNames.isEmpty {
            title = "未检测到已启用的网络服务"
        } else if let route = store.defaultRoute?.interfaceName {
            title = "\(serviceNames.count) 个服务已启用 · 默认路由 \(route)"
        } else {
            title = "\(serviceNames.count) 个服务已启用"
        }
        return SBCard(overline: "当前生效", title: title, padding: SBSpace.s5, spacing: SBSpace.s3) {
            if !store.proxyLoaded {
                HStack(spacing: SBSpace.s2) {
                    SBSkeletonBlock(height: 22, width: 120)
                    SBSkeletonBlock(height: 22, width: 120)
                    SBSkeletonBlock(height: 22, width: 100)
                }
            } else {
                HStack(spacing: SBSpace.s2) {
                    protocolChip("HTTP", enabled: currentConfig.http.enabled, value: currentConfig.http.enabled ? "\(currentConfig.http.host):\(currentConfig.http.port)" : "未启用")
                    protocolChip("HTTPS", enabled: currentConfig.https.enabled, value: currentConfig.https.enabled ? "\(currentConfig.https.host):\(currentConfig.https.port)" : "未启用")
                    protocolChip("SOCKS", enabled: currentConfig.socks.enabled, value: currentConfig.socks.enabled ? "\(currentConfig.socks.host):\(currentConfig.socks.port)" : "未启用")
                    protocolChip("PAC", enabled: currentConfig.pacEnabled, value: currentConfig.pacEnabled ? currentConfig.pacURL : "未启用")
                    protocolChip("忽略列表", enabled: !currentConfig.bypassDomains.isEmpty, value: "\(currentConfig.bypassDomains.count) 项")
                    Spacer(minLength: 0)
                }
                Text(summaryFootnote)
                    .font(SBFont.caption)
                    .foregroundStyle(SBColor.text.tertiary)
                HStack(spacing: SBSpace.s2) {
                    SBButton(title: "从当前配置存为方案", systemImage: "plus.square.on.square", kind: .secondary, size: .small,
                             isEnabled: !currentConfig.isDirect,
                             help: currentConfig.isDirect ? "当前为直连，没有可保存的代理配置" : "把当前系统代理配置载入编辑区，确认后保存为命名方案") {
                        captureCurrentConfig()
                    }
                    if !currentConfig.isDirect {
                        SBButton(title: "停用代理", systemImage: "power", kind: .ghost, size: .small,
                                 help: "把所有已启用网络服务恢复为直连（需管理员授权，可回滚）") {
                            askDisableProxy()
                        }
                    }
                    Spacer(minLength: 0)
                }
            }
        }
    }

    private var summaryFootnote: String {
        if let profile = activeProfile {
            return "当前配置匹配方案「\(profile.name)」· 生效范围：\(enabledServices.map(\.name).joined(separator: "、"))"
        }
        return currentConfig.isDirect
            ? "直连（未启用任何代理协议）· 生效服务：\(enabledServices.map(\.name).joined(separator: "、"))"
            : "当前配置未匹配任何命名方案（可能是外部写入或手动编辑）· 生效服务：\(enabledServices.map(\.name).joined(separator: "、"))"
    }

    private func protocolChip(_ name: String, enabled: Bool, value: String) -> some View {
        HStack(spacing: 6) {
            Circle()
                .fill(enabled ? SBColor.accent.fill : Color.clear)
                .overlay(Circle().strokeBorder(enabled ? SBColor.accent.fill : SBColor.border.control, lineWidth: 1.2))
                .frame(width: 7, height: 7)
            Text(name).font(SBFont.captionMedium).foregroundStyle(enabled ? SBColor.text.primary : SBColor.text.secondary)
            Text(value)
                .font(SBFont.monoS)
                .foregroundStyle(enabled ? SBColor.text.primary : SBColor.text.tertiary)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .padding(.horizontal, SBSpace.s2_5)
        .frame(height: 28)
        .background(SBColor.bg.sunken, in: RoundedRectangle(cornerRadius: SBRadius.md, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: SBRadius.md, style: .continuous).strokeBorder(SBColor.border.hairline, lineWidth: 1))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(name)：\(enabled ? value : "未启用")")
    }

    // MARK: - 方案列表

    /// G.1–G.4：内容宽 728/900 → 2 列；1068/1160 → 3 列；≥1300（1920 窗）→ 4 列，封顶 4（不得出现 5 列）。
    private var profileColumnCount: Int {
        if pageWidth >= 1400 { return 4 }   // 1640 内容宽 → 4 列；再窄会跌破 320pt 单卡宽
        if pageWidth >= 1040 { return 3 }   // 1180 收起（1068）→ 3 列
        return 2
    }

    private var profileColumns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: SBSpace.s3), count: profileColumnCount)
    }

    /// 方案区：网格直接吃满卡片区宽度（960 卡片区 680 → 2 列 ≥320 pt），不再套一层卡片内边距；
    /// 空态仍保留引导卡（P2 非目标：不改空态引导卡）。
    private var profilesSection: some View {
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

    private func profileTile(_ profile: ProxyProfile) -> some View {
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

    @Environment(\.colorScheme) private var colorScheme

    private func configSummaryLine(_ config: ProxyConfiguration) -> String {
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

    private func exportProfiles() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(store.proxyProfiles), let text = String(data: data, encoding: .utf8) else {
            toasts.show(kind: .error, title: "导出代理方案失败", message: "无法编码方案列表。", mergeKey: "export-fail")
            return
        }
        preview = SBPreviewPayload(title: "导出代理方案（不含凭据）", subtitle: "\(store.proxyProfiles.count) 个方案 · JSON · 已剔除任何密码字段", systemImage: "square.and.arrow.up", text: text)
    }

    // MARK: - 编辑器

    private var editorCard: some View {
        SBCard(overline: editorActive ? (selectedProfileID == nil ? "新建方案" : "编辑方案") : "编辑",
               title: editorTitle, padding: SBSpace.s5, spacing: SBSpace.s3) {
            if !editorActive {
                SBEmptyState(kind: .noData, title: "选择一个方案或新建",
                             message: "从左侧选择一个方案载入编辑区，或新建一个命名方案。",
                             primaryTitle: "新建方案", primaryImage: "plus", primaryAction: { newProfile() })
            } else {
                editorForm
            }
        }
    }

    private var editorTitle: String {
        if !editorActive { return "未选择方案" }
        return draftName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "未命名新方案" : draftName
    }

    /// G.6：960（内容宽 728）单栏；≥1180（900+）双栏。表单内部可滚，底部操作栏固定吸底（G.7）。
    private var editorUsesTwoColumns: Bool { pageWidth >= 820 }

    @ViewBuilder private var editorForm: some View {
        // 动作栏放在表单之前：页面本身可滚动，放底部会掉到窗口外（G.7）。
        editorActionBar
        Rectangle().fill(SBColor.border.hairline).frame(height: 1)

        ScrollView {
            Group {
                if editorUsesTwoColumns {
                    HStack(alignment: .top, spacing: SBSpace.s4) {
                        // 两栏必须各自包成一个 VStack：@ViewBuilder 返回多个 sibling 时
                        // HStack 会把每个 sibling 当成独立列（1180 下会碎成 8–9 个窄列）。
                        VStack(alignment: .leading, spacing: SBSpace.s3) { editorIdentityColumn }
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                        VStack(alignment: .leading, spacing: SBSpace.s3) { editorEndpointColumn }
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                    }
                } else {
                    VStack(alignment: .leading, spacing: SBSpace.s3) {
                        editorIdentityColumn
                        editorEndpointColumn
                    }
                }
            }
            .frame(maxWidth: editorUsesTwoColumns ? 960 : .infinity, alignment: .leading)
        }
        .frame(maxHeight: 320)

        editorMessages
        Text("写入经系统管理员授权，每次认证、不缓存密码；写入后自动回读校验，不一致时尝试自动恢复修改前快照。Host、端口、PAC URL 与忽略条目均在本机校验。")
            .font(SBFont.caption)
            .foregroundStyle(SBColor.text.tertiary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var editorActionBar: some View {
        HStack(spacing: SBSpace.s2) {
            SBButton(title: "取消", kind: .secondary, size: .small) { cancelEditing() }
            SBButton(title: "保存方案", systemImage: "square.and.arrow.down", kind: .secondary, size: .small,
                     isEnabled: liveValidationError == nil,
                     help: liveValidationError ?? "保存为命名方案（本机偏好，不写系统代理）") {
                saveProfile()
            }
            Spacer(minLength: 0)
            SBButton(title: "应用到 \(draftServices.count) 个服务", systemImage: "checkmark.circle", kind: .primary, size: .small,
                     isEnabled: !draftServices.isEmpty && !enabledServices.isEmpty,
                     help: draftServices.isEmpty ? "至少选择一个网络服务" : "写入前展示影响清单并调用系统管理员授权") {
                askApplyDraft()
            }
        }
        .padding(.top, SBSpace.s1)
    }

    /// G.9：校验失败给行内提示，并让「保存方案」保持 disabled。
    private var liveValidationError: String? {
        if draftName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "方案名称不能为空。" }
        return validateConfig(finalConfiguration(), requireName: false)
    }

    @ViewBuilder private var editorMessages: some View {
        if let editorError {
            Label(editorError, systemImage: "exclamationmark.circle.fill")
                .font(SBFont.caption)
                .foregroundStyle(SBColor.status.danger.text)
                .fixedSize(horizontal: false, vertical: true)
        } else if let liveValidationError {
            Label(liveValidationError, systemImage: "info.circle")
                .font(SBFont.caption)
                .foregroundStyle(SBColor.text.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        if let editorNote {
            Label(editorNote, systemImage: "checkmark.circle.fill")
                .font(SBFont.caption)
                .foregroundStyle(SBColor.status.success.text)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// 左栏：名称 + 生效服务 + 协议开关。
    @ViewBuilder private var editorIdentityColumn: some View {
        // 名称 + 应用到服务
        VStack(alignment: .leading, spacing: 6) {
            SBTextField("方案名称", placeholder: "例如：本地抓包", text: $draftName, help: "唯一名称，不超过 64 个字符")
        }
        VStack(alignment: .leading, spacing: 6) {
            Text("应用到")
                .font(SBFont.caption)
                .foregroundStyle(SBColor.text.secondary)
            if store.proxyServices.isEmpty {
                Text("未发现网络服务（稍后重试或检查系统网络设置）。")
                    .font(SBFont.caption)
                    .foregroundStyle(SBColor.text.tertiary)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 6, alignment: .leading)], alignment: .leading, spacing: 4) {
                    ForEach(store.proxyServices) { service in
                        SBCheckbox(title: service.isEnabled ? service.name : "\(service.name)（未连接）",
                                   isOn: draftServices.contains(service.name),
                                   help: service.isEnabled ? "应用到 \(service.name)" : "该服务未启用 / 未连接，不建议写入",
                                   isEnabled: service.isEnabled) { isOn in
                            if isOn { draftServices.insert(service.name) } else { draftServices.remove(service.name) }
                        }
                    }
                }
            }
        }

        // 协议开关
        HStack(spacing: SBSpace.s4) {
            SBCheckbox(title: "HTTP", isOn: $draft.http.enabled)
            SBCheckbox(title: "HTTPS", isOn: $draft.https.enabled)
            SBCheckbox(title: "SOCKS", isOn: $draft.socks.enabled)
        }
        HStack(spacing: SBSpace.s4) {
            SBCheckbox(title: "PAC", isOn: $draft.pacEnabled)
            SBCheckbox(title: "自动代理发现（WPAD）", isOn: $draft.autoDiscoveryEnabled)
        }
    }

    /// 右栏：端点 + PAC URL + 忽略列表。
    @ViewBuilder private var editorEndpointColumn: some View {
        // HTTP
        if draft.http.enabled || draft.https.enabled || draft.socks.enabled {
            VStack(alignment: .leading, spacing: SBSpace.s2) {
                if draft.http.enabled {
                    HStack(alignment: .bottom, spacing: SBSpace.s2) {
                        SBTextField("HTTP Host", placeholder: "127.0.0.1", text: $draft.http.host, mono: true, width: 170)
                        SBTextField("Port", placeholder: "8888", text: portBinding(\.http), mono: true, width: 78)
                        Spacer(minLength: 0)
                    }
                }
                if draft.https.enabled {
                    if draft.http.enabled {
                        SBCheckbox(title: "HTTPS 与 HTTP 使用相同主机与端口", isOn: $httpsSameAsHttp)
                    }
                    if !httpsSameAsHttp || !draft.http.enabled {
                        HStack(alignment: .bottom, spacing: SBSpace.s2) {
                            SBTextField("HTTPS Host", placeholder: "127.0.0.1", text: $draft.https.host, mono: true, width: 170)
                            SBTextField("Port", placeholder: "8888", text: portBinding(\.https), mono: true, width: 78)
                            Spacer(minLength: 0)
                        }
                    }
                }
                if draft.socks.enabled {
                    HStack(alignment: .bottom, spacing: SBSpace.s2) {
                        SBTextField("SOCKS Host", placeholder: "127.0.0.1", text: $draft.socks.host, mono: true, width: 170)
                        SBTextField("Port", placeholder: "1080", text: portBinding(\.socks), mono: true, width: 78)
                        Spacer(minLength: 0)
                    }
                }
                probeLine
            }
        }
        if draft.pacEnabled || !draft.pacURL.isEmpty {
            SBTextField("PAC URL", placeholder: "https://example.com/proxy.pac", text: $draft.pacURL, mono: true, help: "仅支持 http、https 或合法本地 file URL")
        }

        // 忽略列表
        VStack(alignment: .leading, spacing: 4) {
            Text("忽略列表（每行一项）")
                .font(SBFont.caption)
                .foregroundStyle(SBColor.text.secondary)
            TextEditor(text: bypassBinding)
                .font(SBFont.monoM)
                .foregroundStyle(SBColor.text.primary)
                .scrollContentBackground(.hidden)
                .padding(6)
                .frame(height: 76)
                .background(SBColor.bg.sunken, in: RoundedRectangle(cornerRadius: SBRadius.md, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: SBRadius.md, style: .continuous).strokeBorder(SBColor.border.control, lineWidth: 1))
                .accessibilityLabel("忽略列表，每行一项")
        }
    }

    @ViewBuilder private var probeLine: some View {
        if probing {
            HStack(spacing: 6) {
                ProgressView().controlSize(.mini)
                Text("端口预检中…（超时 300 ms）").font(SBFont.caption).foregroundStyle(SBColor.text.tertiary)
            }
        } else if let probe = probeResult {
            let portText = probeTarget().map { ":\($0.port)" } ?? ""
            HStack(spacing: 6) {
                Image(systemName: probe.isReachable ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                Text(probe.isReachable ? "端口 \(portText) \(probe.summary)" : "端口 \(portText) \(probe.summary) · 仍可保存并稍后启用")
                Spacer(minLength: 0)
            }
            .font(SBFont.caption)
            .foregroundStyle(probe.isReachable ? SBColor.status.success.text : SBColor.status.warning.text)
        }
    }

    private func portBinding(_ keyPath: WritableKeyPath<ProxyConfiguration, ProxyEndpoint>) -> Binding<String> {
        Binding(get: {
            let p = draft[keyPath: keyPath].port
            return p > 0 ? String(p) : ""
        }, set: { newValue in
            // 仅接受 ASCII 数字；过滤 Unicode 数字，避免 Int(...) 解析失败把端口清零。
            let digits = newValue.filter { $0.isASCII && $0.isNumber }
            draft[keyPath: keyPath].port = Int(digits) ?? 0
        })
    }

    private var bypassBinding: Binding<String> {
        Binding(get: { draft.bypassDomains.joined(separator: "\n") }, set: { newValue in
            draft.bypassDomains = newValue.split(whereSeparator: \.isNewline).map { String($0) }.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        })
    }

    private func finalConfiguration() -> ProxyConfiguration {
        var cfg = draft
        if cfg.https.enabled && cfg.http.enabled && httpsSameAsHttp {
            cfg.https = ProxyEndpoint(enabled: true, host: cfg.http.host, port: cfg.http.port)
        }
        cfg.bypassDomains = cfg.bypassDomains.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return cfg
    }

    private func validateConfig(_ config: ProxyConfiguration, requireName: Bool) -> String? {
        if requireName {
            let name = draftName.trimmingCharacters(in: .whitespacesAndNewlines)
            if name.isEmpty { return "方案名称不能为空。" }
            if name.count > 64 { return "方案名称不能超过 64 个字符。" }
        }
        do {
            try config.validate()
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    // MARK: - 编辑动作

    private func loadIntoEditor(_ profile: ProxyProfile) {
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

    private func newProfile() {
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
    private func captureCurrentConfig() {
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
    private func askDisableProxy() {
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

    private func cancelEditing() {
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

    private func saveProfile() {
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

    private func askApplyDraft() {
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

    private func askSwitch(_ profile: ProxyProfile) {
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
    private func proxyConfirmOutcome(_ result: ActionResult) -> String? {
        if result.success { return nil }
        if result.message.contains("取消") { return nil }
        return result.message
    }

    // MARK: - 快照与回滚

    private var snapshotsCard: some View {
        SBCard(overline: "快照与回滚", title: "修改前自动留档 · 回读校验", padding: SBSpace.s5, spacing: SBSpace.s3) {
            HStack {
                Text("共 \(store.proxySnapshots.count) 个快照 · 每次切换或编辑自动入栈")
                    .font(SBFont.caption)
                    .foregroundStyle(SBColor.text.tertiary)
                Spacer()
                SBButton(title: "恢复上一快照", systemImage: "arrow.uturn.backward", kind: .secondary, size: .small,
                         isEnabled: !store.proxySnapshots.isEmpty,
                         help: store.proxySnapshots.isEmpty ? "还没有可回滚的快照" : "回滚最近一次代理修改，成功后该快照出栈") {
                    askRollbackLast()
                }
            }
            if sortedSnapshots.isEmpty {
                Text("暂无快照。首次切换或编辑后将自动保存修改前状态。")
                    .font(SBFont.callout)
                    .foregroundStyle(SBColor.text.tertiary)
                    .padding(.vertical, SBSpace.s2)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(sortedSnapshots.prefix(12).enumerated()), id: \.element.id) { index, snapshot in
                        snapshotRow(snapshot)
                        if index < min(12, sortedSnapshots.count) - 1 {
                            SBDivider()
                        }
                    }
                }
            }
        }
    }

    private func snapshotRow(_ snapshot: ProxySnapshot) -> some View {
        let rolled = rolledBackIDs.contains(snapshot.id)
        return HStack(spacing: SBSpace.s3) {
            Text(SBFormat.time(snapshot.createdAt))
                .font(SBFont.monoS)
                .foregroundStyle(SBColor.text.tertiary)
                .frame(width: 60, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(snapshot.reason)
                    .font(SBFont.body)
                    .foregroundStyle(SBColor.text.primary)
                    .lineLimit(1)
                Text("\(snapshot.services.joined(separator: "、")) · \(snapshot.summary)")
                    .font(SBFont.caption)
                    .foregroundStyle(SBColor.text.tertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: SBSpace.s2)
            if rolled {
                SBStatusBadge(text: "已回滚", kind: .info, systemImage: "checkmark.circle.fill", compact: true)
            } else {
                SBButton(title: "回滚到此", systemImage: "arrow.uturn.backward", kind: .secondary, size: .small,
                         help: "恢复该快照中的服务代理配置并回读校验") {
                    askRollback(snapshot)
                }
            }
        }
        .frame(minHeight: 42)
    }

    private func snapshotImpacts(_ snapshot: ProxySnapshot) -> [SBImpactItem] {
        var partLines: [String] = []
        for (service, config) in snapshot.configurations.sorted(by: { $0.key < $1.key }) {
            partLines.append("\(service)：\(configSummaryLine(config))")
        }
        return [
            SBImpactItem(label: "快照时间", value: SBFormat.dateTime(snapshot.createdAt)),
            SBImpactItem(label: "快照原因", value: snapshot.reason),
            SBImpactItem(label: "涉及服务", value: snapshot.services.joined(separator: "、")),
            SBImpactItem(label: "恢复内容", value: partLines.isEmpty ? snapshot.summary : partLines.joined(separator: "；")),
            SBImpactItem(label: "可逆性", value: "回滚前同样会自动保存当前快照；失败时保留原配置")
        ]
    }

    private func askRollback(_ snapshot: ProxySnapshot) {
        confirm = SBConfirmRequest(
            kind: .warning,
            systemImage: "arrow.uturn.backward",
            title: "回滚到快照「\(snapshot.reason)」？",
            message: "将把快照中记录的代理配置（含关闭态与空值）写回对应网络服务，并回读校验。",
            impacts: snapshotImpacts(snapshot),
            requiresAdmin: true,
            confirmTitle: "授权并回滚",
            onConfirm: { [store] in
                let result = await store.rollbackToSnapshot(snapshot, confirmed: true)
                if result.success {
                    await MainActor.run { _ = rolledBackIDs.insert(snapshot.id) }
                    return nil
                }
                if result.message.contains("取消") { return nil }
                return result.message
            })
    }

    private func askRollbackLast() {
        guard let last = store.proxySnapshots.last else { return }
        confirm = SBConfirmRequest(
            kind: .warning,
            systemImage: "arrow.uturn.backward",
            title: "恢复上一快照？",
            message: "将回滚最近一次代理修改（\(last.reason)），成功后该快照会从回滚栈移出。",
            impacts: snapshotImpacts(last),
            requiresAdmin: true,
            confirmTitle: "授权并恢复",
            onConfirm: { [store] in
                let result = await store.rollbackLastProxyChange(confirmed: true)
                if result.success {
                    await MainActor.run { _ = rolledBackIDs.insert(last.id) }
                    return nil
                }
                if result.message.contains("取消") { return nil }
                return result.message
            })
    }

    // MARK: - 端口预检

    private func probeTarget() -> (host: String, port: Int)? {
        if draft.http.enabled { return (draft.http.host, draft.http.port) }
        if draft.socks.enabled { return (draft.socks.host, draft.socks.port) }
        if draft.https.enabled {
            if httpsSameAsHttp { return (draft.http.host, draft.http.port) }
            return (draft.https.host, draft.https.port)
        }
        return nil
    }

    private func scheduleProbe() {
        probeTask?.cancel()
        guard let target = probeTarget(), InputValidator.isValidHost(target.host), InputValidator.isValidPort(target.port) else {
            probeResult = nil
            probing = false
            return
        }
        let host = target.host, port = target.port
        probeResult = nil
        probing = true
        probeTask = Task {
            try? await Task.sleep(for: .milliseconds(320))
            guard !Task.isCancelled else { return }
            let result = await SBPortProbe.probe(host: host, port: port)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                probeResult = result
                probing = false
            }
        }
    }
}
