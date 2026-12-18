import Foundation

/// 解析 `nettop -P -L <n> -s 1 -n -x -J bytes_in,bytes_out` 的 CSV 输出（纯逻辑）。
/// 输出形如：
/// ```
/// ,bytes_in,bytes_out,
/// apsd.371,7860,15348,
/// mDNSResponder.417,679342,323897,
/// ```
public enum NettopParser {

    public static func parseCSVRow(_ line: String) -> [String] {
        var fields: [String] = []
        var current = ""
        var inQuotes = false
        var iterator = line.makeIterator()
        var pending: Character?
        while let ch = pending ?? iterator.next() {
            pending = nil
            if inQuotes {
                if ch == "\"" {
                    if let next = iterator.next() {
                        if next == "\"" {
                            current.append("\"")
                        } else {
                            inQuotes = false
                            pending = next
                        }
                    } else {
                        inQuotes = false
                    }
                } else {
                    current.append(ch)
                }
            } else {
                if ch == "\"" {
                    inQuotes = true
                } else if ch == "," {
                    fields.append(current)
                    current = ""
                } else {
                    current.append(ch)
                }
            }
        }
        fields.append(current)
        return fields
    }

    private static func isHeader(_ fields: [String]) -> Bool {
        guard fields.count >= 3 else { return false }
        return fields[0].trimmingCharacters(in: .whitespaces).isEmpty
            && fields[1].trimmingCharacters(in: .whitespaces).lowercased() == "bytes_in"
            && fields[2].trimmingCharacters(in: .whitespaces).lowercased() == "bytes_out"
    }

    private static func parseDataRow(_ fields: [String]) -> NettopProcessCounters? {
        guard fields.count >= 3 else { return nil }
        let nameWithPID = fields[0].trimmingCharacters(in: .whitespaces)
        guard let dot = nameWithPID.lastIndex(of: ".") else { return nil }
        let pidString = nameWithPID[nameWithPID.index(after: dot)...]
        guard let pid = Int32(pidString) else { return nil }
        let name = String(nameWithPID[..<dot])
        let inText = fields[1].trimmingCharacters(in: .whitespaces)
        let outText = fields[2].trimmingCharacters(in: .whitespaces)
        guard let bytesIn = UInt64(inText), let bytesOut = UInt64(outText) else { return nil }
        return NettopProcessCounters(pid: pid, name: name, bytesIn: bytesIn, bytesOut: bytesOut)
    }

    /// 解析一个或多个采样块（重复表头分隔）。空块被忽略。
    public static func parseSnapshots(_ output: String) -> [[NettopProcessCounters]] {
        var snapshots: [[NettopProcessCounters]] = []
        var current: [NettopProcessCounters]?
        for rawLine in output.split(whereSeparator: \.isNewline) {
            let line = String(rawLine).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }
            let fields = parseCSVRow(line)
            if isHeader(fields) {
                if let existing = current, !existing.isEmpty {
                    snapshots.append(existing)
                }
                current = []
                continue
            }
            if current == nil { current = [] }
            if let row = parseDataRow(fields) {
                current?.append(row)
            }
        }
        if let existing = current, !existing.isEmpty {
            snapshots.append(existing)
        }
        return snapshots
    }

    public static func parse(_ singleBlock: String) -> [NettopProcessCounters] {
        parseSnapshots(singleBlock).first ?? []
    }

    /// 根据前后两次采样计算每进程速率（只返回速率 > 0 的进程，按总速率降序）。
    public static func rates(previous: [NettopProcessCounters], current: [NettopProcessCounters], interval: TimeInterval) -> [ProcessNetworkRate] {
        let dt = max(interval, 0.001)
        var previousByPID: [Int32: NettopProcessCounters] = [:]
        for row in previous { previousByPID[row.pid] = row }
        var rates: [ProcessNetworkRate] = []
        for row in current {
            guard let old = previousByPID[row.pid] else { continue }
            let deltaIn = row.bytesIn >= old.bytesIn ? row.bytesIn - old.bytesIn : 0
            let deltaOut = row.bytesOut >= old.bytesOut ? row.bytesOut - old.bytesOut : 0
            let inRate = Double(deltaIn) / dt
            let outRate = Double(deltaOut) / dt
            guard inRate > 0 || outRate > 0 else { continue }
            rates.append(ProcessNetworkRate(pid: row.pid, name: row.name, bytesInPerSecond: inRate, bytesOutPerSecond: outRate))
        }
        return rates.sorted { $0.totalBytesPerSecond > $1.totalBytesPerSecond }
    }
}
