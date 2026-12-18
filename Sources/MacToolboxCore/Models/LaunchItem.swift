import Foundation

// MARK: - 启动项来源

public enum LaunchItemScope: String, Codable, Sendable, CaseIterable, Hashable {
    case userAgent
    case globalAgent
    case globalDaemon
    case systemAgent
    case systemDaemon

    public var displayName: String {
        switch self {
        case .userAgent: return "用户 LaunchAgents"
        case .globalAgent: return "全局 LaunchAgents"
        case .globalDaemon: return "全局 LaunchDaemons"
        case .systemAgent: return "系统 LaunchAgents（只读）"
        case .systemDaemon: return "系统 LaunchDaemons（只读）"
        }
    }

    public var directoryPath: String {
        switch self {
        case .userAgent: return NSHomeDirectory() + "/Library/LaunchAgents"
        case .globalAgent: return "/Library/LaunchAgents"
        case .globalDaemon: return "/Library/LaunchDaemons"
        case .systemAgent: return "/System/Library/LaunchAgents"
        case .systemDaemon: return "/System/Library/LaunchDaemons"
        }
    }

    /// `/System/Library` 下受 SIP 保护的项目：只读，禁用一切启停/删除。
    public var isSystemProtected: Bool {
        self == .systemAgent || self == .systemDaemon
    }

    public var isUserWritable: Bool {
        self == .userAgent
    }

    public var runsInSystemDomain: Bool {
        self == .globalDaemon || self == .systemDaemon
    }

    public var domain: String {
        runsInSystemDomain ? "system" : "gui"
    }
}

// MARK: - 运行状态

public enum LaunchItemState: String, Codable, Sendable, CaseIterable {
    case running
    case loaded
    case disabled
    case orphaned
    case notLoaded
    case unknown

    public var displayName: String {
        switch self {
        case .running: return "运行中"
        case .loaded: return "已加载未运行"
        case .disabled: return "已禁用"
        case .orphaned: return "失效/孤儿"
        case .notLoaded: return "未加载"
        case .unknown: return "未知"
        }
    }
}

// MARK: - 启动项模型

public struct LaunchItem: Identifiable, Codable, Sendable, Equatable, Hashable {
    public let id: String
    public var label: String
    public var plistPath: String
    public var scope: LaunchItemScope
    public var programPath: String?
    public var programArguments: [String]
    public var runAtLoad: Bool
    public var keepAlive: Bool
    public var startInterval: Int?
    public var startCalendarIntervalDescription: String?
    public var standardOutPath: String?
    public var standardErrorPath: String?
    public var workingDirectory: String?
    public var environmentVariableNames: [String]
    public var state: LaunchItemState
    public var pid: Int32?
    public var lastExitCode: Int?
    public var isDisabled: Bool
    public var isOrphaned: Bool
    public var signingStatus: String?
    public var owner: String
    public var plistModifiedAt: Date?
    public var note: String?

    public init(
        id: String,
        label: String,
        plistPath: String,
        scope: LaunchItemScope,
        programPath: String? = nil,
        programArguments: [String] = [],
        runAtLoad: Bool = false,
        keepAlive: Bool = false,
        startInterval: Int? = nil,
        startCalendarIntervalDescription: String? = nil,
        standardOutPath: String? = nil,
        standardErrorPath: String? = nil,
        workingDirectory: String? = nil,
        environmentVariableNames: [String] = [],
        state: LaunchItemState = .notLoaded,
        pid: Int32? = nil,
        lastExitCode: Int? = nil,
        isDisabled: Bool = false,
        isOrphaned: Bool = false,
        signingStatus: String? = nil,
        owner: String = "",
        plistModifiedAt: Date? = nil,
        note: String? = nil
    ) {
        self.id = id
        self.label = label
        self.plistPath = plistPath
        self.scope = scope
        self.programPath = programPath
        self.programArguments = programArguments
        self.runAtLoad = runAtLoad
        self.keepAlive = keepAlive
        self.startInterval = startInterval
        self.startCalendarIntervalDescription = startCalendarIntervalDescription
        self.standardOutPath = standardOutPath
        self.standardErrorPath = standardErrorPath
        self.workingDirectory = workingDirectory
        self.environmentVariableNames = environmentVariableNames
        self.state = state
        self.pid = pid
        self.lastExitCode = lastExitCode
        self.isDisabled = isDisabled
        self.isOrphaned = isOrphaned
        self.signingStatus = signingStatus
        self.owner = owner
        self.plistModifiedAt = plistModifiedAt
        self.note = note
    }

