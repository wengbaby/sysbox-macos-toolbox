import Foundation
import Darwin

// MARK: - 白名单系统工具

/// 核心层允许调用的系统工具白名单（绝对路径）。
/// 任何未在此枚举中的可执行文件都不会被 `SystemCommandExecuting` 调用。
public enum SystemTool: String, Sendable, CaseIterable, Hashable {
    case networksetup = "/usr/sbin/networksetup"
    case scutil = "/usr/sbin/scutil"
    case dscacheutil = "/usr/sbin/dscacheutil"
    case launchctl = "/bin/launchctl"
    case killall = "/usr/bin/killall"
    case kill = "/bin/kill"
    case ping = "/sbin/ping"
    case dig = "/usr/bin/dig"
    case lsof = "/usr/sbin/lsof"
    case nettop = "/usr/bin/nettop"
    case pmset = "/usr/bin/pmset"
    case ps = "/bin/ps"
    case plutil = "/usr/bin/plutil"
    case codesign = "/usr/bin/codesign"
    case defaults = "/usr/bin/defaults"
    case qlmanage = "/usr/bin/qlmanage"
    case vmStat = "/usr/bin/vm_stat"
    case route = "/sbin/route"
    case netstat = "/usr/sbin/netstat"
    /// 仅用于命令执行器的超时回归测试，不参与任何业务逻辑。
    case sleep = "/bin/sleep"

    /// 允许通过管理员授权（osascript 提权路径）执行的工具子集。
    public static let privilegedAllowed: Set<SystemTool> = [
        .networksetup, .launchctl, .dscacheutil, .killall, .kill, .pmset
    ]
}

// MARK: - 结果与错误

public struct CommandResult: Sendable, Equatable {
    public let executable: String
    public let arguments: [String]
    public let exitCode: Int32
    public let stdout: String
    public let stderr: String
    public let timedOut: Bool
    public let duration: TimeInterval

    public init(executable: String, arguments: [String], exitCode: Int32, stdout: String, stderr: String, timedOut: Bool = false, duration: TimeInterval = 0) {
        self.executable = executable
        self.arguments = arguments
        self.exitCode = exitCode
        self.stdout = stdout
        self.stderr = stderr
        self.timedOut = timedOut
        self.duration = duration
    }

    public var succeeded: Bool { exitCode == 0 && !timedOut }

    public var combinedOutput: String {
        switch (stdout.isEmpty, stderr.isEmpty) {
        case (true, true): return ""
        case (false, true): return stdout
        case (true, false): return stderr
        case (false, false): return stdout + "\n" + stderr
        }
    }

