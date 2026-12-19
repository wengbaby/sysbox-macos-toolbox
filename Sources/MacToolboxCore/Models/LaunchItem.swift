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
    /// 表格主列友好名：`.app` 包名 → 可执行文件名 → Label 可读化 → 原 Label。
    public var displayName: String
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
        displayName: String? = nil,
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
        self.displayName = displayName ?? LaunchItemDisplayName.friendly(label: label, programPath: programPath, programArguments: programArguments)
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

// MARK: - 友好名（纯逻辑，可单测）

public enum LaunchItemDisplayName {
    /// 解释器名（比较前会去掉版本号后缀，如 `python3.11`）。
    private static let interpreters: Set<String> = ["python", "bash", "sh", "zsh", "node", "ruby", "perl", "osascript"]

    /// 脚本扩展名：命中则 basename 去掉该扩展名再 humanize。
    private static let scriptExtensions: Set<String> = ["py", "pyw", "sh", "bash", "zsh", "js", "mjs", "cjs", "rb", "pl", "php", "scpt", "scptd", "command", "applescript", "lua", "ts"]

    /// 需要读取下一个 token 作为取值的选项（`python3 -u x.py` 的 `-u` 是开关，不能一律跳过下一个 token）。
    private static let valueTakingOptions: Set<String> = ["-m", "-c", "-e", "-l", "-p", "-r", "-w", "-x", "-o", "-s", "-t", "--eval", "--print", "--require", "--import", "--loader"]

    /// Label 里没有信息量的反域名前缀（`com.` / `ai.` / 用户名段等）。
    private static let genericLabelPrefixes: Set<String> = ["com", "org", "io", "ai", "net", "dev", "cn", "co", "uk", "de", "us", "me", "wpc", "app", "inc", "corp", "group", "local", "system"]

    /// 严格按优先级：
    /// 1. `Program` / `ProgramArguments[0]` 的 `.app` 名；
    /// 2. Program 是解释器 → 脚本参数的 basename（去扩展名、humanize）；
    /// 3. 解释器但没有脚本参数 → Label 最后 1–2 个语义 segment；
    /// 4. 其他 Program → 可执行文件 basename；
    /// 5. Label 可读化 → 原始 Label。
    public static func friendly(label: String, programPath: String?, programArguments: [String] = []) -> String {
        if let name = appBundleName(programPath) ?? appBundleName(programArguments.first) {
            return name
        }
        // Program 缺失时看 ProgramArguments[0]（launchd 允许只写参数数组）。
        let executable = (programPath?.isEmpty == false ? programPath : nil) ?? programArguments.first
        if let executable, !executable.isEmpty {
            let base = (executable as NSString).lastPathComponent
            if isInterpreter(base) {
                if let script = firstScriptArgument(after: executable, in: programArguments, interpreter: base),
                   let name = appBundleName(script) ?? scriptName(script) {
                    return name
                }
                if let name = labelDerivedName(label) { return name }
            } else if !base.isEmpty {
                return base.hasSuffix(".app") ? String(base.dropLast(4)) : base
            }
        }
        return humanizedLabel(label) ?? label
    }

    /// 是否解释器（`/usr/bin/python3`、`python3.11`、`node18` 均归一为 `python` / `node`）。
    public static func isInterpreter(_ executableBaseName: String) -> Bool {
        var name = executableBaseName.lowercased()
        if name.hasSuffix(".exe") { name.removeLast(4) }
        while let last = name.last, last.isNumber || last == "." { name.removeLast() }
        return interpreters.contains(name)
    }

    /// `.app/` 之后的部分属于包内部，因此取第一个 `.app/` 之前的最外层包名。
    public static func appBundleName(_ path: String?) -> String? {
        guard let path, !path.isEmpty else { return nil }
        var bundlePath: String
        if let range = path.range(of: ".app/") {
            bundlePath = String(path[path.startIndex..<range.lowerBound]) + ".app"
        } else if path.hasSuffix(".app") {
            bundlePath = path
        } else {
            return nil
        }
        let last = (bundlePath as NSString).lastPathComponent
        guard last.hasSuffix(".app") else { return nil }
        let name = String(last.dropLast(4))
        return name.isEmpty ? nil : name
    }

