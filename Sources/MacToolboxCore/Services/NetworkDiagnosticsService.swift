import Foundation
import Darwin

// MARK: - 本机端口探活（L3 死代理检测）

/// 端口可达性探测协议：单测注入替身，避免真的连本机端口。
public protocol LocalPortProbing: Sendable {
    func isReachable(host: String, port: Int, timeoutMs: Int) async -> Bool
}

/// 默认实现：非阻塞 `connect` + `poll` 超时（只用于 127.0.0.1 / ::1 这类本机端点）。
public struct LoopbackPortProbe: LocalPortProbing {
    public init() {}

    public func isReachable(host: String, port: Int, timeoutMs: Int = 200) async -> Bool {
        await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            DispatchQueue.global(qos: .utility).async {
                continuation.resume(returning: Self.probe(host: host, port: port, timeoutMs: timeoutMs))
            }
        }
    }

    static func probe(host: String, port: Int, timeoutMs: Int) -> Bool {
        var addr6 = sockaddr_in6()
        if host.contains(":") {
            addr6.sin6_len = UInt8(MemoryLayout<sockaddr_in6>.size)
            addr6.sin6_family = sa_family_t(AF_INET6)
            addr6.sin6_port = in_port_t(UInt16(port).bigEndian)
            guard inet_pton(AF_INET6, host, &addr6.sin6_addr) == 1 else { return false }
            return withUnsafePointer(to: &addr6) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    connectReachable($0, length: socklen_t(MemoryLayout<sockaddr_in6>.size), family: AF_INET6, timeoutMs: timeoutMs)
                }
            }
        }
        var addr4 = sockaddr_in()
        addr4.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr4.sin_family = sa_family_t(AF_INET)
        addr4.sin_port = in_port_t(UInt16(port).bigEndian)
        guard inet_pton(AF_INET, host == "localhost" ? "127.0.0.1" : host, &addr4.sin_addr) == 1 else { return false }
        return withUnsafePointer(to: &addr4) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connectReachable($0, length: socklen_t(MemoryLayout<sockaddr_in>.size), family: AF_INET, timeoutMs: timeoutMs)
            }
        }
    }

    private static func connectReachable(_ address: UnsafePointer<sockaddr>, length: socklen_t, family: Int32, timeoutMs: Int) -> Bool {
        let fd = socket(family, SOCK_STREAM, 0)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL, 0) | O_NONBLOCK)
        if connect(fd, address, length) == 0 { return true }
        guard errno == EINPROGRESS else { return false }
        var descriptor = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
        guard poll(&descriptor, 1, Int32(max(timeoutMs, 1))) > 0 else { return false }
        var error: Int32 = 0
        var errorLength = socklen_t(MemoryLayout<Int32>.size)
        guard getsockopt(fd, SOL_SOCKET, SO_ERROR, &error, &errorLength) == 0 else { return false }
        return error == 0
    }
}

// MARK: - ND-01：6 层全链路网络体检

/// 6 层并发采集 + 纯函数评估。所有命令只读；HTTP 探测需用户点击才会发生。
public final class NetworkDiagnosticsService: @unchecked Sendable {
    public static let defaultDomain = "apple.com"
    /// L4 直连探测使用的两个公共 DNS（PRD 指定）。
    public static let directDNSServers = ["223.5.5.5", "1.1.1.1"]
    /// L2 判定「TUN 是否仍在生效」的代理/VPN 核心进程名（PRD 列表）。
    public static let proxyCoreProcessNames = [
        "mihomo", "clash", "clashx", "sing-box", "singbox", "surge",
        "v2ray", "xray", "wireguard", "wireguard-go", "tailscaled", "openvpn"
    ]
    public static let httpsTarget = "https://www.apple.com/library/test/success.html"

    private let network: NetworkInfoService
    private let proxy: ProxyService
    private let executor: any SystemCommandExecuting
    private let fetcher: DiagnosticHTTP.Fetcher
    private let directFetcher: DiagnosticHTTP.Fetcher
    private let portProbe: any LocalPortProbing

