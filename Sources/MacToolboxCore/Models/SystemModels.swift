import Foundation

// MARK: - 磁盘

public struct DiskVolumeInfo: Identifiable, Codable, Sendable, Equatable {
    public var id: String { mountPath }
    public let name: String
    public let mountPath: String
    public let fileSystemName: String?
    public let totalBytes: Int64
    /// 立即可用（volumeAvailableCapacityKey）。
    public let availableBytes: Int64
    /// 含可清除空间的可用量（volumeAvailableCapacityForImportantUsageKey）。
    public let importantUsageAvailableBytes: Int64?
    /// 实际已用 = 总容量 - 立即可用。
    public let usedBytes: Int64
    public let isEncrypted: Bool?
    public let isRemovable: Bool
    public let isInternal: Bool
    public let snapshotCount: Int?
    public let note: String?

    public init(name: String, mountPath: String, fileSystemName: String? = nil, totalBytes: Int64, availableBytes: Int64, importantUsageAvailableBytes: Int64? = nil, usedBytes: Int64, isEncrypted: Bool? = nil, isRemovable: Bool = false, isInternal: Bool = true, snapshotCount: Int? = nil, note: String? = nil) {
        self.name = name
        self.mountPath = mountPath
        self.fileSystemName = fileSystemName
        self.totalBytes = totalBytes
        self.availableBytes = availableBytes
        self.importantUsageAvailableBytes = importantUsageAvailableBytes
        self.usedBytes = usedBytes
        self.isEncrypted = isEncrypted
        self.isRemovable = isRemovable
        self.isInternal = isInternal
        self.snapshotCount = snapshotCount
        self.note = note
    }

    /// 可清除空间估算（含可清除可用 - 立即可用）。
    public var purgeableBytes: Int64 {
        guard let important = importantUsageAvailableBytes else { return 0 }
        return max(0, important - availableBytes)
    }

    public var usedFraction: Double {
        guard totalBytes > 0 else { return 0 }
        return Double(usedBytes) / Double(totalBytes)
    }
}

// MARK: - 电池

public struct BatteryInfo: Codable, Sendable, Equatable {
    public let hasBattery: Bool
    public let currentCapacityPercent: Int?
    public let isCharging: Bool
    public let isPluggedIn: Bool
    public let isFullyCharged: Bool
    public let designCapacitymAh: Int?
    public let maxCapacitymAh: Int?
    public let healthPercent: Double?
    public let cycleCount: Int?
    public let temperatureCelsius: Double?
    public let voltageMillivolts: Int?
    public let amperageMilliamps: Int?
    public let powerWatts: Double?
    public let powerSource: String
    public let condition: String
    public let note: String?
    public let sampledAt: Date
    /// 系统原始的电池 Condition（如 Normal / ServiceRecommended），用于说明口径；无系统值时 nil。
    public let systemCondition: String?

    public init(hasBattery: Bool, currentCapacityPercent: Int? = nil, isCharging: Bool = false, isPluggedIn: Bool = false, isFullyCharged: Bool = false, designCapacitymAh: Int? = nil, maxCapacitymAh: Int? = nil, healthPercent: Double? = nil, cycleCount: Int? = nil, temperatureCelsius: Double? = nil, voltageMillivolts: Int? = nil, amperageMilliamps: Int? = nil, powerWatts: Double? = nil, powerSource: String = "AC Power", condition: String = "未知", note: String? = nil, sampledAt: Date = Date(), systemCondition: String? = nil) {
        self.hasBattery = hasBattery
        self.currentCapacityPercent = currentCapacityPercent
        self.isCharging = isCharging
        self.isPluggedIn = isPluggedIn
        self.isFullyCharged = isFullyCharged
        self.designCapacitymAh = designCapacitymAh
        self.maxCapacitymAh = maxCapacitymAh
        self.healthPercent = healthPercent
        self.cycleCount = cycleCount
        self.temperatureCelsius = temperatureCelsius
        self.voltageMillivolts = voltageMillivolts
        self.amperageMilliamps = amperageMilliamps
        self.powerWatts = powerWatts
        self.powerSource = powerSource
        self.condition = condition
        self.note = note
        self.sampledAt = sampledAt
        self.systemCondition = systemCondition
    }

