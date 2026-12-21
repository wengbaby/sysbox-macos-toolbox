// NetworkDiagnosticsReport.swift — ND-04：一键诊断报告（Markdown 纯拼装 + URL 脱敏）。
//
// 设计要点（对应 Batch2 验收 ND-04.3/.4/.6）：
// - 输入是一份纯数据快照（`NetworkDiagnosticsSnapshot`），`markdown(_:)` 不读 Store、不发命令、不写盘，
//   同一快照两次输出逐字相等（只有采集时间来自快照，不由函数取当前时间）。
// - 所有自由文本（PAC URL、探测消息、体检摘要）都过 `InputValidator.redactURLsForLog`：
//   查询串 / 片段 / 内嵌凭据遮蔽，报告里不会出现密码或 token。

import Foundation
import MacToolboxCore

/// 报告输入快照：只含已采集的只读事实，便于单测直接构造。
struct NetworkDiagnosticsSnapshot {
    var capturedAt: Date
    var interfaces: [NetworkInterfaceInfo] = []
    var defaultRoute: DefaultRouteInfo?
    var routes: [RouteEntry] = []
    var proxyServices: [NetworkService] = []
    var proxyConfigurations: [String: ProxyConfiguration] = [:]
    var dnsServiceServers: [String: [String]] = [:]
    var dnsResolvers: [DNSResolverInfo] = []
    /// 最近一次 DNS 查询（`dnsQueryServer == nil` 表示系统默认解析器）。
    var dnsQuery: DNSQueryResult?
    var dnsQueryServer: String?
    /// 同一轮的系统真实解析（mDNSResponder）。
    var systemResolution: DNSQueryResult?
    var connectivity: [ConnectivityResult] = []
    var publicIP: PublicIPState = .idle
    /// 六层体检结论；nil = 本次未体检（报告写明，不导出半成品）。
    var health: NetworkHealthReport?

    @MainActor
    static func make(from store: ToolboxStore,
                     dnsQuery: DNSQueryResult?,
                     dnsQueryServer: String?,
                     systemResolution: DNSQueryResult?,
                     health: NetworkHealthReport?,
                     now: Date = Date()) -> NetworkDiagnosticsSnapshot {
        NetworkDiagnosticsSnapshot(
            capturedAt: now,
            // 报告只列有诊断意义的接口：默认路由接口、utun 隧道、以及拿到地址的物理接口。
            // 其余（anpi / awdl / ap / bridge* 与没地址的 enN）列进去只会把报告淹掉。
            interfaces: store.interfaces.filter { item in
                item.name == store.defaultRoute?.interfaceName
                    || item.name.hasPrefix("utun")
                    || (!(item.isVirtual || item.isInternal) && (!item.ipv4Addresses.isEmpty || !item.ipv6Addresses.isEmpty))
            },
            defaultRoute: store.defaultRoute,
            routes: store.routes,
            proxyServices: store.proxyServices,
            proxyConfigurations: store.proxyConfigurations,
            dnsServiceServers: store.dnsServiceServers,
            dnsResolvers: store.dnsResolvers,
            dnsQuery: dnsQuery,
            dnsQueryServer: dnsQueryServer,
            systemResolution: systemResolution,
            connectivity: store.connectivityResults,
            // ND-03 之后公网出口以「当前通道」栏为准（双通道未查询时退回单通道结果）。
            publicIP: store.publicIPChannels?.proxied ?? store.publicIP,
            health: health
        )
    }
}

enum NetworkDiagnosticsReport {
    /// 组装完整 Markdown。
    static func markdown(_ snapshot: NetworkDiagnosticsSnapshot) -> String {
        var lines: [String] = ["# SysBox 网络诊断报告", "",
                               "> 本报告在本机生成，未上传任何数据；所有 URL 的查询串、片段与内嵌凭据已遮蔽。"]
        appendCaptureTime(&lines, snapshot)
        appendInterfaces(&lines, snapshot)
        appendRoutes(&lines, snapshot)
        appendProxy(&lines, snapshot)
        appendDNS(&lines, snapshot)
        appendHealth(&lines, snapshot)
        appendProbes(&lines, snapshot)
        return lines.joined(separator: "\n")
    }