    /// `fetcher` 跟随系统代理，`directFetcher` 显式禁用代理；两者都可在测试中注入。
    public init(
        executor: any SystemCommandExecuting = SafeProcessRunner.shared,
        fetcher: DiagnosticHTTP.Fetcher? = nil,
        directFetcher: DiagnosticHTTP.Fetcher? = nil,
        portProbe: any LocalPortProbing = LoopbackPortProbe()
    ) {
        self.executor = executor
        self.network = NetworkInfoService(executor: executor)
        self.proxy = ProxyService(executor: executor)
        self.fetcher = fetcher ?? DiagnosticHTTP.defaultFetcher
        self.directFetcher = directFetcher ?? DiagnosticHTTP.directFetcher
        self.portProbe = portProbe
    }

    /// 执行 6 层体检。可取消：每个阶段之间检查取消；被取消时抛 `CancellationError`，不返回半成品报告。
    /// 单条命令的超时都被压到 2–5 秒，加上层间并发，正常机器总耗时 < 5 秒。
    public func run(domain: String = NetworkDiagnosticsService.defaultDomain) async throws -> NetworkHealthReport {
        let started = Date()
        try Task.checkCancellation()

        let interfaceStart = Date()
        let interfaces = network.readInterfaces()
        let interfaceDuration = Date().timeIntervalSince(interfaceStart) * 1000

        try Task.checkCancellation()
        // 默认路由先取：L2 与 L5（网关 Ping）都依赖它，且它本身只有 ~10ms。
        let routeStart = Date()
        async let defaultRoute = network.defaultRoute()
        async let routeTable = network.routes()
        let resolvedDefaultRoute = await defaultRoute
        let resolvedRoutes = await routeTable
        let routeDuration = Date().timeIntervalSince(routeStart) * 1000

        try Task.checkCancellation()
        async let proxyFacts = collectProxyFacts()
        async let dnsFacts = collectDNSFacts(domain: domain)
        async let reachability = collectReachability(gateway: resolvedDefaultRoute?.gateway)
        async let processes = proxyCoreProcesses()
        let proxySnapshot = await proxyFacts
        try Task.checkCancellation()
        let dnsSnapshot = await dnsFacts
        try Task.checkCancellation()
        let reachabilitySnapshot = await reachability
        try Task.checkCancellation()
        let runningProcesses = await processes
        try Task.checkCancellation()

        let facts = NetworkDiagnosticsFacts(
            interfaces: interfaces,
            defaultRoute: resolvedDefaultRoute,
            routes: resolvedRoutes,
            localProxyProbes: proxySnapshot.probes,
            systemProxyEnabled: proxySnapshot.systemProxyEnabled,
            dnsResolvers: dnsSnapshot.resolvers,
            systemResolution: dnsSnapshot.systemResolution,
            directDNSProbes: dnsSnapshot.directProbes,
            gatewayPing: reachabilitySnapshot.gateway,
            publicIPPing: reachabilitySnapshot.publicIP,
            directHTTPS: reachabilitySnapshot.directHTTPS,
            proxiedHTTPS: reachabilitySnapshot.proxiedHTTPS,
            proxyCoreProcesses: runningProcesses
        )
        let elapsed = Date().timeIntervalSince(started) * 1000
        return NetworkHealthEvaluator.evaluate(facts, layerDurations: [
            .interfaceAndAddress: interfaceDuration,
            .routeAndTunnel: routeDuration,
            .proxyChain: proxySnapshot.durationMs,
            .dns: dnsSnapshot.durationMs,
            .gatewayAndHTTPS: reachabilitySnapshot.durationMs
        ], elapsedMs: elapsed)
    }

    // MARK: 采集

    private struct ProxySnapshot: Sendable {
        var probes: [LocalPortProbe] = []
        var systemProxyEnabled = false
        var durationMs: Double = 0
    }

