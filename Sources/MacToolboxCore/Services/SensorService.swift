import Foundation
import IOKit

// MARK: - 原始读数（可注入，便于测试降级路径）

/// 一次硬件读取的原始值。`*Error` 非空表示该通道整体读取失败，由 `SensorService.snapshot` 转成
/// `.unavailable` / `.unsupported` 并附原因——不会退化成 0。
public struct SensorRawReadings: Sendable, Equatable {
    public var cpuDieTemperatures: [Double]
    public var gpuClusterTemperatures: [Double]
    public var batteryTemperatures: [Double]
    public var fanRPMs: [Double]
    public var fanMinimumRPM: Double?
    public var fanMaximumRPM: Double?
    public var temperatureError: String?
    public var temperatureUnsupported: Bool
    public var fanError: String?
    public var fanUnsupported: Bool

    public init(
        cpuDieTemperatures: [Double] = [],
        gpuClusterTemperatures: [Double] = [],
        batteryTemperatures: [Double] = [],
        fanRPMs: [Double] = [],
        fanMinimumRPM: Double? = nil,
        fanMaximumRPM: Double? = nil,
        temperatureError: String? = nil,
        temperatureUnsupported: Bool = false,
        fanError: String? = nil,
        fanUnsupported: Bool = false
    ) {
        self.cpuDieTemperatures = cpuDieTemperatures
        self.gpuClusterTemperatures = gpuClusterTemperatures
        self.batteryTemperatures = batteryTemperatures
        self.fanRPMs = fanRPMs
        self.fanMinimumRPM = fanMinimumRPM
        self.fanMaximumRPM = fanMaximumRPM
        self.temperatureError = temperatureError
        self.temperatureUnsupported = temperatureUnsupported
        self.fanError = fanError
        self.fanUnsupported = fanUnsupported
    }
}

// MARK: - 传感器服务

/// 只读传感器采样：温度走 IOHIDEventSystemClient（私有只读 API），风扇走 AppleSMC。
/// 任何通道读不到都返回 `unavailable` / `unsupported` + 原因；绝不 fake 0 或随机值。
public final class SensorService: @unchecked Sendable {
    public typealias RawReader = @Sendable () -> SensorRawReadings

    private let reader: RawReader

    public init(reader: @escaping RawReader = { SensorService.readHardware() }) {
        self.reader = reader
    }

    /// 单次采样（HID 读取约 30–90 ms，调用方应放到后台任务）。
    public func sample(now: Date = Date()) -> SensorSnapshot {
        Self.snapshot(from: reader(), now: now)
    }

    /// 把原始读数映射为带可用性说明的快照（纯函数，可单测）。
    public static func snapshot(from raw: SensorRawReadings, now: Date = Date()) -> SensorSnapshot {
        let cpu = reading(
            raw.cpuDieTemperatures,
            unit: .celsius,
            error: raw.temperatureError,
            unsupported: raw.temperatureUnsupported,
            missing: "未发现 PMU tdie SoC 温度传感器"
        )
        let gpu = reading(
            raw.gpuClusterTemperatures,
            unit: .celsius,
            error: raw.temperatureError,
            unsupported: raw.temperatureUnsupported,
            missing: "未发现 PMU TP*g GPU 簇温度传感器"
        )
        let battery = reading(
            raw.batteryTemperatures,
            unit: .celsius,
            error: raw.temperatureError,
            unsupported: raw.temperatureUnsupported,
            missing: "无电池温度传感器（台式机或未暴露 gas gauge）",
            aggregate: .average
        )
        let fan: SensorReading
        if let error = raw.fanError {
            fan = raw.fanUnsupported ? .unsupported(error, unit: .rpm) : .unavailable(error, unit: .rpm)
        } else if raw.fanRPMs.isEmpty {
            fan = .unsupported("AppleSMC 未提供风扇转速（无风扇机型或系统限制）", unit: .rpm)
        } else {
            let average = raw.fanRPMs.reduce(0, +) / Double(raw.fanRPMs.count)
            fan = .available((average * 10).rounded() / 10, unit: .rpm, sourceCount: raw.fanRPMs.count)
        }
        let snapshot = SensorSnapshot(
            cpuTemperature: cpu,
            gpuTemperature: gpu,
            batteryTemperature: battery,
            fanRPM: fan,
            fanMinimumRPM: raw.fanMinimumRPM,
            fanMaximumRPM: raw.fanMaximumRPM,
            fanCount: raw.fanRPMs.count,
            sampledAt: now
        )
        let missing = snapshot.readings.filter { !$0.isAvailable }
        guard !missing.isEmpty else { return snapshot }
        let note = missing.first?.reason
        return SensorSnapshot(
            cpuTemperature: cpu,
            gpuTemperature: gpu,
            batteryTemperature: battery,
            fanRPM: fan,
            fanMinimumRPM: raw.fanMinimumRPM,
            fanMaximumRPM: raw.fanMaximumRPM,
            fanCount: raw.fanRPMs.count,
            sampledAt: now,
            note: note
        )
    }

