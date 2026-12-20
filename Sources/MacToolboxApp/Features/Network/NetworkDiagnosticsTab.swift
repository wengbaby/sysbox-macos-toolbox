// NetworkDiagnosticsTab.swift — 网络 · 诊断（NW-06/07）：连通性 / 公网 IP / Ping / DNS 查询（仅用户点击时发起网络请求）

import SwiftUI
import MacToolboxCore

enum SBDiagTab: String, CaseIterable, Hashable, Identifiable {
    case connectivity = "连通性"
    case ping = "Ping"
    case dns = "DNS 查询"
    var id: String { rawValue }
}

struct NetworkDiagnosticsTab: View {
    @EnvironmentObject private var store: ToolboxStore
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
    @State private var dnsRunning = false
    @State private var dnsTouched = false
    @State private var dnsTask: Task<Void, Never>? = nil

    // 连通性
    @State private var connectivityTask: Task<Void, Never>? = nil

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
        !trimmedDNSTarget.isEmpty && InputValidator.isValidDiagnosticTarget(trimmedDNSTarget) && InputValidator.isValidDNSType(dnsType) && !dnsRunning
    }

    var body: some View {
        SBPageScroll(spacing: SBSpace.s4) {
            SBInlineBanner(kind: .info, title: "仅在点击时发起网络请求",
                           message: "Ping 与 DNS 查询只在点击「开始 / 查询」时执行；目标格式会校验，命令以参数数组交给受控只读工具，不经过 Shell。公网 IP 查询会连接外部接口 api.ipify.org。诊断报告导出（QT-02）为后续版本，本页不提供导出。")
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
            if let result = dnsResult {
                if result.records.isEmpty {
                    SBInlineBanner(kind: .warning, title: "未返回 \(result.recordType) 记录", message: result.message ?? "目标 \(result.target) 没有该类型的解析记录，或解析超时。")
                }
                VStack(alignment: .leading, spacing: SBSpace.s2) {
                    HStack(spacing: SBSpace.s2) {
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
                Text("输入域名并选择记录类型后点击「查询」。查询通过受控只读命令 dig 执行（参数数组），结果以系统返回为准。")
                    .font(SBFont.caption).foregroundStyle(SBColor.text.tertiary)
            }
        }
    }

    private func runDNSQuery() {
        guard dnsValid else { return }
        let target = trimmedDNSTarget
        let type = dnsType
        dnsRunning = true
        dnsResult = nil
        dnsTask = Task {
            let result = await store.dnsQuery(target, type: type)
            guard !Task.isCancelled else { return }
            dnsRunning = false
            dnsResult = result
        }
    }

    private func cancelDNSQuery() {
        dnsTask?.cancel()
        dnsTask = nil
        dnsRunning = false
    }
}