    public static let noBattery = BatteryInfo(hasBattery: false, powerSource: "AC Power", note: "未检测到内置电池（交流供电模式）")

    /// 充放电方向说明。
    public var powerFlowDescription: String {
        guard let watts = powerWatts, watts > 0.05 else { return "无充放电功率数据" }
        if isCharging { return String(format: "充电 +%.1f W", watts) }
        if isPluggedIn && !isCharging { return String(format: "外接供电 %.1f W（未充电）", watts) }
        return String(format: "放电 -%.1f W", watts)
    }
}

// MARK: - 系统信息

public struct SystemInfo: Codable, Sendable, Equatable {
    public let modelIdentifier: String
    public let chipName: String
    public let osVersion: String
    public let osBuild: String
    public let memoryBytes: UInt64
    public let logicalCPUCount: Int
    public let hostName: String
    public let architecture: String
    public let uptimeSeconds: TimeInterval
    public let sampledAt: Date

    public init(modelIdentifier: String, chipName: String, osVersion: String, osBuild: String, memoryBytes: UInt64, logicalCPUCount: Int, hostName: String, architecture: String, uptimeSeconds: TimeInterval, sampledAt: Date = Date()) {
        self.modelIdentifier = modelIdentifier
        self.chipName = chipName
        self.osVersion = osVersion
        self.osBuild = osBuild
        self.memoryBytes = memoryBytes
        self.logicalCPUCount = logicalCPUCount
        self.hostName = hostName
        self.architecture = architecture
        self.uptimeSeconds = uptimeSeconds
        self.sampledAt = sampledAt
    }
}

// MARK: - 端口占用

public struct PortBinding: Identifiable, Codable, Sendable, Equatable, Hashable {
    public let id: String
    public let command: String
    public let pid: Int32
    public let user: String
    public let protocolName: String
    public let address: String
    public let port: Int
    public let isListening: Bool

    public init(command: String, pid: Int32, user: String, protocolName: String, address: String, port: Int, isListening: Bool = true) {
        self.id = "\(pid)|\(protocolName)|\(address)|\(port)|\(command)"
        self.command = command
        self.pid = pid
        self.user = user
        self.protocolName = protocolName
        self.address = address
        self.port = port
        self.isListening = isListening
    }

    public var displayAddress: String { "\(address):\(port)" }
}

// MARK: - 内存压力

public struct MemoryPressureInfo: Codable, Sendable, Equatable {
    public let pageSize: Int64
    public let freePages: Int64
    public let activePages: Int64
    public let inactivePages: Int64
    public let wiredPages: Int64
    public let compressedPages: Int64
    public let swapUsedBytes: Int64?
    public let sampledAt: Date

    public init(pageSize: Int64, freePages: Int64, activePages: Int64, inactivePages: Int64, wiredPages: Int64, compressedPages: Int64, swapUsedBytes: Int64? = nil, sampledAt: Date = Date()) {
        self.pageSize = pageSize
        self.freePages = freePages
        self.activePages = activePages
        self.inactivePages = inactivePages
        self.wiredPages = wiredPages
        self.compressedPages = compressedPages
        self.swapUsedBytes = swapUsedBytes
        self.sampledAt = sampledAt
    }

    public var freeBytes: Int64 { freePages * pageSize }
    public var activeBytes: Int64 { activePages * pageSize }
    public var inactiveBytes: Int64 { inactivePages * pageSize }
    public var wiredBytes: Int64 { wiredPages * pageSize }
    public var compressedBytes: Int64 { compressedPages * pageSize }

    /// 简化压力判断（仅供参考，不做「释放内存」动作）。
    public var levelDescription: String {
        if freePages < 5_000 { return "偏高" }
        if freePages < 30_000 { return "正常" }
        return "充裕"
    }
}

// MARK: - 防休眠

public struct SleepInhibitState: Sendable, Equatable {
    public let active: Bool
    public let startedAt: Date?
    public let expiresAt: Date?
    public let note: String?

    public static let inactive = SleepInhibitState(active: false, startedAt: nil, expiresAt: nil, note: nil)
}

// MARK: - 快捷动作（白名单封闭集，不支持任意命令输入）