    private func collectProxyFacts() async -> ProxySnapshot {
        let started = Date()
        var snapshot = ProxySnapshot()
        guard let services = try? await proxy.listServices(), !services.isEmpty else {
            snapshot.durationMs = Date().timeIntervalSince(started) * 1000
            return snapshot
        }
        let configurations = (try? await proxy.readConfigurations(for: services.map(\.name))) ?? [:]
        var endpoints: [(service: String, host: String, port: Int)] = []
        var seen = Set<String>()
        for (service, configuration) in configurations {
            if !configuration.isDirect { snapshot.systemProxyEnabled = true }
            for endpoint in [configuration.http, configuration.https, configuration.socks]
            where endpoint.enabled && InputValidator.isLoopbackHost(endpoint.host) && InputValidator.isValidPort(endpoint.port) {
                let key = "\(endpoint.host):\(endpoint.port)"
                guard seen.insert(key).inserted else { continue }
                endpoints.append((service, endpoint.host, endpoint.port))
            }
        }
        snapshot.probes = await withTaskGroup(of: LocalPortProbe.self) { group in
            for endpoint in endpoints {
                group.addTask { [portProbe] in
                    let reachable = await portProbe.isReachable(host: endpoint.host, port: endpoint.port, timeoutMs: 200)
                    return LocalPortProbe(service: endpoint.service, host: endpoint.host, port: endpoint.port, reachable: reachable)
                }
            }
            var probes: [LocalPortProbe] = []
            for await probe in group { probes.append(probe) }
            return probes
        }
        snapshot.durationMs = Date().timeIntervalSince(started) * 1000
        return snapshot
    }

    private struct DNSSnapshot: Sendable {
        var resolvers: [DNSResolverInfo] = []
        var systemResolution: ResolutionProbe?
        var directProbes: [ResolutionProbe] = []
        var durationMs: Double = 0
    }

    private func collectDNSFacts(domain: String) async -> DNSSnapshot {
        let started = Date()
        var snapshot = DNSSnapshot()
        async let resolvers = network.dnsResolvers()
        async let system = network.systemResolve(domain)
        async let direct = directDNSProbes(domain: domain)
        snapshot.resolvers = await resolvers
        let systemResult = await system
        snapshot.systemResolution = ResolutionProbe(
            label: "系统解析（mDNSResponder）",
            domain: domain,
            addresses: systemResult.records,
            message: systemResult.message,
            durationMs: systemResult.durationMs
        )
        snapshot.directProbes = await direct
        snapshot.durationMs = Date().timeIntervalSince(started) * 1000
        return snapshot
    }

    private func directDNSProbes(domain: String) async -> [ResolutionProbe] {
        await withTaskGroup(of: ResolutionProbe.self) { group in
            for server in Self.directDNSServers {
                group.addTask { [network] in
                    let result = await network.dnsQuery(domain, type: "A", server: server)
                    return ResolutionProbe(label: server, domain: domain, addresses: result.records, message: result.message, durationMs: result.durationMs)
                }
            }
            var probes: [ResolutionProbe] = []
            for await probe in group { probes.append(probe) }
            return probes.sorted { $0.label < $1.label }
        }
    }

    private struct ReachabilitySnapshot: Sendable {
        var gateway: PingResult?
        var publicIP: PingResult?
        var directHTTPS: HTTPSProbe?
        var proxiedHTTPS: HTTPSProbe?
        var durationMs: Double = 0
    }

    private func collectReachability(gateway: String?) async -> ReachabilitySnapshot {
        let started = Date()
        async let gatewayPing = pingGateway(gateway)
        async let publicIPPing = network.ping("223.5.5.5", count: 1, timeout: 3)
        async let directHTTPS = httpsProbe(label: "直连", fetcher: directFetcher)
        async let proxiedHTTPS = httpsProbe(label: "当前通道", fetcher: fetcher)
        let snapshot = ReachabilitySnapshot(
            gateway: await gatewayPing,
            publicIP: await publicIPPing,
            directHTTPS: await directHTTPS,
            proxiedHTTPS: await proxiedHTTPS,
            durationMs: Date().timeIntervalSince(started) * 1000
        )
        return snapshot
    }

