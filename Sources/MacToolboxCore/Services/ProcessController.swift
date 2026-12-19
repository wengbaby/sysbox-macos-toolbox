import Foundation
import Darwin

/// 进程身份采样能力（抽出协议便于在测试中注入确定性样本）。
public protocol ProcessIdentitySampling: Sendable {
    func sampleSingle(pid: Int32) async -> ProcessSample?
}

extension ProcessSampler: ProcessIdentitySampling {}

/// 进程信号与护栏。自有进程直接 kill(2)；其他用户/root 进程走系统管理员授权（osascript），
/// 每次授权、不缓存密码；关键进程始终禁止。
public final class ProcessController: @unchecked Sendable {
    private let executor: any SystemCommandExecuting
    private let sampler: any ProcessIdentitySampling

    public init(executor: any SystemCommandExecuting = SafeProcessRunner.shared, sampler: (any ProcessIdentitySampling)? = nil) {
        self.executor = executor
        self.sampler = sampler ?? ProcessSampler(executor: executor)
    }

    public static func signalNumber(for kind: ProcessSignalKind) -> Int32 {
        switch kind {
        case .terminate: return SIGTERM
        case .forceKill: return SIGKILL
        case .stop: return SIGSTOP
        case .resume: return SIGCONT
        }
    }

    public static func privilegedFlag(for kind: ProcessSignalKind) -> String {
        "-\(kind.rawValue)"
    }

    /// PID 复用校验容差：两侧都是内核微秒启动时间时 0.5s；任一侧降级为 ps 秒级时放宽到 1s。
    public static let preciseStartTolerance: TimeInterval = 0.5
    public static let coarseStartTolerance: TimeInterval = 1.0

    static func startTimeTolerance(expected: ProcessSample, live: ProcessSample) -> TimeInterval {
        (expected.startTimeIsPrecise && live.startTimeIsPrecise) ? preciseStartTolerance : coarseStartTolerance
    }

    /// 发送信号。执行前重新采集目标进程并校验 PID 身份（启动时间与属主），防 PID 复用。
    /// 身份无法确认（startTime 缺失）时 fail-closed：拒绝发信号而不是放行。
    public func sendSignal(to sample: ProcessSample, signal: ProcessSignalKind, allowPrivileged: Bool = true) async -> ProcessControlOutcome {
        if let reason = ProcessGuard.protectionReason(pid: sample.pid, name: sample.name) {
            return .blocked(reason)
        }
        guard let expectedStart = sample.startTime else {
            return .failed("无法确认 PID \(sample.pid) 的启动时间（进程身份不明），已中止操作")
        }
        guard let live = await sampler.sampleSingle(pid: sample.pid) else {
            return .notFound
        }
        // 用实时进程名再跑一次护栏：旧快照的名称可能已被替换（或反之）。
        if let reason = ProcessGuard.protectionReason(pid: live.pid, name: live.name) {
            return .blocked(reason)
        }
        guard let actualStart = live.startTime else {
            return .failed("无法读取 PID \(sample.pid) 的启动时间（进程身份不明），已中止操作")
        }
        if abs(expectedStart.timeIntervalSince(actualStart)) >= Self.startTimeTolerance(expected: sample, live: live) {
            return .failed("PID \(sample.pid) 的启动时间已变化（PID 可能被复用），已中止操作")
        }
        if live.uid != sample.uid {
            return .failed("目标进程属主已变化，已中止操作")
        }
        if live.uid == UInt32(getuid()) {
            let rc = kill(sample.pid, Self.signalNumber(for: signal))
            if rc == 0 {
                return .success("已向 PID \(sample.pid)（\(sample.name)）发送 SIG\(signal.rawValue)")
            }
            if errno == ESRCH { return .notFound }
            if errno == EPERM {
                return await privilegedSignal(pid: sample.pid, name: sample.name, expected: sample, signal: signal, allow: allowPrivileged)
            }
            return .failed("kill 失败：\(String(cString: strerror(errno)))")
        }
        return await privilegedSignal(pid: sample.pid, name: sample.name, expected: sample, signal: signal, allow: allowPrivileged)
    }

    /// 提权发信号。管理员授权对话框可能停留数十秒，期间原 PID 可能退出并被复用，
    /// 因此在下发 `/bin/kill` 前再采样一次校验身份（残留风险：授权对话框打开期间仍非原子，见文档）。
    private func privilegedSignal(pid: Int32, name: String, expected: ProcessSample, signal: ProcessSignalKind, allow: Bool) async -> ProcessControlOutcome {
        guard allow else {
            return .requiresAdminAuthorization("进程 \(name)（PID \(pid)）属于其他用户或 root，需要管理员授权")
        }
        guard let live = await sampler.sampleSingle(pid: pid) else {
            return .notFound
        }
        if let reason = ProcessGuard.protectionReason(pid: live.pid, name: live.name) {
            return .blocked(reason)
        }
        guard let expectedStart = expected.startTime, let actualStart = live.startTime else {
            return .failed("无法确认 PID \(pid) 的启动时间（进程身份不明），已中止提权操作")
        }
        if abs(expectedStart.timeIntervalSince(actualStart)) >= Self.startTimeTolerance(expected: expected, live: live) {
            return .failed("PID \(pid) 的启动时间已变化（PID 可能被复用），已中止提权操作")
        }
        if live.uid != expected.uid {
            return .failed("目标进程属主已变化，已中止提权操作")
        }
        let command = PrivilegedCommand(tool: .kill, arguments: [Self.privilegedFlag(for: signal), String(pid)])
        do {
            let result = try await executor.runPrivilegedBatch([command], timeout: 30)
            if result.timedOut { return .failed("管理员授权超时，未确认目标进程状态") }
            if result.exitCode == 0 {
                return .success("已通过管理员授权向 PID \(pid)（\(name)）发送 SIG\(signal.rawValue)")
            }
            return .failed("经管理员授权发送信号失败：\(InputValidator.sanitizeForLog(result.combinedOutput))")
        } catch let error as CommandError {
            switch error {
            case .authorizationCancelled:
                return .failed("已取消管理员授权，未发送信号")
            default:
                return .failed(error.localizedDescription)
            }
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    public static func isAlive(pid: Int32) -> Bool {
        if kill(pid, 0) == 0 { return true }
        return errno == EPERM
    }

    /// 等待进程退出（最多 timeout 秒）。返回 true 表示已退出。
    public func waitForExit(pid: Int32, timeout: TimeInterval) async -> Bool {
        let deadline = Date().addingTimeInterval(max(0, timeout))
        while Date() < deadline {
            if !Self.isAlive(pid: pid) { return true }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        return !Self.isAlive(pid: pid)
    }
}
