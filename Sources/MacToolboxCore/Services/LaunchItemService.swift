import Foundation
import ServiceManagement
import AppKit

public enum LaunchItemError: Error, LocalizedError, Equatable {
    case invalidDraft(String)
    case invalidLabel(String)
    case invalidPath(String)
    case pathNotAllowed(String)
    case alreadyExists(label: String, path: String)
    case writeFailed(String)
    case lintFailed(String)
    case launchctlFailed(String)
    case systemLocked
    case unsupportedScope
    case registrationFailed(String)
    case deletionNotAvailableInTransitionState(String)
    case unsafePrivilegedPath(path: String, reason: String)

    public var errorDescription: String? {
        switch self {
        case .invalidDraft(let reason): return reason
        case .invalidLabel(let label): return "LaunchAgent Label 不合法：\(label)"
        case .invalidPath(let path): return "plist 路径不合法：\(InputValidator.sanitizeForLog(path))"
        case .pathNotAllowed(let path): return "仅允许操作用户级 LaunchAgents 目录内的 plist：\(InputValidator.sanitizeForLog(path))"
        case .alreadyExists(let label, let path): return "已存在同 Label 的 LaunchAgent（\(label)）：\(path)"
        case .writeFailed(let reason): return "写入 plist 失败：\(reason)"
        case .lintFailed(let output): return "plutil 校验失败：\(InputValidator.sanitizeForLog(output, maxLength: 200))"
        case .launchctlFailed(let output): return "launchctl 执行失败：\(InputValidator.sanitizeForLog(output.isEmpty ? "无输出" : output, maxLength: 200))"
        case .systemLocked: return "该系统启动项受 SIP 保护（系统锁定，只读），禁止启停与删除"
        case .unsupportedScope: return "该来源不支持此操作"
        case .registrationFailed(let reason): return "登录项注册失败：\(reason)"
        case .deletionNotAvailableInTransitionState(let path):
            return "当前为系统授权对话框模式（未部署持久化 Helper）：不提供系统级 plist 删除；请经 Finder 认证后手动移入废纸篓：\(path)"
        case .unsafePrivilegedPath(let path, let reason):
            return "拒绝以管理员权限操作该 plist（\(reason)）：\(InputValidator.sanitizeForLog(path))"
        }
    }
}

/// 启动项目录映射（测试可注入临时目录；生产用 `.system`）。
public struct LaunchItemDirectories: Sendable, Equatable {
    public var userAgent: String
    public var globalAgent: String
    public var globalDaemon: String

    public init(userAgent: String, globalAgent: String, globalDaemon: String) {
        self.userAgent = userAgent
        self.globalAgent = globalAgent
        self.globalDaemon = globalDaemon
    }

    public static let system = LaunchItemDirectories(
        userAgent: NSHomeDirectory() + "/Library/LaunchAgents",
        globalAgent: "/Library/LaunchAgents",
        globalDaemon: "/Library/LaunchDaemons"
    )

    /// 可删除/可写的目录；`/System/Library` 两类固定返回 nil（SIP 只读）。
    public func deletableDirectory(for scope: LaunchItemScope) -> String? {
        switch scope {
        case .userAgent: return userAgent
        case .globalAgent: return globalAgent
        case .globalDaemon: return globalDaemon
        case .systemAgent, .systemDaemon: return nil
        }
    }
}

/// 单个启动项的删除路径规划。
public enum LaunchItemDeletionPlan: Sendable, Equatable {
    case userAgent(path: String)
    /// 需要一次管理员授权的 `/Library` 项。
    case privileged(path: String)
    case skipped(reason: String)
}

/// 启动项枚举、状态合并、用户级 LaunchAgent 增删改、SMAppService 登录项注册。
public final class LaunchItemService: @unchecked Sendable {
    private let executor: any SystemCommandExecuting
    private let fileManager: FileManager
    private let directories: LaunchItemDirectories