public enum QuickActionKind: String, Codable, Sendable, CaseIterable, Identifiable {
    case flushDNSCache
    case restartFinder
    case restartDock
    case restartSystemUIServer
    case toggleHiddenFiles
    case toggleSleepInhibit
    case flushQuickLookCache
    case openLaunchAgentsFolder
    case openLaunchDaemonsFolder
    case openHostsFile
    case openNetworkSettings
    case showMemoryPressure

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .flushDNSCache: return "刷新 DNS 缓存"
        case .restartFinder: return "重启 Finder"
        case .restartDock: return "重启 Dock"
        case .restartSystemUIServer: return "重启 SystemUIServer"
        case .toggleHiddenFiles: return "切换访达隐藏文件显示"
        case .toggleSleepInhibit: return "防休眠开关"
        case .flushQuickLookCache: return "重置 QuickLook 缩略图缓存"
        case .openLaunchAgentsFolder: return "打开用户 LaunchAgents 目录"
        case .openLaunchDaemonsFolder: return "打开 LaunchDaemons 目录"
        case .openHostsFile: return "打开 hosts 文件"
        case .openNetworkSettings: return "打开网络设置"
        case .showMemoryPressure: return "查看内存压力"
        }
    }

    public var effectDescription: String {
        switch self {
        case .flushDNSCache: return "清空 DNS 解析缓存（dscacheutil + mDNSResponder HUP）"
        case .restartFinder: return "结束并重启 Finder，窗口可能短暂闪烁"
        case .restartDock: return "重启 Dock 进程"
        case .restartSystemUIServer: return "重启菜单栏状态进程"
        case .toggleHiddenFiles: return "切换 Finder 是否显示隐藏文件"
        case .toggleSleepInhibit: return "创建/释放 IOPM 防休眠断言（默认 60 分钟）"
        case .flushQuickLookCache: return "执行 qlmanage -r 重置缩略图缓存"
        case .openLaunchAgentsFolder: return "在 Finder 中打开 ~/Library/LaunchAgents"
        case .openLaunchDaemonsFolder: return "在 Finder 中打开 /Library/LaunchDaemons"
        case .openHostsFile: return "在文本编辑器中打开 /etc/hosts"
        case .openNetworkSettings: return "打开系统设置 → 网络"
        case .showMemoryPressure: return "读取 vm_stat 与交换区使用情况（只读）"
        }
    }

    public var underlyingOperation: String {
        switch self {
        case .flushDNSCache: return "dscacheutil -flushcache; killall -HUP mDNSResponder（管理员授权）"
        case .restartFinder: return "killall Finder"
        case .restartDock: return "killall Dock"
        case .restartSystemUIServer: return "killall SystemUIServer"
        case .toggleHiddenFiles: return "defaults write com.apple.finder AppleShowAllFiles -bool …；killall Finder"
        case .toggleSleepInhibit: return "IOPMAssertionCreateWithName / IOPMAssertionRelease"
        case .flushQuickLookCache: return "qlmanage -r"
        case .openLaunchAgentsFolder: return "NSWorkspace.open(~/Library/LaunchAgents)"
        case .openLaunchDaemonsFolder: return "NSWorkspace.open(/Library/LaunchDaemons)"
        case .openHostsFile: return "NSWorkspace.open(/etc/hosts)"
        case .openNetworkSettings: return "NSWorkspace.open(x-apple.systempreferences:…Network)"
        case .showMemoryPressure: return "vm_stat + sysctl vm.swapusage（只读）"
        }
    }

    public var requiresAdminAuthorization: Bool {
        self == .flushDNSCache
    }

    public var privilegeLevel: PrivilegeLevel {
        requiresAdminAuthorization ? .L2 : .L1
    }

    public var symbolName: String {
        switch self {
        case .flushDNSCache: return "arrow.triangle.2.circlepath"
        case .restartFinder: return "face.smiling"
        case .restartDock: return "dock.rectangle"
        case .restartSystemUIServer: return "menubar.rectangle"
        case .toggleHiddenFiles: return "eye.slash"
        case .toggleSleepInhibit: return "cup.and.saucer"
        case .flushQuickLookCache: return "magnifyingglass"
        case .openLaunchAgentsFolder: return "folder"
        case .openLaunchDaemonsFolder: return "folder.badge.gearshape"
        case .openHostsFile: return "doc.text"
        case .openNetworkSettings: return "network"
        case .showMemoryPressure: return "memorychip"
        }
    }
}
