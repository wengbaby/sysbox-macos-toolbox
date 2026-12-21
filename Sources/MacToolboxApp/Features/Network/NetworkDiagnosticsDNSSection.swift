// NetworkDiagnosticsDNSSection.swift — 网络 · 诊断 · DNS 查询（ND-02）：指定上游 `@server` + 系统真实解析对照。
//
// 从 NetworkDiagnosticsTab 拆出来（NR-03.12 行数约束），内部自持输入/上游/运行态；
// 只把「最近一次探测结果」通过 Binding 交回父视图，供 ND-04 报告复用（同一次点击，不二次采集）。

import SwiftUI
import MacToolboxCore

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

struct NetworkDNSQuerySection: View {
    @EnvironmentObject private var store: ToolboxStore

    /// 最近一次探测结果（父视图据此生成诊断报告）。
    @Binding var lastQuery: DNSQueryResult?
    @Binding var lastServer: String?
    @Binding var lastSystem: DNSQueryResult?

    @State private var target = ""
    @State private var type = "A"
    @State private var upstream: SBDNSUpstream = .system
    @State private var customServer = ""
    @State private var customTouched = false
    @State private var touched = false
    @State private var running = false
    @State private var systemResult: DNSQueryResult?
    @State private var task: Task<Void, Never>? = nil

    private let types = ["A", "AAAA", "CNAME", "MX", "TXT"]