    private func pingGateway(_ gateway: String?) async -> PingResult? {
        guard let gateway, InputValidator.isValidDiagnosticTarget(gateway) else { return nil }
        return await network.ping(gateway, count: 1, timeout: 3)
    }

    private func httpsProbe(label: String, fetcher: @escaping DiagnosticHTTP.Fetcher) async -> HTTPSProbe {
        guard let url = URL(string: Self.httpsTarget) else {
            return HTTPSProbe(label: label, url: Self.httpsTarget, success: false, message: "测试地址无效")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 5
        let started = Date()
        do {
            let (_, response) = try await fetcher(request)
            let elapsed = Date().timeIntervalSince(started) * 1000
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            let ok = (200..<400).contains(code)
            return HTTPSProbe(label: label, url: Self.httpsTarget, success: ok, latencyMs: elapsed,
                              message: ok ? nil : "HTTPS 返回状态码 \(code)")
        } catch {
            return HTTPSProbe(label: label, url: Self.httpsTarget, success: false,
                              message: "HTTPS 请求失败：\(InputValidator.sanitizeForLog(error.localizedDescription, maxLength: 100))")
        }
    }

    /// `ps -axo comm=`：按可执行文件名匹配常见代理/VPN 核心进程。
    private func proxyCoreProcesses() async -> [String] {
        guard let result = try? await executor.run(.ps, ["-axo", "comm="], timeout: 4), result.succeeded else { return [] }
        var matched: [String] = []
        var seen = Set<String>()
        for rawLine in result.stdout.split(whereSeparator: \.isNewline) {
            let path = String(rawLine).trimmingCharacters(in: .whitespaces)
            guard !path.isEmpty else { continue }
            let name = (path as NSString).lastPathComponent.lowercased()
            guard Self.proxyCoreProcessNames.contains(where: { name == $0 || name.hasPrefix($0 + "-") || name.hasPrefix($0 + " ") }),
                  seen.insert(name).inserted else { continue }
            matched.append(name)
        }
        return matched.sorted()
    }
}

// MARK: - 纯函数评估（5 类故障矩阵的判定中心）

public enum NetworkHealthEvaluator {
    /// `netstat -rn` 对分裂路由的两种写法（长/短 CIDR）与 Fake-IP 段。
    static let suspiciousRouteDestinations: Set<String> = [
        "0.0.0.0/1", "0/1", "128.0.0.0/1", "128.0/1",
        "198.18.0.0/15", "198.18/15", "198.18.0.0/16", "198.18/16"
    ]

    public static func evaluate(
        _ facts: NetworkDiagnosticsFacts,
        layerDurations: [NetworkDiagnosticsLayer: Double] = [:],
        elapsedMs: Double = 0,
        now: Date = Date()
    ) -> NetworkHealthReport {
        let interfaceResult = interfaceLayer(facts, durationMs: layerDurations[.interfaceAndAddress] ?? 0)
        let (routeResult, routeCause) = routeLayer(facts, durationMs: layerDurations[.routeAndTunnel] ?? 0)
        let (proxyResult, proxyCause) = proxyLayer(facts, durationMs: layerDurations[.proxyChain] ?? 0)
        let (dnsResult, dnsCauses) = dnsLayer(facts, durationMs: layerDurations[.dns] ?? 0)
        let (reachabilityResult, reachabilityCause) = reachabilityLayer(facts, durationMs: layerDurations[.gatewayAndHTTPS] ?? 0)

        var causes: [NetworkRootCause] = []
        for cause in [proxyCause, routeCause, reachabilityCause].compactMap({ $0 }) + dnsCauses {
            if !causes.contains(cause) { causes.append(cause) }
        }
        let orderedCauses = NetworkRootCause.allCases.filter { causes.contains($0) }
        let rootCauses = orderedCauses.isEmpty ? [.healthy] : orderedCauses

        let overall: NetworkHealthOverall
        if orderedCauses.contains(.physicalOffline) {
            overall = .offline
        } else if orderedCauses.isEmpty {
            overall = .healthy
        } else {
            overall = .degraded
        }

        var recommendations: [NetworkRepairSuggestion] = []
        for cause in orderedCauses {
            for suggestion in suggestions(for: cause) where !recommendations.contains(suggestion) {
                recommendations.append(suggestion)
            }
        }

        let summary = summaryText(overall: overall, causes: orderedCauses)
        let rootLayer = NetworkLayerResult(
            layer: .rootCause,
            status: overall == .healthy ? .ok : (overall == .offline ? .critical : .warning),
            summary: summary,
            details: orderedCauses.map(\.displayName),
            durationMs: layerDurations[.rootCause] ?? 0
        )
        return NetworkHealthReport(
            generatedAt: now,
            overall: overall,
            layers: [interfaceResult, routeResult, proxyResult, dnsResult, reachabilityResult, rootLayer],
            rootCauses: rootCauses,
            summary: summary,
            recommendations: recommendations,
            durationMs: elapsedMs
        )
    }

