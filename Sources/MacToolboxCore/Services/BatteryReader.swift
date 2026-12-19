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
        // 充电状态必须按 `;` 分隔的字段逐段匹配：直接 `contains("charging")` 会把
        // "discharging" 误判为正在充电（`pmset -g batt` 放电时只报这一行）。
        let states = line.split(separator: ";").map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        func hasState(_ token: String) -> Bool {
            states.contains { $0 == token || $0.hasPrefix(token + " ") || $0.hasPrefix(token + ":") }
        }
        let isDischarging = hasState("discharging") || hasState("discharged")
        let isNotCharging = hasState("not charging")
        let isFinishingCharge = hasState("finishing charge")
        let charging = !isDischarging && !isNotCharging && (hasState("charging") || isFinishingCharge)
        // `Now drawing from 'AC Power'` 是外接电源的权威信号；电池行本身在部分系统版本只报 "not charging"。
        let drawingFromAC = output.lowercased().contains("drawing from 'ac power'")
        let plugged = hasState("ac attached") || drawingFromAC || lower.contains("ac power")
        let charged = !isDischarging && !isNotCharging && hasState("charged")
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

/// 电池健康度计算（纯逻辑，可单测）。
/// 口径与系统「最大容量」一致：优先 `NominalChargeCapacity`（标称满充容量），
/// 缺失时回退 `AppleRawMaxCapacity`；`MaxCapacity` 在 AppleSmartBattery 中通常是百分比（100），
/// 仅当其明显为 mAh 量级（> 100）时才作为回退，避免把 100% 当容量计算。
public enum BatteryHealthCalculator {
    public static func maxCapacitymAh(nominal: Int?, rawMax: Int?, maxCapacity: Int?) -> Int? {
        if let nominal, nominal > 100 { return nominal }
        if let rawMax, rawMax > 100 { return rawMax }
        if let maxCapacity, maxCapacity > 100 { return maxCapacity }
        return nil
    }

    public static func healthPercent(maxCapacitymAh: Int?, designCapacitymAh: Int?) -> Double? {
        guard let maxCapacitymAh, maxCapacitymAh > 0, let designCapacitymAh, designCapacitymAh > 0 else { return nil }
        return Double(maxCapacitymAh) / Double(designCapacitymAh) * 100.0
    }
}

/// 系统 Condition 映射：只翻译系统给出的值，不用健康度阈值自造结论。
public enum BatteryConditionMapper {
    public static func displayName(forSystemCondition raw: String?) -> String {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return "未知"
        }
        let normalized = raw
            .lowercased()
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "_", with: "")
            .replacingOccurrences(of: "-", with: "")
        switch normalized {
        case "normal", "good":
            return "正常"
        case "servicerecommended", "service", "replace", "poor":
            return "建议维修"
        case "fair":
            return "一般"
        default:
            return raw
        }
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
                // 系统 Condition：IOPS 同时提供 BatteryHealth（Good 等）与 BatteryHealthCondition（可能为空）。
                if let health = description["BatteryHealth"] as? String,
                   !health.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    conditionFromPS = health
                }
                if let condition = description["BatteryHealthCondition"] as? String,
                   !condition.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    conditionFromPS = condition
                }
                break
            }
        }

        guard hasSmartBattery || percent != nil else {
            return BatteryInfo.noBattery
        }

        let design = props["DesignCapacity"] as? Int
        let rawMax = props["AppleRawMaxCapacity"] as? Int
        let nominal = props["NominalChargeCapacity"] as? Int
        let percentMax = props["MaxCapacity"] as? Int
        let maxCapacity = BatteryHealthCalculator.maxCapacitymAh(nominal: nominal, rawMax: rawMax, maxCapacity: percentMax)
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

        let health = BatteryHealthCalculator.healthPercent(maxCapacitymAh: maxCapacity, designCapacitymAh: design)
        let temperature: Double? = temperatureRaw.map { Double($0) / 100.0 }
        let effectiveAmperage = (amperage != nil && amperage != 0) ? amperage : instantAmperage
        var powerWatts: Double?
        if let voltage, let effectiveAmperage, voltage > 0 {
            powerWatts = abs(Double(voltage) * Double(effectiveAmperage)) / 1_000_000.0
        }
        // 状态只映射系统 Condition；系统未提供时显示「未知」，绝不用 80% 阈值自造「建议维修」。
        let condition = BatteryConditionMapper.displayName(forSystemCondition: conditionFromPS)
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
            note: "健康度 = 标称最大容量 / 设计容量（系统「最大容量」口径）；状态来自系统 Condition",
            systemCondition: conditionFromPS
        )
    }
}