    /// 非零退出或超时抛出结构化错误；成功时返回自身。
    @discardableResult
    public func checkSuccess() throws -> CommandResult {
        if timedOut {
            throw CommandError.timedOut(executable: executable, seconds: duration)
        }
        guard exitCode == 0 else {
            throw CommandError.nonZeroExit(executable: executable, code: exitCode, stderr: stderr.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return self
    }
}

public enum CommandError: Error, LocalizedError, Equatable, Sendable {
    case toolNotAllowed(String)
    case invalidArgument(String)
    case launchFailed(String)
    case timedOut(executable: String, seconds: TimeInterval)
    case authorizationCancelled
    case authorizationFailed(String)
    case nonZeroExit(executable: String, code: Int32, stderr: String)

    public var errorDescription: String? {
        switch self {
        case .toolNotAllowed(let name): return "未在白名单中的可执行文件：\(name)"
        case .invalidArgument(let reason): return "参数校验失败：\(reason)"
        case .launchFailed(let reason): return "无法启动系统工具：\(reason)"
        case .timedOut(let executable, let seconds): return "系统工具执行超时（\(URL(fileURLWithPath: executable).lastPathComponent)，\(String(format: "%.1f", seconds)) 秒）"
        case .authorizationCancelled: return "已取消管理员授权，未执行任何更改"
        case .authorizationFailed(let reason): return "管理员授权失败：\(reason)"
        case .nonZeroExit(let executable, let code, let stderr):
            let name = URL(fileURLWithPath: executable).lastPathComponent
            let detail = stderr.isEmpty ? "无错误输出" : String(stderr.prefix(240))
            return "\(name) 退出码 \(code)：\(detail)"
        }
    }
}

// MARK: - 提权命令与参数引用

/// 通过受控提权路径（过渡态：macOS 系统管理员授权对话框）执行的白名单命令。
public struct PrivilegedCommand: Sendable, Equatable, Hashable {
    public let tool: SystemTool
    public let arguments: [String]

    public init(tool: SystemTool, arguments: [String]) {
        self.tool = tool
        self.arguments = arguments
    }
}

/// POSIX 单引号引用（纯函数，可单测）。
/// 注意：引用只解决「一个已通过校验的参数被当作字面量」的问题；
/// 业务参数在进入命令构造前仍须经过 `InputValidator` 校验。
public enum ShellQuoting {
    public static func posixSingleQuote(_ argument: String) throws -> String {
        guard !argument.contains("\0") else {
            throw CommandError.invalidArgument("参数包含 NUL 字符")
        }
        guard !argument.contains("\n"), !argument.contains("\r") else {
            throw CommandError.invalidArgument("参数包含换行符")
        }
        return "'" + argument.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    public static func join(_ executable: String, _ arguments: [String]) throws -> String {
        let quoted = try arguments.map(posixSingleQuote)
        return ([executable] + quoted).joined(separator: " ")
    }

    /// 将任意字符串转为 AppleScript 双引号字面量内容（不包含外层引号）。
    public static func appleScriptEscaped(_ text: String) -> String {
        text.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: "\r", with: "\\r")
    }
}

// MARK: - 执行协议

/// 所有系统命令的统一入口。业务层只依赖本协议，便于测试注入。
public protocol SystemCommandExecuting: Sendable {
    func run(_ tool: SystemTool, arguments: [String], timeout: TimeInterval) async throws -> CommandResult
    func runPrivileged(_ tool: SystemTool, arguments: [String], timeout: TimeInterval) async throws -> CommandResult
    func runPrivilegedBatch(_ commands: [PrivilegedCommand], timeout: TimeInterval) async throws -> CommandResult
}

public extension SystemCommandExecuting {
    func run(_ tool: SystemTool, _ arguments: [String] = [], timeout: TimeInterval = 15) async throws -> CommandResult {
        try await run(tool, arguments: arguments, timeout: timeout)
    }

    func runPrivileged(_ tool: SystemTool, _ arguments: [String], timeout: TimeInterval = 40) async throws -> CommandResult {
        try await runPrivileged(tool, arguments: arguments, timeout: timeout)
    }

    func runPrivilegedBatch(_ commands: [PrivilegedCommand], timeout: TimeInterval = 60) async throws -> CommandResult {
        try await runPrivilegedBatch(commands, timeout: timeout)
    }
}

// MARK: - 安全 Process 封装

/// 参数数组 + 精简环境 + 超时终止 + 输出截断的 Process 封装。
/// 不经过 shell，不做字符串拼接（提权路径除外，见 `runPrivilegedBatch` 的严格引用与白名单）。
public struct SafeProcessRunner: SystemCommandExecuting, @unchecked Sendable {
    public static let shared = SafeProcessRunner()

    public let defaultTimeout: TimeInterval
    public let maxOutputBytes: Int

    public init(defaultTimeout: TimeInterval = 15, maxOutputBytes: Int = 4 * 1024 * 1024) {
        self.defaultTimeout = defaultTimeout
        self.maxOutputBytes = maxOutputBytes
    }

    public func run(_ tool: SystemTool, arguments: [String], timeout: TimeInterval) async throws -> CommandResult {
        let path = tool.rawValue
        let limit = maxOutputBytes
        let env = Self.sanitizedEnvironment()
        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<CommandResult, Error>) in
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    let result = try Self.execute(path: path, arguments: arguments, timeout: timeout, maxOutputBytes: limit, environment: env)
                    continuation.resume(returning: result)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    public func runPrivileged(_ tool: SystemTool, arguments: [String], timeout: TimeInterval) async throws -> CommandResult {
        try await runPrivilegedBatch([PrivilegedCommand(tool: tool, arguments: arguments)], timeout: timeout)
    }

    public func runPrivilegedBatch(_ commands: [PrivilegedCommand], timeout: TimeInterval) async throws -> CommandResult {
        guard !commands.isEmpty else {
            throw CommandError.invalidArgument("提权命令列表为空")
        }
        var shellFragments: [String] = []
        for command in commands {
            try Self.validatePrivileged(command)
            let fraction = try ShellQuoting.join(command.tool.rawValue, command.arguments)
            shellFragments.append(fraction)
        }
        let joined = shellFragments.joined(separator: "; ")
        let script = "do shell script \"\(ShellQuoting.appleScriptEscaped(joined))\" with administrator privileges"
        let env = Self.sanitizedEnvironment()
        let raw = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<CommandResult, Error>) in
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    let result = try Self.execute(path: "/usr/bin/osascript", arguments: ["-e", script], timeout: timeout + 90, maxOutputBytes: 256 * 1024, environment: env)
                    continuation.resume(returning: result)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
        if raw.timedOut {
            return raw
        }
        guard raw.exitCode == 0 else {
            let err = raw.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            if err.contains("-128") || err.localizedCaseInsensitiveContains("User canceled") || err.localizedCaseInsensitiveContains("User cancelled") {
                throw CommandError.authorizationCancelled
            }
            if raw.exitCode == 1 && (err.localizedCaseInsensitiveContains("execution error") || err.localizedCaseInsensitiveContains("not authorized") || err.localizedCaseInsensitiveContains("authorization")) {
                // 用户取消在部分系统版本只返回 execution error (-128)，上面已优先匹配；其余归为授权失败/命令失败。
                if err.contains("(-128)") || err.contains("-128") {
                    throw CommandError.authorizationCancelled
                }
                if err.localizedCaseInsensitiveContains("not authorized") || err.localizedCaseInsensitiveContains("authorization") {
                    throw CommandError.authorizationFailed(String(err.prefix(200)))
                }
            }
            // osascript 中 do shell script 的非零退出也会报 execution error；保留原始 stderr 供上层诊断。
            if err.localizedCaseInsensitiveContains("execution error") && !err.localizedCaseInsensitiveContains("not authorized") {
                // 无法区分授权失败与命令失败时，优先按命令失败抛出，避免把权限问题误报为取消。
                if err.contains("-60007") || err.contains("-60005") || err.contains("Interaction is not allowed") {
                    throw CommandError.authorizationFailed(String(err.prefix(200)))
                }
            }
            throw CommandError.nonZeroExit(executable: joined, code: raw.exitCode, stderr: err)
        }
        return CommandResult(
            executable: "osascript(privileged)",
            arguments: shellFragments,
            exitCode: 0,
            stdout: raw.stdout,
            stderr: raw.stderr,
            timedOut: false,
            duration: raw.duration
        )
    }

    // MARK: 校验

    public static func validatePrivileged(_ command: PrivilegedCommand) throws {
        guard SystemTool.privilegedAllowed.contains(command.tool) else {
            throw CommandError.toolNotAllowed(command.tool.rawValue)
        }
        guard command.arguments.count <= 64 else {
            throw CommandError.invalidArgument("参数数量过多")
        }
        for argument in command.arguments {
            guard !argument.contains("\0"), !argument.contains("\n"), !argument.contains("\r") else {
                throw CommandError.invalidArgument("参数包含控制字符")
            }
            guard argument.count <= 1024 else {
                throw CommandError.invalidArgument("单个参数过长")
            }
        }
        switch command.tool {
        case .launchctl:
            let allowed: Set<String> = ["bootstrap", "bootout", "enable", "disable", "kickstart", "print-disabled"]
            guard let sub = command.arguments.first, allowed.contains(sub) else {
                throw CommandError.invalidArgument("launchctl 子命令不在白名单内")
            }
        case .kill:
            let allowedSignals: Set<String> = ["-TERM", "-KILL", "-STOP", "-CONT", "-HUP"]
            guard command.arguments.count == 2, allowedSignals.contains(command.arguments[0]),
                  let pid = Int32(command.arguments[1]), pid > 1 else {
                throw CommandError.invalidArgument("kill 仅允许白名单信号与合法 PID")
            }
        default:
            break
        }
    }

    // MARK: 环境与执行

    /// 最小化环境变量：不继承调用方可能携带令牌的敏感环境。
    public static func sanitizedEnvironment() -> [String: String] {
        var env: [String: String] = [
            "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
            "LANG": "en_US.UTF-8",
            "LC_ALL": "en_US.UTF-8"
        ]
        env["HOME"] = NSHomeDirectory()
        env["USER"] = NSUserName()
        env["LOGNAME"] = NSUserName()
        return env
    }

    private static func execute(path: String, arguments: [String], timeout: TimeInterval, maxOutputBytes: Int, environment: [String: String]) throws -> CommandResult {
        let started = Date()
        guard !arguments.contains(where: { $0.contains("\0") }) else {
            throw CommandError.invalidArgument("参数包含 NUL 字符")
        }
        let fileManager = FileManager.default
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: path, isDirectory: &isDirectory), !isDirectory.boolValue,
              fileManager.isExecutableFile(atPath: path) else {
            throw CommandError.launchFailed("可执行文件不存在或不可执行：\(path)")
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.environment = environment
        process.currentDirectoryURL = URL(fileURLWithPath: NSHomeDirectory())
        process.standardInput = FileHandle.nullDevice

        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe

        let outBuffer = LockedBuffer(limit: maxOutputBytes)
        let errBuffer = LockedBuffer(limit: maxOutputBytes)
        outPipe.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            if chunk.isEmpty {
                handle.readabilityHandler = nil
            } else {
                outBuffer.append(chunk)
            }
        }
        errPipe.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            if chunk.isEmpty {
                handle.readabilityHandler = nil
            } else {
                errBuffer.append(chunk)
            }
        }

