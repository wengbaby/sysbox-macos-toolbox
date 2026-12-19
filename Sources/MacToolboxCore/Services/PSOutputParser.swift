import Foundation

/// `ps -axo pid=,ppid=,uid=,user=,%cpu=,rss=,etime=,comm=` 的一行解析结果。
public struct PSRawProcess: Sendable, Equatable {
    public let pid: Int32
    public let ppid: Int32
    public let uid: UInt32
    public let user: String
    public let cpuPercent: Double
    public let rssKilobytes: UInt64
    public let elapsedSeconds: TimeInterval
    public let commandPath: String

    public init(pid: Int32, ppid: Int32, uid: UInt32, user: String, cpuPercent: Double, rssKilobytes: UInt64, elapsedSeconds: TimeInterval, commandPath: String) {
        self.pid = pid
        self.ppid = ppid
        self.uid = uid
        self.user = user
        self.cpuPercent = cpuPercent
        self.rssKilobytes = rssKilobytes
        self.elapsedSeconds = elapsedSeconds
        self.commandPath = commandPath
    }
}

public enum PSOutputParser {

    /// 解析 `ps` 的 etime 列：`mm:ss`、`hh:mm:ss`、`dd-hh:mm:ss`（秒可带小数）。
    public static func parseElapsed(_ text: String) -> TimeInterval? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        var days: Double = 0
        var timePart = trimmed
        if let dash = trimmed.firstIndex(of: "-") {
            guard let d = Double(trimmed[..<dash]), d >= 0 else { return nil }
            days = d
            timePart = String(trimmed[trimmed.index(after: dash)...])
        }
        let parts = timePart.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 2 || parts.count == 3 else { return nil }
        guard let seconds = Double(parts.last!), seconds >= 0 else { return nil }
        if parts.count == 2 {
            guard let minutes = Double(parts[0]), minutes >= 0 else { return nil }
            return days * 86_400 + minutes * 60 + seconds
        }
        guard let hours = Double(parts[0]), hours >= 0, let minutes = Double(parts[1]), minutes >= 0 else { return nil }
        return days * 86_400 + hours * 3600 + minutes * 60 + seconds
    }

    public static func parseRows(_ output: String) -> [PSRawProcess] {
        var rows: [PSRawProcess] = []
        for rawLine in output.split(whereSeparator: \.isNewline) {
            let line = String(rawLine).trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            let parts = splitPreservingRest(line, maxParts: 8)
            guard parts.count == 8 else { continue }
            guard let pid = Int32(parts[0]), let ppid = Int32(parts[1]),
                  let uid = UInt32(parts[2]),
                  let cpu = Double(parts[4]),
                  let rssKB = UInt64(parts[5]),
                  let elapsed = parseElapsed(parts[6]) else { continue }
            let user = parts[3]
            let command = parts[7]
            rows.append(PSRawProcess(
                pid: pid,
                ppid: ppid,
                uid: uid,
                user: user,
                cpuPercent: max(0, cpu),
                rssKilobytes: rssKB,
                elapsedSeconds: elapsed,
                commandPath: command
            ))
        }
        return rows
    }

    public static func parse(_ output: String, now: Date = Date(), ownUID: UInt32 = getuid(), ownPID: Int32 = getpid()) -> [ProcessSample] {
        let rows = parseRows(output)
        let nowInterval = now.timeIntervalSince1970
        return rows.map { row in
            let start = Date(timeIntervalSince1970: nowInterval - row.elapsedSeconds)
            let name = displayName(forCommand: row.commandPath, pid: row.pid)
            let reason = ProcessGuard.protectionReason(pid: row.pid, name: name, ownPID: ownPID)
            let app = ProcessAppIdentifier.extract(from: row.commandPath)
            return ProcessSample(
                pid: row.pid,
                parentPID: row.ppid,
                name: name,
                commandPath: row.commandPath,
                user: row.user,
                uid: row.uid,
                cpuPercent: row.cpuPercent,
                memoryBytes: row.rssKilobytes * 1024,
                footprintBytes: nil,
                threadCount: nil,
                startTime: start,
                isOwnedByCurrentUser: row.uid == ownUID,
                isProtected: reason != nil,
                protectionReason: reason,
                appName: app?.name,
                appBundlePath: app?.bundlePath
            )
        }
    }

    public static func displayName(forCommand command: String, pid: Int32) -> String {
        let trimmed = command.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return "PID \(pid)" }
        let base = (trimmed as NSString).lastPathComponent
        return base.isEmpty ? trimmed : base
    }

    /// 按空白切分，最多切成 maxParts 段，最后一段保留剩余原文（comm 路径可含空格）。
    static func splitPreservingRest(_ line: String, maxParts: Int) -> [String] {
        var result: [String] = []
        var index = line.startIndex
        while index < line.endIndex && result.count < maxParts - 1 {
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
        while index < line.endIndex && (line[index] == " " || line[index] == "\t") {
            index = line.index(after: index)
        }
        if index < line.endIndex {
            result.append(String(line[index...]).trimmingCharacters(in: .whitespaces))
        }
        return result
    }
}

/// 关键进程护栏（纯函数）。
public enum ProcessGuard {
    public static let protectedNames: Set<String> = [
        "launchd", "kernel_task", "WindowServer", "loginwindow"
    ]

    public static func protectionReason(pid: Int32, name: String, ownPID: Int32 = getpid()) -> String? {
        if pid <= 0 {
            return "PID 0 / kernel_task 受保护，禁止操作"
        }
        if pid == 1 || name == "launchd" {
            return "PID 1（launchd）受保护，禁止操作"
        }
        if pid == ownPID {
            return "SysBox 自身进程受保护，禁止操作"
        }
        if protectedNames.contains(name) {
            return "系统关键进程 \(name) 受保护，禁止操作"
        }
        return nil
    }
}
