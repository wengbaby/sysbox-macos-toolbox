import Foundation

public enum PlistParseError: Error, LocalizedError, Equatable {
    case invalidRoot
    case missingLabel
    case invalidDraft(String)
    case serializationFailed(String)

    public var errorDescription: String? {
        switch self {
        case .invalidRoot: return "plist 根节点不是字典"
        case .missingLabel: return "plist 缺少 Label 字段"
        case .invalidDraft(let reason): return reason
        case .serializationFailed(let reason): return "无法生成 plist：\(reason)"
        }
    }
}

/// 从 launchd plist 解析出的结构化字段。
public struct LaunchdPlistPayload: Sendable, Equatable {
    public let label: String
    public let program: String?
    public let programArguments: [String]
    public let runAtLoad: Bool
    public let keepAlive: Bool
    public let startInterval: Int?
    public let startCalendarIntervalDescription: String?
    public let standardOutPath: String?
    public let standardErrorPath: String?
    public let workingDirectory: String?
    public let disabledKey: Bool
    public let environmentVariableNames: [String]

    /// 实际可执行文件路径：优先 Program；否则 ProgramArguments[0]。
    public var effectiveProgramPath: String? {
        if let program, !program.isEmpty { return program }
        if let first = programArguments.first, first.hasPrefix("/") { return first }
        return nil
    }
}

/// launchd plist 解析/生成（纯逻辑，可单测）。
public enum LaunchdPlistParser {
    private static let maxPlistBytes = 2 * 1024 * 1024

