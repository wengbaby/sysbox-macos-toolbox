import Foundation

public enum AuditResult: String, Codable, Sendable {
    case success, failure, partial, cancelled, rolledBack, degraded

    public var displayName: String {
        switch self {
        case .success: return "成功"
        case .failure: return "失败"
        case .partial: return "部分成功"
        case .cancelled: return "用户取消"
        case .rolledBack: return "已回滚"
        case .degraded: return "降级未执行"
        }
    }
}

public enum AuditRollbackState: String, Codable, Sendable {
    case notApplicable, rollbackAvailable, rolledBack, rollbackFailed, irreversible

    public var displayName: String {
        switch self {
        case .notApplicable: return "不适用"
        case .rollbackAvailable: return "可回滚"
        case .rolledBack: return "已回滚"
        case .rollbackFailed: return "回滚失败"
        case .irreversible: return "不可回滚"
        }
    }
}

public struct AuditEntry: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public let timestamp: Date
    public let module: String
    public let action: String
    /// 列表展示用的截断目标（≤240）。
    public let target: String
    public let result: AuditResult
    public let rollbackState: AuditRollbackState
    public let privilegeLevel: PrivilegeLevel
    public let authorizationMethod: AuthorizationMethod
    public let detail: String?
    /// 完整目标路径（详情展开/核对用，不再截断到 240）。旧日志为 nil。
    public let fullTargetPath: String?
    /// 移入废纸篓后的路径，供 Finder「放回原处」核对；仅磁盘清理条目有值。
    public let trashedURLPath: String?
    /// 该操作耗时（毫秒）；旧日志与未计时路径为 nil。
    public let durationMs: Int?

    public init(id: UUID = UUID(), timestamp: Date = Date(), module: String, action: String, target: String, result: AuditResult, rollbackState: AuditRollbackState = .notApplicable, privilegeLevel: PrivilegeLevel = .L1, authorizationMethod: AuthorizationMethod = .userPreconfirmation, detail: String? = nil, fullTargetPath: String? = nil, trashedURLPath: String? = nil, durationMs: Int? = nil) {
        self.id = id
        self.timestamp = timestamp
        self.module = module
        self.action = action
        self.target = target
        self.result = result
        self.rollbackState = rollbackState
        self.privilegeLevel = privilegeLevel
        self.authorizationMethod = authorizationMethod
        self.detail = detail.map { InputValidator.sanitizeForLog($0, maxLength: 300) }
        self.fullTargetPath = fullTargetPath.map { InputValidator.sanitizeForLog($0, maxLength: 1024) }
        self.trashedURLPath = trashedURLPath.map { InputValidator.sanitizeForLog($0, maxLength: 1024) }
        self.durationMs = durationMs
    }
}

/// 本地追加式操作审计日志（JSONL）。严禁记录密码、令牌、环境变量明文。
@MainActor
public final class AuditLogger: ObservableObject {
    @Published public private(set) var entries: [AuditEntry] = []
    /// 最近一次落盘失败的原因（成功时清空）。审计日志不允许「假装成功」。
    @Published public private(set) var lastWriteError: String?
    public let fileURL: URL?
    public let maxEntries: Int

    public init(fileURL: URL? = LocalDataLocation.applicationSupportDirectory().appendingPathComponent("audit-log.jsonl"), maxEntries: Int = 500) {
        self.fileURL = fileURL
        self.maxEntries = maxEntries
        load()
    }

    public func log(
        module: String,
        action: String,
        target: String,
        result: AuditResult,
        rollbackState: AuditRollbackState = .notApplicable,
        privilegeLevel: PrivilegeLevel = .L1,
        authorizationMethod: AuthorizationMethod = .userPreconfirmation,
        detail: String? = nil,
        fullTargetPath: String? = nil,
        trashedURLPath: String? = nil,
        durationMs: Int? = nil
    ) {
        let entry = AuditEntry(
            module: module,
            action: action,
            target: InputValidator.sanitizeForLog(target, maxLength: 240),
            result: result,
            rollbackState: rollbackState,
            privilegeLevel: privilegeLevel,
            authorizationMethod: authorizationMethod,
            detail: detail,
            fullTargetPath: fullTargetPath,
            trashedURLPath: trashedURLPath,
            durationMs: durationMs
        )
        entries.append(entry)
        if entries.count > maxEntries {
            entries.removeFirst(entries.count - maxEntries)
            rewriteFile()
        } else {
            appendToFile(entry)
        }
    }

    public func clear() {
        entries.removeAll()
        if let fileURL {
            try? FileManager.default.removeItem(at: fileURL)
        }
    }

