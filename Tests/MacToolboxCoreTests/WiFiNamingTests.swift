import XCTest
import CoreLocation
@testable import MacToolboxCore

/// AU-17：Wi-Fi 命名映射与失败降级文案（纯映射，不依赖硬件/网络/提权）。
final class WiFiNamingTests: XCTestCase {

    // MARK: 安全类型

    func testSecurityNameMapping() {
        XCTAssertEqual(WiFiNaming.securityName(raw: 0), "开放（无加密）")
        XCTAssertEqual(WiFiNaming.securityName(raw: 4), "WPA2 Personal")
        XCTAssertEqual(WiFiNaming.securityName(raw: 11), "WPA3 Personal")
        XCTAssertEqual(WiFiNaming.securityName(raw: 15), "OWE Transition")
        // 未知原始值必须显式标注，不得伪装成已知类型或「开放」。
        XCTAssertEqual(WiFiNaming.securityName(raw: 99), "安全类型 99")
    }

    // MARK: PHY 模式

    func testPHYNameMapping() {
        XCTAssertEqual(WiFiNaming.phyName(raw: 1), "802.11a")
        XCTAssertEqual(WiFiNaming.phyName(raw: 6), "802.11ax (Wi-Fi 6)")
        XCTAssertEqual(WiFiNaming.phyName(raw: 7), "802.11be (Wi-Fi 7)")
        XCTAssertEqual(WiFiNaming.phyName(raw: 0), "未知")
    }

    // MARK: 信道宽度

    func testChannelWidthMapping() {
        XCTAssertEqual(WiFiNaming.channelWidth(raw: 1), 20)
        XCTAssertEqual(WiFiNaming.channelWidth(raw: 2), 40)
        XCTAssertEqual(WiFiNaming.channelWidth(raw: 3), 80)
        XCTAssertEqual(WiFiNaming.channelWidth(raw: 4), 160)
        XCTAssertNil(WiFiNaming.channelWidth(raw: 0), "未上报宽度必须是 nil，不能冒充 20MHz")
    }

    // MARK: 频段（含按信道号回退）

    func testBandNamePreferenceAndFallback() {
        XCTAssertEqual(WiFiNaming.bandName(bandRaw: 1, channel: 1), "2.4 GHz")
        XCTAssertEqual(WiFiNaming.bandName(bandRaw: 2, channel: 44), "5 GHz")
        XCTAssertEqual(WiFiNaming.bandName(bandRaw: 3, channel: 37), "6 GHz")
        // bandRaw 不可用时按信道号推断。
        XCTAssertEqual(WiFiNaming.bandName(bandRaw: 0, channel: 11), "2.4 GHz")
        XCTAssertEqual(WiFiNaming.bandName(bandRaw: 0, channel: 149), "5 GHz")
        XCTAssertNil(WiFiNaming.bandName(bandRaw: 0, channel: 200))
    }
}

/// AU-17：定位授权映射与 CoreWLAN 错误降级文案。
@MainActor
final class WiFiServiceFailureBranchTests: XCTestCase {

    func testAuthorizationStatusMapping() {
        XCTAssertEqual(WiFiService.map(.notDetermined), .notDetermined)
        XCTAssertEqual(WiFiService.map(.restricted), .restricted)
        XCTAssertEqual(WiFiService.map(.denied), .denied)
        XCTAssertEqual(WiFiService.map(.authorizedAlways), .authorized)
    }

    func testCoreWLANErrorMessages() {
        let cases: [(Int32, String)] = [
            (-3903, "当前网络/硬件不支持该操作"),
            (-3904, "参数格式不合法"),
            (-3905, "关联超时（可能密码错误或信号过弱）"),
            (-3907, "安全能力不匹配"),
            (-3909, "关联被拒绝（密码错误或 AP 拒绝）"),
            (-3910, "认证算法不支持"),
            (-3912, "认证失败（密码可能错误）"),
            (-3920, "认证失败（密码可能错误或企业认证需要配置）"),
            (-3902, "未知错误")
        ]
        for (code, expected) in cases {
            let error = NSError(domain: "CWErrorDomain", code: Int(code))
            XCTAssertEqual(WiFiService.describe(error), expected, "code \(code)")
        }
    }

    func testUnknownErrorFallsBackToLocalizedDescription() {
        let error = NSError(domain: "SomeOtherDomain", code: 42, userInfo: [NSLocalizedDescriptionKey: "底层错误"])
        XCTAssertEqual(WiFiService.describe(error), "底层错误")
    }

}
