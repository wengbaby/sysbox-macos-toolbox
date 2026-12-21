import Foundation
import CoreWLAN
import CoreLocation
import AppKit

public enum WiFiNaming {
    public static func securityName(raw: Int) -> String {
        switch raw {
        case 0: return "开放（无加密）"
        case 1: return "WEP"
        case 2: return "WPA Personal"
        case 3: return "WPA/WPA2 Personal"
        case 4: return "WPA2 Personal"
        case 5: return "Personal"
        case 6: return "Dynamic WEP"
        case 7: return "WPA Enterprise"
        case 8: return "WPA/WPA2 Enterprise"
        case 9: return "WPA2 Enterprise"
        case 10: return "Enterprise"
        case 11: return "WPA3 Personal"
        case 12: return "WPA3 Enterprise"
        case 13: return "WPA3 Transition"
        case 14: return "OWE"
        case 15: return "OWE Transition"
        default: return "安全类型 \(raw)"
        }
    }

    public static func phyName(raw: Int) -> String {
        switch raw {
        case 1: return "802.11a"
        case 2: return "802.11b"
        case 3: return "802.11g"
        case 4: return "802.11n (Wi-Fi 4)"
        case 5: return "802.11ac (Wi-Fi 5)"
        case 6: return "802.11ax (Wi-Fi 6)"
        case 7: return "802.11be (Wi-Fi 7)"
        default: return "未知"
        }
    }

    public static func channelWidth(raw: Int) -> Int? {
        switch raw {
        case 1: return 20
        case 2: return 40
        case 3: return 80
        case 4: return 160
        default: return nil
        }
    }

    public static func bandName(bandRaw: Int, channel: Int) -> String? {
        switch bandRaw {
        case 1: return "2.4 GHz"
        case 2: return "5 GHz"
        case 3: return "6 GHz"
        default:
            // 回退：按信道号推断
            if channel >= 1 && channel <= 14 { return "2.4 GHz" }
            if channel >= 32 && channel <= 177 { return "5 GHz" }
            return nil
        }
    }

    /// 扫描网络的安全类型：按强度优先选择 supportsSecurity 为真的类型。
    public static func securityName(for network: CWNetwork) -> String {
        let preference: [Int] = [15, 14, 13, 12, 11, 10, 9, 8, 7, 6, 5, 4, 3, 2, 1, 0]
        for raw in preference {
            guard let security = CWSecurity(rawValue: raw), network.supportsSecurity(security) else { continue }
            if raw == 0 { return securityName(raw: 0) }
            return securityName(raw: raw)
        }
        return "未知"
    }

    public static func isSecure(network: CWNetwork) -> Bool {
        if let none = CWSecurity(rawValue: 0), network.supportsSecurity(none) {
            // 同时支持开放与加密时，以不可用开放判断；若仅支持 none 则开放。
            let others = [1, 2, 4, 6, 7, 11, 13, 14].contains { raw in
                if let s = CWSecurity(rawValue: raw) { return network.supportsSecurity(s) }
                return false
            }
            return others
        }
        return true
    }
}

/// CoreWLAN 封装：读取当前连接、扫描周边网络、加入/断开/开关电源。
/// macOS 14+ 未授予定位权限时 SSID/BSSID 被系统隐藏：保留 RSSI/信道/速率等指标并给出可操作说明。
///
/// 线程模型：CoreWLAN 的 `associate` / `setPower` / `disassociate` 是阻塞 IPC（密码错误或 AP 无响应时
/// 可阻塞数秒到十余秒），绝不可以在 `@MainActor` 上同步执行（会冻结整个窗口）。
/// 它们统一通过 `CoreWLANSession` 的单条后台串行队列执行：既不占用主线程，也不会并发访问 `CWInterface`
/// （CoreWLAN 的接口对象不是线程安全的）。UI 侧调用方（`ToolboxStore.joinWiFi` 等）已经是 `async`，无需改动。
@MainActor
public final class WiFiService: NSObject, ObservableObject, CLLocationManagerDelegate {
    private let locationManager = CLLocationManager()
    private var didRequestAuthorization = false
    /// 定位授权缓存：`CLLocationManager.authorizationStatus` 也是同步 XPC（实测主线程 ~109ms），
    /// 只在 init 与 delegate 回调时刷新；读取路径不再触发 XPC。
    private var cachedAuthorization: LocationAuthorizationState = .unknown

