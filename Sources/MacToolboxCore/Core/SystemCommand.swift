import Foundation
import Darwin

// MARK: - 白名单系统工具

/// 核心层允许调用的系统工具白名单（绝对路径）。
/// 任何未在此枚举中的可执行文件都不会被 `SystemCommandExecuting` 调用。
public enum SystemTool: String, Sendable, CaseIterable, Hashable {
    case networksetup = "/usr/sbin/networksetup"
    case scutil = "/usr/sbin/scutil"
    /// 真实路径是 `/usr/bin/dscacheutil`（`/usr/sbin/dscacheutil` 在 macOS 26 上不存在）。
    case dscacheutil = "/usr/bin/dscacheutil"
    /// 提权：只有 `ipconfig set <enX> DHCP`（续租活跃网卡）这一种形状，见 `validatePrivileged`。
    case ipconfig = "/usr/sbin/ipconfig"
    case launchctl = "/bin/launchctl"
    case killall = "/usr/bin/killall"
    case kill = "/bin/kill"
    case ping = "/sbin/ping"
    /// 只读：IPv6 目标（macOS `ping` 只支持 IPv4）。不进提权白名单。
    case ping6 = "/sbin/ping6"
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
    case mv = "/bin/mv"
    /// 只读：磁盘清理的挂载映像检测（`hdiutil info -plist`）。不进提权白名单。
    case hdiutil = "/usr/bin/hdiutil"
    /// 只读：磁盘清理的有界目录枚举（固定参数、无 shell；卡住的目录由超时 kill）。不进提权白名单。
    case find = "/usr/bin/find"
    /// 只读：一级子目录体积（`du -d 1 -k`）。不进提权白名单。
    case du = "/usr/bin/du"
    /// 仅用于命令执行器的超时回归测试，不参与任何业务逻辑。
    case sleep = "/bin/sleep"

    /// 允许通过管理员授权（osascript 提权路径）执行的工具子集。
    /// 注意：`.pmset` 只有只读调用方（`pmset -g batt` 走非提权路径），不进提权白名单。
    public static let privilegedAllowed: Set<SystemTool> = [
        .networksetup, .ipconfig, .route, .launchctl, .dscacheutil, .killall, .kill, .mv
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
    /// 输出超过执行器的 `maxOutputBytes` 上限而被截断：调用方据此区分「命令只输出这么多」与「被切掉了」。
    public let outputTruncated: Bool

    public init(executable: String, arguments: [String], exitCode: Int32, stdout: String, stderr: String, timedOut: Bool = false, duration: TimeInterval = 0, outputTruncated: Bool = false) {
        self.executable = executable
        self.arguments = arguments
        self.exitCode = exitCode
        self.stdout = stdout
        self.stderr = stderr
        self.timedOut = timedOut
        self.duration = duration
        self.outputTruncated = outputTruncated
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
    /// 明确允许失败的命令（如 `launchctl bootout` 目标未加载、`killall` 目标进程不存在）。
    /// 这类命令在批次里渲染为 `(cmd || true)` 子 shell：自身失败不中断后续步骤，
    /// 也不会掩盖其他命令的失败（区别于把整条批次末尾接 `|| true`）。
    public let allowsFailure: Bool

    public init(tool: SystemTool, arguments: [String], allowsFailure: Bool = false) {
        self.tool = tool
        self.arguments = arguments
        self.allowsFailure = allowsFailure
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

    /// 提权批次的固定错误标签：绝不把拼接后的完整命令行（可能含 PAC 令牌/凭据）放进错误信息。
    public static let privilegedBatchLabel = "privileged-batch"

    public let defaultTimeout: TimeInterval
    public let maxOutputBytes: Int

    public init(defaultTimeout: TimeInterval = 15, maxOutputBytes: Int = 4 * 1024 * 1024) {
        self.defaultTimeout = defaultTimeout
        self.maxOutputBytes = maxOutputBytes
    }

    public func run(_ tool: SystemTool, arguments: [String], timeout: TimeInterval) async throws -> CommandResult {
        try await executeOffMain(executable: tool.rawValue, arguments: arguments, timeout: timeout)
    }

    /// 测试接缝（internal，不对外）：绕过 `SystemTool` 白名单执行任意可执行文件 + 参数数组，
    /// 仅供「大输出不截断 / 交错流 / 短命令耗时」回归测试使用；业务代码一律走 `run(_:arguments:timeout:)`。
    func runForTesting(executable: String, arguments: [String], timeout: TimeInterval) async throws -> CommandResult {
        try await executeOffMain(executable: executable, arguments: arguments, timeout: timeout)
    }

    private func executeOffMain(executable: String, arguments: [String], timeout: TimeInterval) async throws -> CommandResult {
        let limit = maxOutputBytes
        let env = Self.sanitizedEnvironment()
        // 协作式取消（AU2-03）：诊断页「取消」取消 Task 后，子进程必须真的被终止，不能留在后台跑完。
        // 取消可能早于进程启动，CancellationBox 记下「已取消」，进程登记时补一次终止。
        let box = CancellationBox()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<CommandResult, Error>) in
                DispatchQueue.global(qos: .userInitiated).async {
                    do {
                        let result = try Self.execute(path: executable, arguments: arguments, timeout: timeout, maxOutputBytes: limit, environment: env, onStart: { box.attach($0) })
                        continuation.resume(returning: result)
                    } catch {
                        continuation.resume(throwing: error)
                    }
                }
            }
        } onCancel: {
            box.cancel()
        }
    }