    public static func parse(data: Data, fallbackLabel: String) throws -> LaunchdPlistPayload {
        guard data.count <= maxPlistBytes else { throw PlistParseError.invalidRoot }
        let object: Any
        do {
            object = try PropertyListSerialization.propertyList(from: data, options: [], format: nil)
        } catch {
            throw PlistParseError.invalidRoot
        }
        guard let dict = object as? [String: Any] else {
            throw PlistParseError.invalidRoot
        }
        let label = (dict["Label"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? fallbackLabel
        guard !label.isEmpty else { throw PlistParseError.missingLabel }
        let program = dict["Program"] as? String
        let args = (dict["ProgramArguments"] as? [Any])?.compactMap { $0 as? String } ?? []
        let runAtLoad = boolValue(dict["RunAtLoad"])
        let keepAlive = keepAliveValue(dict["KeepAlive"])
        let startInterval = intValue(dict["StartInterval"])
        let calendarDescription = describeCalendar(dict["StartCalendarInterval"])
        let outPath = dict["StandardOutPath"] as? String
        let errPath = dict["StandardErrorPath"] as? String
        let workingDirectory = dict["WorkingDirectory"] as? String
        let disabledKey = boolValue(dict["Disabled"])
        let envNames = (dict["EnvironmentVariables"] as? [String: Any])?.keys.sorted() ?? []
        return LaunchdPlistPayload(
            label: label,
            program: program,
            programArguments: args,
            runAtLoad: runAtLoad,
            keepAlive: keepAlive,
            startInterval: startInterval,
            startCalendarIntervalDescription: calendarDescription,
            standardOutPath: outPath,
            standardErrorPath: errPath,
            workingDirectory: workingDirectory,
            disabledKey: disabledKey,
            environmentVariableNames: envNames
        )
    }

    /// 读取并解析单个 plist 为 `LaunchItem`（含孤儿检测）。无法读取时返回 nil。
    public static func item(forFileAt path: String, scope: LaunchItemScope, fileManager: FileManager = .default) -> LaunchItem? {
        let url = URL(fileURLWithPath: path)
        guard let data = try? Data(contentsOf: url) else { return nil }
        let attributes = try? fileManager.attributesOfItem(atPath: path)
        let modifiedAt = attributes?[.modificationDate] as? Date
        let owner = attributes?[.ownerAccountName] as? String ?? ""
        let fallbackLabel = url.deletingPathExtension().lastPathComponent
        let id = "\(scope.rawValue)|\(path)"
        do {
            let payload = try parse(data: data, fallbackLabel: fallbackLabel)
            let programPath = payload.effectiveProgramPath
            let orphaned: Bool
            if let programPath, InputValidator.isValidAbsolutePath(programPath) {
                orphaned = !fileManager.fileExists(atPath: programPath)
            } else {
                orphaned = true
            }
            return LaunchItem(
                id: id,
                label: payload.label,
                plistPath: path,
                scope: scope,
                programPath: programPath,
                programArguments: payload.programArguments,
                runAtLoad: payload.runAtLoad,
                keepAlive: payload.keepAlive,
                startInterval: payload.startInterval,
                startCalendarIntervalDescription: payload.startCalendarIntervalDescription,
                standardOutPath: payload.standardOutPath,
                standardErrorPath: payload.standardErrorPath,
                workingDirectory: payload.workingDirectory,
                environmentVariableNames: payload.environmentVariableNames,
                state: orphaned ? .orphaned : .notLoaded,
                isDisabled: payload.disabledKey,
                isOrphaned: orphaned,
                owner: owner,
                plistModifiedAt: modifiedAt,
                note: orphaned ? (programPath == nil ? "未声明 Program / ProgramArguments" : "关联可执行文件不存在：\(programPath ?? "")") : nil
            )
        } catch {
            return LaunchItem(
                id: id,
                label: fallbackLabel,
                plistPath: path,
                scope: scope,
                state: .orphaned,
                isOrphaned: true,
                owner: owner,
                plistModifiedAt: modifiedAt,
                note: "plist 解析失败（按失效项处理）"
            )
        }
    }

    /// 生成用户级 LaunchAgent 的 XML plist。
    public static func buildPlistData(for draft: LaunchAgentDraft, fileManager: FileManager = .default) throws -> Data {
        if let error = draft.validationError(fileManager: fileManager) {
            throw PlistParseError.invalidDraft(error)
        }
        var dict: [String: Any] = [
            "Label": draft.label,
            "ProgramArguments": [draft.programPath] + draft.arguments,
            "RunAtLoad": draft.runAtLoad,
            "KeepAlive": draft.keepAlive
        ]
        if let interval = draft.startInterval {
            dict["StartInterval"] = interval
        }
        if let out = draft.standardOutPath {
            dict["StandardOutPath"] = out
        }
        if let err = draft.standardErrorPath {
            dict["StandardErrorPath"] = err
        }
        do {
            return try PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0)
        } catch {
            throw PlistParseError.serializationFailed(error.localizedDescription)
        }
    }

    // MARK: 辅助解析

    private static func boolValue(_ value: Any?) -> Bool {
        if let b = value as? Bool { return b }
        if let n = value as? NSNumber { return n.boolValue }
        if let s = value as? String { return s.lowercased() == "true" || s == "1" }
        return false
    }

    private static func intValue(_ value: Any?) -> Int? {
        if let i = value as? Int { return i }
        if let n = value as? NSNumber { return n.intValue }
        return nil
    }

    private static func keepAliveValue(_ value: Any?) -> Bool {
        if let b = value as? Bool { return b }
        if let n = value as? NSNumber { return n.boolValue }
        if let dict = value as? [String: Any] { return !dict.isEmpty }
        if value is [Any] { return true }
        return false
    }

    private static func describeCalendar(_ value: Any?) -> String? {
        guard let value else { return nil }
        if let dict = value as? [String: Any] {
            return describeCalendarDict(dict)
        }
        if let array = value as? [[String: Any]], !array.isEmpty {
            let parts = array.prefix(3).map { describeCalendarDict($0) }
            let suffix = array.count > 3 ? " 等 \(array.count) 条规则" : ""
            return parts.joined(separator: "；") + suffix
        }
        return nil
    }

    private static func describeCalendarDict(_ dict: [String: Any]) -> String {
        let keys = ["Month", "Day", "Weekday", "Hour", "Minute"]
        let parts = keys.compactMap { key -> String? in
            guard let v = intValue(dict[key]) else { return nil }
            return "\(key)=\(v)"
        }
        return parts.isEmpty ? "日历规则" : parts.joined(separator: " ")
    }
}
