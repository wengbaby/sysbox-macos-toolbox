import XCTest
@testable import MacToolboxCore

// MARK: - AU2-05：WiFiService 非 Demo 行为（注入最小硬件，不真实连网）

/// 可编排的最小硬件实现：记录调用、按脚本返回读数/扫描结果/错误。
final class FakeWiFiHardware: WiFiHardwareProviding, @unchecked Sendable {
    enum Script {
        case ok
        case failure(Error)
    }

    private let lock = NSLock()
    private var _stateScript: Script
    private var _scanScript: Script
    private var _scanNetworks: [WiFiNetwork]
    private var _associateCalls: [(ssid: String?, bssid: String?, password: String?)] = []
    private var _disassociateCalls = 0
    private var _setPowerCalls: [Bool] = []
    private var _scanCalls = 0

    var associateScript: Script = .ok
    var setPowerScript: Script = .ok

    init(state: Script = .ok,
         stateValue: WiFiHardwareState = WiFiHardwareState(),
         scan: Script = .ok,
         networks: [WiFiNetwork] = []) {
        self._stateScript = state
        self._stateValue = stateValue
        self._scanScript = scan
        self._scanNetworks = networks
    }

    private var _stateValue: WiFiHardwareState

    var associateCalls: [(ssid: String?, bssid: String?, password: String?)] { lock.withLock { _associateCalls } }
    var disassociateCalls: Int { lock.withLock { _disassociateCalls } }
    var setPowerCalls: [Bool] { lock.withLock { _setPowerCalls } }
    var scanCalls: Int { lock.withLock { _scanCalls } }

    func state() async throws -> WiFiHardwareState {
        switch lock.withLock({ _stateScript }) {
        case .ok: return lock.withLock { _stateValue }
        case .failure(let error): throw error
        }
    }

    func scan() async throws -> [WiFiNetwork] {
        let (script, networks) = lock.withLock { () -> (Script, [WiFiNetwork]) in
            _scanCalls += 1
            return (_scanScript, _scanNetworks)
        }
        switch script {
        case .ok: return networks
        case .failure(let error): throw error
        }
    }

    func associate(ssid: String?, bssid: String?, password: String?) async throws {
        let script = lock.withLock { () -> Script in
            _associateCalls.append((ssid, bssid, password))
            return associateScript
        }
        switch script {
        case .ok: return
        case .failure(let error): throw error
        }
    }

    func disassociate() async throws {
        lock.withLock { _disassociateCalls += 1 }
    }

    func setPower(_ on: Bool) async throws {
        let script = lock.withLock { () -> Script in
            _setPowerCalls.append(on)
            return setPowerScript
        }
        if case .failure(let error) = script { throw error }
    }
}

private func network(_ ssid: String?, _ rssi: Int, secure: Bool = true, bssid: String? = nil) -> WiFiNetwork {
    WiFiNetwork(id: bssid ?? ssid ?? "hidden-\(rssi)", ssid: ssid, bssid: bssid, rssi: rssi, isSecure: secure, security: secure ? "WPA2 Personal" : "开放（无加密）")
}

@MainActor
final class WiFiServiceBehaviorTests: XCTestCase {

    private func service(_ hardware: FakeWiFiHardware,
                         auth: LocationAuthorizationState = .authorized) -> WiFiService {
        WiFiService(hardware: hardware, authorization: auth)
    }

    // MARK: 无接口 / 电源关闭

    func testNoInterfaceYieldsUnavailableSnapshot() async {
        let hardware = FakeWiFiHardware(state: .failure(WiFiHardwareError.noInterface))
        let snapshot = await service(hardware).readCurrent()

        XCTAssertFalse(snapshot.isAvailable, "无接口必须标记不可用")
        XCTAssertNil(snapshot.current)
        XCTAssertTrue(snapshot.networks.isEmpty)
        XCTAssertEqual(snapshot.message, "未检测到活跃 Wi-Fi 接口（可能无 Wi-Fi 硬件或接口已停用）")
        XCTAssertEqual(snapshot.locationAuthorization, .authorized)
    }

    func testPowerOffSnapshotKeepsInterfaceButNoAssociation() async {
        let hardware = FakeWiFiHardware(stateValue: WiFiHardwareState(interfaceName: "en1", powerOn: false))
        let snapshot = await service(hardware).readCurrent()

        XCTAssertTrue(snapshot.isAvailable, "有接口只是关电源 → 仍可用（可在此开启）")
        XCTAssertEqual(snapshot.current?.powerOn, false)
        XCTAssertEqual(snapshot.current?.isAssociated, false)
        XCTAssertEqual(snapshot.current?.interfaceName, "en1")
        XCTAssertEqual(snapshot.message, "Wi-Fi 已关闭，可在此重新开启")
        XCTAssertEqual(snapshot.current?.note, "Wi-Fi 电源已关闭")
    }

