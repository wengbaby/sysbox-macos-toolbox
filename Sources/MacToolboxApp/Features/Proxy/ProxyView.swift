// ProxyView.swift — 代理（⌘4）：当前生效摘要 + 编辑区 + 外部变更横幅（DESIGN-SYSTEM §8.4）。方案网格/批量应用见 ProxyBatchSheet.swift，端口预检/快照回滚见 ProxyDiagnosticsSection.swift（AU-19b 按职责拆分，行为零变化）。
// 评审边界：写操作经预确认 + 系统授权；失败不乐观翻转，成功以核心层回读为准；成功/失败由 ToolboxStore 回读后写入。

import SwiftUI
import AppKit
import MacToolboxCore

struct ProxyView: View {
    @EnvironmentObject var store: ToolboxStore
    @Environment(AppModel.self) var app
    @Environment(SBToastCenter.self) var toasts
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @Environment(\.colorScheme) var colorScheme

    @State var selectedProfileID: UUID? = nil
    @State var editorActive = false
    @State var draftName = ""
    @State var draft = ProxyConfiguration()
    @State var httpsSameAsHttp = true
    @State var draftServices: Set<String> = []
    @State var editorError: String? = nil
    @State var editorNote: String? = nil
    @State var probeResult: SBPortProbeResult? = nil
    @State var probing = false
    @State var probeTask: Task<Void, Never>? = nil
    @State var confirm: SBConfirmRequest? = nil
    @State var preview: SBPreviewPayload? = nil
    @State var rolledBackIDs: Set<UUID> = []
    @State var didLoad = false
    /// 页面内容宽度（窗宽 − 侧栏）：决定方案网格列数与编辑器单/双栏（v0.8 验收 G.1–G.6）。
    @State var pageWidth: CGFloat = 0

    // MARK: - 派生状态

    var enabledServices: [NetworkService] { store.proxyServices.filter { $0.isEnabled } }
    var activeService: NetworkService? { enabledServices.first }
    var currentConfig: ProxyConfiguration {
        guard let name = activeService?.name else { return .direct }
        return store.proxyConfigurations[name] ?? ProxyConfiguration()
    }
    var activeProfile: ProxyProfile? {
        store.proxyProfiles.first(where: { $0.configuration.normalizedEquals(currentConfig) })
    }
    var sortedSnapshots: [ProxySnapshot] { store.proxySnapshots.reversed() }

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

    func externalChangeBanner(_ change: ExternalProxyChange) -> some View {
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

    // MARK: - 编辑器

    var editorCard: some View {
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

    var editorTitle: String {
        if !editorActive { return "未选择方案" }
        return draftName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "未命名新方案" : draftName
    }

    /// G.6：960（内容宽 728）单栏；≥1180（900+）双栏。表单内部可滚，底部操作栏固定吸底（G.7）。
    var editorUsesTwoColumns: Bool { pageWidth >= 820 }

    @ViewBuilder var editorForm: some View {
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

    var editorActionBar: some View {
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
    var liveValidationError: String? {
        if draftName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "方案名称不能为空。" }
        return validateConfig(finalConfiguration(), requireName: false)
    }

    @ViewBuilder var editorMessages: some View {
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
    @ViewBuilder var editorIdentityColumn: some View {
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
    @ViewBuilder var editorEndpointColumn: some View {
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

    func portBinding(_ keyPath: WritableKeyPath<ProxyConfiguration, ProxyEndpoint>) -> Binding<String> {
        Binding(get: {
            let p = draft[keyPath: keyPath].port
            return p > 0 ? String(p) : ""
        }, set: { newValue in
            // 仅接受 ASCII 数字；过滤 Unicode 数字，避免 Int(...) 解析失败把端口清零。
            let digits = newValue.filter { $0.isASCII && $0.isNumber }
            draft[keyPath: keyPath].port = Int(digits) ?? 0
        })
    }

    var bypassBinding: Binding<String> {
        Binding(get: { draft.bypassDomains.joined(separator: "\n") }, set: { newValue in
            draft.bypassDomains = newValue.split(whereSeparator: \.isNewline).map { String($0) }.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        })
    }

    func finalConfiguration() -> ProxyConfiguration {
        var cfg = draft
        if cfg.https.enabled && cfg.http.enabled && httpsSameAsHttp {
            cfg.https = ProxyEndpoint(enabled: true, host: cfg.http.host, port: cfg.http.port)
        }
        cfg.bypassDomains = cfg.bypassDomains.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return cfg
    }

    func validateConfig(_ config: ProxyConfiguration, requireName: Bool) -> String? {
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

}