    /// 导出/复制用的预览标题副标题（与既有审计导出文案同口径）。
    static func summaryLine(_ snapshot: NetworkDiagnosticsSnapshot) -> String {
        let health = snapshot.health?.overall.displayName ?? "未执行六层体检"
        return "\(snapshot.interfaces.count) 个接口 · \(snapshot.routes.count) 条路由 · \(health)"
    }

    // MARK: - 1. 采集时间

    private static func appendCaptureTime(_ lines: inout [String], _ snapshot: NetworkDiagnosticsSnapshot) {
        lines.append(contentsOf: [
            "", "## 1. 采集时间",
            "- 采集时间：\(timestamp(snapshot.capturedAt))",
            "- 主机：\(redact(ProcessInfo.processInfo.hostName))（\(operatingSystem)）",
            "- 应用版本：\(appVersion)",
            "- 数据来源：本机只读命令（ifconfig / netstat / scutil / networksetup / dscacheutil / dig）与主动探测"
        ])
    }

    // MARK: - 2. 接口与 IP

    private static func appendInterfaces(_ lines: inout [String], _ snapshot: NetworkDiagnosticsSnapshot) {
        lines.append(contentsOf: ["", "## 2. 接口与 IP"])
        guard !snapshot.interfaces.isEmpty else {
            lines.append("- 尚未采集（网络页刷新后重试）")
            return
        }
        for item in snapshot.interfaces {
            let state = "\(item.isUp ? "UP" : "DOWN")·\(item.isRunning ? "RUNNING" : "NOT-RUNNING")"
            let ipv4 = addressList(item.ipv4Addresses.map { info in "\(info.address)/\(info.netmask)" })
            let ipv6 = addressList(item.ipv6Addresses.map { info in
                if let prefix = info.prefixLength { return "\(info.address)/\(prefix)" }
                return info.address
            })
            var parts: [String] = ["\(item.name)（\(item.typeDescription)）", state, "IPv4 \(ipv4)", "IPv6 \(ipv6)"]
            if let mtu = item.mtu { parts.append("MTU \(mtu)") }
            if item.isVirtual { parts.append("虚拟接口") }
            if item.name == snapshot.defaultRoute?.interfaceName { parts.append("默认路由接口") }
            lines.append("- " + parts.joined(separator: " · "))
        }
    }

    // MARK: - 3. 路由与可疑 TUN 路由

    private static func appendRoutes(_ lines: inout [String], _ snapshot: NetworkDiagnosticsSnapshot) {
        lines.append(contentsOf: ["", "## 3. 默认路由与可疑 TUN 路由"])
        if let route = snapshot.defaultRoute {
            lines.append("- 默认路由：\(route.gateway) · 接口 \(route.interfaceName)\(route.isIPv6 ? " · IPv6" : "")")
        } else {
            lines.append("- 默认路由：未读到（可能已断网）")
        }
        // 可疑 = NR-01 白名单内的分裂路由 / Fake-IP 段（不论接口），或 IPv4 默认路由被 TUN/PPP 接管。
        // 每块 utun 自带的 `fe80::%utunN` 链路本地默认是 macOS 正常形态，不算可疑。
        let suspicious = snapshot.routes.filter { entry in
            if InputValidator.isRepairRouteCIDR(entry.destination) { return true }
            return entry.isVPNTunnel && entry.destination == "default" && !entry.isIPv6
        }
        lines.append("- 可疑 TUN / 分裂路由：\(suspicious.count) 条")
        for entry in suspicious.prefix(12) {
            lines.append("  - \(entry.destination) → \(entry.gateway)（\(entry.interfaceName)，flags \(entry.flags)）")
        }
        if suspicious.count > 12 {
            lines.append("  - 其余 \(suspicious.count - 12) 条略")
        }
    }

    // MARK: - 4. 代理配置