    static func suggestions(for cause: NetworkRootCause) -> [NetworkRepairSuggestion] {
        switch cause {
        case .deadProxy: return [.clearDeadProxy]
        case .fakeIPDNSResidue: return [.restoreDHCPDNS, .flushDNSCache]
        case .orphanTunnelRoute: return [.tunExitRepair]
        // 矩阵 ⑤：只推荐 L3（续租 / 重置网卡），不得推荐 L4 重启 configd。
        case .physicalOffline: return [.renewDHCP, .resetActiveInterface]
        case .httpsBlocked: return []
        case .healthy: return []
        }
    }

    // MARK: L1 接口与 IP

    /// L1（ND-01.2 / ND-01.3）：en0 UP+RUNNING 且有有效 IPv4 → normal；169.254 → warning「自指派」；
    /// 接口非 RUNNING 或无有效 IPv4 → error。utun 不算物理接口，但要逐个列出状态。
    private static func interfaceLayer(_ facts: NetworkDiagnosticsFacts, durationMs: Double) -> NetworkLayerResult {
        let physical = facts.interfaces.filter { !$0.isLoopback && !$0.isVirtual }
        let active = physical.filter { $0.isUp && $0.isRunning }
        let linkLocal = active.flatMap(\.ipv4Addresses).filter { InputValidator.isLinkLocalIPv4($0.address) }
        let withValidIPv4 = active.filter { $0.ipv4Addresses.contains { !InputValidator.isLinkLocalIPv4($0.address) } }
        let tunnels = facts.interfaces.filter { $0.name.hasPrefix("utun") }

        var details = physical.map { interface in
            "\(interface.name) · \(interface.displayAddress) · \(interface.isUp ? "up" : "down")/\(interface.isRunning ? "running" : "not running")"
        }
        if !linkLocal.isEmpty {
            details.append("自指派地址：\(linkLocal.map(\.address).joined(separator: "、"))")
        }
        for tunnel in tunnels {
            details.append("\(tunnel.name) · \(tunnel.isUp ? "up" : "down")/\(tunnel.isRunning ? "running" : "无数据通道")")
        }

        if active.isEmpty {
            return NetworkLayerResult(layer: .interfaceAndAddress, status: .critical, summary: "无活跃物理接口（网卡未连接或未 RUNNING）", details: details, durationMs: durationMs)
        }
        if withValidIPv4.isEmpty && !linkLocal.isEmpty {
            return NetworkLayerResult(layer: .interfaceAndAddress, status: .warning, summary: "拿到自指派地址 169.254.x.x（DHCP 未成功）", details: details, durationMs: durationMs)
        }
        if withValidIPv4.isEmpty {
            return NetworkLayerResult(layer: .interfaceAndAddress, status: .critical, summary: "接口在运行但没有有效 IPv4 地址", details: details, durationMs: durationMs)
        }
        return NetworkLayerResult(layer: .interfaceAndAddress, status: .ok, summary: "\(active.count) 个活跃物理接口，IPv4 正常", details: details, durationMs: durationMs)
    }

