import Foundation

/// 演示模式示例数据（确定性，不访问真实系统、不写系统状态）。
public enum DemoDataProvider {
    private static let now = Date()

    public static func processes() -> [ProcessSample] {
        let ownPID = getpid()
        let rows: [(Int32, Int32, String, String, Double, UInt64, Int?, Int)] = [
            (1001, 1, "WindowServer", "root", 18.4, 612 * 1024 * 1024, 12, -30),
            (1002, 1, "kernel_task", "root", 6.1, 128 * 1024 * 1024, 8, -600),
            (1003, 501, "Xcode", "dev", 142.7, 2_480 * 1024 * 1024, 64, -1800),
            (1004, 501, "Simulator", "dev", 64.2, 1_320 * 1024 * 1024, 28, -900),
            (1005, 501, "Google Chrome", "dev", 23.8, 980 * 1024 * 1024, 42, -3600),
            (1006, 501, "Docker Desktop", "dev", 12.5, 720 * 1024 * 1024, 33, -2400),
            (1007, 501, "node", "dev", 4.3, 210 * 1024 * 1024, 11, -420),
            (1008, 501, "python3", "dev", 0.8, 86 * 1024 * 1024, 6, -200),
            (1009, 0, "launchd", "root", 0.2, 36 * 1024 * 1024, 4, -7200),
            (1010, 501, "SysBox", "dev", 1.1, 58 * 1024 * 1024, 9, -120)
        ]
        return rows.enumerated().map { index, row in
            let name = row.2
            let reason = ProcessGuard.protectionReason(pid: row.0, name: name, ownPID: ownPID)
            return ProcessSample(
                pid: row.0, parentPID: row.1, name: name, commandPath: "/Applications/\(name).app/Contents/MacOS/\(name)",
                user: row.3, uid: row.3 == "root" ? 0 : 501,
                cpuPercent: row.4, memoryBytes: row.5, footprintBytes: row.5, threadCount: row.6,
                startTime: now.addingTimeInterval(TimeInterval(row.7)),
                isOwnedByCurrentUser: row.3 != "root",
                isProtected: reason != nil, protectionReason: reason
            )
        }
    }

    public static func throughputHistory(count: Int = 40) -> [ThroughputSample] {
        var samples: [ThroughputSample] = []
        var rxTotal: UInt64 = 0
        var txTotal: UInt64 = 0
        for i in 0..<count {
            let t = Double(i)
            let rx = max(0, 420_000 + 180_000 * sin(t / 3.0) + 60_000 * sin(t / 1.7))
            let tx = max(0, 90_000 + 40_000 * sin(t / 4.0 + 0.8))
            rxTotal += UInt64(rx)
            txTotal += UInt64(tx)
            samples.append(ThroughputSample(
                timestamp: now.addingTimeInterval(TimeInterval(i - count) * 1.0),
                rxBytesPerSecond: rx, txBytesPerSecond: tx,
                totalRxBytes: rxTotal, totalTxBytes: txTotal, interfaceCount: 2
            ))
        }
        return samples
    }

    public static func latestThroughput() -> ThroughputSample {
        throughputHistory().last ?? .zero
    }

    public static func perProcessNetwork() -> PerProcessNetworkState {
        .available(samples: [
            ProcessNetworkRate(pid: 1003, name: "Xcode", bytesInPerSecond: 24_000, bytesOutPerSecond: 6_000),
            ProcessNetworkRate(pid: 1005, name: "Google Chrome", bytesInPerSecond: 180_000, bytesOutPerSecond: 22_000),
            ProcessNetworkRate(pid: 1007, name: "node", bytesInPerSecond: 8_500, bytesOutPerSecond: 14_200),
            ProcessNetworkRate(pid: 1006, name: "Docker Desktop", bytesInPerSecond: 42_000, bytesOutPerSecond: 9_300)
        ], sampledAt: now)
    }