    private static func appendProxy(_ lines: inout [String], _ snapshot: NetworkDiagnosticsSnapshot) {
        lines.append(contentsOf: ["", "## 4. 系统代理配置"])
        let enabled = snapshot.proxyServices.filter(\.isEnabled)
        guard !enabled.isEmpty else {
            lines.append("- 未读到已启用的网络服务")
            return
        }
        for service in enabled {
            guard let config = snapshot.proxyConfigurations[service.name] else {
                lines.append("- \(service.name)：配置未读取")
                continue
            }
            lines.append("- \(service.name)：\(proxySummary(config))")
        }
        let skipped = snapshot.proxyServices.count - enabled.count
        if skipped > 0 {
            lines.append("- 其余 \(skipped) 个未启用的服务未列入")
        }
    }

    private static func proxySummary(_ config: ProxyConfiguration) -> String {
        guard !config.isDirect else {
            return config.bypassDomains.isEmpty ? "直连（未启用代理）" : "直连（忽略 \(config.bypassDomains.count) 项）"
        }
        var parts: [String] = []
        if config.http.enabled { parts.append("HTTP \(config.http.host):\(config.http.port)") }
        if config.https.enabled {
            if config.http.enabled, config.https.host == config.http.host, config.https.port == config.http.port {
                parts.append("HTTPS 同 HTTP")
            } else {
                parts.append("HTTPS \(config.https.host):\(config.https.port)")
            }
        }
        if config.socks.enabled { parts.append("SOCKS \(config.socks.host):\(config.socks.port)") }
        if config.pacEnabled { parts.append("PAC \(config.pacURL.isEmpty ? "（空 URL）" : redact(config.pacURL))") }
        if config.autoDiscoveryEnabled { parts.append("WPAD") }
        if !config.bypassDomains.isEmpty { parts.append("忽略 \(config.bypassDomains.count) 项") }
        return redact(parts.joined(separator: " · "))
    }

    // MARK: - 5. DNS 配置与解析对照

    private static func appendDNS(_ lines: inout [String], _ snapshot: NetworkDiagnosticsSnapshot) {
        lines.append(contentsOf: ["", "## 5. DNS 配置与解析对照"])
        if snapshot.dnsServiceServers.isEmpty {
            lines.append("- 服务 DNS：尚未读取")
        } else {
            for name in snapshot.dnsServiceServers.keys.sorted() {
                let servers = snapshot.dnsServiceServers[name] ?? []
                lines.append("- \(name)：\(servers.isEmpty ? "自动（DHCP）" : servers.joined(separator: ", "))")
            }
        }
        if !snapshot.dnsResolvers.isEmpty {
            lines.append("- 系统解析器（scutil 视角，只读）：")
            for resolver in snapshot.dnsResolvers.prefix(8) {
                let scope = resolver.isScoped ? " · scoped \(resolver.domain ?? "")" : (resolver.domain.map { " · \($0)" } ?? "")
                let servers = resolver.servers.isEmpty ? "（无服务器）" : resolver.servers.joined(separator: ", ")
                lines.append("  - #\(resolver.index) \(servers)\(scope)")
            }
            if snapshot.dnsResolvers.count > 8 {
                lines.append("  - 其余 \(snapshot.dnsResolvers.count - 8) 个略")
            }
        }
        // 来源标记（ND-02.7）：系统真实解析 ≠ 公共 DNS，两者分开写。
        if let system = snapshot.systemResolution {
            lines.append("- 系统真实解析（mDNSResponder）\(system.target)：\(resolutionText(system))")
        }
        if let query = snapshot.dnsQuery {
            let source = snapshot.dnsQueryServer.map { "指定上游 DNS @\($0)" } ?? "系统默认解析器（未指定 @server）"
            lines.append("- \(source) \(query.target) \(query.recordType)：\(resolutionText(query))")
        }
        if snapshot.systemResolution == nil && snapshot.dnsQuery == nil {
            lines.append("- 解析对照：本次未做 DNS 对照查询")
        }
        let fakeIP = (snapshot.systemResolution?.records ?? []).filter { InputValidator.isFakeIPAddress($0) }
        if !fakeIP.isEmpty {
            lines.append("- ⚠︎ 系统解析返回 Fake-IP 段地址（198.18.0.0/15）：\(fakeIP.joined(separator: ", "))")
        }
    }