    // MARK: L2 路由与 TUN 残留

    private static func routeLayer(_ facts: NetworkDiagnosticsFacts, durationMs: Double) -> (NetworkLayerResult, NetworkRootCause?) {
        let defaultRoutes = facts.routes.filter(\.isDefault)
        if facts.defaultRoute == nil && defaultRoutes.isEmpty {
            return (
                NetworkLayerResult(layer: .routeAndTunnel, status: .critical, summary: "无默认路由（物理断网/网卡未连网）", details: [], durationMs: durationMs),
                nil
            )
        }
        let hijacks = facts.routes.filter { route in
            guard route.interfaceName.hasPrefix("utun") else { return false }
            return route.isDefault || suspiciousRouteDestinations.contains(route.destination)
        }
        let hijackedInterfaces = Set(hijacks.map(\.interfaceName)).sorted()
        var details = defaultRoutes.map { route in
            "默认路由 → \(route.gateway)（\(route.interfaceName)）"
        }
        if !hijacks.isEmpty {
            details.append("可疑路由：\(hijacks.prefix(6).map { "\($0.destination) → \($0.interfaceName)" }.joined(separator: "、"))")
        }
        if !facts.proxyCoreProcesses.isEmpty {
            details.append("代理/VPN 进程：\(facts.proxyCoreProcesses.joined(separator: "、"))")
        }

        let result: NetworkLayerResult
        var cause: NetworkRootCause?
        if hijacks.isEmpty {
            result = NetworkLayerResult(layer: .routeAndTunnel, status: .ok, summary: "无 TUN 分裂/Fake-IP 残留路由", details: details, durationMs: durationMs)
        } else if facts.proxyCoreProcesses.isEmpty {
            cause = .orphanTunnelRoute
            result = NetworkLayerResult(
                layer: .routeAndTunnel,
                status: .critical,
                summary: "疑似 TUN 退出残留路由：\(hijacks.count) 条指向 \(hijackedInterfaces.joined(separator: "、"))，但无代理/VPN 进程在运行",
                details: details,
                durationMs: durationMs
            )
        } else {
            // N1：代理进程在跑 → 只能报「生效中」的信息级结论，不得报残留。
            result = NetworkLayerResult(
                layer: .routeAndTunnel,
                status: .ok,
                summary: "TUN 路由生效中（代理进程在运行）：\(hijacks.count) 条经 \(hijackedInterfaces.joined(separator: "、"))",
                details: details,
                durationMs: durationMs
            )
        }
        return (result, cause)
    }

    // MARK: L3 系统代理链

    private static func proxyLayer(_ facts: NetworkDiagnosticsFacts, durationMs: Double) -> (NetworkLayerResult, NetworkRootCause?) {
        let dead = facts.localProxyProbes.filter { !$0.reachable }
        let details = facts.localProxyProbes.map { probe in
            "\(probe.service) → \(probe.endpoint) \(probe.reachable ? "可达" : "无监听")"
        }
        if dead.isEmpty {
            if facts.localProxyProbes.isEmpty {
                // N2：指向非本机时不探活、不判死代理。
                let summary = facts.systemProxyEnabled ? "未检查（非本机代理）" : "未启用系统代理"
                return (NetworkLayerResult(layer: .proxyChain, status: .ok, summary: summary, details: details, durationMs: durationMs), nil)
            }
            return (NetworkLayerResult(layer: .proxyChain, status: .ok, summary: "本机代理端口可达（\(facts.localProxyProbes.count) 个）", details: details, durationMs: durationMs), nil)
        }
        let endpoints = dead.map(\.endpoint).joined(separator: "、")
        return (
            NetworkLayerResult(
                layer: .proxyChain,
                status: .critical,
                summary: "死代理阻断：系统代理指向 \(endpoints)，但端口无监听",
                details: details,
                durationMs: durationMs
            ),
            .deadProxy
        )
    }

    // MARK: L4 DNS 双通道