    /// 解释器后面的脚本参数：跳过 `ProgramArguments[0]`（多数 plist 会重复可执行路径）、
    /// 选项及其取值（`-l JavaScript`、`-c "cmd"`、`-m module`），返回第一个像脚本/文件的 token。
    public static func firstScriptArgument(after executable: String, in arguments: [String], interpreter: String) -> String? {
        var rest = arguments
        if let first = rest.first,
           first == executable || (first as NSString).lastPathComponent == (executable as NSString).lastPathComponent {
            rest.removeFirst()
        }
        var skipNext = false
        for argument in rest {
            if skipNext {
                skipNext = false
                continue
            }
            if argument.hasPrefix("-") {
                skipNext = valueTakingOptions.contains(argument.lowercased())
                continue
            }
            guard isScriptCandidate(argument, interpreter: interpreter) else { continue }
            return argument
        }
        return nil
    }

    /// 脚本参数 basename → 去扩展名 → humanize；`/x/bananafix.py` → `Bananafix`，`qilinrefresh` → `Qilinrefresh`。
    public static func scriptName(_ scriptPath: String) -> String? {
        var base = (scriptPath as NSString).lastPathComponent
        let ext = (base as NSString).pathExtension.lowercased()
        let dropExtension = scriptExtensions.contains(ext) || (!ext.isEmpty && ext.count <= 6 && ext.contains(where: { $0.isLetter }))
        if dropExtension { base = (base as NSString).deletingPathExtension }
        return humanize(base)
    }

    /// Label 派生：跳过反域名前缀与数字/哈希段，取最后 1–2 个语义 segment。
    /// `ai.pachat.listen` → `Pachat Listen`；`com.wpc.qilinrefresh` → `Qilinrefresh`。
    public static func labelDerivedName(_ label: String) -> String? {
        var meaningful: [String] = []
        for segment in label.split(separator: ".").map(String.init) {
            if genericLabelPrefixes.contains(segment.lowercased()) { continue }
            if isNoiseSegment(segment) { continue }
            // 段内尾部哈希/数字 token 也去掉：workbuddy-token-93a0b87c → workbuddy token
            var tokens = segment
                .replacingOccurrences(of: "_", with: " ")
                .replacingOccurrences(of: "-", with: " ")
                .split(whereSeparator: { $0.isWhitespace })
                .map(String.init)
            while let last = tokens.last, isNoiseSegment(last) { tokens.removeLast() }
            let cleaned = tokens.joined(separator: " ")
            guard !cleaned.isEmpty, cleaned.contains(where: { $0.isLetter }) else { continue }
            meaningful.append(cleaned)
        }
        guard !meaningful.isEmpty else { return nil }
        let lastSegment = meaningful[meaningful.count - 1]
        // 最后一段自身已经由多个词组成时就用它，否则拼上倒数第二段（1–2 个 segment）。
        let picked = lastSegment.split(separator: " ").count >= 2
            ? lastSegment
            : meaningful.suffix(2).joined(separator: " ")
        return humanize(picked)
    }

    /// Label 可读化：反复去掉反域名前缀与末尾哈希/版本段，再做 humanize。
    /// 读不出有意义文本（如只剩哈希）时返回 nil，由调用方回退到原始 Label。
    public static func humanizedLabel(_ label: String) -> String? {
        let segments = label.split(separator: ".").map(String.init)
        var start = 0
        while start < segments.count - 1, genericLabelPrefixes.contains(segments[start].lowercased()) {
            start += 1
        }
        var kept = Array(segments[start...])
        while let last = kept.last, isNoiseSegment(last) { kept.removeLast() }
        guard !kept.isEmpty else { return nil }
        return humanize(kept.joined(separator: " "))
    }

