import Foundation

public struct LaunchctlListEntry: Sendable, Equatable {
    public let pid: Int32?
    public let lastExitCode: Int?
    public let label: String

    public init(pid: Int32?, lastExitCode: Int?, label: String) {
        self.pid = pid
        self.lastExitCode = lastExitCode
        self.label = label
    }
}

/// 解析 launchctl 输出（纯逻辑，可单测）。
public enum LaunchctlOutputParser {

    /// 解析 `launchctl list`（列：PID Status Label；PID 为 "-" 表示已加载未运行）。
    public static func parseList(_ output: String) -> [String: LaunchctlListEntry] {
        var result: [String: LaunchctlListEntry] = [:]
        for rawLine in output.split(whereSeparator: \.isNewline) {
            let line = String(rawLine).trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            if line.uppercased().hasPrefix("PID") { continue }
            let parts = splitFields(line, maxSplits: 2)
            guard parts.count >= 3 else { continue }
            let pid = parts[0] == "-" ? nil : Int32(parts[0])
            let status = parts[1] == "-" ? nil : Int(parts[1])
            let label = parts[2]
            result[label] = LaunchctlListEntry(pid: pid, lastExitCode: status, label: label)
        }
        return result
    }

    /// 解析 `launchctl print-disabled <domain>`（`"label" => disabled|enabled|true|false`）。
    public static func parseDisabled(_ output: String) -> [String: Bool] {
        var result: [String: Bool] = [:]
        for rawLine in output.split(whereSeparator: \.isNewline) {
            let line = String(rawLine).trimmingCharacters(in: .whitespaces)
            guard line.contains("=>") else { continue }
            let parts = line.components(separatedBy: "=>")
            guard parts.count >= 2 else { continue }
            var key = parts[0].trimmingCharacters(in: .whitespaces)
            key = key.trimmingCharacters(in: CharacterSet(charactersIn: "\""))
            guard !key.isEmpty, !key.contains(" ") else { continue }
            let value = parts[1].trimmingCharacters(in: .whitespaces).lowercased()
            if value.hasPrefix("disabled") || value.hasPrefix("true") {
                result[key] = true
            } else if value.hasPrefix("enabled") || value.hasPrefix("false") {
                result[key] = false
            }
        }
        return result
    }

    /// 解析 `launchctl print system` 的 `services = { ... }` 区块（pid status label）。
    public static func parsePrintServices(_ output: String) -> [String: LaunchctlListEntry] {
        var result: [String: LaunchctlListEntry] = [:]
        var insideServices = false
        var depth = 0
        for rawLine in output.split(whereSeparator: \.isNewline) {
            let line = String(rawLine).trimmingCharacters(in: .whitespaces)
            if !insideServices {
                if line == "services = {" {
                    insideServices = true
                    depth = 1
                }
                continue
            }
            if line == "}" {
                depth -= 1
                if depth <= 0 { break }
                continue
            }
            if line.hasSuffix("{") || line.hasSuffix("(") {
                depth += 1
                continue
            }
            if line.hasSuffix("}") || line.hasSuffix(")") {
                depth -= 1
                continue
            }
            guard depth == 1 else { continue }
            let parts = splitFields(line, maxSplits: 2)
            guard parts.count == 3, let rawPid = Int32(parts[0]) else { continue }
            let status = parts[1] == "-" ? nil : Int(parts[1])
            let label = parts[2]
            guard !label.isEmpty else { continue }
            let pid: Int32? = rawPid > 0 ? rawPid : nil
            result[label] = LaunchctlListEntry(pid: pid, lastExitCode: status, label: label)
        }
        return result
    }

    /// 把运行时与禁用状态合并到 plist 解析出的条目上（纯函数）。
    public static func merge(
        base: LaunchItem,
        runtime: [String: LaunchctlListEntry],
        disabled: [String: Bool]
    ) -> LaunchItem {
        var item = base
        let disabledState = disabled[item.label] ?? item.isDisabled
        item.isDisabled = disabledState
        if let entry = runtime[item.label] {
            item.lastExitCode = entry.lastExitCode
        }
        if item.isOrphaned {
            item.state = .orphaned
            item.pid = nil
            return item
        }
        if disabledState {
            item.state = .disabled
            item.pid = nil
            return item
        }
        if let entry = runtime[item.label] {
            if let pid = entry.pid {
                item.pid = pid
                item.state = .running
            } else {
                item.pid = nil
                item.state = .loaded
            }
        } else {
            item.pid = nil
            item.state = .notLoaded
        }
        return item
    }

    private static func splitFields(_ line: String, maxSplits: Int) -> [String] {
        splitPreservingRest(line, maxSplits: maxSplits)
    }

    /// 按空白切分，最多切 maxSplits 次，最后一段保留剩余原文（用于 label 可能含空格的情况）。
    private static func splitPreservingRest(_ line: String, maxSplits: Int) -> [String] {
        var result: [String] = []
        var index = line.startIndex
        while index < line.endIndex && result.count < maxSplits {
            while index < line.endIndex && (line[index] == " " || line[index] == "\t") {
                index = line.index(after: index)
            }
            guard index < line.endIndex else { break }
            let start = index
            while index < line.endIndex && line[index] != " " && line[index] != "\t" {
                index = line.index(after: index)
            }
            result.append(String(line[start..<index]))
        }
        // 剩余部分（去掉前导空白）
        while index < line.endIndex && (line[index] == " " || line[index] == "\t") {
            index = line.index(after: index)
        }
        if index < line.endIndex {
            result.append(String(line[index...]).trimmingCharacters(in: .whitespaces))
        }
        return result
    }
}
