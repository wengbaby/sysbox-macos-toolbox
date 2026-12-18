// probe.swift — QA 只读探测：直接调用 MacToolboxCore 公开 API，导出真实系统数据为 Markdown。
// 仅用于 docs/qa 验收取证，不修改产品代码。
import Foundation
import MacToolboxCore

final class Out: @unchecked Sendable {
    static let shared = Out()
    var lines: [String] = []
}
func line(_ s: String) { Out.shared.lines.append(s) }

func fmtBytes(_ v: UInt64?) -> String {
    guard let v else { return "nil" }
    let d = Double(v)
    if d > 1_073_741_824 { return String(format: "%.2f GB", d / 1_073_741_824) }
    if d > 1_048_576 { return String(format: "%.1f MB", d / 1_048_576) }
    if d > 1024 { return String(format: "%.1f KB", d / 1024) }
    return String(format: "%.0f B", d)
}
func fmtBytes64(_ v: Int64?) -> String {
    guard let v else { return "nil" }
    return fmtBytes(UInt64(max(0, v)))
}
func fmtRate(_ v: Double) -> String {
    if v > 1_048_576 { return String(format: "%.2f MB/s", v / 1_048_576) }
    if v > 1024 { return String(format: "%.1f KB/s", v / 1024) }
    return String(format: "%.0f B/s", v)
}

