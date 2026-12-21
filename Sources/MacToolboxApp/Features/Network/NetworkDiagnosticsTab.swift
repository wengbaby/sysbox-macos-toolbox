// NetworkDiagnosticsTab.swift — 网络 · 诊断（NW-06/07 + ND-01/02/04 + NR-04）：体检主卡 + 连通性 / Ping / DNS / 网络修复。
// 体检卡、DNS 段与修复段各自独立文件，本文件只做页面骨架（NR-03.12 行数约束）。

import SwiftUI
import MacToolboxCore

enum SBDiagTab: String, CaseIterable, Hashable, Identifiable {
    case connectivity = "连通性"
    case ping = "Ping"
    case dns = "DNS 查询"
    case repair = "网络修复"
    var id: String { rawValue }
}

struct NetworkDiagnosticsTab: View {
    @EnvironmentObject private var store: ToolboxStore
    @Environment(AppModel.self) private var app
    @Environment(SBToastCenter.self) private var toasts
    @State private var diagTab: SBDiagTab = .connectivity
    /// 体检卡「推荐修复」→ 切到网络修复分段并高亮这张卡。
    @State private var focusRepairAction: NetworkRepairAction? = nil

    // Ping
    @State private var pingTarget = ""
    @State private var pingCount = 3
    @State private var pingResult: PingResult? = nil
    @State private var pingRunning = false
    @State private var pingTouched = false
    @State private var pingTask: Task<Void, Never>? = nil

    // DNS（子视图 NetworkDNSQuerySection 持有输入/上游状态，这里只留报告需要的结果）
    @State private var dnsQuery: DNSQueryResult? = nil
    @State private var dnsQueryServer: String? = nil
    @State private var dnsSystemResolve: DNSQueryResult? = nil

    // 连通性
    @State private var connectivityTask: Task<Void, Never>? = nil

    // 诊断报告（ND-04）：预览 sheet 与复制共用同一份快照。
    @State private var reportPreview: SBPreviewPayload? = nil

    private let pingCounts = [3, 5, 10]

    private var trimmedPingTarget: String { pingTarget.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var pingError: String? {
        guard pingTouched, !trimmedPingTarget.isEmpty else { return nil }
        return InputValidator.isValidDiagnosticTarget(trimmedPingTarget) ? nil : "目标格式不合法：仅支持域名、IPv4 或 IPv6（不含空格、协议前缀或注入字符）"
    }

    private var pingValid: Bool {
        !trimmedPingTarget.isEmpty && InputValidator.isValidDiagnosticTarget(trimmedPingTarget) && !pingRunning
    }

    var body: some View {
        SBPageScroll(spacing: SBSpace.s4) {
            SBInlineBanner(kind: .info, title: "体检与查询只在点击时执行",
                           message: "体检、Ping、DNS 查询与公网 IP 都只在点击时执行；目标格式会校验，命令以参数数组交给受控只读工具，不经过 Shell。修复动作需在「网络修复」分段逐项预确认 + 管理员授权。诊断报告（Markdown）可复制或预览导出，URL 查询串与内嵌凭据已脱敏。")
            NetworkDiagnosticsHealthCard { action in
                focusRepairAction = action
                diagTab = .repair
            }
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
                case .dns:
                    NetworkDNSQuerySection(lastQuery: $dnsQuery, lastServer: $dnsQueryServer,
                                           lastSystem: $dnsSystemResolve)
                case .repair:
                    NetworkRepairSection(focusAction: focusRepairAction)
                }
            }
        }
        .task {
            // 快捷工具「网络诊断与修复…」入口：直接落到网络修复分段。
            if let pending = app.pendingDiagnosticsTab {
                diagTab = pending
                app.pendingDiagnosticsTab = nil
            }
        }
        .onChange(of: app.pendingDiagnosticsTab) { _, pending in
            guard let pending else { return }
            diagTab = pending
            app.pendingDiagnosticsTab = nil
        }
        .onDisappear {
            // 离开本页即作废在跑的探测（切页 / 切网络子页）：别让被丢弃的视图继续占着「测试中」。
            connectivityTask?.cancel()
            connectivityTask = nil
            store.cancelConnectivityChecks()
            pingTask?.cancel()
            pingTask = nil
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
                                        dnsQuery: dnsQuery,
                                        dnsQueryServer: dnsQueryServer,
                                        systemResolution: dnsSystemResolve,
                                        health: store.networkHealth)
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
}
