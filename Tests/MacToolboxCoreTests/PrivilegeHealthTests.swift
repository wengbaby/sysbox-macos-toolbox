import XCTest
@testable import MacToolboxCore

/// 管理员助手状态中心（验收 D.7）：签名形态判定用桩证明分支，不依赖真实构建环境。
final class PrivilegeHealthTests: XCTestCase {

    func testParseSigningProfileBranches() {
        // 本地 ad-hoc（SwiftPM 构建的真实输出形态）。
        let adHoc = """
        Executable=/Users/dev/.build/debug/MacToolboxApp
        Identifier=MacToolboxApp-55554944dbd2ffd9348b38a59916b51f593db3b8
        CodeDirectory v=20400 size=44815 flags=0x2(adhoc) hashes=1389+7 location=embedded
        Signature=adhoc
        TeamIdentifier=not set
        """
        XCTAssertEqual(PermissionService.parseSigningProfile(adHoc), .adHocLocal)

        // Developer ID（正式分发）。
        let developerID = """
        Signature size=4442
        Authority=Developer ID Application: Example Corp (ABCDE12345)
        Authority=Developer ID Certification Authority
        Authority=Apple Root CA
        TeamIdentifier=ABCDE12345
        """
        XCTAssertEqual(PermissionService.parseSigningProfile(developerID), .developerID)

        // Apple Development（Xcode 真机调试签名，同样具备 Team ID）。
        let appleDevelopment = "Authority=Apple Development: dev@example.com (ABCDE12345)\nTeamIdentifier=ABCDE12345"
        XCTAssertEqual(PermissionService.parseSigningProfile(appleDevelopment), .developerID)

        // 未签名 / 无法判定。
        XCTAssertEqual(PermissionService.parseSigningProfile("code object is not signed at all"), .unknown)
        XCTAssertEqual(PermissionService.parseSigningProfile(""), .unknown)
    }

    func testSigningProfileDegradesWhenCodesignUnavailable() async {
        let profile = await PermissionService.signingProfile(executor: ThrowingExecutor())
        XCTAssertEqual(profile, .unknown, "codesign 不可用时不阻塞状态页，降级为 unknown")
    }

    func testHelperModeIsDialogOnly() {
        let mode = HelperMode.dialogOnly(reason: "SwiftPM ad-hoc")
        XCTAssertEqual(mode.displayName, "系统授权对话框")
        XCTAssertEqual(AuthorizationMethod.systemAuthorizationDialog.displayName, "系统授权对话框")
    }

    func testAdHocReportFlagsPermissionResets() {
        let report = PrivilegeHealthReport(
            checkedAt: Date(),
            isAdminUser: true,
            signingProfile: .adHocLocal,
            locationStatus: .authorized,
            fullDiskAccess: .likelyGranted,
            helperMode: .dialogOnly(reason: "SwiftPM ad-hoc 本地签名"),
            authorizationMode: .systemAuthorizationDialog
        )
        XCTAssertTrue(report.resetsPermissionsOnRebuild, "ad-hoc 重编译会重置 TCC，界面须明示")
        XCTAssertEqual(report.authorizationMode, .systemAuthorizationDialog)

        let signed = PrivilegeHealthReport(
            checkedAt: Date(),
            isAdminUser: false,
            signingProfile: .developerID,
            locationStatus: .notDetermined,
            fullDiskAccess: .unknown,
            helperMode: .dialogOnly(reason: "v0.8 未打包特权助手"),
            authorizationMode: .systemAuthorizationDialog
        )
        XCTAssertFalse(signed.resetsPermissionsOnRebuild)
    }
}