    /// 真实硬件读取：温度（HID）+ 风扇（SMC）。失败原因原样上报。
    public static func readHardware() -> SensorRawReadings {
        var raw = SensorRawReadings()
        switch readTemperatures() {
        case .success(let groups):
            raw.cpuDieTemperatures = groups.cpu
            raw.gpuClusterTemperatures = groups.gpu
            raw.batteryTemperatures = groups.battery
        case .failure(let failure):
            raw.temperatureError = failure.reason
            raw.temperatureUnsupported = failure.unsupported
        }
        switch SMCFanReader.readFans() {
        case .success(let info):
            raw.fanRPMs = info.rpm
            raw.fanMinimumRPM = info.minimumRPM
            raw.fanMaximumRPM = info.maximumRPM
        case .failure(let failure):
            raw.fanError = failure.reason
            raw.fanUnsupported = true
        }
        return raw
    }

    // MARK: 聚合

    private enum Aggregate {
        case peak
        case average
    }

    private static func reading(
        _ values: [Double],
        unit: SensorUnit,
        error: String?,
        unsupported: Bool,
        missing: String,
        aggregate: Aggregate = .peak
    ) -> SensorReading {
        if let error {
            return unsupported ? .unsupported(error, unit: unit) : .unavailable(error, unit: unit)
        }
        guard !values.isEmpty else { return .unsupported(missing, unit: unit) }
        let raw: Double
        switch aggregate {
        case .peak: raw = values.max() ?? 0
        case .average: raw = values.reduce(0, +) / Double(values.count)
        }
        // 0 ℃ 及以下不可能来自真实温度传感器；读到就当作不可用，避免把无效值画成读数。
        guard raw > 0 else { return .unavailable("读数无效（\(raw)）", unit: unit) }
        return .available((raw * 10).rounded() / 10, unit: unit, sourceCount: values.count)
    }

    // MARK: HID 温度（私有只读 API）

    private struct TemperatureFailure: Error, Equatable {
        let reason: String
        let unsupported: Bool
    }

    private struct TemperatureGroups {
        var cpu: [Double] = []
        var gpu: [Double] = []
        var battery: [Double] = []
    }

    /// 温度事件类型（IOHIDEventTypeTemperature）与字段基址（type << 16）。
    private static let temperatureEventType: Int64 = 15

    private enum HIDPrivate {
        typealias CreateClient = @convention(c) (CFAllocator?, Int32, UnsafeMutableRawPointer?) -> Unmanaged<CFTypeRef>?
        typealias CopyServices = @convention(c) (CFTypeRef) -> Unmanaged<CFArray>?
        typealias CopyProperty = @convention(c) (CFTypeRef, CFString) -> Unmanaged<CFTypeRef>?
        typealias CopyEvent = @convention(c) (CFTypeRef, Int64, Int64, Int64) -> Unmanaged<CFTypeRef>?
        typealias GetFloat = @convention(c) (CFTypeRef, Int32) -> Double

        struct Symbols {
            let createClient: CreateClient
            let copyServices: CopyServices
            let copyProperty: CopyProperty
            let copyEvent: CopyEvent
            let getFloat: GetFloat
        }

