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
            adminHelperStatus: "未安装（过渡态：使用系统授权对话框）",
            locationAuthorization: locationAuthorization,
            fullDiskAccess: fullDiskAccessState(),
            updatedAt: Date()
        )
    }
}
