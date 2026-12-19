import Foundation

// MARK: - 管理员助手状态中心（只读自检）

/// 当前二进制的签名档位。ad-hoc 本地签名下 `SMAppService` 特权 daemon 不可靠，只能走系统授权对话框。
public enum SigningProfile: String, Sendable, Equatable, CaseIterable {
    /// 本地 ad-hoc 签名（`codesign -dv` 输出 `Signature=adhoc`）：每次重编译 CDHash 变化。
    case adHocLocal
    /// 正式 Developer ID / Apple Development 签名。
    case developerID
    /// 未签名或无法判定。
    case unknown

    public var displayName: String {
        switch self {
        case .adHocLocal: return "本地 ad-hoc 签名"
        case .developerID: return "Developer ID 签名"
        case .unknown: return "未签名 / 未知"
        }
    }
}

/// 特权通道实现方式。v0.8 只有系统授权对话框一种；`privilegedDaemon` 留给 v0.9+。
public enum HelperMode: Equatable, Sendable {
    /// 不安装常驻 helper，系统级写操作走一次性管理员授权对话框。
    case dialogOnly(reason: String)
    case privilegedDaemon(pendingInfo: String)

    public var displayName: String {
        switch self {
        case .dialogOnly: return "系统授权对话框"
        case .privilegedDaemon: return "受控特权助手"
        }
    }
}

/// 管理员助手状态中心的数据（纯只读，不做任何提权动作）。
public struct PrivilegeHealthReport: Equatable, Sendable {
    public let checkedAt: Date
    public let isAdminUser: Bool
    public let signingProfile: SigningProfile
    public let locationStatus: LocationAuthorizationState
    public let fullDiskAccess: FullDiskAccessState
    public let helperMode: HelperMode
    /// 系统级写操作实际使用的授权方式：`dialogOnly` 下恒为系统授权对话框。
    public let authorizationMode: AuthorizationMethod

    public init(
        checkedAt: Date,
        isAdminUser: Bool,
        signingProfile: SigningProfile,
        locationStatus: LocationAuthorizationState,
        fullDiskAccess: FullDiskAccessState,
        helperMode: HelperMode,
        authorizationMode: AuthorizationMethod
    ) {
        self.checkedAt = checkedAt
        self.isAdminUser = isAdminUser
        self.signingProfile = signingProfile
        self.locationStatus = locationStatus
        self.fullDiskAccess = fullDiskAccess
        self.helperMode = helperMode
        self.authorizationMode = authorizationMode
    }

    /// ad-hoc 构建的 TCC 授权会随重编译重置——这是 macOS 行为，不是缺陷，界面须明示。
    public var resetsPermissionsOnRebuild: Bool { signingProfile == .adHocLocal }
}