        static let handle: UnsafeMutableRawPointer? = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW)

        static let symbols: Symbols? = {
            guard let handle else { return nil }
            guard let create = dlsym(handle, "IOHIDEventSystemClientCreateWithType"),
                  let services = dlsym(handle, "IOHIDEventSystemClientCopyServices"),
                  let property = dlsym(handle, "IOHIDServiceClientCopyProperty"),
                  let event = dlsym(handle, "IOHIDServiceClientCopyEvent"),
                  let float = dlsym(handle, "IOHIDEventGetFloatValue") else { return nil }
            return Symbols(
                createClient: unsafeBitCast(create, to: CreateClient.self),
                copyServices: unsafeBitCast(services, to: CopyServices.self),
                copyProperty: unsafeBitCast(property, to: CopyProperty.self),
                copyEvent: unsafeBitCast(event, to: CopyEvent.self),
                getFloat: unsafeBitCast(float, to: GetFloat.self)
            )
        }()

        /// kIOHIDEventSystemClientTypeMonitor：只读监视类型，不注册任何回调。
        static let monitorClientType: Int32 = 3
    }

    private static func readTemperatures() -> Result<TemperatureGroups, TemperatureFailure> {
        guard let symbols = HIDPrivate.symbols else {
            return .failure(TemperatureFailure(reason: "IOHIDEventSystemClient 私有 API 不可用（该 macOS 版本未导出）", unsupported: true))
        }
        guard let clientRef = symbols.createClient(kCFAllocatorDefault, HIDPrivate.monitorClientType, nil) else {
            return .failure(TemperatureFailure(reason: "无法创建 IOHIDEventSystemClient（权限或系统限制）", unsupported: false))
        }
        let client = clientRef.takeRetainedValue()
        guard let servicesRef = symbols.copyServices(client) else {
            return .failure(TemperatureFailure(reason: "HID 服务列表读取失败", unsupported: false))
        }
        let services = servicesRef.takeRetainedValue()
        let count = CFArrayGetCount(services)
        guard count > 0 else {
            return .failure(TemperatureFailure(reason: "HID 未枚举到任何传感器服务", unsupported: true))
        }
        var groups = TemperatureGroups()
        var seenProducts = Set<String>()
        for index in 0..<count {
            guard let rawPointer = CFArrayGetValueAtIndex(services, index) else { continue }
            let service = unsafeBitCast(rawPointer, to: CFTypeRef.self)
            guard let productRef = symbols.copyProperty(service, "Product" as CFString) else { continue }
            let product = (productRef.takeRetainedValue() as? String) ?? ""
            // 同一传感器会以多个 HID 服务重复出现；按 Product 去重，避免 sourceCount 虚高。
            guard seenProducts.insert(product).inserted else { continue }
            let channel = channel(forProduct: product)
            guard channel != .other else { continue }
            guard let eventRef = symbols.copyEvent(service, temperatureEventType, 0, 0) else { continue }
            let event = eventRef.takeRetainedValue()
            let value = symbols.getFloat(event, Int32(temperatureEventType << 16))
            guard value.isFinite, value > 0, value < 200 else { continue }
            switch channel {
            case .cpu: groups.cpu.append(value)
            case .gpu: groups.gpu.append(value)
            case .battery: groups.battery.append(value)
            case .other: break
            }
        }
        return .success(groups)
    }

    private enum TemperatureChannel {
        case cpu
        case gpu
        case battery
        case other
    }

    /// 传感器命名归类（Apple Silicon）：`PMU tdie*` = SoC die（CPU），`PMU TP*g` = GPU 簇，
    /// `gas gauge battery` = 电池。其余（NAND / tdev / tcal / 环境光…）不参与展示。
    private static func channel(forProduct product: String) -> TemperatureChannel {
        let name = product.lowercased()
        if name.hasPrefix("pmu tdie") { return .cpu }
        if name.hasPrefix("pmu tp"), name.hasSuffix("g") { return .gpu }
        if name.contains("gas gauge") && name.contains("battery") { return .battery }
        return .other
    }
}