    // MARK: 定位受限 → SSID 被系统隐藏

    func testRedactedSSIDMessageFollowsAuthorization() async {
        // 已关联（rssi 有效）但 ssid/bssid 为 nil = macOS 14+ 定位脱敏，而不是「未连接」。
        let hardware = FakeWiFiHardware(stateValue: WiFiHardwareState(ssid: nil, bssid: nil, rssi: -55, noise: -90, channelNumber: 36, channelBandRaw: 2, channelWidthRaw: 3))

        let notDetermined = await service(hardware, auth: .notDetermined).readCurrent()
        XCTAssertEqual(notDetermined.current?.ssidRedacted, true)
        XCTAssertEqual(notDetermined.current?.isAssociated, true, "RSSI 有效即视为已关联，不能误判为未连接")
        XCTAssertEqual(notDetermined.current?.rssi, -55)
        XCTAssertEqual(notDetermined.current?.band, "5 GHz")
        XCTAssertTrue(notDetermined.current?.note?.contains("未授予定位权限") ?? false, notDetermined.current?.note ?? "")

        let denied = await service(hardware, auth: .denied).readCurrent()
        XCTAssertTrue(denied.current?.note?.contains("定位服务被拒绝") ?? false, denied.current?.note ?? "")

        let restricted = await service(hardware, auth: .restricted).readCurrent()
        XCTAssertTrue(restricted.current?.note?.contains("受系统限制") ?? false, restricted.current?.note ?? "")
        XCTAssertEqual(restricted.message, restricted.current?.note, "受限说明同时进 message 供 UI 直接展示")
    }

    func testAssociatedWithSSIDIsNotRedacted() async {
        let hardware = FakeWiFiHardware(stateValue: WiFiHardwareState(ssid: "HomeNet", bssid: "aa:bb:cc:dd:ee:ff", rssi: -48, noise: -92, transmitRate: 866, channelNumber: 44, channelBandRaw: 2, channelWidthRaw: 3, phyModeRaw: 6, securityRaw: 4, countryCode: "CN", hardwareAddress: "11:22:33:44:55:66"))
        let snapshot = await service(hardware).readCurrent()
        let current = snapshot.current

        XCTAssertEqual(current?.ssid, "HomeNet")
        XCTAssertEqual(current?.ssidRedacted, false)
        XCTAssertNil(current?.note)
        XCTAssertEqual(current?.snr, 44)
        XCTAssertEqual(current?.channelWidthMHz, 80)
        XCTAssertEqual(current?.phyMode, "802.11ax (Wi-Fi 6)")
        XCTAssertEqual(current?.security, "WPA2 Personal")
        XCTAssertEqual(current?.transmitRateMbps, 866)
        XCTAssertEqual(current?.qualityLabel, "极佳")
    }

    // MARK: 扫描排序

    func testScanSortsBySSIDThenSignalDescending() async {
        let hardware = FakeWiFiHardware(
            scan: .ok,
            networks: [
                network("Beta", -70),
                network("Alpha", -60),
                network(nil, -30),
                network("Alpha", -40)
            ]
        )
        let snapshot = await service(hardware).scan()

        XCTAssertEqual(snapshot.networks.map(\.ssid), ["Alpha", "Alpha", "Beta", nil], "按 SSID 升序，同名按信号由强到弱，隐藏 SSID 排最后")
        XCTAssertEqual(snapshot.networks.map(\.rssi), [-40, -60, -70, -30])
        XCTAssertFalse(snapshot.isScanning)
        XCTAssertNotNil(snapshot.lastScanAt)
        XCTAssertEqual(hardware.scanCalls, 1)
    }

    func testScanWithAllHiddenSSIDsExplainsRedaction() async {
        let hardware = FakeWiFiHardware(
            stateValue: WiFiHardwareState(ssid: nil, bssid: nil, rssi: -60),
            scan: .ok,
            networks: [network(nil, -60), network(nil, -70)]
        )
        let snapshot = await service(hardware, auth: .notDetermined).scan()
        XCTAssertEqual(snapshot.networks.count, 2)
        XCTAssertTrue(snapshot.message?.contains("SSID 均为空") ?? false, snapshot.message ?? "")
    }

    func testScanFailureIsReportedAndClearsList() async {
        let hardware = FakeWiFiHardware(
            stateValue: WiFiHardwareState(ssid: "Home", bssid: "aa", rssi: -50),
            scan: .failure(WiFiHardwareError.powerOff)
        )
        var previous = WiFiSnapshot(isAvailable: true)
        previous.networks = [network("Stale", -80)]
        let snapshot = await service(hardware).scan(previous: previous)

        XCTAssertTrue(snapshot.networks.isEmpty, "扫描失败不得留下上一次的陈旧列表")
        XCTAssertTrue(snapshot.message?.contains("扫描失败：Wi-Fi 已关闭") ?? false, snapshot.message ?? "")
        XCTAssertFalse(snapshot.isScanning)
    }

