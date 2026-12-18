import Foundation

public enum AppTheme: String, Codable, Sendable, CaseIterable {
    case system, light, dark

    public var displayName: String {
        switch self {
        case .system: return "跟随系统"
        case .light: return "浅色"
        case .dark: return "深色"
        }
    }
}

public enum TemperatureUnit: String, Codable, Sendable, CaseIterable {
    case celsius, fahrenheit

    public var displayName: String {
        switch self {
        case .celsius: return "°C"
        case .fahrenheit: return "°F"
        }
    }
}

/// 用户偏好（持久化到 UserDefaults；不含任何敏感信息）。
public struct AppSettings: Codable, Sendable, Equatable {
    public var theme: AppTheme
    public var refreshInterval: Double
    public var autoRefreshEnabled: Bool
    public var menuBarShowCPU: Bool
    public var menuBarShowThroughput: Bool
    public var temperatureUnit: TemperatureUnit
    public var demoMode: Bool
    public var auditLoggingEnabled: Bool
    public var historyRetentionDays: Int
    public var showInternalInterfaces: Bool
    public var sleepInhibitMinutes: Int

    public init(
        theme: AppTheme = .system,
        refreshInterval: Double = 2.0,
        autoRefreshEnabled: Bool = true,
        menuBarShowCPU: Bool = false,
        menuBarShowThroughput: Bool = false,
        temperatureUnit: TemperatureUnit = .celsius,
        demoMode: Bool = false,
        auditLoggingEnabled: Bool = true,
        historyRetentionDays: Int = 7,
        showInternalInterfaces: Bool = false,
        sleepInhibitMinutes: Int = 60
    ) {
        self.theme = theme
        self.refreshInterval = refreshInterval
        self.autoRefreshEnabled = autoRefreshEnabled
        self.menuBarShowCPU = menuBarShowCPU
        self.menuBarShowThroughput = menuBarShowThroughput
        self.temperatureUnit = temperatureUnit
        self.demoMode = demoMode
        self.auditLoggingEnabled = auditLoggingEnabled
        self.historyRetentionDays = historyRetentionDays
        self.showInternalInterfaces = showInternalInterfaces
        self.sleepInhibitMinutes = sleepInhibitMinutes
    }

    private enum CodingKeys: String, CodingKey {
        case theme, refreshInterval, autoRefreshEnabled, menuBarShowCPU, menuBarShowThroughput
        case temperatureUnit, demoMode, auditLoggingEnabled, historyRetentionDays, showInternalInterfaces, sleepInhibitMinutes
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = AppSettings()
        theme = try c.decodeIfPresent(AppTheme.self, forKey: .theme) ?? defaults.theme
        refreshInterval = try c.decodeIfPresent(Double.self, forKey: .refreshInterval) ?? defaults.refreshInterval
        autoRefreshEnabled = try c.decodeIfPresent(Bool.self, forKey: .autoRefreshEnabled) ?? defaults.autoRefreshEnabled
        menuBarShowCPU = try c.decodeIfPresent(Bool.self, forKey: .menuBarShowCPU) ?? defaults.menuBarShowCPU
        menuBarShowThroughput = try c.decodeIfPresent(Bool.self, forKey: .menuBarShowThroughput) ?? defaults.menuBarShowThroughput
        temperatureUnit = try c.decodeIfPresent(TemperatureUnit.self, forKey: .temperatureUnit) ?? defaults.temperatureUnit
        demoMode = try c.decodeIfPresent(Bool.self, forKey: .demoMode) ?? defaults.demoMode
        auditLoggingEnabled = try c.decodeIfPresent(Bool.self, forKey: .auditLoggingEnabled) ?? defaults.auditLoggingEnabled
        historyRetentionDays = try c.decodeIfPresent(Int.self, forKey: .historyRetentionDays) ?? defaults.historyRetentionDays
        showInternalInterfaces = try c.decodeIfPresent(Bool.self, forKey: .showInternalInterfaces) ?? defaults.showInternalInterfaces
        sleepInhibitMinutes = try c.decodeIfPresent(Int.self, forKey: .sleepInhibitMinutes) ?? defaults.sleepInhibitMinutes
    }

    /// 归一化（防止外部写入非法刷新间隔）。
    public var normalized: AppSettings {
        var copy = self
        copy.refreshInterval = min(max(refreshInterval, 0.5), 30.0)
        copy.historyRetentionDays = min(max(historyRetentionDays, 1), 30)
        copy.sleepInhibitMinutes = min(max(sleepInhibitMinutes, 1), 12 * 60)
        return copy
    }
}

/// 设置持久化（UserDefaults，键 `sysbox.settings.v1`）。
@MainActor
public final class SettingsStore: ObservableObject {
    public static let shared = SettingsStore()
    public static let defaultsKey = "sysbox.settings.v1"

    @Published public var settings: AppSettings {
        didSet { persist() }
    }

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.settings = Self.load(from: defaults)
    }

    private static func load(from defaults: UserDefaults) -> AppSettings {
        guard let data = defaults.data(forKey: defaultsKey),
              let decoded = try? JSONDecoder().decode(AppSettings.self, from: data) else {
            return AppSettings()
        }
        return decoded.normalized
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(settings) {
            defaults.set(data, forKey: Self.defaultsKey)
        }
    }

    public func update(_ transform: (inout AppSettings) -> Void) {
        var copy = settings
        transform(&copy)
        settings = copy.normalized
    }

    public func reset() {
        settings = AppSettings()
        defaults.removeObject(forKey: Self.defaultsKey)
    }
}
