import Foundation
import IOKit
import IOKit.ps

/// 解析 `pmset -g batt` 摘要（IOKit 不可用时的降级解析，纯逻辑）。
public enum PMSetBatteryParser {
    public static func parse(_ output: String) -> BatteryInfo? {
        guard let line = output.split(whereSeparator: \.isNewline).map(String.init).first(where: { $0.contains("%") }) else {
            return nil
        }
        var percent: Int?
        if let range = line.range(of: #"(\d+)%"#, options: .regularExpression) {
            percent = Int(line[range].replacingOccurrences(of: "%", with: ""))
        }
        let lower = line.lowercased()
        let charging = lower.contains("charging") && !lower.contains("not charging")
        let plugged = lower.contains("ac attached") || lower.contains("ac power")
        let charged = lower.contains("charged") && !lower.contains("not charging")
        return BatteryInfo(
            hasBattery: true,
            currentCapacityPercent: percent,
            isCharging: charging,
            isPluggedIn: plugged,
            isFullyCharged: charged,
            powerSource: plugged ? "AC Power" : "Battery Power",
            condition: "未知",
            note: "来自 pmset 摘要（IOKit 细节不可用）"
        )
    }
}

/// 电池信息读取：IOKit `AppleSmartBattery` + IOPS 电源来源；台式机返回 noBattery 说明。
public enum BatteryReader {
    public static func read() -> BatteryInfo {
        var service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        var props: [String: Any] = [:]
        if service != 0 {
            var unmanaged: Unmanaged<CFMutableDictionary>?
            if IORegistryEntryCreateCFProperties(service, &unmanaged, kCFAllocatorDefault, 0) == KERN_SUCCESS,
               let dict = unmanaged?.takeRetainedValue() as? [String: Any] {
                props = dict
            }
        }
        let hasSmartBattery = service != 0 && !props.isEmpty
        if service != 0 {
            IOObjectRelease(service)
            service = 0
        }
        // IOPS 电源来源（百分比 / 是否充电 / 电源状态）
        var percent: Int?
        var isCharging = false
        var isPluggedIn = false
        var isFullyCharged = false
        var powerSource = "AC Power"
        var conditionFromPS: String?

        if let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
           let list = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue() as? [CFTypeRef] {
            for source in list {
                guard let description = IOPSGetPowerSourceDescription(snapshot, source)?.takeUnretainedValue() as? [String: Any] else { continue }
                let type = description[kIOPSTypeKey] as? String
                if type != nil && type != kIOPSInternalBatteryType { continue }
                let current = description[kIOPSCurrentCapacityKey] as? Int
                let maxCapacity = description[kIOPSMaxCapacityKey] as? Int
                if let current, let maxCapacity, maxCapacity > 0 {
                    percent = Int((Double(current) / Double(maxCapacity) * 100).rounded())
                }
                isCharging = (description[kIOPSIsChargingKey] as? Bool) ?? false
                let state = description[kIOPSPowerSourceStateKey] as? String
                isPluggedIn = (state == kIOPSACPowerValue)
                isFullyCharged = (description[kIOPSIsChargedKey] as? Bool) ?? false
                powerSource = isPluggedIn ? "AC Power" : "Battery Power"
                if let health = description["Battery Health"] as? String { conditionFromPS = health }
                break
            }
        }

        guard hasSmartBattery || percent != nil else {
            return BatteryInfo.noBattery
        }

        let design = props["DesignCapacity"] as? Int
        let rawMax = props["AppleRawMaxCapacity"] as? Int
        let nominal = props["NominalChargeCapacity"] as? Int
        let maxCapacity = rawMax ?? nominal
        let cycleCount = props["CycleCount"] as? Int
        let temperatureRaw = props["Temperature"] as? Int
        let voltage = props["Voltage"] as? Int
        let amperage = props["Amperage"] as? Int
        let instantAmperage = props["InstantAmperage"] as? Int
        if percent == nil, let current = props["CurrentCapacity"] as? Int, let maxCap = props["MaxCapacity"] as? Int, maxCap > 0 {
            // CurrentCapacity / MaxCapacity 在 AppleSmartBattery 中通常已是百分比（MaxCapacity=100）。
            percent = (maxCap == 100) ? current : Int((Double(current) / Double(maxCap) * 100).rounded())
        }
        let smartCharging = (props["IsCharging"] as? Bool) ?? (props["IsCharging"] as? Int == 1)
        if smartCharging { isCharging = true }
        if (props["ExternalConnected"] as? Int) == 1 || (props["ExternalConnected"] as? Bool) == true {
            isPluggedIn = true
            powerSource = "AC Power"
        } else if props["ExternalConnected"] != nil {
            isPluggedIn = false
            powerSource = "Battery Power"
        }
        if (props["FullyCharged"] as? Bool) == true { isFullyCharged = true }

        let health: Double? = {
            guard let design, design > 0, let maxCapacity else { return nil }
            return Double(maxCapacity) / Double(design) * 100.0
        }()
        let temperature: Double? = temperatureRaw.map { Double($0) / 100.0 }
        let effectiveAmperage = (amperage != nil && amperage != 0) ? amperage : instantAmperage
        var powerWatts: Double?
        if let voltage, let effectiveAmperage, voltage > 0 {
            powerWatts = abs(Double(voltage) * Double(effectiveAmperage)) / 1_000_000.0
        }
        var condition = conditionFromPS ?? "未知"
        if conditionFromPS == nil, let health {
            if health < 80 {
                condition = "建议维修（健康度低于 80%）"
            } else {
                condition = "正常"
            }
        }
        return BatteryInfo(
            hasBattery: true,
            currentCapacityPercent: percent,
            isCharging: isCharging,
            isPluggedIn: isPluggedIn,
            isFullyCharged: isFullyCharged,
            designCapacitymAh: design,
            maxCapacitymAh: maxCapacity,
            healthPercent: health,
            cycleCount: cycleCount,
            temperatureCelsius: temperature,
            voltageMillivolts: voltage,
            amperageMilliamps: effectiveAmperage,
            powerWatts: powerWatts,
            powerSource: powerSource,
            condition: condition,
            note: nil
        )
    }
}
