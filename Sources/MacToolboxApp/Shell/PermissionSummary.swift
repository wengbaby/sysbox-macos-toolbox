import MacToolboxCore

/// 权限告警的统一判定（AU-11）：侧栏徽章、页头胶囊与总览横幅必须读同一套函数，
/// 禁止各写一遍枚举比较——`.unknown` 曾导致「徽章告警 + 页头称权限正常」自相矛盾。
///
/// 口径：`.unknown` 是「还没确认」，不是问题；只有已明确未授予（定位 denied/restricted/notDetermined、
/// 完全磁盘访问 likelyDenied）才告警。
enum PermissionSummary {
    static func locationNeedsAttention(_ state: LocationAuthorizationState) -> Bool {
        switch state {
        case .authorized, .unknown: return false
        case .notDetermined, .restricted, .denied: return true
        }
    }

    static func fullDiskNeedsAttention(_ state: FullDiskAccessState) -> Bool {
        state == .likelyDenied
    }

    /// 是否有需授权项：徽章数字与页头「需授权」都读它。
    static func requiresAttention(_ snapshot: PermissionSnapshot) -> Bool {
        locationNeedsAttention(snapshot.locationAuthorization) || fullDiskNeedsAttention(snapshot.fullDiskAccess)
    }

    /// 是否有未确认项（无告警且存在 `.unknown`）：页头给中性「待确认」，与徽章 0 不矛盾。
    static func hasUnconfirmed(_ snapshot: PermissionSnapshot) -> Bool {
        guard !requiresAttention(snapshot) else { return false }
        return snapshot.locationAuthorization == .unknown || snapshot.fullDiskAccess == .unknown
    }

    /// 真值表自检：App target 没有测试宿主，由 RootView 启动时的 `assert` 调用——
    /// debug 构建（断言开启）会真的求值并卡住口径回归，release 构建随 `assert` 一起被编译掉。
    static func selfCheck() -> Bool {
        func snap(_ loc: LocationAuthorizationState, _ fda: FullDiskAccessState) -> PermissionSnapshot {
            PermissionSnapshot(locationAuthorization: loc, fullDiskAccess: fda)
        }
        // `.unknown` 永不告警
        guard !requiresAttention(snap(.unknown, .unknown)) else { return false }
        guard !requiresAttention(snap(.authorized, .unknown)) else { return false }
        // 明确未授予要告警
        guard requiresAttention(snap(.denied, .likelyGranted)) else { return false }
        guard requiresAttention(snap(.notDetermined, .likelyGranted)) else { return false }
        guard requiresAttention(snap(.authorized, .likelyDenied)) else { return false }
        // 待确认只在无告警时成立
        guard hasUnconfirmed(snap(.authorized, .unknown)) else { return false }
        guard !hasUnconfirmed(snap(.unknown, .likelyDenied)) else { return false }
        return true
    }
}
