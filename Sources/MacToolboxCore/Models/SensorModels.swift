import Foundation

// MARK: - 传感器读数（只读；不可用时必须带原因，绝不填 0 或伪值）

public enum SensorUnit: String, Codable, Sendable {
    case celsius
    case rpm

    public var displayName: String {
        switch self {
        case .celsius: return "°C"
        case .rpm: return "RPM"
        }
    }
}

public enum SensorAvailability: String, Codable, Sendable {
    /// 读到真实数值。
    case available
    /// 本次读取失败 / 权限不足：值缺失，原因必填。
    case unavailable
    /// 该机型或该通道不提供此传感器：值缺失，原因必填。
    case unsupported

    public var displayName: String {
        switch self {
        case .available: return "可用"
        case .unavailable: return "不可用"
        case .unsupported: return "不支持"
        }
    }
}

public struct SensorReading: Codable, Sendable, Equatable {
    public let unit: SensorUnit
    public let value: Double?
    public let availability: SensorAvailability
    public let reason: String?
    /// 参与聚合的原始传感器数量（0 表示没有任何来源）。
    public let sourceCount: Int

    public init(unit: SensorUnit, value: Double?, availability: SensorAvailability, reason: String? = nil, sourceCount: Int = 0) {
        self.unit = unit
        self.value = availability == .available ? value : nil
        self.availability = availability
        self.reason = availability == .available ? nil : (reason ?? "传感器不可用")
        self.sourceCount = sourceCount
    }

    public static func available(_ value: Double, unit: SensorUnit, sourceCount: Int = 1) -> SensorReading {
        SensorReading(unit: unit, value: value, availability: .available, sourceCount: sourceCount)
    }

    public static func unavailable(_ reason: String, unit: SensorUnit) -> SensorReading {
        SensorReading(unit: unit, value: nil, availability: .unavailable, reason: reason)
    }

    public static func unsupported(_ reason: String, unit: SensorUnit) -> SensorReading {
        SensorReading(unit: unit, value: nil, availability: .unsupported, reason: reason)
    }

    public var isAvailable: Bool { availability == .available && value != nil }

    /// 展示文案：不可用统一 `—`；风扇读到 0 明确写「停转」而不是留一个 0 RPM。
    public var displayText: String {
        guard let value, availability == .available else { return "—" }
        switch unit {
        case .celsius:
            return String(format: "%.1f %@", value, unit.displayName)
        case .rpm:
            if value < 1 { return "停转 (0 RPM)" }
            return "\(Int(value.rounded())) \(unit.displayName)"
        }
    }
}

/// 一次传感器快照。所有字段都可能是「不可用 + 原因」，UI 直接渲染即可，不需要再猜。
public struct SensorSnapshot: Codable, Sendable, Equatable {
    public let cpuTemperature: SensorReading
    public let gpuTemperature: SensorReading
    public let batteryTemperature: SensorReading
    public let fanRPM: SensorReading
    public let fanMinimumRPM: Double?
    public let fanMaximumRPM: Double?
    public let fanCount: Int
    public let sampledAt: Date
    /// 整体说明（例如「Apple Silicon 未暴露 SMC 风扇」），仅在部分通道不可用时提供。
    public let note: String?

    public init(cpuTemperature: SensorReading, gpuTemperature: SensorReading, batteryTemperature: SensorReading, fanRPM: SensorReading, fanMinimumRPM: Double? = nil, fanMaximumRPM: Double? = nil, fanCount: Int = 0, sampledAt: Date = Date(), note: String? = nil) {
        self.cpuTemperature = cpuTemperature
        self.gpuTemperature = gpuTemperature
        self.batteryTemperature = batteryTemperature
        self.fanRPM = fanRPM
        self.fanMinimumRPM = fanMinimumRPM
        self.fanMaximumRPM = fanMaximumRPM
        self.fanCount = fanCount
        self.sampledAt = sampledAt
        self.note = note
    }

    public var readings: [SensorReading] { [cpuTemperature, gpuTemperature, batteryTemperature, fanRPM] }

    public var isAnyAvailable: Bool { readings.contains { $0.isAvailable } }

    public static func unavailable(reason: String, sampledAt: Date = Date()) -> SensorSnapshot {
        SensorSnapshot(
            cpuTemperature: .unavailable(reason, unit: .celsius),
            gpuTemperature: .unavailable(reason, unit: .celsius),
            batteryTemperature: .unavailable(reason, unit: .celsius),
            fanRPM: .unavailable(reason, unit: .rpm),
            sampledAt: sampledAt,
            note: reason
        )
    }

    public static func unsupported(reason: String, sampledAt: Date = Date()) -> SensorSnapshot {
        SensorSnapshot(
            cpuTemperature: .unsupported(reason, unit: .celsius),
            gpuTemperature: .unsupported(reason, unit: .celsius),
            batteryTemperature: .unsupported(reason, unit: .celsius),
            fanRPM: .unsupported(reason, unit: .rpm),
            sampledAt: sampledAt,
            note: reason
        )
    }
}