    private static func resolutionText(_ result: DNSQueryResult) -> String {
        if result.records.isEmpty {
            return "\(result.message ?? "无记录")（\(String(format: "%.0f ms", result.durationMs))）"
        }
        return "\(result.records.joined(separator: ", "))（\(String(format: "%.0f ms", result.durationMs))）"
    }

    // MARK: - 6. 六层体检

    private static func appendHealth(_ lines: inout [String], _ snapshot: NetworkDiagnosticsSnapshot) {
        lines.append(contentsOf: ["", "## 6. 六层体检结果与建议修复项"])
        guard let health = snapshot.health else {
            lines.append("- 本次未执行六层体检（在诊断页开始体检后再导出，报告才会包含逐层结论）")
            return
        }
        let causes = health.rootCauses.isEmpty ? "—" : health.rootCauses.map(\.displayName).joined(separator: "、")
        lines.append("- 总评：\(health.overall.displayName) · 根因：\(causes)")
        if !health.summary.isEmpty {
            lines.append("- 摘要：\(redact(health.summary))")
        }
        for layer in health.layers {
            lines.append("- \(layer.layer.displayName)：\(layer.status.displayName) — \(redact(layer.summary))")
            for detail in layer.details.prefix(5) {
                lines.append("  - \(redact(detail))")
            }
        }
        if health.recommendations.isEmpty {
            lines.append("- 建议修复：无")
        } else {
            lines.append("- 建议修复：\(health.recommendations.map(\.displayName).joined(separator: "、"))")
        }
    }

    // MARK: - 附录：主动探测

    private static func appendProbes(_ lines: inout [String], _ snapshot: NetworkDiagnosticsSnapshot) {
        lines.append(contentsOf: ["", "## 附录：本次主动探测"])
        if snapshot.connectivity.isEmpty {
            lines.append("- 连通性：本次未测试")
        } else {
            for item in snapshot.connectivity {
                let latency = item.latencyMs.map { value in String(format: " · %.0f ms", value) } ?? ""
                let note = item.message.map { message in " · \(redact(message))" } ?? ""
                lines.append("- \(item.kind.displayName) \(item.target)：\(item.success ? "可达" : "不可达")\(latency)\(note)")
            }
        }
        switch snapshot.publicIP {
        case .idle:
            lines.append("- 公网出口 IP：未查询")
        case .loading:
            lines.append("- 公网出口 IP：查询中")
        case .success(let ip, let provider, let queriedAt):
            lines.append("- 公网出口 IP：\(ip) · 来源 \(redact(provider)) · \(timestamp(queriedAt))（可能经代理 / VPN）")
        case .unavailable(let reason):
            lines.append("- 公网出口 IP：不可用 · \(redact(reason))")
        }
    }

    // MARK: - 小工具

    private static func addressList(_ addresses: [String]) -> String {
        guard !addresses.isEmpty else { return "无" }
        let head = addresses.prefix(2).joined(separator: ", ")
        return addresses.count > 2 ? "\(head) 等 \(addresses.count) 个" : head
    }

    private static func timestamp(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter.string(from: date)
    }

    /// 报告内自由文本统一脱敏：URL 查询串 / 片段 / userinfo 遮蔽，控制字符剔除，超长截断。
    private static func redact(_ text: String) -> String {
        InputValidator.redactURLsForLog(text, maxLength: 600)
    }

    private static var operatingSystem: String {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        return "macOS \(version.majorVersion).\(version.minorVersion).\(version.patchVersion)"
    }

    private static var appVersion: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "dev"
        guard let build = info?["CFBundleVersion"] as? String else { return short }
        return "\(short)（Build \(build)）"
    }
}