    public func runPrivileged(_ tool: SystemTool, arguments: [String], timeout: TimeInterval) async throws -> CommandResult {
        try await runPrivilegedBatch([PrivilegedCommand(tool: tool, arguments: arguments)], timeout: timeout)
    }

    public func runPrivilegedBatch(_ commands: [PrivilegedCommand], timeout: TimeInterval) async throws -> CommandResult {
        guard !commands.isEmpty else {
            throw CommandError.invalidArgument("提权命令列表为空")
        }
        let script = try Self.privilegedScript(commands)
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
            throw Self.privilegedFailure(exitCode: raw.exitCode, stderr: err)
        }
        return CommandResult(
            executable: "osascript(privileged)",
            // 只保留工具名：完整参数（含 PAC URL/令牌）不留在结果对象里，避免被上层日志或错误面板带出。
            arguments: commands.map(\.tool.rawValue),
            exitCode: 0,
            stdout: raw.stdout,
            stderr: raw.stderr,
            timedOut: false,
            duration: raw.duration
        )
    }

    /// 批次非零退出的结构化错误：固定标签 + 脱敏 stderr（URL userinfo/查询串被遮蔽）。
    public static func privilegedFailure(exitCode: Int32, stderr: String) -> CommandError {
        .nonZeroExit(
            executable: privilegedBatchLabel,
            code: exitCode,
            stderr: InputValidator.redactURLsForLog(stderr, maxLength: 400)
        )
    }

    /// 构造提权脚本（纯函数，可单测）：
    /// - 命令之间用 `&&` 串联，前序失败即中断，不再被末条成功掩盖；
    /// - 显式允许忽略的命令包成 `(cmd || true)`，只吞自己的失败；
    /// - 参数经 POSIX 单引号引用后再做 AppleScript 双引号转义。
    public static func privilegedScript(_ commands: [PrivilegedCommand]) throws -> String {
        guard !commands.isEmpty else {
            throw CommandError.invalidArgument("提权命令列表为空")
        }
        var fragments: [String] = []
        fragments.reserveCapacity(commands.count)
        for command in commands {
            try validatePrivileged(command)
            let line = try ShellQuoting.join(command.tool.rawValue, command.arguments)
            fragments.append(command.allowsFailure ? "(\(line) || true)" : line)
        }
        let joined = fragments.joined(separator: " && ")
        return "do shell script \"\(ShellQuoting.appleScriptEscaped(joined))\" with administrator privileges"
    }

    // MARK: 校验

    public static func validatePrivileged(_ command: PrivilegedCommand) throws {
        guard SystemTool.privilegedAllowed.contains(command.tool) else {
            throw CommandError.toolNotAllowed(command.tool.rawValue)
        }
        // bypass 域最多 64 条，加上子命令与服务名共 66 个参数，上限放到 128 留出余量。
        guard command.arguments.count <= 128 else {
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
                  let pid = Int32(command.arguments[1]), pid > 1,
                  pid != getpid() else {
                throw CommandError.invalidArgument("kill 仅允许白名单信号与合法 PID")
            }
        case .networksetup:
            try validateNetworksetupArguments(command.arguments)
        case .ipconfig:
            // 只放行续租物理网卡 DHCP：`ipconfig set enX DHCP`。
            guard command.arguments.count == 3,
                  command.arguments[0] == "set",
                  InputValidator.isValidBSDDevice(command.arguments[1]),
                  command.arguments[2] == "DHCP" else {
                throw CommandError.invalidArgument("ipconfig 仅允许 `set <enX> DHCP`")
            }
        case .route:
            try validateRouteDeleteArguments(command.arguments)
        case .killall:
            // 三组封闭参数：刷新 DNS 缓存、重启 DNS 解析服务、重启网络配置守护进程。
            guard allowedKillallArguments.contains(command.arguments) else {
                throw CommandError.invalidArgument("killall 参数不在白名单内")
            }
        case .dscacheutil:
            guard command.arguments == ["-flushcache"] else {
                throw CommandError.invalidArgument("dscacheutil 仅允许 -flushcache")
            }
        case .mv:
            // 仅用于「把 /Library 下已校验的启动项 plist 移入当前用户废纸篓」，不开放任意移动能力。
            guard command.arguments.count == 3, command.arguments[0] == "-n" else {
                throw CommandError.invalidArgument("mv 仅允许 `-n <源> <目标>` 形式")
            }
            let source = command.arguments[1]
            let destination = command.arguments[2]
            guard InputValidator.isValidAbsolutePath(source), InputValidator.isValidAbsolutePath(destination) else {
                throw CommandError.invalidArgument("mv 源/目标必须是绝对路径且不含 `..`")
            }
            let sourceURL = URL(fileURLWithPath: source).standardizedFileURL
            let allowedParents: Set<String> = ["/Library/LaunchAgents", "/Library/LaunchDaemons"]
            guard allowedParents.contains(sourceURL.deletingLastPathComponent().path),
                  sourceURL.pathExtension.lowercased() == "plist" else {
                throw CommandError.invalidArgument("mv 源必须是 /Library LaunchAgents|LaunchDaemons 下的 .plist")
            }
            let destinationURL = URL(fileURLWithPath: destination).standardizedFileURL
            // 目标父目录必须严格等于当前用户废纸篓根目录：其他账户、深层子目录、软链跳转一律拒绝。
            let resolvedParent = destinationURL.deletingLastPathComponent()
                .resolvingSymlinksInPath().standardizedFileURL.path
            guard resolvedParent == trashRootPath else {
                throw CommandError.invalidArgument("mv 目标父目录必须是当前用户废纸篓根目录")
            }
            let name = destinationURL.lastPathComponent
            guard !name.isEmpty, name != ".", name != "..", !name.contains("/") else {
                throw CommandError.invalidArgument("mv 目标文件名不合法")
            }
        default:
            break
        }
    }

    /// 当前用户废纸篓根目录的规范化路径（相对组件与软链全部解析）。
    public static var trashRootPath: String {
        URL(fileURLWithPath: NSHomeDirectory() + "/.Trash")
            .resolvingSymlinksInPath().standardizedFileURL.path
    }

    /// killall 提权白名单：三组封闭参数（参见 NR-01）。
    public static let allowedKillallArguments: [[String]] = [
        ["-HUP", "mDNSResponder"],
        ["-TERM", "mDNSResponder"],
        ["-TERM", "configd"]
    ]

    /// `route` 提权白名单：只允许删除指向 `utun*` 的 TUN 分裂/Fake-IP/默认残留路由。
    /// 形状固定为 `-n delete -net <白名单 CIDR> -interface <utunX>` 或 `-n delete default -interface <utunX>`。
    private static func validateRouteDeleteArguments(_ arguments: [String]) throws {
        guard arguments.count == 5 || arguments.count == 6,
              arguments[0] == "-n", arguments[1] == "delete" else {
            throw CommandError.invalidArgument("route 仅允许 `-n delete ... -interface utunX`")
        }
        let destination: String
        let interfaceName: String
        if arguments.count == 6 {
            guard arguments[2] == "-net", arguments[4] == "-interface" else {
                throw CommandError.invalidArgument("route 删除网段的参数形状不合法")
            }
            destination = arguments[3]
            interfaceName = arguments[5]
            guard InputValidator.isRepairRouteCIDR(destination) else {
                throw CommandError.invalidArgument("route 只允许删除白名单内的 TUN 残留网段")
            }
        } else {
            guard arguments[2] == "default", arguments[3] == "-interface" else {
                throw CommandError.invalidArgument("route 删除默认路由的参数形状不合法")
            }
            interfaceName = arguments[4]
        }
        guard InputValidator.isValidTunnelInterface(interfaceName) else {
            throw CommandError.invalidArgument("route 只允许删除指向 utunX 的残留路由")
        }
    }

    /// networksetup 提权参数白名单：只放行本项目真实使用的子命令与参数形状，
    /// 防止调用方（或未来的代码改动）把任意 networksetup 选项塞进提权批次。
    private static func validateNetworksetupArguments(_ arguments: [String]) throws {
        guard let flag = arguments.first else {
            throw CommandError.invalidArgument("networksetup 缺少子命令")
        }
        switch flag {
        case "-setwebproxy", "-setsecurewebproxy", "-setsocksfirewallproxy":
            guard arguments.count == 4,
                  InputValidator.isValidServiceName(arguments[1]),
                  InputValidator.isValidHost(arguments[2]),
                  InputValidator.parsePort(arguments[3]) != nil else {
                throw CommandError.invalidArgument("networksetup 代理端点参数不合法")
            }
        case "-setwebproxystate", "-setsecurewebproxystate", "-setsocksfirewallproxystate",
             "-setautoproxystate", "-setproxyautodiscovery":
            guard arguments.count == 3,
                  InputValidator.isValidServiceName(arguments[1]),
                  arguments[2] == "on" || arguments[2] == "off" else {
                throw CommandError.invalidArgument("networksetup 开关参数不合法")
            }
        case "-setnetworkserviceenabled":
            // 网卡重置（L3 修复）：`networksetup -setnetworkserviceenabled <服务名> on|off`。
            guard arguments.count == 3,
                  InputValidator.isValidServiceName(arguments[1]),
                  arguments[2] == "on" || arguments[2] == "off" else {
                throw CommandError.invalidArgument("networksetup 服务启停参数不合法")
            }
        case "-setautoproxyurl":
            guard arguments.count == 3,
                  InputValidator.isValidServiceName(arguments[1]),
                  InputValidator.isValidPACURL(arguments[2]) else {
                throw CommandError.invalidArgument("networksetup PAC URL 参数不合法")
            }
        case "-setproxybypassdomains":
            guard arguments.count >= 3, InputValidator.isValidServiceName(arguments[1]) else {
                throw CommandError.invalidArgument("networksetup 忽略列表参数不合法")
            }
            let entries = Array(arguments.dropFirst(2))
            guard entries.count <= 65 else {
                throw CommandError.invalidArgument("忽略列表条目过多")
            }
            guard !(entries.contains("Empty") && entries.count > 1) else {
                throw CommandError.invalidArgument("Empty 不能与其他忽略列表条目混用")
            }
            for entry in entries where entry != "Empty" {
                guard InputValidator.isValidBypassEntry(entry) else {
                    throw CommandError.invalidArgument("忽略列表条目不在允许字符集内")
                }
            }
        case "-setdnsservers":
            guard arguments.count >= 3, InputValidator.isValidServiceName(arguments[1]) else {
                throw CommandError.invalidArgument("networksetup DNS 参数不合法")
            }
            let servers = Array(arguments.dropFirst(2))
            guard servers.count <= 9 else {
                throw CommandError.invalidArgument("DNS 服务器数量过多")
            }
            guard !(servers.contains("Empty") && servers.count > 1) else {
                throw CommandError.invalidArgument("Empty 不能与其他 DNS 服务器混用")
            }
            for server in servers where server != "Empty" {
                guard InputValidator.isValidDNSServer(server) else {
                    throw CommandError.invalidArgument("DNS 服务器地址不合法")
                }
            }
        default:
            throw CommandError.invalidArgument("networksetup 子命令不在白名单内：\(flag)")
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

    private static func execute(path: String, arguments: [String], timeout: TimeInterval, maxOutputBytes: Int, environment: [String: String], onStart: ((Process) -> Void)? = nil) throws -> CommandResult {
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
        // 读句柄回调与收尾排空必须串行：旧实现里「回调读到字节」与「drainRemaining 读剩余字节」
        // 分属两条队列，回调可能在排空之后才落库，导致尾部字节乱序（AU2-02）。
        let outQueue = DispatchQueue(label: "sysbox.runner.stdout")
        let errQueue = DispatchQueue(label: "sysbox.runner.stderr")
        Self.installReader(outPipe.fileHandleForReading, queue: outQueue, buffer: outBuffer)
        Self.installReader(errPipe.fileHandleForReading, queue: errQueue, buffer: errBuffer)

        // 退出信号由 terminationHandler 投递，不再轮询 isRunning（旧实现每条命令固定多花 25–35ms）。
        // 必须在 run 之前挂上，否则极短命命令可能在挂之前就退出，信号永远等不到。
        let exited = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in exited.signal() }
        do {
            try process.run()
        } catch {
            outPipe.fileHandleForReading.readabilityHandler = nil
            errPipe.fileHandleForReading.readabilityHandler = nil
            throw CommandError.launchFailed(error.localizedDescription)
        }
        // 登记必须在 run 之后：只有真正起来的进程才谈得上终止（未 run 的 Process.terminate() 可能打到进程组）。
        onStart?(process)

        var timedOut = false
        var abandoned = false
        if exited.wait(timeout: .now() + max(timeout, 0.05)) == .timedOut {
            timedOut = true
            if process.isRunning { process.terminate() }
            if exited.wait(timeout: .now() + 0.25) == .timedOut {
                if process.isRunning { kill(process.processIdentifier, SIGKILL) }
                // SIGKILL 后仍未退出（卡在不可中断状态）：跳过 waitUntilExit，否则工作线程永久阻塞。
                // 管道读端不显式 close：句柄随作用域释放，避免与仍在排队的回调争用已关闭的 fd。
                if exited.wait(timeout: .now() + 1) == .timedOut { abandoned = true }
            }
        }
        // `terminationStatus` 只在进程确已退出时有效；被放弃的进程不触碰它（exitCode 固定 -1）。
        if !abandoned { process.waitUntilExit() }
        // 先停止流式读取，再把管道里剩余字节排空：大输出（ps/lsof）的尾部不会丢。
        // 不用 readDataToEndOfFile：超时被杀的子进程若有孙进程仍持有写端，等 EOF 会永久阻塞。
        outPipe.fileHandleForReading.readabilityHandler = nil
        errPipe.fileHandleForReading.readabilityHandler = nil
        outQueue.sync { Self.drainRemaining(outPipe.fileHandleForReading, into: outBuffer) }
        errQueue.sync { Self.drainRemaining(errPipe.fileHandleForReading, into: errBuffer) }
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
            duration: Date().timeIntervalSince(started),
            outputTruncated: outBuffer.truncated || errBuffer.truncated
        )
    }

    /// 把「读一次 + 追加」整体放到串行队列上：drainRemaining 在同一队列 sync 执行，
    /// 因此回调读到的字节一定先于排空字节落库，尾部不会乱序。
    private static func installReader(_ handle: FileHandle, queue: DispatchQueue, buffer: LockedBuffer) {
        handle.readabilityHandler = { handle in
            queue.sync {
                let chunk = handle.availableData
                if chunk.isEmpty {
                    handle.readabilityHandler = nil
                } else {
                    buffer.append(chunk)
                }
            }
        }
    }

    /// 非阻塞排空管道剩余字节（原因见调用处）。
    private static func drainRemaining(_ handle: FileHandle, into buffer: LockedBuffer) {
        let fd = handle.fileDescriptor
        let flags = fcntl(fd, F_GETFL)
        if flags >= 0 { _ = fcntl(fd, F_SETFL, flags | O_NONBLOCK) }
        var chunk = [UInt8](repeating: 0, count: 64 * 1024)
        while true {
            let count = chunk.withUnsafeMutableBytes { read(fd, $0.baseAddress, $0.count) }
            guard count > 0 else { return }
            buffer.append(Data(chunk[0..<count]))
        }
    }
}

/// 取消登记盒：Task 取消与子进程启动可能赛跑，取消早到时由 `attach` 补一次终止。
private final class CancellationBox: @unchecked Sendable {
    private let lock = NSLock()
    private var process: Process?
    private var cancelled = false

    func attach(_ child: Process) {
        lock.lock()
        let killNow = cancelled
        if !killNow { process = child }
        lock.unlock()
        if killNow { child.terminate() }
    }

    func cancel() {
        lock.lock()
        cancelled = true
        let running = process
        process = nil
        lock.unlock()
        running?.terminate()
    }
}

private final class LockedBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()
    private let limit: Int
    /// 有过超出上限的字节被丢弃（AU10.7：截断必须可观测，不得静默丢数据）。
    private var wasTruncated = false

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
            if chunk.count > remaining { wasTruncated = true }
        } else {
            wasTruncated = true
        }
    }

    func snapshot() -> Data {
        lock.lock()
        defer { lock.unlock() }
        return data
    }

    var truncated: Bool {
        lock.lock()
        defer { lock.unlock() }
        return wasTruncated
    }
}