    public override init() {
        self.hardware = CoreWLANHardware.shared
        super.init()
        configureLocationManager()
        cachedAuthorization = Self.map(locationManager.authorizationStatus)
    }

    /// 测试接缝（AU2-05）：注入最小硬件实现与定位授权态，不触碰真实网卡。
    init(hardware: any WiFiHardwareProviding, authorization: LocationAuthorizationState = .notDetermined) {
        self.hardware = hardware
        super.init()
        configureLocationManager()
        cachedAuthorization = authorization
    }

    private func configureLocationManager() {
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyThreeKilometers
    }

    public var authorizationStatus: LocationAuthorizationState { cachedAuthorization }

    nonisolated public static func map(_ status: CLAuthorizationStatus) -> LocationAuthorizationState {
        switch status {
        case .notDetermined: return .notDetermined
        case .restricted: return .restricted
        case .denied: return .denied
        case .authorizedAlways, .authorized: return .authorized
        @unknown default: return .unknown
        }
    }

    /// 仅在进入 Wi-Fi 模块、用户触发时调用（延迟申请定位）。
    public func requestLocationAuthorization() {
        guard cachedAuthorization == .notDetermined, !didRequestAuthorization else { return }
        didRequestAuthorization = true
        locationManager.requestWhenInUseAuthorization()
    }

    public func openLocationSettings() {
        if let url = SystemSettingsPane.locationServices.url {
            NSWorkspace.shared.open(url)
        }
    }

