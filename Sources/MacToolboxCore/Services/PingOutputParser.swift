import Foundation

/// 解析 macOS `ping` 输出（纯逻辑）。
public enum PingOutputParser {
    public static func parse(output: String, target: String) -> PingResult {
        var transmitted = 0
        var received = 0
        var loss: Double = 100
        var minMs: Double?
        var avgMs: Double?
        var maxMs: Double?
        var stddevMs: Double?

        for rawLine in output.split(whereSeparator: \.isNewline) {
            let line = String(rawLine).trimmingCharacters(in: .whitespaces)
            if line.contains("packets transmitted"), line.contains("packets received") {
                let parts = line.components(separatedBy: ",")
                for part in parts {
                    let text = part.trimmingCharacters(in: .whitespaces)
                    if text.hasSuffix("packets transmitted") {
                        transmitted = Int(text.split(separator: " ").first ?? "") ?? transmitted
                    } else if text.hasSuffix("packets received") {
                        received = Int(text.split(separator: " ").first ?? "") ?? received
                    } else if text.hasSuffix("packet loss") {
                        let number = text.replacingOccurrences(of: "% packet loss", with: "")
                        loss = Double(number.trimmingCharacters(in: .whitespaces)) ?? (received > 0 ? 0 : 100)
                    }
                }
            }
            if line.hasPrefix("round-trip min/avg/max/stddev") || line.contains("min/avg/max/stddev =") {
                guard let equals = line.firstIndex(of: "=") else { continue }
                let values = line[line.index(after: equals)...]
                    .trimmingCharacters(in: .whitespaces)
                    .replacingOccurrences(of: " ms", with: "")
                    .split(separator: "/")
                    .map { Double($0.trimmingCharacters(in: .whitespaces)) }
                if values.count == 4 {
                    minMs = values[0]
                    avgMs = values[1]
                    maxMs = values[2]
                    stddevMs = values[3]
                } else if values.count == 3 {
                    minMs = values[0]
                    avgMs = values[1]
                    maxMs = values[2]
                }
            }
        }
        // 统计行缺失但存在回包行时的兜底
        if transmitted == 0 && received == 0 {
            let replyCount = output.split(whereSeparator: \.isNewline).filter { String($0).contains("bytes from") && String($0).contains("icmp_seq=") }.count
            if replyCount > 0 {
                transmitted = replyCount
                received = replyCount
                loss = 0
            }
        }
        if received > 0 && received == transmitted {
            loss = 0
        }
        if minMs == 0 && avgMs == 0 && received > 0 {
            // 本地回环可能为 0.0x ms，保留真实值
        }
        return PingResult(
            target: target,
            transmitted: transmitted,
            received: received,
            packetLossPercent: loss,
            minMs: minMs,
            avgMs: avgMs,
            maxMs: maxMs,
            stddevMs: stddevMs,
            rawSummary: output.trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }
}