    private static func dnsLayer(_ facts: NetworkDiagnosticsFacts, durationMs: Double) -> (NetworkLayerResult, [NetworkRootCause]) {
        let fakeIPConfigured = facts.dnsResolvers.contains { resolver in
            resolver.servers.contains { InputValidator.isFakeIPAddress($0) }
        }
        let loopbackConfigured = facts.dnsResolvers.contains { resolver in
            resolver.servers.contains { InputValidator.isLoopbackHost($0) }
        }
        let directReachable = facts.directDNSProbes.contains { $0.succeeded && !$0.isFakeIP }
        let directFailed = !facts.directDNSProbes.isEmpty && !directReachable
        let localProxyReachable = facts.localProxyProbes.contains { $0.reachable }
        let system = facts.systemResolution

        var details: [String] = []
        if let system {
            details.append("系统解析（\(system.domain)）\(String(format: "%.0fms", system.durationMs))：\(system.succeeded ? system.addresses.joined(separator: "、") : (system.message ?? "无结果"))")
        }
        for probe in facts.directDNSProbes {
            details.append("@\(probe.label) \(String(format: "%.0fms", probe.durationMs))：\(probe.succeeded ? probe.addresses.joined(separator: "、") : (probe.message ?? "无结果"))")
        }
        let configuredServers = facts.dnsResolvers.flatMap(\.servers)
        if !configuredServers.isEmpty {
            details.append("配置中的 DNS：\(configuredServers.joined(separator: "、"))")
        }

        if let system, !system.succeeded || system.isFakeIP {
            if directReachable {
                // ND-01.10：直连公共 DNS 通而系统解析坏 → 本机配置/缓存问题，不是外网断连。
                return (
                    NetworkLayerResult(
                        layer: .dns,
                        status: .critical,
                        summary: system.isFakeIP
                            ? "本机 DNS 配置/缓存污染（非外网断连）：系统解析返回 Fake-IP \(system.addresses.joined(separator: "、"))，直连公共 DNS 正常"
                            : "本机 DNS 配置/缓存污染（非外网断连）：系统解析失败，直连公共 DNS 正常",
                        details: details,
                        durationMs: durationMs
                    ),
                    [.fakeIPDNSResidue]
                )
            }
            return (
                NetworkLayerResult(layer: .dns, status: .critical, summary: "外网不可达：系统解析与直连公共 DNS 均失败", details: details, durationMs: durationMs),
                []
            )
        }
        if loopbackConfigured && !localProxyReachable {
            return (
                NetworkLayerResult(layer: .dns, status: .warning, summary: "DNS 配置异常：DNS 指向本机回环（127.0.0.1/::1）但端口无监听", details: details, durationMs: durationMs),
                []
            )
        }
        if fakeIPConfigured {
            // N3：解析成功时只报「配置可疑」，不得报解析失败/已断网。
            return (
                NetworkLayerResult(layer: .dns, status: .warning, summary: "DNS 配置指向 Fake-IP 段（可疑）：系统解析暂未命中，TUN 退出后易复发", details: details, durationMs: durationMs),
                [.fakeIPDNSResidue]
            )
        }
        if directFailed {
            return (
                NetworkLayerResult(layer: .dns, status: .warning, summary: "系统解析正常，但直连公共 DNS 不可达（可能被 TUN/防火墙拦截）", details: details, durationMs: durationMs),
                []
            )
        }
        let summary = system.map { "系统解析正常（\($0.addresses.count) 个地址）" } ?? "未执行系统解析"
        return (NetworkLayerResult(layer: .dns, status: .ok, summary: summary, details: details, durationMs: durationMs), [])
    }

    // MARK: L5 网关与直连/代理 HTTPS

