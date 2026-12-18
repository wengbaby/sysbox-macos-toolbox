// SBPortProbe.swift — 本地代理端口非阻塞 TCP 可达性预检（PX-06，超时 ≤ 300 ms，不阻断保存/启用）

import Foundation
import MacToolboxCore
import Network

enum SBPortProbeResult: Equatable {
    case reachable(milliseconds: Double)
    case unreachable(reason: String)

    var isReachable: Bool {
        if case .reachable = self { return true }
        return false
    }

    var summary: String {
        switch self {
        case .reachable(let ms): return String(format: "可达 · TCP 握手 %.0f ms", ms)
        case .unreachable(let reason): return "无响应（\(reason)）"
        }
    }
}

enum SBPortProbe {
    /// 对 host:port 发起一次非阻塞 TCP 连接探测；超时默认 300 ms，绝不阻塞主线程。
    static func probe(host: String, port: Int, timeout: TimeInterval = 0.3) async -> SBPortProbeResult {
        guard InputValidator.isValidHost(host), InputValidator.isValidPort(port), let nwPort = NWEndpoint.Port(rawValue: UInt16(port)) else {
            return .unreachable(reason: "主机或端口格式不合法")
        }
        let start = Date()
        return await withCheckedContinuation { (continuation: CheckedContinuation<SBPortProbeResult, Never>) in
            let queue = DispatchQueue(label: "com.sysbox.portprobe.\(port)")
            let connection = NWConnection(host: NWEndpoint.Host(host), port: nwPort, using: .tcp)
            let lock = NSLock()
            var finished = false
            func finish(_ result: SBPortProbeResult) {
                lock.lock()
                if finished { lock.unlock(); return }
                finished = true
                lock.unlock()
                connection.cancel()
                continuation.resume(returning: result)
            }
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    finish(.reachable(milliseconds: Date().timeIntervalSince(start) * 1000))
                case .failed:
                    finish(.unreachable(reason: "连接失败"))
                case .waiting:
                    finish(.unreachable(reason: "连接被拒绝或等待中"))
                default:
                    break
                }
            }
            connection.start(queue: queue)
            queue.asyncAfter(deadline: .now() + timeout) {
                finish(.unreachable(reason: "超时 \(Int(timeout * 1000)) ms"))
            }
        }
    }
}