    /// `_` / `-` / `.` 转空格，逐词首字母大写；没有字母时返回 nil。
    public static func humanize(_ text: String) -> String? {
        let words = text
            .replacingOccurrences(of: "-", with: " ")
            .replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: ".", with: " ")
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
            .filter { $0.contains(where: { $0.isLetter }) }
        guard !words.isEmpty else { return nil }
        return words.map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
    }

    /// 像脚本/文件的 token：路径或已知脚本扩展名；裸名字只允许出现在非 `osascript` 解释器上
    /// （`osascript -l JavaScript` 里的 `JavaScript` 是选项值，不是脚本）。
    private static func isScriptCandidate(_ token: String, interpreter: String) -> Bool {
        guard !token.isEmpty, !token.hasPrefix("-") else { return false }
        guard token.rangeOfCharacter(from: CharacterSet.whitespacesAndNewlines) == nil else { return false }
        guard token.rangeOfCharacter(from: CharacterSet(charactersIn: "\"'`;$(){}|&<>=")) == nil else { return false }
        if token.contains("/") { return true }
        let ext = (token as NSString).pathExtension.lowercased()
        if !ext.isEmpty, scriptExtensions.contains(ext) { return true }
        if isInterpreter(token.lowercased()) { return false }
        guard !interpreter.lowercased().hasPrefix("osascript") else { return false }
        return token.contains(where: { $0.isLetter })
    }

    /// 末尾的十六进制哈希 / 纯数字版本号（如 `.a1b2c3`、`.20240101`）对用户没有意义。
    private static func isNoiseSegment(_ segment: String) -> Bool {
        guard !segment.isEmpty else { return true }
        if segment.count >= 6, segment.allSatisfy({ $0.isHexDigit }) { return true }
        if segment.count >= 3, segment.allSatisfy({ $0.isNumber }) { return true }
        return false
    }
}

// MARK: - 批量删除结果

/// 单个启动项的删除结果。
public struct LaunchItemDeletion: Identifiable, Sendable, Equatable {
    public enum Status: String, Sendable, Codable {
        case deleted
        case failed
        case skipped

        public var displayName: String {
            switch self {
            case .deleted: return "已删除"
            case .failed: return "失败"
            case .skipped: return "已跳过"
            }
        }
    }

    public let id: String
    public let label: String
    public let plistPath: String
    public let status: Status
    public let message: String
    public let trashPath: String?

    public init(item: LaunchItem, status: Status, message: String, trashPath: String? = nil) {
        self.id = item.id
        self.label = item.label
        self.plistPath = item.plistPath
        self.status = status
        self.message = message
        self.trashPath = trashPath
    }
}

/// 批量删除汇总：逐项结果 + 整体文案（可直接做 Toast）。
public struct BatchActionResult: Sendable, Equatable {
    public let items: [LaunchItemDeletion]
    /// 整体被拒绝（未确认 / 演示模式）时的原因；nil 表示已实际执行。
    public let errorMessage: String?

    public init(items: [LaunchItemDeletion] = [], errorMessage: String? = nil) {
        self.items = items
        self.errorMessage = errorMessage
    }

    public static let empty = BatchActionResult()

    public static func blocked(_ message: String) -> BatchActionResult {
        BatchActionResult(errorMessage: message)
    }

    public var isBlocked: Bool { errorMessage != nil }
    public var deleted: [LaunchItemDeletion] { items.filter { $0.status == .deleted } }
    public var failed: [LaunchItemDeletion] { items.filter { $0.status == .failed } }
    public var skipped: [LaunchItemDeletion] { items.filter { $0.status == .skipped } }

    public var summary: String {
        if let errorMessage { return errorMessage }
        guard !items.isEmpty else { return "没有可删除的启动项" }
        var parts: [String] = []
        if !deleted.isEmpty { parts.append("已删除 \(deleted.count) 项") }
        if !failed.isEmpty { parts.append("\(failed.count) 项失败") }
        if !skipped.isEmpty { parts.append("\(skipped.count) 项跳过") }
        return parts.isEmpty ? "没有可删除的启动项" : parts.joined(separator: "，")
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