    private static func reachabilityLayer(_ facts: NetworkDiagnosticsFacts, durationMs: Double) -> (NetworkLayerResult, NetworkRootCause?) {
        guard facts.publicIPPing != nil || facts.directHTTPS != nil else {
            return (NetworkLayerResult(layer: .gatewayAndHTTPS, status: .skipped, summary: "未执行外网探测", durationMs: durationMs), nil)
        }
        let gatewayOK = (facts.gatewayPing?.received ?? 0) > 0
        let publicIPOK = (facts.publicIPPing?.received ?? 0) > 0
        let directOK = facts.directHTTPS?.success ?? false
        let proxiedOK = facts.proxiedHTTPS?.success ?? false
        var details: [String] = []
        if let gatewayPing = facts.gatewayPing {
            details.append("网关 \(gatewayPing.target)：\(gatewayOK ? "可达 \(String(format: "%.1f", gatewayPing.avgMs ?? 0))ms" : "无响应")")
        } else {
            details.append("网关：未找到默认网关")
        }
        if let publicIPPing = facts.publicIPPing {
            details.append("公网 \(publicIPPing.target)：\(publicIPOK ? "可达" : "无响应")")
        }
        if let directHTTPS = facts.directHTTPS {
            details.append("直连 HTTPS：\(directHTTPS.success ? "成功" : (directHTTPS.message ?? "失败"))")
        }
        if let proxiedHTTPS = facts.proxiedHTTPS {
            details.append("当前通道 HTTPS：\(proxiedHTTPS.success ? "成功" : (proxiedHTTPS.message ?? "失败"))")
        }

        if facts.defaultRoute == nil {
            return (NetworkLayerResult(layer: .gatewayAndHTTPS, status: .critical, summary: "外网不可达：无默认路由（物理断网或网卡未连接）", details: details, durationMs: durationMs), .physicalOffline)
        }
        if !publicIPOK && !directOK {
            return (NetworkLayerResult(layer: .gatewayAndHTTPS, status: .critical, summary: "外网不可达：默认路由存在，但公网纯 IP Ping 与直连 HTTPS 均失败", details: details, durationMs: durationMs), .physicalOffline)
        }
        if directOK && !proxiedOK && facts.systemProxyEnabled {
            return (NetworkLayerResult(layer: .gatewayAndHTTPS, status: .critical, summary: "系统代理配置故障：直连 HTTPS 正常，经默认通道失败", details: details, durationMs: durationMs), .deadProxy)
        }
        if publicIPOK && !directOK && !facts.systemProxyEnabled {
            return (NetworkLayerResult(layer: .gatewayAndHTTPS, status: .warning, summary: "三层可达，但直连 HTTPS 失败（可能被防火墙/中间设备拦截）", details: details, durationMs: durationMs), .httpsBlocked)
        }
        if gatewayOK && !publicIPOK && directOK {
            // ND-01.12：网关通、公网 Pure-IP 不通 → 上游/运营商结论，不得归因代理。
            return (NetworkLayerResult(layer: .gatewayAndHTTPS, status: .warning, summary: "网关可达但公网纯 IP Ping 不可达（上游/运营商链路问题，非代理问题）", details: details, durationMs: durationMs), nil)
        }
        if !gatewayOK && publicIPOK {
            return (NetworkLayerResult(layer: .gatewayAndHTTPS, status: .warning, summary: "网关不响应 Ping（三层外网正常，多为路由器禁 Ping）", details: details, durationMs: durationMs), nil)
        }
        if !publicIPOK {
            return (NetworkLayerResult(layer: .gatewayAndHTTPS, status: .warning, summary: "公网纯 IP Ping 无响应（HTTPS 可用，可能被禁 Ping）", details: details, durationMs: durationMs), nil)
        }
        return (NetworkLayerResult(layer: .gatewayAndHTTPS, status: .ok, summary: "网关与三层外网可达", details: details, durationMs: durationMs), nil)
    }

    private static func summaryText(overall: NetworkHealthOverall, causes: [NetworkRootCause]) -> String {
        switch overall {
        case .healthy:
            return "未发现异常：接口、路由、代理、DNS 与 HTTPS 均正常"
        case .offline:
            return "已断网：\(causes.first?.displayName ?? "外网不可达")"
        case .degraded:
            return "部分异常：" + causes.map(\.displayName).joined(separator: "、")
        }
    }
}