        do {
            try process.run()
        } catch {
            outPipe.fileHandleForReading.readabilityHandler = nil
            errPipe.fileHandleForReading.readabilityHandler = nil
            throw CommandError.launchFailed(error.localizedDescription)
        }

        let deadline = Date().addingTimeInterval(max(timeout, 0.05))
        var timedOut = false
        while process.isRunning {
            if Date() >= deadline {
                timedOut = true
                process.terminate()
                let grace = Date().addingTimeInterval(0.25)
                while process.isRunning && Date() < grace {
                    usleep(10_000)
                }
                if process.isRunning {
                    kill(process.processIdentifier, SIGKILL)
                }
                break
            }
            usleep(10_000)
        }
        process.waitUntilExit()
        // 等待 readabilityHandler 收尾。
        usleep(25_000)
        outPipe.fileHandleForReading.readabilityHandler = nil
        errPipe.fileHandleForReading.readabilityHandler = nil
        let stdoutData = outBuffer.snapshot()
        let stderrData = errBuffer.snapshot()
        let stdout = String(decoding: stdoutData, as: UTF8.self)
        let stderr = String(decoding: stderrData, as: UTF8.self)
        return CommandResult(
            executable: path,
            arguments: arguments,
            exitCode: timedOut ? -1 : process.terminationStatus,
            stdout: stdout,
            stderr: stderr,
            timedOut: timedOut,
            duration: Date().timeIntervalSince(started)
        )
    }
}

private final class LockedBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()
    private let limit: Int

    init(limit: Int) {
        self.limit = limit
    }

    func append(_ chunk: Data) {
        guard !chunk.isEmpty else { return }
        lock.lock()
        defer { lock.unlock() }
        if data.count < limit {
            let remaining = limit - data.count
            data.append(chunk.prefix(remaining))
        }
    }

    func snapshot() -> Data {
        lock.lock()
        defer { lock.unlock() }
        return data
    }
}