    nonisolated public func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = Self.map(manager.authorizationStatus)
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.cachedAuthorization = status
            self.objectWillChange.send()
        }
    }

    nonisolated private static let noHardwareMessage = "未检测到活跃 Wi-Fi 接口（可能无 Wi-Fi 硬件或接口已停用）"
    nonisolated private static let redactedMessage = "未授予定位权限：SSID/BSSID 已被系统隐藏（RSSI、信道、速率等指标仍可读）。前往 系统设置 → 隐私与安全性 → 定位服务 授权后恢复显示。"
    nonisolated private static let deniedMessage = "定位服务被拒绝：SSID/BSSID 已被系统隐藏（RSSI、信道、速率等指标仍可读）。请在 系统设置 → 隐私与安全性 → 定位服务 中为 SysBox 开启定位。"
    nonisolated private static let restrictedMessage = "定位服务受系统限制（可能由屏幕使用时间或 MDM 策略管控），SSID/BSSID 不可读。"

    /// CoreWLAN 硬件会话：所有阻塞调用排在同一条串行队列上，避免并发访问 `CWInterface`。
    private let hardware: any WiFiHardwareProviding

    /// 读取当前 Wi-Fi 状态（不主动扫描）。Power off 或无硬件时给出明确说明。
    /// CoreWLAN 属性调用是同步 XPC（本机实测单次 refresh 可阻塞主线程 140–570ms），
    /// 因此整段读取放进 `CoreWLANSession` 的串行后台队列；主线程只等 `await`。
    public func readCurrent(previous: WiFiSnapshot? = nil) async -> WiFiSnapshot {
        let auth = authorizationStatus
        do {
            let state = try await hardware.state()
            return Self.snapshot(from: state, previous: previous, auth: auth)
        } catch {
            var snapshot = previous ?? WiFiSnapshot()
            snapshot.locationAuthorization = auth
            snapshot.isScanning = false
            snapshot.isAvailable = false
            snapshot.current = nil
            snapshot.networks = []
            snapshot.message = Self.noHardwareMessage
            return snapshot
        }
    }

    /// 纯映射（非 MainActor）：只吃硬件读数，不触碰位置授权等主线程状态。
    nonisolated static func snapshot(from state: WiFiHardwareState,
                                     previous: WiFiSnapshot?,
                                     auth: LocationAuthorizationState) -> WiFiSnapshot {
        var snapshot = previous ?? WiFiSnapshot()
        snapshot.locationAuthorization = auth
        snapshot.isScanning = false
        snapshot.isAvailable = true
        if !state.powerOn {
            snapshot.current = WiFiCurrentInfo(interfaceName: state.interfaceName ?? "en0", powerOn: false, isAssociated: false, note: "Wi-Fi 电源已关闭")
            snapshot.networks = []
            snapshot.message = "Wi-Fi 已关闭，可在此重新开启"
            return snapshot
        }
        let rawSSID = state.ssid
        let rawBSSID = state.bssid
        let rssiValue = state.rssi
        let noiseValue = state.noise
        let txRate = state.transmitRate
        let isAssociated = rawSSID != nil || rawBSSID != nil || (rssiValue < 0 && rssiValue > -120)
        let channelNumber = state.channelNumber
        let band = channelNumber.flatMap { WiFiNaming.bandName(bandRaw: state.channelBandRaw, channel: $0) }
        let width = WiFiNaming.channelWidth(raw: state.channelWidthRaw)
        let rssi: Int? = rssiValue < 0 ? rssiValue : nil
        let noise: Int? = noiseValue < 0 ? noiseValue : nil
        let ssidRedacted = isAssociated && rawSSID == nil
        var note: String?
        if ssidRedacted {
            switch auth {
            case .denied: note = Self.deniedMessage
            case .restricted: note = Self.restrictedMessage
            default: note = Self.redactedMessage
            }
        } else if !isAssociated {
            note = "当前未关联任何 Wi-Fi 网络"
        }
        let current = WiFiCurrentInfo(
            interfaceName: state.interfaceName ?? "en0",
            powerOn: true,
            isAssociated: isAssociated,
            ssid: rawSSID,
            bssid: rawBSSID,
            ssidRedacted: ssidRedacted,
            rssi: rssi,
            noise: noise,
            channel: channelNumber,
            channelWidthMHz: width,
            band: band,
            transmitRateMbps: isAssociated ? txRate : nil,
            phyMode: WiFiNaming.phyName(raw: state.phyModeRaw),
            security: WiFiNaming.securityName(raw: state.securityRaw),
            countryCode: state.countryCode,
            hardwareAddress: state.hardwareAddress,
            note: note
        )
        snapshot.current = current
        if let note {
            snapshot.message = note
        }
        return snapshot
    }

    /// 主动扫描周边网络。未授权定位时仍返回扫描结果（SSID 为 nil）并标注信息受限。
    public func scan(previous: WiFiSnapshot? = nil) async -> WiFiSnapshot {
        var snapshot = await readCurrent(previous: previous)
        guard snapshot.isAvailable else { return snapshot }
        snapshot.isScanning = true
        let result: Result<[WiFiNetwork], Error> = await {
            do {
                return .success(try await hardware.scan())
            } catch {
                return .failure(error)
            }
        }()
        snapshot.isScanning = false
        switch result {
        case .success(let items):
            var sorted = items
            sorted.sort { ($0.ssid ?? "\u{10FFFF}") < ($1.ssid ?? "\u{10FFFF}") || ($0.ssid == $1.ssid && $0.rssi > $1.rssi) }
            snapshot.networks = sorted
            snapshot.lastScanAt = Date()
            if sorted.isEmpty {
                snapshot.message = "扫描未发现周边网络"
            } else if sorted.allSatisfy({ $0.ssid == nil }) {
                snapshot.message = (snapshot.current?.ssidRedacted == true ? Self.redactedMessage : Self.noHardwareMessage) + " 当前扫描结果中的 SSID 均为空。"
            } else if snapshot.current?.ssidRedacted == true {
                snapshot.message = Self.redactedMessage
            }
        case .failure(let error):
            snapshot.networks = []
            snapshot.lastScanAt = Date()
            snapshot.message = "扫描失败：\(Self.describe(error))"
        }
        return snapshot
    }

    // MARK: 操作

    public func join(network: WiFiNetwork, password: String?) async -> ActionResult {
        let auth = authorizationStatus
        if auth == .denied || auth == .restricted {
            return .failure("定位服务不可用，系统不允许识别/加入该 Wi-Fi 网络", detail: "请在系统设置 → 隐私与安全性 → 定位服务 中授权后重试。")
        }
        guard network.ssid != nil else {
            return .failure("该网络 SSID 被系统隐藏，请先授予定位权限并重新扫描")
        }
        if network.isSecure && (password ?? "").isEmpty {
            return .failure("该网络需要密码")
        }
        do {
            try await hardware.associate(ssid: network.ssid, bssid: network.bssid, password: password)
            return .ok("已请求加入 Wi-Fi「\(network.ssid ?? "")」", detail: "连接建立可能需要数秒；密码仅通过 CoreWLAN 会话传递，不落盘。")
        } catch WiFiHardwareError.noInterface {
            return .failure("未检测到活跃 Wi-Fi 接口")
        } catch {
            return .failure("加入 Wi-Fi 失败：\(Self.describe(error))", detail: "请核对密码，或改用系统 Wi-Fi 菜单加入。")
        }
    }

    public func disconnect() async -> ActionResult {
        do {
            try await hardware.disassociate()
        } catch WiFiHardwareError.noInterface {
            return .failure("未检测到活跃 Wi-Fi 接口")
        } catch WiFiHardwareError.powerOff {
            return .failure("Wi-Fi 已关闭")
        } catch {
            return .failure("断开 Wi-Fi 失败：\(Self.describe(error))")
        }
        return .ok("已请求断开当前 Wi-Fi 连接")
    }

    public func setPower(_ on: Bool) async -> ActionResult {
        do {
            try await hardware.setPower(on)
            return .ok(on ? "已开启 Wi-Fi" : "已关闭 Wi-Fi")
        } catch WiFiHardwareError.noInterface {
            return .failure("未检测到活跃 Wi-Fi 接口")
        } catch {
            return .failure("\(on ? "开启" : "关闭") Wi-Fi 失败：\(Self.describe(error))", detail: "可尝试在系统设置 → Wi-Fi 中切换，或在支持的情况下授予管理员权限。")
        }
    }

    public static func describe(_ error: Error) -> String {
        let ns = error as NSError
        if ns.domain == "CWErrorDomain" || ns.domain.contains("CW") {
            switch ns.code {
            case -3903: return "当前网络/硬件不支持该操作"
            case -3904: return "参数格式不合法"
            case -3905: return "关联超时（可能密码错误或信号过弱）"
            case -3907: return "安全能力不匹配"
            case -3909: return "关联被拒绝（密码错误或 AP 拒绝）"
            case -3910: return "认证算法不支持"
            case -3912: return "认证失败（密码可能错误）"
            case -3920: return "认证失败（密码可能错误或企业认证需要配置）"
            case -3902: return "未知错误"
            default: return "\(ns.localizedDescription)（\(ns.code)）"
            }
        }
        return ns.localizedDescription
    }
}

