// NetworkDiagnosticsReport.swift — ND-04 诊断报告的 App 侧薄调用层（F5 下沉后）。
//
// Markdown 组装逻辑已下沉到 Core `NetworkDiagnosticsReportBuilder`（纯函数、可单测、不读 Store）；本文件只做两件事：
//   1) 把 Store 的已采集状态映射成报告快照（只读：不发命令、不发网络请求、不写盘）；
//   2) 维持既有调用点 `NetworkDiagnosticsSnapshot.make(from:…)` 与 `NetworkDiagnosticsReport.markdown/summaryLine`。
//
// 报告六节（顺序即输出顺序）：采集时间 / 接口与 IP / 默认路由与可疑 TUN 路由 /
// 系统代理配置 / DNS 配置与解析对照 / 六层体检结果与建议修复项（+ 附录：本次主动探测）。
// URL 脱敏（查询串 / 片段 / 内嵌凭据）统一在 Core 侧走 `InputValidator.redactURLsForLog`。

import Foundation
import MacToolboxCore

/// App 侧报告快照 = Core 的报告输入（保留旧名，调用点零改动）。
typealias NetworkDiagnosticsSnapshot = NetworkDiagnosticsReportBuilder.Input

@MainActor
extension NetworkDiagnosticsSnapshot {
    /// 从 Store 当前已采集状态生成快照。`health` 为 nil 时报告写明「本次未执行六层体检」。
    static func make(from store: ToolboxStore,
                     dnsQuery: DNSQueryResult?,
                     dnsQueryServer: String?,
                     systemResolution: DNSQueryResult?,
                     health: NetworkHealthReport?,
                     now: Date = Date()) -> NetworkDiagnosticsSnapshot {
        NetworkDiagnosticsSnapshot(
            capturedAt: now,
            // 只列有诊断意义的接口：默认路由接口、utun 隧道、拿到地址的物理接口（系统虚拟口会把报告淹掉）。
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
    /// 组装完整 Markdown（逻辑在 Core；本层不重复实现）。
    static func markdown(_ snapshot: NetworkDiagnosticsSnapshot) -> String {
        NetworkDiagnosticsReportBuilder.markdown(snapshot)
    }

    /// 预览副标题（接口 / 路由计数 + 六层状态）。该串不含 URL，脱敏是防御性的、输出不变。
    static func summaryLine(_ snapshot: NetworkDiagnosticsSnapshot) -> String {
        InputValidator.redactURLsForLog(NetworkDiagnosticsReportBuilder.summaryLine(snapshot), maxLength: 240)
    }
}
