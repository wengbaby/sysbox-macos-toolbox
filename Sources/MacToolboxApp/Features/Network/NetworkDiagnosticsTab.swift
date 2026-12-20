// NetworkDiagnosticsTab.swift — 网络 · 诊断（NW-06/07）：连通性 / 公网 IP / Ping / DNS 查询（仅用户点击时发起网络请求）

import SwiftUI
import MacToolboxCore

enum SBDiagTab: String, CaseIterable, Hashable, Identifiable {
    case connectivity = "连通性"
    case ping = "Ping"
    case dns = "DNS 查询"
    var id: String { rawValue }
}

/// ND-02：DNS 查询的上游选择。`system` = 不带 `@server`（回退系统解析器）。
enum SBDNSUpstream: String, CaseIterable, Hashable, Identifiable {
    case system, aliyun, tencent, cloudflare, google, custom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return "系统默认"
        case .aliyun: return "阿里 223.5.5.5"
        case .tencent: return "腾讯 119.29.29.29"
        case .cloudflare: return "Cloudflare 1.1.1.1"
        case .google: return "Google 8.8.8.8"
        case .custom: return "自定义…"
        }
    }

    /// 预置项的 `@server`：`system` 与 `custom` 都返回 nil（前者不带 `@`，后者用输入框里的值）。
    var presetServer: String? {
        switch self {
        case .system, .custom: return nil
        case .aliyun: return "223.5.5.5"
        case .tencent: return "119.29.29.29"
        case .cloudflare: return "1.1.1.1"
        case .google: return "8.8.8.8"
        }
    }
}

struct NetworkDiagnosticsTab: View {
    @EnvironmentObject private var store: ToolboxStore
    @Environment(SBToastCenter.self) private var toasts
    @State private var diagTab: SBDiagTab = .connectivity

    // Ping
    @State private var pingTarget = ""
    @State private var pingCount = 3
    @State private var pingResult: PingResult? = nil
    @State private var pingRunning = false
    @State private var pingTouched = false
    @State private var pingTask: Task<Void, Never>? = nil

    // DNS
    @State private var dnsTarget = ""
    @State private var dnsType = "A"
    @State private var dnsResult: DNSQueryResult? = nil
    @State private var dnsSystemResult: DNSQueryResult? = nil
    /// 最近一次查询实际用的 `@server`（nil = 系统默认）；报告按它标注来源，不按当前选择器，避免「改了选择器没查」时写错来源。
    @State private var dnsResultServer: String? = nil
    @State private var dnsUpstream: SBDNSUpstream = .system
    @State private var dnsCustomServer = ""
    @State private var dnsCustomTouched = false
    @State private var dnsRunning = false
    @State private var dnsTouched = false
    @State private var dnsTask: Task<Void, Never>? = nil

    // 连通性
    @State private var connectivityTask: Task<Void, Never>? = nil

    // 诊断报告（ND-04）：预览 sheet 与复制共用同一份快照。
    @State private var reportPreview: SBPreviewPayload? = nil

    private let dnsTypes = ["A", "AAAA", "CNAME", "MX", "TXT"]
    private let pingCounts = [3, 5, 10]