    func testScanIsSkippedWhenNoInterface() async {
        let hardware = FakeWiFiHardware(state: .failure(WiFiHardwareError.noInterface))
        let snapshot = await service(hardware).scan()
        XCTAssertFalse(snapshot.isAvailable)
        XCTAssertEqual(hardware.scanCalls, 0, "无接口时不得尝试扫描")
    }

    // MARK: join 失败错误码映射（不真实连网）

    func testJoinMapsCWErrorCodes() async {
        let cases: [(code: Int, text: String)] = [
            (-3905, "关联超时"),
            (-3909, "关联被拒绝"),
            (-3912, "认证失败"),
            (-3907, "安全能力不匹配"),
            (-3920, "企业认证需要配置")
        ]
        for item in cases {
            let hardware = FakeWiFiHardware()
            hardware.associateScript = .failure(NSError(domain: "CWErrorDomain", code: item.code))
            let action = await service(hardware).join(network: network("HomeNet", -50), password: "secret")

            XCTAssertFalse(action.success, "\(item.code) 必须失败")
            XCTAssertTrue(action.message.contains(item.text), "\(item.code) 应映射为「\(item.text)」，实际：\(action.message)")
            XCTAssertNotNil(action.detail)
            XCTAssertEqual(hardware.associateCalls.count, 1)
        }
    }

    func testJoinRejectsBeforeTouchingHardware() async {
        // 定位被拒：系统不允许识别/加入网络 → 不发 associate。
        let deniedHardware = FakeWiFiHardware()
        let denied = await service(deniedHardware, auth: .denied).join(network: network("HomeNet", -50), password: "x")
        XCTAssertFalse(denied.success)
        XCTAssertTrue(denied.message.contains("定位服务不可用"), denied.message)
        XCTAssertTrue(deniedHardware.associateCalls.isEmpty)

        // SSID 被隐藏 → 先提示授权重新扫描。
        let hiddenHardware = FakeWiFiHardware()
        let hidden = await service(hiddenHardware).join(network: network(nil, -50), password: "x")
        XCTAssertFalse(hidden.success)
        XCTAssertTrue(hidden.message.contains("SSID 被系统隐藏"), hidden.message)
        XCTAssertTrue(hiddenHardware.associateCalls.isEmpty)

        // 加密网络缺密码 → 本地拦截。
        let noPasswordHardware = FakeWiFiHardware()
        let noPassword = await service(noPasswordHardware).join(network: network("HomeNet", -50, secure: true), password: "")
        XCTAssertFalse(noPassword.success)
        XCTAssertEqual(noPassword.message, "该网络需要密码")
        XCTAssertTrue(noPasswordHardware.associateCalls.isEmpty)
    }

    func testJoinSuccessPassesSSIDBSSIDAndPasswordOnce() async {
        let hardware = FakeWiFiHardware()
        let target = network("HomeNet", -50, bssid: "aa:bb:cc:dd:ee:ff")
        let action = await service(hardware).join(network: target, password: "secret")

        XCTAssertTrue(action.success)
        XCTAssertTrue(action.message.contains("HomeNet"))
        XCTAssertEqual(hardware.associateCalls.count, 1)
        XCTAssertEqual(hardware.associateCalls.first?.ssid, "HomeNet")
        XCTAssertEqual(hardware.associateCalls.first?.bssid, "aa:bb:cc:dd:ee:ff")
        XCTAssertEqual(hardware.associateCalls.first?.password, "secret")
    }

    func testJoinNoInterfaceIsReportedSeparately() async {
        let hardware = FakeWiFiHardware()
        hardware.associateScript = .failure(WiFiHardwareError.noInterface)
        let action = await service(hardware).join(network: network("HomeNet", -50, secure: false), password: nil)
        XCTAssertFalse(action.success)
        XCTAssertEqual(action.message, "未检测到活跃 Wi-Fi 接口")
    }

    // MARK: 电源 / 断开

    func testSetPowerAndDisconnectSurfaceHardwareErrors() async {
        let okHardware = FakeWiFiHardware()
        let off = await service(okHardware).setPower(false)
        XCTAssertTrue(off.success)
        XCTAssertEqual(off.message, "已关闭 Wi-Fi")
        XCTAssertEqual(okHardware.setPowerCalls, [false])

        let noInterface = FakeWiFiHardware()
        noInterface.setPowerScript = .failure(WiFiHardwareError.noInterface)
        let power = await service(noInterface).setPower(true)
        XCTAssertFalse(power.success)
        XCTAssertEqual(power.message, "未检测到活跃 Wi-Fi 接口")

        let disconnected = await service(FakeWiFiHardware()).disconnect()
        XCTAssertTrue(disconnected.success)
    }
}