@MainActor
func main() async {
    let store = ToolboxStore.shared
    line("# MacToolboxCore 真实数据探测（QA 取证）")
    line("")
    line("- 探测时间（UTC）：`\(ISO8601DateFormatter().string(from: Date()))`")
    let arch: String = {
        var a = "arm64"
        #if arch(x86_64)
        a = "x86_64"
        #endif
        return a
    }()
    line("- 宿主：macOS \(ProcessInfo.processInfo.operatingSystemVersionString)，架构 \(arch)")
    line("")

    let t0 = Date()
    await store.refreshAll()
    await store.refreshQuickActionStates()
    let warm = Date().timeIntervalSince(t0)
    line("## 1. 全量刷新")
    line("")
    line("- `refreshAll()` + `refreshQuickActionStates()` 用时：**\(String(format: "%.2f", warm)) s**")
    line("- isRefreshing=`\(store.isRefreshing)`，lastRefreshAt=`\(store.lastRefreshAt.map { ISO8601DateFormatter().string(from: $0) } ?? "nil")`")
    line("- errorMessage=`\(store.errorMessage ?? "nil")`，isDemoMode=`\(store.isDemoMode)`")
    line("")

    line("## 2. 进程（PR-01 / AC-03 数据面）")
    line("")
    let procs = store.processes
    line("- 进程总数：**\(procs.count)**")
    let numericCPU = procs.filter { $0.cpuPercent.isFinite }.count
    let nonZeroMem = procs.filter { $0.memoryBytes > 0 }.count
    let footprintCount = procs.filter { ($0.footprintBytes ?? 0) > 0 }.count
    let threadCount = procs.filter { $0.threadCount != nil }.count
    line("- CPU 有限数值：\(numericCPU)/\(procs.count)；RSS>0：\(nonZeroMem)；footprint 有值：\(footprintCount)；线程数有值：\(threadCount)")
    line("- 用户集合：\(store.processUsers.prefix(8).joined(separator: ", "))")
    line("")
    line("| PID | 名称 | 用户 | CPU% | RSS | Footprint | 线程 | 受保护 |")
    line("| ---: | --- | --- | ---: | ---: | ---: | ---: | :---: |")
    for p in procs.sorted(by: { $0.cpuPercent > $1.cpuPercent }).prefix(10) {
        line("| \(p.pid) | \(p.name) | \(p.user) | \(String(format: "%.1f", p.cpuPercent)) | \(fmtBytes(p.memoryBytes)) | \(fmtBytes(p.footprintBytes)) | \(p.threadCount.map(String.init) ?? "nil") | \(p.isProtected ? "是" : "") |")
    }
    line("")
    let prot = procs.filter { $0.isProtected }
    line("- 受保护（禁止终止）进程 \(prot.count) 个：\(prot.prefix(8).map { "\($0.name)(\($0.pid)):\($0.protectionReason ?? "-")" }.joined(separator: "；"))")
    line("- launchd(PID 1) 是否在列表：\(procs.contains { $0.pid == 1 } ? "是" : "否")；WindowServer：\(procs.first { $0.name == "WindowServer" }.map { "存在 pid=\($0.pid) 受保护=\($0.isProtected)" } ?? "未出现")")
    line("")

    line("## 3. 网络吞吐（NW-02 / PR-02）")
    line("")
    await store.refreshThroughput()
    let first = store.latestThroughput
    line("- 采样 1：rx=\(fmtRate(first.rxBytesPerSecond)) tx=\(fmtRate(first.txBytesPerSecond)) 接口=\(first.interfaceCount) 累计 rx=\(fmtBytes(first.totalRxBytes)) tx=\(fmtBytes(first.totalTxBytes))")
    try? await Task.sleep(nanoseconds: 1_500_000_000)
    await store.refreshThroughput()
    let second = store.latestThroughput
    line("- 采样 2（+1.5 s）：rx=\(fmtRate(second.rxBytesPerSecond)) tx=\(fmtRate(second.txBytesPerSecond)) 接口=\(second.interfaceCount) 累计 rx=\(fmtBytes(second.totalRxBytes)) tx=\(fmtBytes(second.totalTxBytes))")
    let changed = second.totalRxBytes != first.totalRxBytes || second.totalTxBytes != first.totalTxBytes || second.rxBytesPerSecond != first.rxBytesPerSecond
    line("- 计数变化：\(changed ? "**是**" : "否（空闲网络可接受）")；负值：rx<0=\(second.rxBytesPerSecond < 0)，tx<0=\(second.txBytesPerSecond < 0)")
    line("- 历史点数：\(store.throughputHistory.count)（上限 120）")
    line("")
    await store.refreshPerProcessNetwork()
    switch store.perProcessNetwork {
    case .unavailable(let reason):
        line("- 每进程网速：`unavailable(reason: \(reason))`（PR-02 允许的降级态）")
    case .available(let samples, let at):
        line("- 每进程网速：**available**，\(samples.count) 行，采样于 \(ISO8601DateFormatter().string(from: at))")
        for s in samples.sorted(by: { $0.totalBytesPerSecond > $1.totalBytesPerSecond }).prefix(3) {
            line("  - \(s.name)(\(s.pid))↓\(fmtRate(s.bytesInPerSecond)) ↑\(fmtRate(s.bytesOutPerSecond))")
        }
    }
    line("")

    line("## 4. 系统代理（PX-01 / AC-04 读取面）")
    line("")
    line("- proxyLoaded=`\(store.proxyLoaded)`，lastProxyError=`\(store.lastProxyError ?? "nil")`，服务数=\(store.proxyServices.count)")
    line("")
    line("| 服务 | 启用 | HTTP | HTTPS | SOCKS | PAC | WPAD | 例外数 |")
    line("| --- | :---: | --- | --- | --- | --- | :---: | ---: |")
    for svc in store.proxyServices.prefix(12) {
        let c = store.proxyConfigurations[svc.id]
        func ep(_ e: ProxyEndpoint?) -> String {
            guard let e else { return "-" }
            return e.enabled ? "on \(e.host):\(e.port)" : "off"
        }
        line("| \(svc.name) | \(svc.isEnabled ? "是" : "否") | \(ep(c?.http)) | \(ep(c?.https)) | \(ep(c?.socks)) | \(c?.pacEnabled == true ? "on \(c?.pacURL ?? "")" : "off") | \(c?.autoDiscoveryEnabled == true ? "on" : "off") | \(c?.bypassDomains.count ?? 0) |")
    }
    line("")
    line("- 方案 Profiles：\(store.proxyProfiles.count) 组；快照：\(store.proxySnapshots.count) 份；外部变更横幅：\(store.externalProxyChange == nil ? "无" : "有")")
    line("")

    line("## 5. Wi-Fi（WF-01 / AC-06 数据面）")
    line("")
    let snap = store.wifi
    let cur = snap.current
    line("- isAvailable=\(snap.isAvailable)，定位授权=\(snap.locationAuthorization)，扫描中=\(snap.isScanning)，扫描结果=\(snap.networks.count)，message=`\(snap.message ?? "nil")`")
    if let c = cur {
        line("- 接口：\(c.interfaceName)，电源=\(c.powerOn)，已关联=\(c.isAssociated)，ssidRedacted=\(c.ssidRedacted)")
        line("- SSID=`\(c.ssid ?? "nil")`，BSSID=`\(c.bssid ?? "nil")`")
        line("- 信道=\(c.channel.map(String.init) ?? "nil")，频段=\(c.band ?? "nil")，频宽=\(c.channelWidthMHz.map { "\($0) MHz" } ?? "nil")")
        line("- RSSI=\(c.rssi.map(String.init) ?? "nil") dBm，Noise=\(c.noise.map(String.init) ?? "nil") dBm，SNR=\(c.snr.map(String.init) ?? "nil")，质量=\(c.qualityLabel)")
        line("- 安全=\(c.security ?? "nil")，PHY=\(c.phyMode ?? "nil")，TxRate=\(c.transmitRateMbps.map { String(format: "%.0f Mbps", $0) } ?? "nil")")
        line("- note=`\(c.note ?? "nil")`")
    } else {
        line("- 当前连接信息：nil（未关联或无 Wi-Fi 硬件）")
    }
    line("")

    line("## 6. 接口 / 路由 / DNS（NW-01~04 / AC-07 数据面）")
    line("")
    line("- networkLoaded=\(store.networkLoaded)，接口=\(store.interfaces.count)，路由=\(store.routes.count)，Resolver=\(store.dnsResolvers.count)")
    line("- 默认路由：\(store.defaultRoute.map { "\($0.gateway) via \($0.interfaceName)" } ?? "nil")")
    line("")
    line("| 接口 | IPv4 | 状态 | MAC | MTU | 类型 | 默认 |")
    line("| --- | --- | --- | --- | ---: | --- | :---: |")
    for i in store.interfaces.prefix(12) {
        line("| \(i.name) | \(i.ipv4Addresses.map(\.address).joined(separator: ",")) | \(i.isUp ? "up" : "down") | \(i.macAddress ?? "-") | \(i.mtu.map(String.init) ?? "-") | \(i.typeDescription) | \(i.isDefaultRouteInterface ? "✓" : "") |")
    }
    line("")
    line("| # | 域 | 名称服务器 | 分域 |")
    line("| ---: | --- | --- | :---: |")
    for r in store.dnsResolvers.prefix(8) {
        line("| \(r.index) | \(r.domain ?? r.searchDomains.joined(separator: " ")) | \(r.servers.joined(separator: " ")) | \(r.isScoped ? "是" : "") |")
    }
    line("")
    line("- 按服务 DNS：")
    for (svc, servers) in store.dnsServiceServers.sorted(by: { $0.key < $1.key }).prefix(10) {
        line("  - \(svc)：\(servers.isEmpty ? "(空)" : servers.joined(separator: ", "))")
    }
    line("")
    let vpnRoutes = store.routes.filter(\.isVPNTunnel).count
    line("- 路由表中 VPN 隧道条目：\(vpnRoutes)；默认路由条目：\(store.routes.filter(\.isDefault).count)")
    line("")

    line("## 7. 系统工具（DK-01 / BT-01）")
    line("")
    line("- 卷数量：\(store.diskVolumes.count)")
    for v in store.diskVolumes.prefix(4) {
        line("  - `\(v.name)` \(v.mountPath)：总 \(fmtBytes64(v.totalBytes))，已用 \(fmtBytes64(v.usedBytes))，可用 \(fmtBytes64(v.availableBytes))，含可清除 \(fmtBytes64(v.importantUsageAvailableBytes))，可清除差值 \(fmtBytes64(v.purgeableBytes))，快照数 \(v.snapshotCount.map(String.init) ?? "nil")")
    }
    if let b = store.battery, b.hasBattery {
        line("- 电池：\(b.currentCapacityPercent.map { "\($0)%" } ?? "nil")，电源=\(b.powerSource)，充电=\(b.isCharging)，循环=\(b.cycleCount.map(String.init) ?? "nil")，健康=\(b.healthPercent.map { String(format: "%.0f%%", $0) } ?? "nil")，温度=\(b.temperatureCelsius.map { String(format: "%.1f℃", $0) } ?? "nil")，功率=\(b.powerWatts.map { String(format: "%.1f W", $0) } ?? "nil")，状态=\(b.condition)")
    } else {
        line("- 电池：`hasBattery=false`（台式机/无内置电池 → 界面须显示空状态，AC-09）")
    }
    if let s = store.systemInfo {
        line("- 系统：\(s.modelIdentifier) / \(s.chipName) / \(s.logicalCPUCount) 核 / 内存 \(fmtBytes(s.memoryBytes)) / \(s.osVersion) (\(s.osBuild)) / \(s.architecture)")
    }
    line("- 监听端口：\(store.portBindings.count) 条；\(store.portBindings.prefix(5).map { "\($0.command):\($0.port)/\($0.protocolName)" }.joined(separator: ", "))")
    line("- 内存压力：\(store.memoryPressure.map { "\($0.levelDescription)（free \(fmtBytes64($0.freeBytes))）" } ?? "nil")")
    line("- 防休眠状态：active=\(store.sleepInhibitState.active)；隐藏文件显示=\(store.hiddenFilesShown)")
    line("")

    line("## 8. 启动项（ST-01~05 / AC-01 / AC-02）")
    line("")
    line("- launchItemsLoaded=\(store.launchItemsLoaded)，launchItemsError=`\(store.launchItemsError ?? "nil")`，条目=\(store.launchItems.count)")
    line("")
    line("| 来源 | 条数 | 系统锁定（只读） |")
    line("| --- | ---: | :---: |")
    let byScope = Dictionary(grouping: store.launchItems, by: \.scope)
    for scope in LaunchItemScope.allCases {
        let items = byScope[scope] ?? []
        line("| \(scope.displayName) | \(items.count) | \(scope.isSystemProtected ? "是" : "否") |")
    }
    line("")
    line("- 运行中 \(store.launchItems.filter { $0.state == .running }.count) / 已加载未运行 \(store.launchItems.filter { $0.state == .loaded }.count) / 已禁用 \(store.launchItems.filter { $0.state == .disabled }.count) / 孤儿 \(store.launchItems.filter(\.isOrphaned).count)")
    line("- 登录项（SMAppService）状态：\(store.loginItemStatus)")
    line("")
    line("| Label | 来源 | 状态 | 可写 | 孤儿 |")
    line("| --- | --- | --- | :---: | :---: |")
    for item in store.launchItems.prefix(14) {
        line("| `\(item.label)` | \(item.scope.displayName) | \(item.state.displayName) | \(item.scope.isUserWritable ? "是" : "否") | \(item.isOrphaned ? "是" : "") |")
    }
    line("")

    line("## 9. 权限与审计（GL-04）")
    line("")
    line("- isAdminUser=\(store.permissions.isAdminUser)，adminHelper=\(store.permissions.adminHelperStatus)，定位=\(store.permissions.locationAuthorization)，FDA=\(store.permissions.fullDiskAccess)")
    line("- 审计条目 \(store.auditEntries.count) 条；最近 5 条：")
    for e in store.auditEntries.suffix(5) {
        line("  - `\(ISO8601DateFormatter().string(from: e.timestamp))` [\(e.module)] \(e.action) → \(e.target) / \(e.result) / rollback=\(e.rollbackState) / \(e.privilegeLevel)")
    }
    line("")

    line("## 10. 演示模式（写入隔离）")
    line("")
    store.setDemoMode(true)
    line("- setDemoMode(true)：isDemoMode=\(store.isDemoMode)，进程=\(store.processes.count)，启动项=\(store.launchItems.count)，接口=\(store.interfaces.count)")
    store.setDemoMode(false)
    line("- 还原：isDemoMode=\(store.isDemoMode)，进程=\(store.processes.count)")
    line("")

    line("## 11. 设置（AppSettings 持久化）")
    line("")
    line("- theme=\(store.settings.theme.displayName)，refreshInterval=\(store.settings.refreshInterval)s，autoRefresh=\(store.settings.autoRefreshEnabled)，menuBarCPU=\(store.settings.menuBarShowCPU)，menuBarThroughput=\(store.settings.menuBarShowThroughput)，tempUnit=\(store.settings.temperatureUnit.displayName)，audit=\(store.settings.auditLoggingEnabled)，retention=\(store.settings.historyRetentionDays)d，showInternalInterfaces=\(store.settings.showInternalInterfaces)")
    line("")
    line("---")
    line("")
    line("探测结束（只读；未写入系统配置）。")

    let text = Out.shared.lines.joined(separator: "\n")
    print(text)
    try? text.write(toFile: "/tmp/sbprobe-out.md", atomically: true, encoding: .utf8)
}

await main()
