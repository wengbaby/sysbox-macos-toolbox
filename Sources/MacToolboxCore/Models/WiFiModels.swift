import Foundation

// MARK: - Wi-Fi 当前连接

public struct WiFiCurrentInfo: Sendable, Equatable, Codable {
    public var interfaceName: String
    public var powerOn: Bool
    public var isAssociated: Bool
    /// 未授予定位权限时 macOS 14+ 返回 nil（系统脱敏），并非「未连接」。
    public var ssid: String?
    public var bssid: String?
    public var ssidRedacted: Bool
    public var rssi: Int?
    public var noise: Int?
    public var snr: Int?
    public var channel: Int?
    public var channelWidthMHz: Int?
    public var band: String?
    public var transmitRateMbps: Double?
    public var phyMode: String?
    public var security: String?
    public var countryCode: String?
    public var hardwareAddress: String?
    public var note: String?

    public init(interfaceName: String, powerOn: Bool, isAssociated: Bool, ssid: String? = nil, bssid: String? = nil, ssidRedacted: Bool = false, rssi: Int? = nil, noise: Int? = nil, channel: Int? = nil, channelWidthMHz: Int? = nil, band: String? = nil, transmitRateMbps: Double? = nil, phyMode: String? = nil, security: String? = nil, countryCode: String? = nil, hardwareAddress: String? = nil, note: String? = nil) {
        self.interfaceName = interfaceName
        self.powerOn = powerOn
        self.isAssociated = isAssociated
        self.ssid = ssid
        self.bssid = bssid
        self.ssidRedacted = ssidRedacted
        self.rssi = rssi
        self.noise = noise
        self.snr = (rssi != nil && noise != nil) ? (rssi! - noise!) : nil
        self.channel = channel
        self.channelWidthMHz = channelWidthMHz
        self.band = band
        self.transmitRateMbps = transmitRateMbps
        self.phyMode = phyMode
        self.security = security
        self.countryCode = countryCode
        self.hardwareAddress = hardwareAddress
        self.note = note
    }

    /// 质量评级（结合 SNR）。
    public var qualityLabel: String {
        guard let snr else { return "未知" }
        switch snr {
        case 40...: return "极佳"
        case 30..<40: return "良好"
        case 20..<30: return "一般"
        case 10..<20: return "较差"
        default: return "很差"
        }
    }
}

// MARK: - 扫描到的网络

public struct WiFiNetwork: Identifiable, Sendable, Equatable, Codable {
    public let id: String
    public var ssid: String?
    public var bssid: String?
    public var rssi: Int
    public var noise: Int?
    public var snr: Int?
    public var channel: Int?
    public var channelWidthMHz: Int?
    public var band: String?
    public var isSecure: Bool
    public var security: String?
    public var phyMode: String?

    public init(id: String, ssid: String?, bssid: String?, rssi: Int, noise: Int? = nil, channel: Int? = nil, channelWidthMHz: Int? = nil, band: String? = nil, isSecure: Bool = true, security: String? = nil, phyMode: String? = nil) {
        self.id = id
        self.ssid = ssid
        self.bssid = bssid
        self.rssi = rssi
        self.noise = noise
        self.snr = (noise != nil) ? (rssi - noise!) : nil
        self.channel = channel
        self.channelWidthMHz = channelWidthMHz
        self.band = band
        self.isSecure = isSecure
        self.security = security
        self.phyMode = phyMode
    }

    public var displayName: String {
        ssid ?? "（SSID 被系统隐藏，需定位授权）"
    }
}

public struct WiFiSnapshot: Sendable, Equatable {
    public var isAvailable: Bool
    public var current: WiFiCurrentInfo?
    public var networks: [WiFiNetwork]
    public var isScanning: Bool
    public var lastScanAt: Date?
    public var message: String?
    public var locationAuthorization: LocationAuthorizationState

    public init(isAvailable: Bool = false, current: WiFiCurrentInfo? = nil, networks: [WiFiNetwork] = [], isScanning: Bool = false, lastScanAt: Date? = nil, message: String? = nil, locationAuthorization: LocationAuthorizationState = .notDetermined) {
        self.isAvailable = isAvailable
        self.current = current
        self.networks = networks
        self.isScanning = isScanning
        self.lastScanAt = lastScanAt
        self.message = message
        self.locationAuthorization = locationAuthorization
    }

    public static let placeholder = WiFiSnapshot(isAvailable: false, message: "尚未读取 Wi-Fi 状态")
}
