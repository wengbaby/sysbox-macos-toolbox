import Foundation

// MARK: - 操作结果

/// 所有面向用户的操作结果（成功/失败信息可直接作为 Toast 显示）。
public struct ActionResult: Sendable, Equatable {
    public let success: Bool
    public let message: String
    public let detail: String?
    public let timestamp: Date

    public init(success: Bool, message: String, detail: String? = nil, timestamp: Date = Date()) {
        self.success = success
        self.message = message
        self.detail = detail
        self.timestamp = timestamp
    }

    public static func ok(_ message: String, detail: String? = nil) -> ActionResult {
        ActionResult(success: true, message: message, detail: detail)
    }

    public static func failure(_ message: String, detail: String? = nil) -> ActionResult {
        ActionResult(success: false, message: message, detail: detail)
    }
}

// MARK: - Toast

public enum ToastStyle: String, Sendable, Codable {
    case success, warning, error, info
}

public struct ToastMessage: Identifiable, Sendable, Equatable {
    public let id: UUID
    public let style: ToastStyle
    public let title: String
    public let detail: String?
    public let createdAt: Date

    public init(id: UUID = UUID(), style: ToastStyle, title: String, detail: String? = nil, createdAt: Date = Date()) {
        self.id = id
        self.style = style
        self.title = title
        self.detail = detail
        self.createdAt = createdAt
    }
}

// MARK: - 权限与系统设置

public enum PrivilegeLevel: String, Sendable, Codable, CaseIterable {
    case L0, L1, L2, L3

    public var displayName: String {
        switch self {
        case .L0: return "L0 只读"
        case .L1: return "L1 用户级写入"
        case .L2: return "L2 管理员授权"
        case .L3: return "L3 禁止"
        }
    }
}

public enum AuthorizationMethod: String, Sendable, Codable {
    case none
    case userPreconfirmation
    case systemAuthorizationDialog
    case controlledHelper
    case degradedNotExecuted

    public var displayName: String {
        switch self {
        case .none: return "无需授权"
        case .userPreconfirmation: return "应用内预确认"
        case .systemAuthorizationDialog: return "系统授权对话框"
        case .controlledHelper: return "受控特权助手"
        case .degradedNotExecuted: return "降级未执行"
        }
    }
}

public enum LocationAuthorizationState: String, Sendable, Codable {
    case notDetermined, restricted, denied, authorized, unknown

    public var displayName: String {
        switch self {
        case .notDetermined: return "未请求"
        case .restricted: return "受系统限制"
        case .denied: return "已拒绝"
        case .authorized: return "已授权"
        case .unknown: return "未知"
        }
    }
}

public enum FullDiskAccessState: String, Sendable, Codable {
    case likelyGranted, likelyDenied, unknown

    public var displayName: String {
        switch self {
        case .likelyGranted: return "已授权（探测）"
        case .likelyDenied: return "未授权（探测）"
        case .unknown: return "未知"
        }
    }
}

public struct PermissionSnapshot: Sendable, Equatable {
    public var isAdminUser: Bool
    public var adminHelperStatus: String
    public var locationAuthorization: LocationAuthorizationState
    public var fullDiskAccess: FullDiskAccessState
    public var updatedAt: Date

    public init(isAdminUser: Bool = false, adminHelperStatus: String = "系统授权对话框模式 · 未部署持久化 Helper", locationAuthorization: LocationAuthorizationState = .notDetermined, fullDiskAccess: FullDiskAccessState = .unknown, updatedAt: Date = Date()) {
        self.isAdminUser = isAdminUser
        self.adminHelperStatus = adminHelperStatus
        self.locationAuthorization = locationAuthorization
        self.fullDiskAccess = fullDiskAccess
        self.updatedAt = updatedAt
    }
}

public enum SystemSettingsPane: String, Sendable, CaseIterable {
    case loginItems = "x-apple.systempreferences:com.apple.LoginItems-Settings.extension"
    case locationServices = "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices"
    case fullDiskAccess = "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles"
    case network = "x-apple.systempreferences:com.apple.Network-Settings.extension"
    case wifi = "x-apple.systempreferences:com.apple.wifi-settings-extension"
    case notifications = "x-apple.systempreferences:com.apple.Notifications-Settings.extension"
    case privacy = "x-apple.systempreferences:com.apple.preference.security?Privacy"

    public var url: URL? { URL(string: rawValue) }
}
