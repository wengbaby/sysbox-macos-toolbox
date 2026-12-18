import Foundation

/// 每进程网络吞吐采样（nettop 桥接）。失败/不可用时返回明确原因，绝不编造数值。
public final class PerProcessNetworkService: @unchecked Sendable {
    private let executor: any SystemCommandExecuting

    /// `-P` 每进程汇总；`-L 2 -s 1` 两个采样点；`-n` 禁止 DNS 反解；`-x` 原始字节数；`-J` 仅保留收发字节。
    public static let arguments = ["-P", "-L", "2", "-s", "1", "-n", "-x", "-J", "bytes_in,bytes_out"]

    public init(executor: any SystemCommandExecuting = SafeProcessRunner.shared) {
        self.executor = executor
    }

    public func sample() async -> PerProcessNetworkState {
        do {
            let result = try await executor.run(.nettop, Self.arguments, timeout: 8)
            if result.timedOut {
                return .unavailable(reason: "nettop 采样超时，当前不可用")
            }
            guard result.exitCode == 0 else {
                let text = result.stderr.isEmpty ? result.stdout : result.stderr
                return .unavailable(reason: "nettop 不可用：\(InputValidator.sanitizeForLog(text, maxLength: 120))")
            }
            let snapshots = NettopParser.parseSnapshots(result.stdout)
            guard snapshots.count >= 2 else {
                return .unavailable(reason: "nettop 输出不足两个采样点，暂不可用")
            }
            let rates = NettopParser.rates(previous: snapshots[snapshots.count - 2], current: snapshots[snapshots.count - 1], interval: 1.0)
            return .available(samples: rates, sampledAt: Date())
        } catch {
            return .unavailable(reason: "nettop 不可用：\(InputValidator.sanitizeForLog(error.localizedDescription, maxLength: 120))")
        }
    }
}