    public static func launchItems() -> [LaunchItem] {
        [
            LaunchItem(id: "userAgent|~/Library/LaunchAgents/com.demo.sync.plist", label: "com.demo.sync", plistPath: NSHomeDirectory() + "/Library/LaunchAgents/com.demo.sync.plist", scope: .userAgent, programPath: "/usr/local/bin/demo-sync", programArguments: ["/usr/local/bin/demo-sync", "--daemon"], runAtLoad: true, keepAlive: true, state: .running, pid: 4321, isDisabled: false, isOrphaned: false, owner: "dev", note: "演示数据"),
            LaunchItem(id: "userAgent|~/Library/LaunchAgents/com.old.helper.plist", label: "com.old.helper", plistPath: NSHomeDirectory() + "/Library/LaunchAgents/com.old.helper.plist", scope: .userAgent, programPath: "/Applications/OldApp.app/Contents/MacOS/OldHelper", programArguments: ["/Applications/OldApp.app/Contents/MacOS/OldHelper"], runAtLoad: true, keepAlive: false, state: .orphaned, isDisabled: false, isOrphaned: true, owner: "dev", note: "关联可执行文件不存在：/Applications/OldApp.app/Contents/MacOS/OldHelper"),
            LaunchItem(id: "globalAgent|/Library/LaunchAgents/com.demo.updater.plist", label: "com.demo.updater", plistPath: "/Library/LaunchAgents/com.demo.updater.plist", scope: .globalAgent, programPath: "/Library/Application Support/Demo/Updater", programArguments: ["/Library/Application Support/Demo/Updater"], runAtLoad: true, keepAlive: false, startInterval: 3600, state: .disabled, isDisabled: true, isOrphaned: false, owner: "root"),
            LaunchItem(id: "globalDaemon|/Library/LaunchDaemons/com.demo.agent.plist", label: "com.demo.agent", plistPath: "/Library/LaunchDaemons/com.demo.agent.plist", scope: .globalDaemon, programPath: "/Library/Application Support/Demo/Agent", programArguments: ["/Library/Application Support/Demo/Agent", "--service"], runAtLoad: true, keepAlive: true, state: .running, pid: 612, isDisabled: false, isOrphaned: false, owner: "root"),
            LaunchItem(id: "systemAgent|/System/Library/LaunchAgents/com.apple.demoagent.plist", label: "com.apple.demoagent", plistPath: "/System/Library/LaunchAgents/com.apple.demoagent.plist", scope: .systemAgent, programPath: "/System/Library/CoreServices/demoagent", programArguments: ["/System/Library/CoreServices/demoagent"], runAtLoad: true, keepAlive: true, state: .running, pid: 380, isDisabled: false, isOrphaned: false, owner: "root"),
            LaunchItem(id: "systemDaemon|/System/Library/LaunchDaemons/com.apple.demodaemon.plist", label: "com.apple.demodaemon", plistPath: "/System/Library/LaunchDaemons/com.apple.demodaemon.plist", scope: .systemDaemon, programPath: "/usr/libexec/demodaemon", programArguments: ["/usr/libexec/demodaemon"], runAtLoad: true, keepAlive: true, state: .disabled, isDisabled: true, isOrphaned: false, owner: "root")
        ]
    }

    public static func proxyServices() -> [NetworkService] {
        [
            NetworkService(name: "Wi-Fi", isEnabled: true),
            NetworkService(name: "Thunderbolt Bridge", isEnabled: true),
            NetworkService(name: "USB 10/100/1000 LAN", isEnabled: false)
        ]
    }

    public static func proxyConfigurations() -> [String: ProxyConfiguration] {
        [
            "Wi-Fi": ProxyConfiguration(
                http: ProxyEndpoint(enabled: true, host: "127.0.0.1", port: 8888),
                https: ProxyEndpoint(enabled: true, host: "127.0.0.1", port: 8888),
                socks: ProxyEndpoint(enabled: true, host: "127.0.0.1", port: 8888),
                bypassDomains: ["localhost", "127.0.0.0/8", "::1", "*.local"]
            ),
            "Thunderbolt Bridge": .direct
        ]
    }

    public static func proxyProfiles() -> [ProxyProfile] {
        [
            ProxyProfile(name: "直连", configuration: .direct, services: nil),
            ProxyProfile(name: "本地抓包 127.0.0.1:8888", configuration: ProxyConfiguration(
                http: ProxyEndpoint(enabled: true, host: "127.0.0.1", port: 8888),
                https: ProxyEndpoint(enabled: true, host: "127.0.0.1", port: 8888),
                socks: ProxyEndpoint(enabled: true, host: "127.0.0.1", port: 8888),
                bypassDomains: ["localhost", "127.0.0.0/8", "::1"]
            ), services: ["Wi-Fi"])
        ]
    }