// MARK: - 最小硬件接缝（AU2-05）

/// `WiFiService` 真正用到的硬件能力：生产实现走 CoreWLAN，测试注入假实现（不触碰真实网卡、不真实连网）。
protocol WiFiHardwareProviding: Sendable {
    func state() async throws -> WiFiHardwareState
    func scan() async throws -> [WiFiNetwork]
    func associate(ssid: String?, bssid: String?, password: String?) async throws
    func disassociate() async throws
    func setPower(_ on: Bool) async throws
}

/// 一次硬件读取的最小结果：把 `CWInterface` 的字段摘出来，避免把 CoreWLAN 类型泄进接缝。
struct WiFiHardwareState: Sendable, Equatable {
    var interfaceName: String?
    var powerOn: Bool
    var ssid: String?
    var bssid: String?
    var rssi: Int
    var noise: Int
    var transmitRate: Double
    var channelNumber: Int?
    var channelBandRaw: Int
    var channelWidthRaw: Int
    var phyModeRaw: Int
    var securityRaw: Int
    var countryCode: String?
    var hardwareAddress: String?

    init(
        interfaceName: String? = "en0",
        powerOn: Bool = true,
        ssid: String? = nil,
        bssid: String? = nil,
        rssi: Int = 0,
        noise: Int = 0,
        transmitRate: Double = 0,
        channelNumber: Int? = nil,
        channelBandRaw: Int = 0,
        channelWidthRaw: Int = 0,
        phyModeRaw: Int = 0,
        securityRaw: Int = 0,
        countryCode: String? = nil,
        hardwareAddress: String? = nil
    ) {
        self.interfaceName = interfaceName
        self.powerOn = powerOn
        self.ssid = ssid
        self.bssid = bssid
        self.rssi = rssi
        self.noise = noise
        self.transmitRate = transmitRate
        self.channelNumber = channelNumber
        self.channelBandRaw = channelBandRaw
        self.channelWidthRaw = channelWidthRaw
        self.phyModeRaw = phyModeRaw
        self.securityRaw = securityRaw
        self.countryCode = countryCode
        self.hardwareAddress = hardwareAddress
    }
}