    private var trimmed: String { target.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var targetError: String? {
        guard touched, !trimmed.isEmpty else { return nil }
        return InputValidator.isValidDiagnosticTarget(trimmed) ? nil : "目标格式不合法：仅支持域名、IPv4 或 IPv6（不含空格、协议前缀或注入字符）"
    }

    private var customValue: String { customServer.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// 当前选择对应的 `@server`（`system` 为 nil；`custom` 未填写时也为 nil，由 `serverValid` 拦住查询）。
    private var server: String? {
        upstream == .custom ? (customValue.isEmpty ? nil : customValue) : upstream.presetServer
    }

    private var customError: String? {
        guard upstream == .custom else { return nil }
        if customValue.isEmpty {
            return customTouched ? "请输入 DNS 服务器地址（仅 IPv4 / IPv6）" : nil
        }
        return InputValidator.isValidDNSServer(customValue) ? nil : "DNS 服务器不合法：仅接受 IPv4 / IPv6 字面量，不含端口、掩码或注入字符"
    }

    private var serverValid: Bool {
        if upstream == .custom {
            return !customValue.isEmpty && InputValidator.isValidDNSServer(customValue)
        }
        guard let server else { return true }
        return InputValidator.isValidDNSServer(server)
    }

    private var valid: Bool {
        !trimmed.isEmpty && InputValidator.isValidDiagnosticTarget(trimmed) && InputValidator.isValidDNSType(type) && serverValid && !running
    }

    var body: some View {
        VStack(alignment: .leading, spacing: SBSpace.s3) {
            HStack(alignment: .bottom, spacing: SBSpace.s2) {
                SBTextField("Name（域名）", placeholder: "例如 example.com", text: $target, mono: true,
                            error: targetError, help: "仅支持合法主机名或 IP 字面量", width: 250)
                    .onChange(of: target) { _, _ in touched = true }
                VStack(alignment: .leading, spacing: 4) {
                    Text("类型").font(SBFont.caption).foregroundStyle(SBColor.text.secondary)
                    SBSegmentedTabs(options: types.map { SBSegmentedOption(id: $0, title: $0) }, selection: $type)
                }
                Spacer(minLength: 0)
                SBButton(title: running ? "查询中…" : "查询", systemImage: "magnifyingglass", kind: .secondary,
                         size: .regular, isLoading: running, isEnabled: valid) {
                    run()
                }
                if running {
                    SBButton(title: "取消", kind: .secondary, size: .regular) { cancel() }
                        .accessibilityIdentifier("diag-cancel-dns")
                }
            }
            // 上游选择单独一行：960 最小窗（内容宽 728）下与域名/类型同行会挤掉按钮。
            HStack(alignment: .bottom, spacing: SBSpace.s2) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("上游 DNS（可选 @server）").font(SBFont.caption).foregroundStyle(SBColor.text.secondary)
                    Picker("上游 DNS", selection: $upstream) {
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
                if upstream == .custom {
                    SBTextField("自定义 DNS 服务器", placeholder: "例如 9.9.9.9", text: $customServer, mono: true,
                                error: customError, help: "仅 IPv4 / IPv6 字面量", width: 240)
                        .accessibilityIdentifier("diag-dns-custom-server")
                        .onChange(of: customServer) { _, _ in customTouched = true }
                }
                Spacer(minLength: 0)
            }
            Text(hint).font(SBFont.caption).foregroundStyle(SBColor.text.tertiary)
            resultBlock
        }
        .onDisappear {
            task?.cancel()
            task = nil
            running = false
        }
    }

    // MARK: - 结果

    @ViewBuilder
    private var resultBlock: some View {
        if let result = lastQuery {
            if result.records.isEmpty {
                SBInlineBanner(kind: .warning, title: "指定上游未返回 \(result.recordType) 记录",
                               message: result.message ?? "目标 \(result.target) 在该上游没有解析记录，或解析超时。系统真实解析结果单列展示，不受此行影响。")
            }
            VStack(alignment: .leading, spacing: SBSpace.s2) {
                HStack(spacing: SBSpace.s2) {
                    SBStatusBadge(text: lastServer.map { "指定上游 @\($0)" } ?? "系统默认解析器",
                                  kind: .neutral, systemImage: "network", compact: true)
                    Text("\(result.target) · \(result.recordType)").font(SBFont.monoM).foregroundStyle(SBColor.text.primary)
                    Spacer()
                    Text(String(format: "耗时 %.0f ms · %d 条记录", result.durationMs, result.records.count))
                        .font(SBFont.caption).foregroundStyle(SBColor.text.tertiary)
                }
                if !result.records.isEmpty {
                    SBWell {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(Array(result.records.enumerated()), id: \.offset) { _, record in
                                Text(record).font(SBFont.monoM).foregroundStyle(SBColor.text.primary)
                                    .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        } else if !running {
            Text("输入域名并选择记录类型后点击「查询」。查询通过受控只读命令 dig 执行（参数数组），结果以系统返回为准；指定上游时 dig 参数含 @server。")
                .font(SBFont.caption).foregroundStyle(SBColor.text.tertiary)
        }
        if let systemResult {
            systemRow(systemResult)
            if let verdict = comparisonVerdict {
                SBInlineBanner(kind: verdict.kind, title: verdict.title, message: verdict.message)
            }
        }
    }

    /// 系统真实解析（mDNSResponder）独立一行：三态文案明确（ND-02.5），来源标记为系统而非公共 DNS（ND-02.7）。
    private func systemRow(_ result: DNSQueryResult) -> some View {
        VStack(alignment: .leading, spacing: SBSpace.s2) {
            HStack(spacing: SBSpace.s2) {
                SBStatusBadge(text: "系统真实解析", kind: result.succeeded ? .info : .warning,
                              systemImage: "desktopcomputer", compact: true)
                Text("mDNSResponder · \(result.target)").font(SBFont.monoM).foregroundStyle(SBColor.text.primary)
                Spacer(minLength: SBSpace.s2)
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
    private var hint: String {
        if upstream == .system { return "当前查询不带 @server，走系统解析器（与改动前一致）。" }
        guard let server else {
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
    private var comparisonVerdict: (kind: SBStatusKind, title: String, message: String)? {
        guard let upstreamResult = lastQuery, let systemResult else { return nil }
        let fakeIP = systemResult.records.filter { InputValidator.isFakeIPAddress($0) }
        if !fakeIP.isEmpty {
            return (.warning, "系统解析返回 Fake-IP 段地址",
                    "系统解析落在 198.18.0.0/15（\(fakeIP.joined(separator: ", "))）：TUN / Fake-IP 模式的 DNS 未随代理退出恢复，属于本机 DNS 配置问题，不是外网断连。")
        }
        if !systemResult.succeeded && upstreamResult.succeeded {
            return (.warning, "系统解析失败 · 指定上游可达",
                    "指定上游能解析 \(upstreamResult.target)，系统解析却失败：问题在本机 DNS 配置 / 缓存 / 劫持，而非外网不通。")
        }
        if systemResult.succeeded && !upstreamResult.succeeded {
            return (.warning, "指定上游不可达 · 系统解析正常",
                    "系统仍可解析：该上游 DNS 被阻断或不可用，不影响当前上网。")
        }
        if !systemResult.succeeded && !upstreamResult.succeeded {
            return (.danger, "两条通道都失败",
                    "系统解析与指定上游均无结果：优先排查外网连接或 DNS 服务不可用。")
        }
        // 系统解析同时返回 v4 + v6：只比与本次记录类型同族的地址，否则 A 查询永远「不一致」。
        let systemSet = Set(systemResult.records.filter { address in
            switch upstreamResult.recordType {
            case "A": return InputValidator.isValidIPv4(address)
            case "AAAA": return InputValidator.isValidIPv6(address)
            default: return true
            }
        })
        let upstreamSet = Set(upstreamResult.records)
        guard !systemSet.isEmpty else {
            return (.info, "系统解析没有同族地址",
                    "系统解析只返回了 \(systemResult.records.joined(separator: ", "))，没有与 \(upstreamResult.recordType) 同族的地址；可能是 scoped DNS 或该记录只存在于上游。")
        }
        if systemSet == upstreamSet {
            return (.success, "系统解析与指定上游一致",
                    "两者返回同一组地址（\(systemSet.sorted().joined(separator: ", "))）。")
        }
        return (.info, "两条通道结果不一致",
                "系统：\(systemSet.sorted().joined(separator: ", "))｜上游：\(upstreamSet.sorted().joined(separator: ", "))。差异可能来自 /etc/hosts、scoped DNS、Fake-IP 或 CDN 就近解析。")
    }

    // MARK: - 执行

    private func run() {
        guard valid else { return }
        let queryTarget = trimmed
        let queryType = type
        let queryServer = server
        running = true
        lastQuery = nil
        systemResult = nil
        lastSystem = nil
        lastServer = queryServer
        task = Task {
            // 两条探测并发（ND-02.8）：一条超时不影响另一条，总耗时不叠加。
            async let upstream = store.dnsQuery(queryTarget, type: queryType, server: queryServer)
            async let system = store.systemResolve(queryTarget)
            let (upstreamResult, systemResolved) = await (upstream, system)
            guard !Task.isCancelled else { return }
            running = false
            lastQuery = upstreamResult
            systemResult = systemResolved
            lastSystem = systemResolved
        }
    }

    /// 真取消：先复位空闲态，被取消的 Task 回来时不再写结果。
    private func cancel() {
        task?.cancel()
        task = nil
        running = false
    }
}