    public static func wifiSnapshot() -> WiFiSnapshot {
        let current = WiFiCurrentInfo(
            interfaceName: "en0", powerOn: true, isAssociated: true,
            ssid: "SysBox-Demo-5G", bssid: "aa:bb:cc:dd:ee:01", ssidRedacted: false,
            rssi: -58, noise: -92, channel: 149, channelWidthMHz: 80, band: "5 GHz",
            transmitRateMbps: 866, phyMode: "802.11ax (Wi-Fi 6)", security: "WPA3 Personal",
            countryCode: "CN", hardwareAddress: "aa:bb:cc:dd:ee:ff", note: nil
        )
        let networks: [WiFiNetwork] = [
            WiFiNetwork(id: "aa:bb:cc:dd:ee:01", ssid: "SysBox-Demo-5G", bssid: "aa:bb:cc:dd:ee:01", rssi: -58, noise: -92, channel: 149, channelWidthMHz: 80, band: "5 GHz", isSecure: true, security: "WPA3 Personal"),
            WiFiNetwork(id: "aa:bb:cc:dd:ee:02", ssid: "SysBox-Demo-2.4G", bssid: "aa:bb:cc:dd:ee:02", rssi: -71, noise: -90, channel: 6, channelWidthMHz: 40, band: "2.4 GHz", isSecure: true, security: "WPA2 Personal"),
            WiFiNetwork(id: "aa:bb:cc:dd:ee:03", ssid: "Cafe Guest", bssid: "aa:bb:cc:dd:ee:03", rssi: -80, noise: -88, channel: 44, channelWidthMHz: 80, band: "5 GHz", isSecure: false, security: "开放（无加密）")
        ]
        return WiFiSnapshot(isAvailable: true, current: current, networks: networks, isScanning: false, lastScanAt: now, message: nil, locationAuthorization: .authorized)
    }

    public static func interfaces() -> [NetworkInterfaceInfo] {
        [
            NetworkInterfaceInfo(name: "en0", isUp: true, isRunning: true, isLoopback: false, isVirtual: false, macAddress: "aa:bb:cc:dd:ee:ff", ipv4Addresses: [IPv4AddressInfo(address: "192.168.50.24", netmask: "255.255.255.0")], ipv6Addresses: [IPv6AddressInfo(address: "2408:8207::1", prefixLength: 64)], mtu: 1500, typeDescription: "以太网 / Wi-Fi", isDefaultRouteInterface: true),
            NetworkInterfaceInfo(name: "utun4", isUp: true, isRunning: true, isLoopback: false, isVirtual: true, macAddress: nil, ipv4Addresses: [IPv4AddressInfo(address: "10.8.0.2", netmask: "255.255.255.0")], ipv6Addresses: [], mtu: 1380, typeDescription: "VPN 隧道", isDefaultRouteInterface: false),
            NetworkInterfaceInfo(name: "lo0", isUp: true, isRunning: true, isLoopback: true, isVirtual: true, macAddress: nil, ipv4Addresses: [IPv4AddressInfo(address: "127.0.0.1", netmask: "255.0.0.0")], ipv6Addresses: [IPv6AddressInfo(address: "::1", prefixLength: 128)], mtu: 16384, typeDescription: "回环", isDefaultRouteInterface: false)
        ]
    }

    public static func defaultRoute() -> DefaultRouteInfo {
        DefaultRouteInfo(gateway: "192.168.50.1", interfaceName: "en0", isIPv6: false, rawSummary: "default via 192.168.50.1 dev en0")
    }

    public static func dnsResolvers() -> [DNSResolverInfo] {
        [
            DNSResolverInfo(index: 1, servers: ["223.5.5.5"], domain: nil, searchDomains: ["lan"], isScoped: false, flagsDescription: "Request A records, Request AAAA records"),
            DNSResolverInfo(index: 2, servers: ["223.5.5.5"], domain: "local", searchDomains: [], isScoped: true, flagsDescription: "Scoped, mdns")
        ]
    }

    public static func dnsServiceServers() -> [String: [String]] {
        ["Wi-Fi": ["223.5.5.5", "119.29.29.29"], "Thunderbolt Bridge": []]
    }

    public static func connectivityResults() -> [ConnectivityResult] {
        [
            ConnectivityResult(kind: .gateway, target: "192.168.50.1", success: true, latencyMs: 2.4, message: nil, executedAt: now),
            ConnectivityResult(kind: .publicDNS, target: "apple.com（DNS A 记录）", success: true, latencyMs: 26.8, message: nil, executedAt: now),
            ConnectivityResult(kind: .https, target: "apple.com", success: true, latencyMs: 142.0, message: nil, executedAt: now)
        ]
    }

    public static func diskVolumes() -> [DiskVolumeInfo] {
        [
            DiskVolumeInfo(name: "Macintosh HD", mountPath: "/", fileSystemName: "APFS", totalBytes: 1_000_000_000_000, availableBytes: 420_000_000_000, importantUsageAvailableBytes: 452_000_000_000, usedBytes: 580_000_000_000, isEncrypted: true, isRemovable: false, isInternal: true, snapshotCount: nil, note: "演示数据"),
            DiskVolumeInfo(name: "Data", mountPath: "/System/Volumes/Data", fileSystemName: "APFS", totalBytes: 1_000_000_000_000, availableBytes: 420_000_000_000, importantUsageAvailableBytes: 452_000_000_000, usedBytes: 580_000_000_000, isEncrypted: true, isRemovable: false, isInternal: true, snapshotCount: nil, note: "演示数据")
        ]
    }