    public init(executor: any SystemCommandExecuting = SafeProcessRunner.shared, fileManager: FileManager = .default, directories: LaunchItemDirectories = .system) {
        self.executor = executor
        self.fileManager = fileManager
        self.directories = directories
    }

    public var userAgentsDirectory: String { directories.userAgent }

    private var guiDomain: String { "gui/\(getuid())" }

    // MARK: 枚举

    /// 枚举六类来源（含用户/系统 LaunchAgents、LaunchDaemons 与系统锁定项），并合并 launchctl 状态。
    public func listItems() async -> [LaunchItem] {
        async let userListResult = try? executor.run(.launchctl, ["list"], timeout: 8)
        async let sysPrintResult = try? executor.run(.launchctl, ["print", "system"], timeout: 15)
        async let guiDisabledResult = try? executor.run(.launchctl, ["print-disabled", guiDomain], timeout: 8)
        async let sysDisabledResult = try? executor.run(.launchctl, ["print-disabled", "system"], timeout: 8)

        let userRuntime = LaunchctlOutputParser.parseList((await userListResult)?.stdout ?? "")
        let sysRuntime = LaunchctlOutputParser.parsePrintServices((await sysPrintResult)?.stdout ?? "")
        let guiDisabled = LaunchctlOutputParser.parseDisabled((await guiDisabledResult)?.stdout ?? "")
        let sysDisabled = LaunchctlOutputParser.parseDisabled((await sysDisabledResult)?.stdout ?? "")

        var items: [LaunchItem] = []
        for scope in LaunchItemScope.allCases {
            let dir = directories.deletableDirectory(for: scope) ?? scope.directoryPath
            let names = ((try? fileManager.contentsOfDirectory(atPath: dir)) ?? [])
                .filter { $0.hasSuffix(".plist") }
                .sorted()
            for name in names {
                let path = dir + "/" + name
                guard var item = LaunchdPlistParser.item(forFileAt: path, scope: scope, fileManager: fileManager) else { continue }
                if scope.runsInSystemDomain {
                    item = LaunchctlOutputParser.merge(base: item, runtime: sysRuntime, disabled: sysDisabled)
                } else {
                    item = LaunchctlOutputParser.merge(base: item, runtime: userRuntime, disabled: guiDisabled)
                }
                items.append(item)
            }
        }
        return items
    }

    // MARK: SMAppService 登录项

    public func loginItemStatus() -> LoginItemRegistrationState {
        switch SMAppService.mainApp.status {
        case .enabled: return .enabled
        case .notRegistered: return .notRegistered
        case .requiresApproval: return .requiresApproval
        case .notFound: return .notFound
        @unknown default: return .unknown
        }
    }

    public func registerLoginItem() throws {
        do {
            try SMAppService.mainApp.register()
        } catch {
            throw LaunchItemError.registrationFailed(error.localizedDescription)
        }
    }

    public func unregisterLoginItem() throws {
        do {
            try SMAppService.mainApp.unregister()
        } catch {
            throw LaunchItemError.registrationFailed(error.localizedDescription)
        }
    }