enum WiFiHardwareError: LocalizedError {
    case noInterface
    case powerOff
    case networkNotFound

    var errorDescription: String? {
        switch self {
        case .noInterface: return "未检测到活跃 Wi-Fi 接口（可能无 Wi-Fi 硬件或接口已停用）"
        case .powerOff: return "Wi-Fi 已关闭"
        case .networkNotFound: return "目标网络已不在扫描结果中，请重新扫描"
        }
    }
}

/// CoreWLAN 生产实现：所有阻塞调用排在同一条后台串行队列上
/// （每个 CoreWLAN 会话都重新获取 `CWInterface`，队列同时充当互斥锁）。
final class CoreWLANHardware: WiFiHardwareProviding, @unchecked Sendable {
    static let shared = CoreWLANHardware()

    private let queue = DispatchQueue(label: "com.sysbox.corewlan.serial", qos: .userInitiated)

    private func perform<T: Sendable>(_ work: @escaping @Sendable (CWInterface) throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                do {
                    guard let iface = CWWiFiClient.shared().interface() else {
                        throw WiFiHardwareError.noInterface
                    }
                    continuation.resume(returning: try work(iface))
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    func state() async throws -> WiFiHardwareState {
        try await perform { iface in
            let channel = iface.wlanChannel()
            return WiFiHardwareState(
                interfaceName: iface.interfaceName,
                powerOn: iface.powerOn(),
                ssid: iface.ssid(),
                bssid: iface.bssid(),
                rssi: iface.rssiValue(),
                noise: iface.noiseMeasurement(),
                transmitRate: iface.transmitRate(),
                channelNumber: channel?.channelNumber,
                channelBandRaw: channel?.channelBand.rawValue ?? 0,
                channelWidthRaw: channel?.channelWidth.rawValue ?? 0,
                phyModeRaw: iface.activePHYMode().rawValue,
                securityRaw: iface.security().rawValue,
                countryCode: iface.countryCode(),
                hardwareAddress: iface.hardwareAddress()
            )
        }
    }

    func scan() async throws -> [WiFiNetwork] {
        try await perform { iface in
            guard iface.powerOn() else { throw WiFiHardwareError.powerOff }
            let set = try iface.scanForNetworks(withSSID: nil)
            return set.enumerated().map { Self.makeWiFiNetwork($0.element, index: $0.offset) }
        }
    }

    private nonisolated static func makeWiFiNetwork(_ net: CWNetwork, index: Int) -> WiFiNetwork {
        let ssid = net.ssid
        let bssid = net.bssid
        let id = bssid ?? ssid ?? "hidden-\(index)-\(net.rssiValue)-\(net.wlanChannel?.channelNumber ?? 0)"
        let channel = net.wlanChannel
        let noiseValue = net.noiseMeasurement
        return WiFiNetwork(
            id: id, ssid: ssid, bssid: bssid, rssi: net.rssiValue,
            noise: noiseValue < 0 ? noiseValue : nil,
            channel: channel?.channelNumber,
            channelWidthMHz: channel.flatMap { WiFiNaming.channelWidth(raw: $0.channelWidth.rawValue) },
            band: channel.flatMap { WiFiNaming.bandName(bandRaw: $0.channelBand.rawValue, channel: $0.channelNumber) },
            isSecure: WiFiNaming.isSecure(network: net),
            security: WiFiNaming.securityName(for: net), phyMode: nil
        )
    }

    func associate(ssid: String?, bssid: String?, password: String?) async throws {
        try await perform { iface in
            guard iface.powerOn() else { throw WiFiHardwareError.powerOff }
            let set = try iface.scanForNetworks(withSSID: nil)
            guard let target = set.first(where: { candidate in
                if let bssid, !bssid.isEmpty { return candidate.bssid == bssid }
                return candidate.ssid == ssid
            }) else { throw WiFiHardwareError.networkNotFound }
            try iface.associate(to: target, password: password)
        }
    }

    func disassociate() async throws {
        try await perform { iface in
            guard iface.powerOn() else { throw WiFiHardwareError.powerOff }
            iface.disassociate()
        }
    }

    func setPower(_ on: Bool) async throws {
        try await perform { iface in
            try iface.setPower(on)
        }
    }
}