    public static func battery() -> BatteryInfo {
        BatteryInfo(hasBattery: true, currentCapacityPercent: 80, isCharging: false, isPluggedIn: true, isFullyCharged: false, designCapacitymAh: 8694, maxCapacitymAh: 6980, healthPercent: 80.3, cycleCount: 97, temperatureCelsius: 30.9, voltageMillivolts: 12091, amperageMilliamps: 0, powerWatts: 12.5, powerSource: "AC Power", condition: "正常", note: "演示数据（健康度按标称最大容量/设计容量）", systemCondition: "Normal")
    }

    public static func systemInfo() -> SystemInfo {
        SystemInfo(modelIdentifier: "Mac14,6", chipName: "Apple M2 Max", osVersion: "macOS 14.5", osBuild: "23F79", memoryBytes: 96 * 1024 * 1024 * 1024, logicalCPUCount: 12, hostName: "SysBox-Demo", architecture: "arm64", uptimeSeconds: 86_400, sampledAt: now)
    }

    public static func portBindings() -> [PortBinding] {
        [
            PortBinding(command: "node", pid: 1007, user: "dev", protocolName: "TCP", address: "*", port: 3000, isListening: true),
            PortBinding(command: "python3", pid: 1008, user: "dev", protocolName: "TCP", address: "127.0.0.1", port: 8888, isListening: true),
            PortBinding(command: "ControlCe", pid: 1006, user: "dev", protocolName: "TCP", address: "*", port: 7000, isListening: true),
            PortBinding(command: "Docker", pid: 1005, user: "dev", protocolName: "TCP", address: "127.0.0.1", port: 5432, isListening: true)
        ]
    }

    public static func memoryPressure() -> MemoryPressureInfo {
        MemoryPressureInfo(pageSize: 16_384, freePages: 180_000, activePages: 2_200_000, inactivePages: 900_000, wiredPages: 320_000, compressedPages: 410_000, swapUsedBytes: 512 * 1024 * 1024, sampledAt: now)
    }

    /// 演示用系统内存（与 `systemInfo().memoryBytes` 的 96 GB 口径一致；used = App + 联动 + 压缩）。
    public static func systemMemory() -> SystemMemorySample {
        let gib: Int64 = 1024 * 1024 * 1024
        return SystemMemorySample(
            totalBytes: 96 * gib,
            appBytes: 48 * gib,
            wiredBytes: 20 * gib,
            compressedBytes: 14 * gib,
            cachedFilesBytes: 8 * gib,
            freeBytes: 4 * gib,
            activeBytes: 52 * gib,
            inactiveBytes: 6 * gib,
            swapUsedBytes: 512 * 1024 * 1024,
            pageSize: 16_384,
            sampledAt: now
        )
    }

    /// 演示用传感器读数（真实模式不会用这些值；不可用的通道仍会显示 `—`）。
    public static func sensors() -> SensorSnapshot {
        SensorSnapshot(
            cpuTemperature: .available(48.2, unit: .celsius, sourceCount: 11),
            gpuTemperature: .available(46.5, unit: .celsius, sourceCount: 4),
            batteryTemperature: .available(31.0, unit: .celsius),
            fanRPM: .available(1_500, unit: .rpm),
            fanMinimumRPM: 1_350,
            fanMaximumRPM: 5_349,
            fanCount: 2,
            sampledAt: now
        )
    }

    /// 演示用 6 层体检报告：全绿，不触发任何真实探测（ND-01）。
    public static func networkHealthReport() -> NetworkHealthReport {
        let layers = NetworkDiagnosticsLayer.allCases.map { layer in
            NetworkLayerResult(
                layer: layer,
                status: .ok,
                summary: layer == .rootCause ? "未发现异常（演示数据）" : "\(layer.displayName) 正常（演示数据）",
                details: ["演示数据：未执行真实探测"],
                durationMs: 8
            )
        }
        return NetworkHealthReport(
            overall: .healthy,
            layers: layers,
            rootCauses: [.healthy],
            summary: "未发现异常（演示数据）",
            recommendations: [],
            durationMs: 48
        )
    }

    public static func permissions() -> PermissionSnapshot {
        PermissionSnapshot(isAdminUser: true, adminHelperStatus: "系统授权对话框模式 · 未部署持久化 Helper", locationAuthorization: .authorized, fullDiskAccess: .likelyGranted, updatedAt: now)
    }
}