    @MainActor
    public func openLoginItemsSettings() {
        if let url = SystemSettingsPane.loginItems.url {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: 用户级 LaunchAgent 添加/删除/启停

    public func addUserAgent(_ draft: LaunchAgentDraft) async throws -> LaunchItem {
        if let error = draft.validationError(fileManager: fileManager) {
            throw LaunchItemError.invalidDraft(error)
        }
        let dir = userAgentsDirectory
        do {
            try fileManager.createDirectory(atPath: dir, withIntermediateDirectories: true)
        } catch {
            throw LaunchItemError.writeFailed(error.localizedDescription)
        }
        let path = dir + "/" + draft.plistFileName
        guard !fileManager.fileExists(atPath: path) else {
            throw LaunchItemError.alreadyExists(label: draft.label, path: path)
        }
        let data = try LaunchdPlistParser.buildPlistData(for: draft, fileManager: fileManager)
        do {
            try data.write(to: URL(fileURLWithPath: path), options: .atomic)
        } catch {
            throw LaunchItemError.writeFailed(error.localizedDescription)
        }
        // plutil -lint 双重校验
        let lint = try? await executor.run(.plutil, ["-lint", path], timeout: 5)
        if lint?.exitCode != 0 {
            try? fileManager.removeItem(atPath: path)
            throw LaunchItemError.lintFailed(lint?.combinedOutput ?? "plutil 不可用")
        }
        let domain = guiDomain
        var bootstrap = try await executor.run(.launchctl, ["bootstrap", domain, path], timeout: 8)
        if !bootstrap.succeeded && (bootstrap.combinedOutput.localizedCaseInsensitiveContains("already") || bootstrap.combinedOutput.localizedCaseInsensitiveContains("37:")) {
            _ = try? await executor.run(.launchctl, ["bootout", "\(domain)/\(draft.label)"], timeout: 8)
            bootstrap = try await executor.run(.launchctl, ["bootstrap", domain, path], timeout: 8)
        }
        if !bootstrap.succeeded {
            try? fileManager.removeItem(atPath: path)
            throw LaunchItemError.launchctlFailed(bootstrap.combinedOutput.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        _ = try? await executor.run(.launchctl, ["enable", "\(domain)/\(draft.label)"], timeout: 5)
        var item = LaunchdPlistParser.item(forFileAt: path, scope: .userAgent, fileManager: fileManager)
            ?? LaunchItem(id: "userAgent|\(path)", label: draft.label, plistPath: path, scope: .userAgent)
        let runtimeResult = try? await executor.run(.launchctl, ["list"], timeout: 8)
        item = LaunchctlOutputParser.merge(base: item, runtime: LaunchctlOutputParser.parseList(runtimeResult?.stdout ?? ""), disabled: [:])
        return item
    }

    public func setUserAgentEnabled(label: String, path: String, enabled: Bool) async throws {
        try validateUserAgentLocation(path)
        guard InputValidator.isValidLaunchLabel(label) else { throw LaunchItemError.invalidLabel(label) }
        let domain = guiDomain
        if enabled {
            let enable = try await executor.run(.launchctl, ["enable", "\(domain)/\(label)"], timeout: 8)
            if !enable.succeeded { throw LaunchItemError.launchctlFailed(enable.combinedOutput) }
            let boot = try await executor.run(.launchctl, ["bootstrap", domain, path], timeout: 8)
            if !boot.succeeded {
                let text = boot.combinedOutput
                let alreadyLoaded = text.localizedCaseInsensitiveContains("already") || text.contains("37:") || text.contains("5: Input/output error")
                if alreadyLoaded {
                    let kick = try await executor.run(.launchctl, ["kickstart", "-k", "\(domain)/\(label)"], timeout: 8)
                    if !kick.succeeded { throw LaunchItemError.launchctlFailed(kick.combinedOutput) }
                } else {
                    throw LaunchItemError.launchctlFailed(text)
                }
            }
        } else {
            let disable = try await executor.run(.launchctl, ["disable", "\(domain)/\(label)"], timeout: 8)
            if !disable.succeeded { throw LaunchItemError.launchctlFailed(disable.combinedOutput) }
            // 停止正在运行的实例；未加载时 bootout 会报错，这里忽略并由上层刷新回读状态。
            _ = try? await executor.run(.launchctl, ["bootout", "\(domain)/\(label)"], timeout: 8)
        }
    }

    /// 删除用户级 LaunchAgent：先 bootout，再移入废纸篓（可恢复，不做静默 rm）。
    @discardableResult
    public func removeUserAgent(label: String, path: String) async throws -> URL {
        try validateUserAgentLocation(path)
        guard InputValidator.isValidLaunchLabel(label) else { throw LaunchItemError.invalidLabel(label) }
        guard fileManager.fileExists(atPath: path) else {
            throw LaunchItemError.invalidPath(path)
        }
        if label == (URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent) || !label.isEmpty {
            _ = try? await executor.run(.launchctl, ["bootout", "\(guiDomain)/\(label)"], timeout: 8)
        }
        var resulting: NSURL?
        do {
            try fileManager.trashItem(at: URL(fileURLWithPath: path), resultingItemURL: &resulting)
        } catch {
            throw LaunchItemError.writeFailed("移入废纸篓失败：\(error.localizedDescription)")
        }
        return (resulting as URL?) ?? URL(fileURLWithPath: path)
    }

    // MARK: 全局（/Library）项

    /// 通过系统管理员授权对话框启停 `/Library/LaunchAgents` 或 `/Library/LaunchDaemons` 项。
    public func togglePrivilegedItem(_ item: LaunchItem, enabled: Bool) async throws {
        guard !item.scope.isSystemProtected else { throw LaunchItemError.systemLocked }
        guard item.scope == .globalAgent || item.scope == .globalDaemon else { throw LaunchItemError.unsupportedScope }
        guard InputValidator.isValidLaunchLabel(item.label) else { throw LaunchItemError.invalidLabel(item.label) }
        // 系统级启停会以 root 加载 plist：路径、类型、属主必须全部通过校验，否则直接拒绝。
        let plistPath = try Self.validatedPrivilegedPlistPath(item.plistPath, directory: item.scope.directoryPath)
        let domain = item.scope == .globalDaemon ? "system" : guiDomain
        var commands: [PrivilegedCommand] = []
        if enabled {
            commands.append(PrivilegedCommand(tool: .launchctl, arguments: ["enable", "\(domain)/\(item.label)"]))
            if item.state == .running || item.state == .loaded {
                commands.append(PrivilegedCommand(tool: .launchctl, arguments: ["kickstart", "-k", "\(domain)/\(item.label)"]))
            } else {
                commands.append(PrivilegedCommand(tool: .launchctl, arguments: ["bootstrap", domain, plistPath]))
            }
        } else {
            commands.append(PrivilegedCommand(tool: .launchctl, arguments: ["disable", "\(domain)/\(item.label)"]))
            // 未加载时 bootout 必然失败：显式允许忽略，但不能吞掉 disable 的失败。
            commands.append(PrivilegedCommand(tool: .launchctl, arguments: ["bootout", "\(domain)/\(item.label)"], allowsFailure: true))
        }
        let result = try await executor.runPrivilegedBatch(commands, timeout: 30)
        if result.timedOut { throw CommandError.timedOut(executable: "launchctl", seconds: 30) }
        if result.exitCode != 0 {
            let text = result.stderr.isEmpty ? result.stdout : result.stderr
            if text.localizedCaseInsensitiveContains("no such process") || text.localizedCaseInsensitiveContains("not loaded") {
                return
            }
            throw LaunchItemError.launchctlFailed(text)
        }
    }

    /// 过渡态：系统级 plist 删除不提供自动化通道（没有受控特权助手时不得以 rm/任意路径写入越权）。
    public func deletePrivilegedItem(_ item: LaunchItem) async throws {
        guard !item.scope.isSystemProtected else { throw LaunchItemError.systemLocked }
        guard item.scope == .globalAgent || item.scope == .globalDaemon else { throw LaunchItemError.unsupportedScope }
        throw LaunchItemError.deletionNotAvailableInTransitionState(item.plistPath)
    }

    // MARK: 批量删除

    /// 批量删除启动项：
    /// - `~/Library/LaunchAgents`：先 `launchctl bootout`，再移入废纸篓（可恢复）；
    /// - `/Library/LaunchAgents`、`/Library/LaunchDaemons`：全部合并为**一次**管理员授权，`bootout` 后 `mv` 进废纸篓；
    /// - `/System/Library`、`com.apple.*`、带 SIP restricted 标记、路径不合法或软链：直接 skipped，绝不尝试删除。
    /// 每一项都先做静态校验再动手；结束后按「源文件是否还在」判定真实结果（不信任命令退出码）。
    public func deleteItems(_ items: [LaunchItem]) async -> BatchActionResult {
        guard !items.isEmpty else { return .empty }
        var seen = Set<String>()
        let unique = items.filter { seen.insert($0.id).inserted }
        var order: [String: Int] = [:]
        for (index, item) in unique.enumerated() { order[item.id] = index }

        var results: [LaunchItemDeletion] = []
        var privilegedJobs: [(item: LaunchItem, path: String, destination: String)] = []
        for item in unique {
            switch Self.deletionPlan(for: item, directories: directories) {
            case .skipped(let reason):
                results.append(LaunchItemDeletion(item: item, status: .skipped, message: reason))
            case .userAgent(let path):
                results.append(await deleteUserAgentItem(item, path: path))
            case .privileged(let path):
                privilegedJobs.append((item: item, path: path, destination: trashDestination(for: path)))
            }
        }
        if !privilegedJobs.isEmpty {
            results.append(contentsOf: await deletePrivilegedItems(privilegedJobs))
        }
        return BatchActionResult(items: results.sorted { (order[$0.id] ?? 0) < (order[$1.id] ?? 0) })
    }

    /// 删除规划（纯校验，可单测）：不合规项一律 skipped 并给出原因，不做任何系统写入。
    public static func deletionPlan(for item: LaunchItem, directories: LaunchItemDirectories = .system) -> LaunchItemDeletionPlan {
        guard !item.scope.isSystemProtected else {
            return .skipped(reason: "系统启动项目录（/System/Library）受 SIP 保护，只读")
        }
        guard !item.label.hasPrefix("com.apple.") else {
            return .skipped(reason: "Apple 系统启动项（com.apple.*）不提供删除")
        }
        guard InputValidator.isValidLaunchLabel(item.label) else {
            return .skipped(reason: "Label 不合法：\(InputValidator.sanitizeForLog(item.label, maxLength: 80))")
        }
        guard let directory = directories.deletableDirectory(for: item.scope) else {
            return .skipped(reason: "该来源不支持删除")
        }
        do {
            let path = try validatedDeletablePlistPath(item.plistPath, directory: directory)
            switch item.scope {
            case .userAgent: return .userAgent(path: path)
            case .globalAgent, .globalDaemon: return .privileged(path: path)
            case .systemAgent, .systemDaemon: return .skipped(reason: "系统启动项目录受 SIP 保护，只读")
            }
        } catch {
            return .skipped(reason: error.localizedDescription)
        }
    }

    private func deleteUserAgentItem(_ item: LaunchItem, path: String) async -> LaunchItemDeletion {
        _ = try? await executor.run(.launchctl, ["bootout", "\(guiDomain)/\(item.label)"], timeout: 8)
        var resulting: NSURL?
        do {
            try fileManager.trashItem(at: URL(fileURLWithPath: path), resultingItemURL: &resulting)
            let trashPath = (resulting as URL?)?.path ?? path
            return LaunchItemDeletion(item: item, status: .deleted, message: "已移入废纸篓", trashPath: trashPath)
        } catch {
            return LaunchItemDeletion(item: item, status: .failed, message: "移入废纸篓失败：\(error.localizedDescription)")
        }
    }

    private func deletePrivilegedItems(_ jobs: [(item: LaunchItem, path: String, destination: String)]) async -> [LaunchItemDeletion] {
        var commands: [PrivilegedCommand] = []
        for job in jobs {
            let domain = job.item.scope == .globalDaemon ? "system" : guiDomain
            commands.append(PrivilegedCommand(tool: .launchctl, arguments: ["bootout", "\(domain)/\(job.item.label)"], allowsFailure: true))
            commands.append(PrivilegedCommand(tool: .mv, arguments: ["-n", job.path, job.destination], allowsFailure: true))
        }
        var authorizationFailure: String?
        do {
            let result = try await executor.runPrivilegedBatch(commands, timeout: 60)
            if result.timedOut { authorizationFailure = "管理员授权超时（60 秒）" }
        } catch {
            authorizationFailure = error.localizedDescription
        }
        return jobs.map { job in
            if !fileManager.fileExists(atPath: job.path) {
                return LaunchItemDeletion(item: job.item, status: .deleted, message: "已移入废纸篓", trashPath: job.destination)
            }
            if let authorizationFailure {
                return LaunchItemDeletion(item: job.item, status: .failed, message: authorizationFailure)
            }
            return LaunchItemDeletion(item: job.item, status: .failed, message: "管理员授权已通过，但文件仍在原处（目标冲突或权限不足）")
        }
    }

    /// 废纸篓目标路径：带时间戳避免覆盖同名 plist（`mv -n` 兜底，冲突时保留源文件）。
    private func trashDestination(for path: String) -> String {
        let name = (path as NSString).lastPathComponent
        let base = name.hasSuffix(".plist") ? String(name.dropLast(6)) : name
        let stamp = Self.trashStampFormatter.string(from: Date())
        return NSHomeDirectory() + "/.Trash/" + base + " " + stamp + ".plist"
    }

    private static let trashStampFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HHmmss"
        return formatter
    }()

    // MARK: 删除路径护栏

    /// 批量删除/系统级移入废纸篓前必须通过的路径校验：
    /// 1. 绝对路径、无 `..` 与控制字符；
    /// 2. 扩展名为 `.plist`；
    /// 3. 父目录严格等于目标目录（不是 `hasPrefix`）；
    /// 4. `lstat` 判定为常规文件（拒绝符号链接、FIFO、目录与缺失文件）；
    /// 5. 不带 SIP `restricted` 标记（`/System` 与受保护项）。
    public static func validatedDeletablePlistPath(_ path: String, directory: String) throws -> String {
        guard InputValidator.isValidAbsolutePath(path) else {
            throw LaunchItemError.invalidPath(path)
        }
        let dirURL = URL(fileURLWithPath: directory).standardizedFileURL
        let fileURL = URL(fileURLWithPath: path).standardizedFileURL
        guard fileURL.pathExtension.lowercased() == "plist" else {
            throw LaunchItemError.unsafePrivilegedPath(path: path, reason: "扩展名不是 .plist")
        }
        guard fileURL.deletingLastPathComponent().path == dirURL.path else {
            throw LaunchItemError.unsafePrivilegedPath(path: path, reason: "父目录不是 \(directory)")
        }
        // 父目录本身也必须是真实目录：standardized 不解析符号链接。
        guard fileURL.deletingLastPathComponent().resolvingSymlinksInPath().path == dirURL.resolvingSymlinksInPath().path else {
            throw LaunchItemError.unsafePrivilegedPath(path: path, reason: "父目录经符号链接解析后不是 \(directory)")
        }
        var info = stat()
        guard lstat(fileURL.path, &info) == 0 else {
            throw LaunchItemError.unsafePrivilegedPath(path: path, reason: "无法读取文件属性（lstat 失败）")
        }
        guard (info.st_mode & S_IFMT) == S_IFREG else {
            throw LaunchItemError.unsafePrivilegedPath(path: path, reason: "不是常规文件（符号链接或特殊文件）")
        }
        guard (info.st_flags & Self.sipRestrictedFlag) == 0 else {
            throw LaunchItemError.unsafePrivilegedPath(path: path, reason: "文件带 SIP restricted 标记")
        }
        return fileURL.path
    }

    /// `SF_RESTRICTED`（sys/stat.h）：SIP 给受保护文件打的标记。
    private static let sipRestrictedFlag: UInt32 = 0x0008_0000

    // MARK: 签名核验（仅按需调用，不在列表刷新中执行）

    public func signatureStatus(for item: LaunchItem) async -> String {
        guard let path = item.programPath, FileManager.default.fileExists(atPath: path) else {
            return "无关联可执行文件"
        }
        do {
            let result = try await executor.run(.codesign, ["--verify", "--verbose=2", path], timeout: 8)
            if result.succeeded { return "签名有效" }
            let text = result.combinedOutput
            if text.localizedCaseInsensitiveContains("not signed at all") {
                return "未签名"
            }
            return "签名校验失败"
        } catch {
            return "签名校验不可用"
        }
    }

    // MARK: 路径护栏

    /// 校验「将以 root 加载」的系统级 plist 路径。返回标准化后的路径供 launchctl 使用。
    /// 规则（任一不满足即拒绝）：
    /// 1. 绝对路径、无 `..`、无控制字符；
    /// 2. `standardizedFileURL` 的父目录严格等于目标目录（不是 `hasPrefix`）；
    /// 3. 扩展名为 `.plist`；
    /// 4. `lstat` 判定为常规文件（拒绝符号链接、FIFO、目录）；
    /// 5. 属主为 root，且组/其他用户不可写。
    public static func validatedPrivilegedPlistPath(_ path: String, directory: String) throws -> String {
        guard InputValidator.isValidAbsolutePath(path) else {
            throw LaunchItemError.invalidPath(path)
        }
        let dirURL = URL(fileURLWithPath: directory).standardizedFileURL
        let fileURL = URL(fileURLWithPath: path).standardizedFileURL
        guard fileURL.pathExtension.lowercased() == "plist" else {
            throw LaunchItemError.unsafePrivilegedPath(path: path, reason: "扩展名不是 .plist")
        }
        guard fileURL.deletingLastPathComponent().path == dirURL.path else {
            throw LaunchItemError.unsafePrivilegedPath(path: path, reason: "不在系统级目录 \(directory) 内")
        }
        guard fileURL.deletingLastPathComponent().resolvingSymlinksInPath().path == dirURL.resolvingSymlinksInPath().path else {
            throw LaunchItemError.unsafePrivilegedPath(path: path, reason: "父目录经符号链接解析后不在 \(directory) 内")
        }
        var info = stat()
        guard lstat(fileURL.path, &info) == 0 else {
            throw LaunchItemError.unsafePrivilegedPath(path: path, reason: "无法读取文件属性（lstat 失败）")
        }
        guard (info.st_mode & S_IFMT) == S_IFREG else {
            throw LaunchItemError.unsafePrivilegedPath(path: path, reason: "不是常规文件（可能是符号链接或特殊文件）")
        }
        guard info.st_uid == 0 else {
            throw LaunchItemError.unsafePrivilegedPath(path: path, reason: "属主不是 root")
        }
        guard (info.st_mode & (S_IWGRP | S_IWOTH)) == 0 else {
            throw LaunchItemError.unsafePrivilegedPath(path: path, reason: "文件对组或其他用户可写")
        }
        return fileURL.path
    }

    private func validateUserAgentLocation(_ path: String) throws {
        guard InputValidator.isValidAbsolutePath(path) else { throw LaunchItemError.invalidPath(path) }
        let dirURL = URL(fileURLWithPath: userAgentsDirectory).standardizedFileURL
        let fileURL = URL(fileURLWithPath: path).standardizedFileURL
        guard fileURL.pathExtension.lowercased() == "plist" else { throw LaunchItemError.pathNotAllowed(path) }
        guard fileURL.deletingLastPathComponent().path == dirURL.path else { throw LaunchItemError.pathNotAllowed(path) }
        // 解析符号链接后仍须位于同一目录（防止 plist 是指向任意位置的符号链接）。
        let resolvedDir = dirURL.resolvingSymlinksInPath().path
        let resolvedFile = fileURL.resolvingSymlinksInPath()
        guard resolvedFile.deletingLastPathComponent().path == resolvedDir else {
            throw LaunchItemError.pathNotAllowed(path)
        }
    }
}
