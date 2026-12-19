import Foundation
import Darwin
import CoreLocation
import AppKit

/// 权限状态探测（管理员身份 / 完全磁盘访问估算 / 定位授权）。
public enum PermissionService {

    public static func isAdminUser() -> Bool {
        if getuid() == 0 { return true }
        guard let adminEntry = getgrnam("admin") else { return false }
        let adminGID = adminEntry.pointee.gr_gid
        if let pw = getpwuid(getuid()), pw.pointee.pw_gid == adminGID { return true }
        // 先问内核需要多少附加组，再按需分配：固定 32 个缓冲区在 AD/域账户（附加组更多）上
        // 会让 getgroups 返回 -1(EINVAL)，把管理员误判为标准账户。
        let needed = getgroups(0, nil)
        guard needed > 0 else { return false }
        var groups = [gid_t](repeating: 0, count: Int(needed))
        let count = getgroups(needed, &groups)
        guard count > 0 else { return false }
        return groups.prefix(Int(count)).contains(adminGID)
    }

    /// 通过探测受 TCC 保护路径估算完全磁盘访问状态（accurate 状态由系统决定，这里标注为「探测」）。
    public static func fullDiskAccessState() -> FullDiskAccessState {
        let home = NSHomeDirectory()
        let candidates = [
            home + "/Library/Safari",
            home + "/Library/Mail",
            home + "/Library/Messages",
            home + "/Library/Application Support/com.apple.TCC/TCC.db"
        ]
        var existingCount = 0
        var deniedCount = 0
        for path in candidates {
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) else { continue }
            existingCount += 1
            if isDirectory.boolValue {
                if (try? FileManager.default.contentsOfDirectory(atPath: path)) != nil {
                    return .likelyGranted
                }
                deniedCount += 1
            } else {
                if let handle = FileHandle(forReadingAtPath: path) {
                    try? handle.close()
                    return .likelyGranted
                }
                deniedCount += 1
            }
        }
        if existingCount == 0 { return .unknown }
        return deniedCount > 0 ? .likelyDenied : .unknown
    }

    @MainActor
    public static func snapshot(locationAuthorization: LocationAuthorizationState) -> PermissionSnapshot {
        PermissionSnapshot(
            isAdminUser: isAdminUser(),
            adminHelperStatus: "系统授权对话框模式 · 未部署持久化 Helper",
            locationAuthorization: locationAuthorization,
            fullDiskAccess: fullDiskAccessState(),
            updatedAt: Date()
        )
    }

    // MARK: - 管理员助手状态中心（只读自检）

    /// 当前可执行文件路径（`codesign` 的检查目标）。
    public static var runningExecutableURL: URL? {
        Bundle.main.executableURL ?? URL(fileURLWithPath: CommandLine.arguments.first ?? "")
    }

    /// 纯函数：从 `codesign -dv --verbose=2` 的输出判定签名档位（ad-hoc 无 Authority 行，须先判）。
    public static func parseSigningProfile(_ output: String) -> SigningProfile {
        if output.contains("Signature=adhoc") || output.contains("(adhoc)") { return .adHocLocal }
        if output.contains("Authority=Developer ID Application")
            || output.contains("Authority=Developer ID Installer")
            || output.contains("Authority=Apple Development") {
            return .developerID
        }
        return .unknown
    }

    /// `codesign -dv` 只读自检（不校验、不修改二进制）。失败一律 `.unknown`，不阻塞状态页。
    public static func signingProfile(
        of url: URL? = nil,
        executor: any SystemCommandExecuting = SafeProcessRunner.shared
    ) async -> SigningProfile {
        guard let target = url ?? runningExecutableURL,
              FileManager.default.fileExists(atPath: target.path) else { return .unknown }
        do {
            let result = try await executor.run(.codesign, ["-dv", "--verbose=2", target.path], timeout: 8)
            return parseSigningProfile(result.combinedOutput)
        } catch {
            return .unknown
        }
    }

    /// 管理员助手状态中心数据：账户是否管理员 / 签名档位 / FDA / 授权模式。纯只读。
    public static func privilegeHealth(
        locationAuthorization: LocationAuthorizationState,
        executor: any SystemCommandExecuting = SafeProcessRunner.shared
    ) async -> PrivilegeHealthReport {
        let profile = await signingProfile(executor: executor)
        let helperMode: HelperMode = profile == .developerID
            ? .dialogOnly(reason: "v0.8 未打包特权助手；具备 Developer ID 后可在 PrivilegeChannel 下升级")
            : .dialogOnly(reason: "SwiftPM ad-hoc 本地签名，CDHash 每次重编译都会变化，无法建立稳定 Team ID 信任锚点")
        return PrivilegeHealthReport(
            checkedAt: Date(),
            isAdminUser: isAdminUser(),
            signingProfile: profile,
            locationStatus: locationAuthorization,
            fullDiskAccess: fullDiskAccessState(),
            helperMode: helperMode,
            authorizationMode: .systemAuthorizationDialog
        )
    }
}
