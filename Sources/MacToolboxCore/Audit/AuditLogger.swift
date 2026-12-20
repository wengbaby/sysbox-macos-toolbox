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
    /// 追加与压缩共用的串行 I/O 队列：压缩是 O(n) 全量重写，不能占住 `@MainActor`。
    /// 进程内共享：同一进程里新建实例的 `flush()` 也能等到旧实例排队的写入。
    private static let ioQueue = DispatchQueue(label: "com.sysbox.audit.log.io", qos: .utility)
    /// 文件里已有的有效行数；到 `trimThreshold` 才压缩一次，其余写入都是 O(1) 追加。
    private var fileLineCount = 0

    public init(fileURL: URL? = LocalDataLocation.applicationSupportDirectory().appendingPathComponent("audit-log.jsonl"), maxEntries: Int = 500) {
        self.fileURL = fileURL
        self.maxEntries = maxEntries
        load()
    }

    /// 平摊压缩阈值：500 条上限时第 600 条触发一次裁剪（回落到 500），99% 的写入只是追加一行。
    private var trimThreshold: Int { max(maxEntries + maxEntries / 5, maxEntries + 1) }

    /// 等 I/O 队列排空（同一进程内「写完即可读到」；测试用它取确定性文件状态）。
    func flush() {
        Self.ioQueue.sync {}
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
        }
        guard fileURL != nil else { return }
        fileLineCount += 1
        if fileLineCount >= trimThreshold {
            fileLineCount = maxEntries
            compact(entries)
        } else {
            append(entry)
        }
    }

    public func clear() {
        entries.removeAll()
        fileLineCount = 0
        if let fileURL {
            // 先排空：删除之后才不会有排队的追加把文件重新建出来。
            flush()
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
        flush()
        // O_NOFOLLOW：日志路径被替换为符号链接时直接失败，不读目标文件。
        let fd = open(fileURL.path, O_RDONLY | O_NOFOLLOW)
        guard fd >= 0 else { return }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        // 日志由本进程轮转，但外部文件可能被异常放大；只读尾部 4MB，避免主线程启动 OOM。
        let limit: UInt64 = 4 * 1024 * 1024
        guard let size = try? handle.seekToEnd() else { return }
        let readSize: UInt64 = min(size, limit)
        let windowStart = size - readSize
        // 截断读取只有首行可能是残行：起点前一字节是换行（或窗口首字节就是换行）说明窗口从行首开始，不能丢行。
        var startsMidLine = false
        if windowStart > 0 {
            try? handle.seek(toOffset: windowStart - 1)
            startsMidLine = ((try? handle.read(upToCount: 1)) ?? nil)?.first != 0x0A
        }
        try? handle.seek(toOffset: windowStart)
        let data = (try? handle.readToEnd()) ?? Data()
        // 尾部截断可能从多字节 UTF-8 字符中间切开：用不可失败的解码（坏字节变成 U+FFFD），
        // 否则 String(data:encoding:) 返回 nil，整份日志被静默清空。
        var lines = String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline)
        if startsMidLine, data.first != 0x0A, !lines.isEmpty { lines.removeFirst() }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        var loaded: [AuditEntry] = []
        for line in lines {
            guard let lineData = String(line).data(using: .utf8), let entry = try? decoder.decode(AuditEntry.self, from: lineData) else { continue }
            loaded.append(entry)
        }
        fileLineCount = loaded.count
        entries = Array(loaded.suffix(maxEntries))
    }

    /// 追加一行（O(1)，实际 open/write 在 I/O 队列上）：仅新建或常规文件可写。
    private func append(_ entry: AuditEntry) {
        guard let fileURL else { return }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        var line: Data
        do {
            line = try encoder.encode(entry)
        } catch {
            lastWriteError = "审计条目编码失败：\(error.localizedDescription)"
            return
        }
        line.append(0x0A)
        let path = fileURL.path
        let directory = fileURL.deletingLastPathComponent()
        // 同步预检：路径被换成符号链接/特殊文件时立即报错并拒绝，不排队、不写目标。
        guard Self.isWritableTarget(path) else {
            lastWriteError = "审计日志不可写或路径是符号链接：\(fileURL.lastPathComponent)"
            return
        }
        Self.ioQueue.async { [weak self] in
            LocalDataLocation.ensureDirectory(directory)
            // O_NOFOLLOW：预检与写入之间被换成符号链接也不会跟随。
            let fd = open(path, O_WRONLY | O_CREAT | O_APPEND | O_NOFOLLOW, 0o600)
            guard fd >= 0 else {
                self?.report("审计日志不可写或路径是符号链接：\(fileURL.lastPathComponent)")
                return
            }
            defer { close(fd) }
            // 第一个字节落盘前就把权限收到 0600：旧版本留下的 0644 不再有暴露窗口。
            _ = fchmod(fd, 0o600)
            guard Self.writeAll(fd, line) else {
                self?.report("写入审计日志失败（短写）")
                return
            }
            self?.report(nil)
        }
    }

    /// 平摊压缩：写满 `maxEntries` 条的 0600 临时文件，再 `rename` 原子替换（无 0644 窗口、无半份文件）。
    private func compact(_ keep: [AuditEntry]) {
        guard let fileURL else { return }
        let path = fileURL.path
        let directory = fileURL.deletingLastPathComponent()
        let tempName = fileURL.lastPathComponent
        guard Self.isWritableTarget(path) else {
            lastWriteError = "审计日志是符号链接，已拒绝重写"
            return
        }
        Self.ioQueue.async { [weak self] in
            LocalDataLocation.ensureDirectory(directory)
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            var payload = Data()
            payload.reserveCapacity(keep.count * 320)
            for entry in keep {
                guard let data = try? encoder.encode(entry) else { continue }
                payload.append(data)
                payload.append(0x0A)
            }
            let temp = directory.appendingPathComponent(".\(tempName).tmp-\(UUID().uuidString)")
            let fd = open(temp.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0o600)
            guard fd >= 0 else {
                self?.report("压缩审计日志失败：无法创建临时文件")
                return
            }
            let written = Self.writeAll(fd, payload)
            fsync(fd)
            close(fd)
            guard written else {
                unlink(temp.path)
                self?.report("压缩审计日志失败：写入不完整")
                return
            }
            // rename 在同一目录内是原子替换，权限随临时文件保持 0600。
            guard rename(temp.path, path) == 0 else {
                unlink(temp.path)
                self?.report("压缩审计日志失败：替换目标失败")
                return
            }
            self?.report(nil)
        }
    }

    /// I/O 队列上的结果要回到主线程写 `@Published` 状态。
    private nonisolated func report(_ message: String?) {
        Task { @MainActor [weak self] in
            self?.lastWriteError = message
        }
    }

    /// 目标必须不存在或是常规文件：符号链接 / FIFO / 目录一律拒绝（配合 open 的 `O_NOFOLLOW`）。
    private nonisolated static func isWritableTarget(_ path: String) -> Bool {
        var info = stat()
        if lstat(path, &info) != 0 { return errno == ENOENT }
        return (info.st_mode & S_IFMT) == S_IFREG
    }

    private nonisolated static func writeAll(_ fd: Int32, _ data: Data) -> Bool {
        data.withUnsafeBytes { buffer -> Bool in
            guard let base = buffer.baseAddress else { return data.isEmpty }
            var offset = 0
            while offset < buffer.count {
                let written = write(fd, base + offset, buffer.count - offset)
                guard written > 0 else { return false }
                offset += written
            }
            return true
        }
    }
}