    /// 导出为 Markdown（已脱敏）。
    public func exportMarkdown() -> String {
        var lines: [String] = ["# SysBox 本地操作审计日志", "", "导出时间：\(ISO8601DateFormatter().string(from: Date()))", "", "| 时间 | 模块 | 动作 | 目标对象 | 结果 | 回滚状态 | 权限 | 授权方式 | 详情 |", "|---|---|---|---|---|---|---|---|---|"]
        let formatter = ISO8601DateFormatter()
        for entry in entries {
            let fields = [
                formatter.string(from: entry.timestamp),
                entry.module,
                entry.action,
                entry.target,
                entry.result.displayName,
                entry.rollbackState.displayName,
                entry.privilegeLevel.rawValue,
                entry.authorizationMethod.displayName,
                entry.detail ?? ""
            ].map { $0.replacingOccurrences(of: "|", with: "\\|").replacingOccurrences(of: "\n", with: " ") }
            lines.append("| " + fields.joined(separator: " | ") + " |")
        }
        return lines.joined(separator: "\n")
    }

    // MARK: 持久化

    private func load() {
        guard let fileURL else { return }
        // 日志由本进程轮转，但外部文件可能被异常放大；只读尾部 4MB，避免主线程启动 OOM。
        let limit: UInt64 = 4 * 1024 * 1024
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: fileURL.path),
              let size = attrs[.size] as? UInt64 else { return }
        let data: Data
        if size > limit {
            guard let handle = try? FileHandle(forReadingFrom: fileURL) else { return }
            defer { try? handle.close() }
            try? handle.seek(toOffset: size - limit)
            data = (try? handle.readToEnd()) ?? Data()
        } else {
            data = (try? Data(contentsOf: fileURL)) ?? Data()
        }
        guard let text = String(data: data, encoding: .utf8) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        var loaded: [AuditEntry] = []
        for line in text.split(whereSeparator: \.isNewline) {
            guard let lineData = String(line).data(using: .utf8), let entry = try? decoder.decode(AuditEntry.self, from: lineData) else { continue }
            loaded.append(entry)
        }
        entries = Array(loaded.suffix(maxEntries))
    }

    private func appendToFile(_ entry: AuditEntry) {
        guard let fileURL else { return }
        LocalDataLocation.ensureDirectory(fileURL.deletingLastPathComponent())
        // 拒绝写符号链接：避免本地攻击者把审计日志指向任意可写路径。
        if let values = try? fileURL.resourceValues(forKeys: [.isSymbolicLinkKey]), values.isSymbolicLink == true {
            lastWriteError = "审计日志是符号链接，已拒绝写入"
            return
        }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data: Data
        do {
            data = try encoder.encode(entry)
        } catch {
            lastWriteError = "审计条目编码失败：\(error.localizedDescription)"
            return
        }
        var line = data
        line.append(0x0A)
        let path = fileURL.path
        // 追加写：不再每次把整个文件读进内存重写。
        if !FileManager.default.fileExists(atPath: path) {
            guard FileManager.default.createFile(atPath: path, contents: line, attributes: [.posixPermissions: 0o600]) else {
                lastWriteError = "无法创建审计日志文件：\(fileURL.lastPathComponent)"
                return
            }
            LocalDataLocation.restrictFilePermissions(fileURL)
            lastWriteError = nil
            return
        }
        guard let handle = FileHandle(forWritingAtPath: path) else {
            lastWriteError = "审计日志不可写：\(fileURL.lastPathComponent)"
            return
        }
        do {
            _ = try handle.seekToEnd()
            try handle.write(contentsOf: line)
            try handle.close()
            LocalDataLocation.restrictFilePermissions(fileURL)
            lastWriteError = nil
        } catch {
            try? handle.close()
            lastWriteError = "写入审计日志失败：\(error.localizedDescription)"
        }
    }

    private func rewriteFile() {
        guard let fileURL else { return }
        LocalDataLocation.ensureDirectory(fileURL.deletingLastPathComponent())
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        var lines: [String] = []
        for entry in entries {
            if let data = try? encoder.encode(entry), let line = String(data: data, encoding: .utf8) {
                lines.append(line)
            }
        }
        do {
            try Data((lines.joined(separator: "\n") + "\n").utf8).write(to: fileURL, options: .atomic)
            LocalDataLocation.restrictFilePermissions(fileURL)
            lastWriteError = nil
        } catch {
            lastWriteError = "重写审计日志失败：\(error.localizedDescription)"
        }
    }
}