    public var isSystemLocked: Bool { scope.isSystemProtected }

    /// 是否允许从本应用发起启停/删除。
    /// 过渡态（未安装受控特权助手）只开放当前用户 `~/Library/LaunchAgents`：
    /// 系统锁定项（/System/Library）与 `/Library` 下系统级项一律只读。
    public var canModify: Bool { scope.isUserWritable }

    /// 是否属于第三方（非 Apple 路径、非 Apple 标签）。
    public var isThirdParty: Bool {
        if label.hasPrefix("com.apple.") { return false }
        if plistPath.hasPrefix("/System/Library/") { return false }
        return true
    }

    /// 运行时状态徽章文案。
    public var stateSummary: String {
        switch state {
        case .running:
            if let pid { return "运行中 · PID \(pid)" }
            return "运行中"
        case .loaded: return "已加载未运行"
        case .disabled: return "已禁用"
        case .orphaned: return "失效/孤儿"
        case .notLoaded: return "未加载"
        case .unknown: return "状态未知"
        }
    }
}

// MARK: - 添加用户级 LaunchAgent 的草稿

public struct LaunchAgentDraft: Sendable, Equatable {
    public var label: String
    public var programPath: String
    public var arguments: [String]
    public var runAtLoad: Bool
    public var keepAlive: Bool
    public var startInterval: Int?
    public var standardOutPath: String?
    public var standardErrorPath: String?

    public init(label: String, programPath: String, arguments: [String] = [], runAtLoad: Bool = true, keepAlive: Bool = false, startInterval: Int? = nil, standardOutPath: String? = nil, standardErrorPath: String? = nil) {
        self.label = label
        self.programPath = programPath
        self.arguments = arguments
        self.runAtLoad = runAtLoad
        self.keepAlive = keepAlive
        self.startInterval = startInterval
        self.standardOutPath = standardOutPath
        self.standardErrorPath = standardErrorPath
    }

    public var plistFileName: String { "\(label).plist" }

    /// 校验草稿；返回错误描述，nil 表示合法。
    public func validationError(fileManager: FileManager = .default) -> String? {
        guard InputValidator.isValidLaunchLabel(label) else {
            return "Label 仅允许字母、数字、点、下划线和连字符（≤128 字符，且以字母或数字开头）"
        }
        guard InputValidator.isExecutableFile(programPath, fileManager: fileManager) else {
            return "可执行文件不存在或不可执行：\(programPath)"
        }
        guard arguments.count <= 32 else { return "参数数量不能超过 32 个" }
        for argument in arguments where !InputValidator.isValidArgument(argument) {
            return "参数包含非法控制字符：\(InputValidator.sanitizeForLog(argument))"
        }
        if let interval = startInterval {
            guard interval >= 10, interval <= 31_536_000 else { return "启动间隔需在 10 秒到 1 年之间" }
        }
        if let out = standardOutPath, !InputValidator.isValidAbsolutePath(out) {
            return "标准输出日志路径必须是绝对路径：\(out)"
        }
        if let err = standardErrorPath, !InputValidator.isValidAbsolutePath(err) {
            return "标准错误日志路径必须是绝对路径：\(err)"
        }
        if !runAtLoad && !keepAlive && startInterval == nil {
            return "未设置 RunAtLoad / KeepAlive / StartInterval 任一触发条件，任务不会启动"
        }
        return nil
    }
}

// MARK: - 登录项（SMAppService.mainApp）

public enum LoginItemRegistrationState: String, Sendable, Codable {
    case enabled
    case notRegistered
    case requiresApproval
    case notFound
    case unknown

    public var displayName: String {
        switch self {
        case .enabled: return "已注册为登录项"
        case .notRegistered: return "未注册"
        case .requiresApproval: return "等待用户在系统设置中批准"
        case .notFound: return "未找到应用注册信息"
        case .unknown: return "未知"
        }
    }
}