    private var trimmedPingTarget: String { pingTarget.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var pingError: String? {
        guard pingTouched, !trimmedPingTarget.isEmpty else { return nil }
        return InputValidator.isValidDiagnosticTarget(trimmedPingTarget) ? nil : "目标格式不合法：仅支持域名、IPv4 或 IPv6（不含空格、协议前缀或注入字符）"
    }

    private var pingValid: Bool {
        !trimmedPingTarget.isEmpty && InputValidator.isValidDiagnosticTarget(trimmedPingTarget) && !pingRunning
    }

    private var trimmedDNSTarget: String { dnsTarget.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var dnsError: String? {
        guard dnsTouched, !trimmedDNSTarget.isEmpty else { return nil }
        return InputValidator.isValidDiagnosticTarget(trimmedDNSTarget) ? nil : "目标格式不合法：仅支持域名、IPv4 或 IPv6（不含空格、协议前缀或注入字符）"
    }

    private var dnsValid: Bool {
        !trimmedDNSTarget.isEmpty
            && InputValidator.isValidDiagnosticTarget(trimmedDNSTarget)
            && InputValidator.isValidDNSType(dnsType)
            && dnsServerValid
            && !dnsRunning
    }

    private var dnsCustomServerValue: String { dnsCustomServer.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// 当前选择对应的 `@server`（`system` 为 nil；`custom` 未填写时也为 nil，由 `dnsServerValid` 拦住查询）。
    private var dnsUpstreamServer: String? {
        dnsUpstream == .custom ? (dnsCustomServerValue.isEmpty ? nil : dnsCustomServerValue) : dnsUpstream.presetServer
    }

    /// 自定义服务器的 UI 侧校验（ND-02.3）；Core 侧还会再校验一次。
    private var dnsCustomServerError: String? {
        guard dnsUpstream == .custom else { return nil }
        if dnsCustomServerValue.isEmpty {
            return dnsCustomTouched ? "请输入 DNS 服务器地址（仅 IPv4 / IPv6）" : nil
        }
        return InputValidator.isValidDNSServer(dnsCustomServerValue) ? nil : "DNS 服务器不合法：仅接受 IPv4 / IPv6 字面量，不含端口、掩码或注入字符"
    }

    private var dnsServerValid: Bool {
        if dnsUpstream == .custom {
            return !dnsCustomServerValue.isEmpty && InputValidator.isValidDNSServer(dnsCustomServerValue)
        }
        guard let server = dnsUpstreamServer else { return true }
        return InputValidator.isValidDNSServer(server)
    }

    var body: some View {
        SBPageScroll(spacing: SBSpace.s4) {
            SBInlineBanner(kind: .info, title: "仅在点击时发起网络请求",
                           message: "Ping 与 DNS 查询只在点击「开始 / 查询」时执行；目标格式会校验，命令以参数数组交给受控只读工具，不经过 Shell。公网 IP 查询会连接外部接口 api.ipify.org。诊断报告（Markdown）可复制或预览导出，URL 查询串与内嵌凭据已脱敏。")
            reportCard
            publicIPCard
            SBCard(padding: SBSpace.s5, spacing: SBSpace.s3) {
                HStack {
                    SBOverlineText(text: "诊断工具")
                    Spacer()
                    SBSegmentedTabs(options: SBDiagTab.allCases.map { SBSegmentedOption(id: $0, title: $0.rawValue) }, selection: $diagTab)
                }
                switch diagTab {
                case .connectivity: connectivitySection
                case .ping: pingSection
                case .dns: dnsSection
                }
            }
        }
        .onDisappear {
            // 离开本页即作废在跑的探测（切页 / 切网络子页）：别让被丢弃的视图继续占着「测试中」。
            connectivityTask?.cancel()
            connectivityTask = nil
            store.cancelConnectivityChecks()
            pingTask?.cancel()
            pingTask = nil
            dnsTask?.cancel()
            dnsTask = nil
        }
        .sheet(item: $reportPreview) { payload in
            SBTextPreviewSheet(title: payload.title, subtitle: payload.subtitle, systemImage: payload.systemImage, text: payload.text)
        }
    }

    // MARK: - 诊断报告（ND-04）

    private var reportCard: some View {
        SBCard(overline: "诊断报告 · Markdown · 已脱敏", padding: SBSpace.s5, spacing: SBSpace.s3) {
            HStack(alignment: .center, spacing: SBSpace.s3) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("把当前诊断结论带走").font(SBFont.bodyMedium).foregroundStyle(SBColor.text.primary)
                    Text("含采集时间、接口与 IP、默认路由与可疑 TUN 路由、代理配置、DNS 配置与解析对照、六层体检结论；URL 查询串与内嵌凭据已遮蔽，不含密码。")
                        .font(SBFont.caption).foregroundStyle(SBColor.text.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: SBSpace.s2)
                SBButton(title: "复制诊断报告", systemImage: "doc.on.doc", kind: .secondary, size: .small,
                         help: "复制 Markdown 到剪贴板") {
                    copyReport()
                }
                .accessibilityIdentifier("diag-copy-report")
                SBButton(title: "导出 Markdown", systemImage: "square.and.arrow.up", kind: .secondary, size: .small,
                         help: "预览 Markdown，可复制保存") {
                    previewReport()
                }
                .accessibilityIdentifier("diag-export-report")
            }
        }
    }

    /// 报告只读当前已采集状态：同一次点击后界面与报告一致（不二次采集）。
    private func reportSnapshot() -> NetworkDiagnosticsSnapshot {
        NetworkDiagnosticsSnapshot.make(from: store,
                                        dnsQuery: dnsResult,
                                        dnsQueryServer: dnsResultServer,
                                        systemResolution: dnsSystemResult,
                                        health: nil)
    }

    private func copyReport() {
        sbCopyToPasteboard(NetworkDiagnosticsReport.markdown(reportSnapshot()))
        toasts.show(kind: .info, title: "已复制诊断报告",
                    message: "Markdown 已写入剪贴板（URL 已脱敏）", mergeKey: "diag-report-copy")
    }

    private func previewReport() {
        let snapshot = reportSnapshot()
        reportPreview = SBPreviewPayload(title: "诊断报告（Markdown）",
                                         subtitle: "\(NetworkDiagnosticsReport.summaryLine(snapshot)) · URL 已脱敏，不含密码",
                                         systemImage: "doc.text",
                                         text: NetworkDiagnosticsReport.markdown(snapshot))
    }

    // MARK: - 公网 IP

    private var publicIPCard: some View {
        SBCard(overline: "公网出口 IP · 当前探测出口（可能经代理 / VPN）", padding: SBSpace.s5, spacing: SBSpace.s3) {
            HStack(alignment: .center, spacing: SBSpace.s3) {
                switch store.publicIP {
                case .idle:
                    Text("尚未查询").font(SBFont.body).foregroundStyle(SBColor.text.secondary)
                    Spacer()
                    SBButton(title: "查询公网 IP（将连接 api.ipify.org）", systemImage: "globe", kind: .secondary, size: .small) {
                        sbRun { await store.queryPublicIP() }
                    }
                case .loading:
                    ProgressView().controlSize(.small)
                    Text("正在查询公网出口 IP…").font(SBFont.body).foregroundStyle(SBColor.text.secondary)
                    Spacer()
                case .success(let ip, let provider, let queriedAt):
                    VStack(alignment: .leading, spacing: 2) {
                        SBReadout(value: ip, size: .m)
                        Text("来源 \(provider) · \(SBFormat.time(queriedAt)) · 当前探测出口可能经代理或 VPN")
                            .font(SBFont.caption).foregroundStyle(SBColor.text.tertiary)
                    }
                    Spacer()
                    SBButton(title: "重新查询", systemImage: "arrow.clockwise", kind: .ghost, size: .small) {
                        sbRun { await store.queryPublicIP() }
                    }
                case .unavailable(let reason):
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(SBColor.status.warning.fill)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("无法获取公网出口 IP").font(SBFont.bodyMedium).foregroundStyle(SBColor.text.primary)
                        Text(reason).font(SBFont.caption).foregroundStyle(SBColor.text.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    SBButton(title: "重试", kind: .secondary, size: .small) { sbRun { await store.queryPublicIP() } }
                }
            }
            Text("默认不自动查询；只有点击按钮时才发起 HTTPS 请求。结果可能因代理 / VPN / 分流而与真实公网出口不同。")
                .font(SBFont.caption).foregroundStyle(SBColor.text.tertiary)
        }
    }

    // MARK: - 连通性

    private var connectivitySection: some View {
        VStack(alignment: .leading, spacing: SBSpace.s3) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("网关 / 公网 DNS / HTTPS 连通性").font(SBFont.bodyMedium).foregroundStyle(SBColor.text.primary)
                    Text("默认路由网关：\(store.defaultRoute?.gateway ?? "—") · ICMP 失败不等同于断网，HTTPS 探测单独展示")
                        .font(SBFont.caption).foregroundStyle(SBColor.text.tertiary)
                }
                Spacer()
                SBButton(title: store.isTestingConnectivity ? "测试中…" : "开始连通性测试", systemImage: "dot.radiowaves.left.and.right", kind: .secondary, size: .small, isLoading: store.isTestingConnectivity) {
                    startConnectivity()
                }
                if store.isTestingConnectivity {
                    SBButton(title: "取消", kind: .secondary, size: .small) { cancelConnectivity() }
                        .accessibilityIdentifier("diag-cancel-connectivity")
                }
            }
            if store.connectivityResults.isEmpty {
                Text("尚未测试。点击「开始连通性测试」后分别探测网关、公网 DNS 与 HTTPS。")
                    .font(SBFont.caption).foregroundStyle(SBColor.text.tertiary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(SBSpace.s3)
                    .background(SBColor.bg.sunken, in: RoundedRectangle(cornerRadius: SBRadius.md, style: .continuous))
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(store.connectivityResults.enumerated()), id: \.element.id) { index, item in
                        HStack(spacing: SBSpace.s2) {
                            SBStatusBadge(text: item.success ? "可达" : "不可达", kind: item.success ? .success : .warning,
                                          systemImage: item.success ? "checkmark.circle.fill" : "exclamationmark.triangle.fill", compact: true)
                            Text(item.kind.displayName).font(SBFont.bodyMedium).foregroundStyle(SBColor.text.primary).frame(width: 84, alignment: .leading)
                            Text(item.target).font(SBFont.monoS).foregroundStyle(SBColor.text.secondary).lineLimit(1).truncationMode(.middle)
                            Spacer(minLength: SBSpace.s2)
                            if let ms = item.latencyMs {
                                Text(String(format: "%.0f ms", ms)).font(SBFont.monoBadge).foregroundStyle(SBColor.text.primary)
                            }
                            if let message = item.message, !message.isEmpty {
                                Text(message).font(SBFont.caption).foregroundStyle(SBColor.text.tertiary).lineLimit(1).frame(maxWidth: 160, alignment: .trailing)
                            }
                        }
                        .frame(height: 32)
                        if index < store.connectivityResults.count - 1 { SBDivider() }
                    }
                }
            }
        }
    }

    // MARK: - Ping

    private var pingSection: some View {
        VStack(alignment: .leading, spacing: SBSpace.s3) {
            HStack(alignment: .bottom, spacing: SBSpace.s2) {
                SBTextField("Host（域名 / IPv4 / IPv6）", placeholder: "例如 1.1.1.1 或 example.com", text: $pingTarget, mono: true, error: pingError, help: "仅支持合法主机名与 IP 字面量", width: 260)
                    .onChange(of: pingTarget) { _, _ in pingTouched = true }
                VStack(alignment: .leading, spacing: 4) {
                    Text("次数").font(SBFont.caption).foregroundStyle(SBColor.text.secondary)
                    SBSegmentedTabs(options: pingCounts.map { SBSegmentedOption(id: $0, title: "\($0)") }, selection: $pingCount)
                }
                Spacer(minLength: 0)
                SBButton(title: pingRunning ? "正在 Ping…" : "开始", systemImage: "play.fill", kind: .secondary, size: .regular, isLoading: pingRunning, isEnabled: pingValid) {
                    runPing()
                }
                if pingRunning {
                    SBButton(title: "取消", kind: .secondary, size: .regular) { cancelPing() }
                        .accessibilityIdentifier("diag-cancel-ping")
                }
            }
            if pingRunning {
                HStack(spacing: SBSpace.s2) {
                    ProgressView().controlSize(.small)
                    Text("正在执行 ping -c \(pingCount) \(trimmedPingTarget) …（可随时取消，结果不写回）")
                        .font(SBFont.monoS).foregroundStyle(SBColor.text.secondary)
                }
            }
            if let result = pingResult {
                if !result.succeeded {
                    SBInlineBanner(kind: .warning, title: "请求超时 · 丢包 \(String(format: "%.0f", result.packetLossPercent))%",
                                   message: "目标 \(result.target) 未返回任何回包。可能被防火墙拦截 ICMP，或主机不可达；不等同于整体断网。")
                }
                VStack(alignment: .leading, spacing: SBSpace.s2_5) {
                    HStack(spacing: SBSpace.s2) {
                        pingStat("发送", "\(result.transmitted)")
                        pingStat("接收", "\(result.received)")
                        pingStat("丢包", String(format: "%.0f%%", result.packetLossPercent))
                        pingStat("最小", result.minMs.map { String(format: "%.1f ms", $0) } ?? "—")
                        pingStat("平均", result.avgMs.map { String(format: "%.1f ms", $0) } ?? "—")
                        pingStat("最大", result.maxMs.map { String(format: "%.1f ms", $0) } ?? "—")
                        pingStat("抖动", result.stddevMs.map { String(format: "%.1f ms", $0) } ?? "—")
                    }
                    SBWell {
                        Text(result.rawSummary.isEmpty ? "（无原始输出）" : result.rawSummary)
                            .font(SBFont.monoS).foregroundStyle(SBColor.text.secondary)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            } else if !pingRunning {
                Text("输入目标后点击「开始」。Ping 使用 /sbin/ping 与参数数组执行，不拼接 Shell。")
                    .font(SBFont.caption).foregroundStyle(SBColor.text.tertiary)
            }
        }
    }

    private func pingStat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(SBFont.overline).foregroundStyle(SBColor.text.tertiary)
            Text(value).font(SBFont.monoM).foregroundStyle(SBColor.text.primary).lineLimit(1).minimumScaleFactor(0.75)
        }
        .padding(.horizontal, SBSpace.s2_5).padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(SBColor.bg.sunken, in: RoundedRectangle(cornerRadius: SBRadius.md, style: .continuous))
    }

    private func startConnectivity() {
        connectivityTask?.cancel()
        connectivityTask = Task { await store.runConnectivityChecks() }
    }

    private func cancelConnectivity() {
        connectivityTask?.cancel()
        connectivityTask = nil
        store.cancelConnectivityChecks()
    }

    private func runPing() {
        guard pingValid else { return }
        let target = trimmedPingTarget
        let count = pingCount
        pingRunning = true
        pingResult = nil
        pingTask = Task {
            let result = await store.ping(target, count: count)
            guard !Task.isCancelled else { return }
            pingRunning = false
            pingResult = result
        }
    }

    /// 真取消：先复位空闲态，被取消的 Task 回来时不再写结果（避免取消后又弹旧结果）。
    private func cancelPing() {
        pingTask?.cancel()
        pingTask = nil
        pingRunning = false
    }

    // MARK: - DNS 查询

    private var dnsSection: some View {
        VStack(alignment: .leading, spacing: SBSpace.s3) {
            HStack(alignment: .bottom, spacing: SBSpace.s2) {
                SBTextField("Name（域名）", placeholder: "例如 example.com", text: $dnsTarget, mono: true, error: dnsError, help: "仅支持合法主机名或 IP 字面量", width: 250)
                    .onChange(of: dnsTarget) { _, _ in dnsTouched = true }
                VStack(alignment: .leading, spacing: 4) {
                    Text("类型").font(SBFont.caption).foregroundStyle(SBColor.text.secondary)
                    SBSegmentedTabs(options: dnsTypes.map { SBSegmentedOption(id: $0, title: $0) }, selection: $dnsType)
                }
                Spacer(minLength: 0)
                SBButton(title: dnsRunning ? "查询中…" : "查询", systemImage: "magnifyingglass", kind: .secondary, size: .regular, isLoading: dnsRunning, isEnabled: dnsValid) {
                    runDNSQuery()
                }
                if dnsRunning {
                    SBButton(title: "取消", kind: .secondary, size: .regular) { cancelDNSQuery() }
                        .accessibilityIdentifier("diag-cancel-dns")
                }
            }
            // 上游选择单独一行：960 最小窗（内容宽 728）下与域名/类型同行会挤掉按钮。
            HStack(alignment: .bottom, spacing: SBSpace.s2) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("上游 DNS（可选 @server）").font(SBFont.caption).foregroundStyle(SBColor.text.secondary)
                    Picker("上游 DNS", selection: $dnsUpstream) {
                        ForEach(SBDNSUpstream.allCases) { option in
                            Text(option.title).tag(option)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .frame(width: 176)
                    .accessibilityIdentifier("diag-dns-upstream")
                    .accessibilityLabel("上游 DNS 服务器")
                }
                if dnsUpstream == .custom {
                    SBTextField("自定义 DNS 服务器", placeholder: "例如 9.9.9.9", text: $dnsCustomServer, mono: true, error: dnsCustomServerError, help: "仅 IPv4 / IPv6 字面量", width: 240)
                        .accessibilityIdentifier("diag-dns-custom-server")
                        .onChange(of: dnsCustomServer) { _, _ in dnsCustomTouched = true }
                }
                Spacer(minLength: 0)
            }
            Text(dnsHint)
                .font(SBFont.caption).foregroundStyle(SBColor.text.tertiary)
            if let result = dnsResult {
                if result.records.isEmpty {
                    SBInlineBanner(kind: .warning, title: "指定上游未返回 \(result.recordType) 记录", message: result.message ?? "目标 \(result.target) 在该上游没有解析记录，或解析超时。系统真实解析结果单列展示，不受此行影响。")
                }
                VStack(alignment: .leading, spacing: SBSpace.s2) {
                    HStack(spacing: SBSpace.s2) {
                        SBStatusBadge(text: dnsUpstreamServer.map { "指定上游 @\($0)" } ?? "系统默认解析器",
                                      kind: .neutral, systemImage: "network", compact: true)
                        Text("\(result.target) · \(result.recordType)").font(SBFont.monoM).foregroundStyle(SBColor.text.primary)
                        Spacer()
                        Text(String(format: "耗时 %.0f ms · %d 条记录", result.durationMs, result.records.count)).font(SBFont.caption).foregroundStyle(SBColor.text.tertiary)
                    }
                    if !result.records.isEmpty {
                        SBWell {
                            VStack(alignment: .leading, spacing: 4) {
                                ForEach(Array(result.records.enumerated()), id: \.offset) { _, record in
                                    Text(record).font(SBFont.monoM).foregroundStyle(SBColor.text.primary).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
            } else if !dnsRunning {
                Text("输入域名并选择记录类型后点击「查询」。查询通过受控只读命令 dig 执行（参数数组），结果以系统返回为准；指定上游时 dig 参数含 @server。")
                    .font(SBFont.caption).foregroundStyle(SBColor.text.tertiary)
            }
            if let system = dnsSystemResult {
                systemResolveRow(system)
                if let verdict = dnsComparisonVerdict {
                    SBInlineBanner(kind: verdict.kind, title: verdict.title, message: verdict.message)
                }
            }
        }
    }

    /// 系统真实解析（mDNSResponder）独立一行：三态文案明确（ND-02.5），来源标记为系统而非公共 DNS（ND-02.7）。
    private func systemResolveRow(_ result: DNSQueryResult) -> some View {
        VStack(alignment: .leading, spacing: SBSpace.s2) {
            HStack(spacing: SBSpace.s2) {
                SBStatusBadge(text: "系统真实解析", kind: result.succeeded ? .info : .warning,
                              systemImage: "desktopcomputer", compact: true)
                Text("mDNSResponder · \(result.target)").font(SBFont.monoM).foregroundStyle(SBColor.text.primary)
                Spacer(minLength: SBSpace.s2)
                // 状态短语只在右侧出现一次；失败原因放正文，避免同一句话重复两遍。
                if result.succeeded {
                    Text("\(result.records.count) 个地址 · \(String(format: "%.0f ms", result.durationMs))")
                        .font(SBFont.caption).foregroundStyle(SBColor.text.tertiary)
                }
            }
            .accessibilityIdentifier("diag-dns-system-result")
            if result.records.isEmpty {
                Text(stateText(result)).font(SBFont.caption).foregroundStyle(SBColor.status.warning.text)
            } else {
                SBWell {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(result.records.enumerated()), id: \.offset) { _, record in
                            HStack(spacing: SBSpace.s2) {
                                Text(record).font(SBFont.monoM).foregroundStyle(SBColor.text.primary).textSelection(.enabled)
                                if InputValidator.isFakeIPAddress(record) {
                                    SBStatusBadge(text: "Fake-IP 段", kind: .warning, compact: true)
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    /// 上游提示文案：系统默认 / 预置上游 / 自定义（空值给出可操作指引）。
    private var dnsHint: String {
        if dnsUpstream == .system { return "当前查询不带 @server，走系统解析器（与改动前一致）。" }
        guard let server = dnsUpstreamServer else {
            return "请先填写自定义 DNS 服务器（仅 IPv4 / IPv6 字面量）；非法地址在本页与 Core 两处都会被拒。"
        }
        return "当前查询会以 @\(server) 指定上游，并与系统真实解析（mDNSResponder）并发对照。"
    }

    /// 系统解析三态（有记录 / 无记录 / 失败）。
    private func stateText(_ result: DNSQueryResult) -> String {
        let message = (result.message ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if message.contains("超时") { return "系统解析超时" }
        if message.contains("失败") { return message }
        if !message.isEmpty && message != "系统无解析结果" { return "系统无解析结果（\(message)）" }
        return "系统无解析结果（可能被 /etc/hosts、scoped DNS 或上游屏蔽）"
    }

    /// 两条通道的交叉结论（ND-02 的核心价值：区分「外网断」与「本机 DNS 配置/劫持」）。
    private var dnsComparisonVerdict: (kind: SBStatusKind, title: String, message: String)? {
        guard let upstream = dnsResult, let system = dnsSystemResult else { return nil }
        let systemFakeIP = system.records.filter { InputValidator.isFakeIPAddress($0) }
        if !systemFakeIP.isEmpty {
            return (.warning, "系统解析返回 Fake-IP 段地址",
                    "系统解析落在 198.18.0.0/15（\(systemFakeIP.joined(separator: ", "))）：TUN / Fake-IP 模式的 DNS 未随代理退出恢复，属于本机 DNS 配置问题，不是外网断连。")
        }
        if !system.succeeded && upstream.succeeded {
            return (.warning, "系统解析失败 · 指定上游可达",
                    "指定上游能解析 \(upstream.target)，系统解析却失败：问题在本机 DNS 配置 / 缓存 / 劫持，而非外网不通。")
        }
        if system.succeeded && !upstream.succeeded {
            return (.warning, "指定上游不可达 · 系统解析正常",
                    "系统仍可解析：该上游 DNS 被阻断或不可用，不影响当前上网。")
        }
        if !system.succeeded && !upstream.succeeded {
            return (.danger, "两条通道都失败",
                    "系统解析与指定上游均无结果：优先排查外网连接或 DNS 服务不可用。")
        }
        // 系统解析同时返回 v4 + v6：只比与本次记录类型同族的地址，否则 A 查询永远「不一致」。
        let systemSet = Set(system.records.filter { address in
            switch upstream.recordType {
            case "A": return InputValidator.isValidIPv4(address)
            case "AAAA": return InputValidator.isValidIPv6(address)
            default: return true
            }
        })
        let upstreamSet = Set(upstream.records)
        guard !systemSet.isEmpty else {
            return (.info, "系统解析没有同族地址",
                    "系统解析只返回了 \(system.records.joined(separator: ", "))，没有与 \(upstream.recordType) 同族的地址；可能是 scoped DNS 或该记录只存在于上游。")
        }
        if systemSet == upstreamSet {
            return (.success, "系统解析与指定上游一致",
                    "两者返回同一组地址（\(systemSet.sorted().joined(separator: ", "))）。")
        }
        return (.info, "两条通道结果不一致",
                "系统：\(systemSet.sorted().joined(separator: ", "))｜上游：\(upstreamSet.sorted().joined(separator: ", "))。差异可能来自 /etc/hosts、scoped DNS、Fake-IP 或 CDN 就近解析。")
    }

    private func runDNSQuery() {
        guard dnsValid else { return }
        let target = trimmedDNSTarget
        let type = dnsType
        let server = dnsUpstreamServer
        dnsRunning = true
        dnsResult = nil
        dnsSystemResult = nil
        dnsResultServer = server
        dnsTask = Task {
            // 两条探测并发（ND-02.8）：一条超时不影响另一条，总耗时不叠加。
            async let upstream = store.dnsQuery(target, type: type, server: server)
            async let system = store.systemResolve(target)
            let (upstreamResult, systemResult) = await (upstream, system)
            guard !Task.isCancelled else { return }
            dnsRunning = false
            dnsResult = upstreamResult
            dnsSystemResult = systemResult
        }
    }

    private func cancelDNSQuery() {
        dnsTask?.cancel()
        dnsTask = nil
        dnsRunning = false
    }
}
