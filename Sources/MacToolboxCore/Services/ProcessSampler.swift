import Foundation
import Darwin

/// 进程采集器：以 `ps` 为全量基线（可见 root 进程），对当前用户可读进程叠加 libproc
/// 的精确 RSS / 线程数 / CPU 时间差分；无权限读取的字段保持 nil，不伪造 0。
public final class ProcessSampler: @unchecked Sendable {
    private let executor: any SystemCommandExecuting
    private let ownPID: Int32
    private let ownUID: uid_t
    private var previous: [Int32: (start: TimeInterval, cpuNanos: UInt64, at: TimeInterval)] = [:]
    private let lock = NSLock()
    private let architectureReader: ProcessArchitectureReader

    public static let psArguments = ["-axo", "pid=,ppid=,uid=,user=,%cpu=,rss=,etime=,comm="]

    public init(
        executor: any SystemCommandExecuting = SafeProcessRunner.shared,
        ownPID: Int32 = getpid(),
        ownUID: uid_t = getuid(),
        architectureReader: ProcessArchitectureReader = ProcessArchitectureReader()
    ) {
        self.executor = executor
        self.ownPID = ownPID
        self.ownUID = ownUID
        self.architectureReader = architectureReader
    }

    public func reset() {
        lock.withLock {
            previous.removeAll()
        }
        architectureReader.invalidate()
    }

    /// 采集一次全量进程。失败时返回空数组（调用方保留上一次成功列表并展示错误）。
    public func sample() async -> [ProcessSample] {
        guard let result = try? await executor.run(.ps, PSOutputParser.argumentsForPS(), timeout: 10), result.succeeded else {
            return []
        }
        let output = result.stdout
        let now = Date()
        let rows = PSOutputParser.parseRows(output)
        let nowInterval = now.timeIntervalSince1970

        var newPrevious: [Int32: (start: TimeInterval, cpuNanos: UInt64, at: TimeInterval)] = [:]
        var samples: [ProcessSample] = []
        samples.reserveCapacity(rows.count)

        for row in rows {
            let name = PSOutputParser.displayName(forCommand: row.commandPath, pid: row.pid)
            let psStart = nowInterval - row.elapsedSeconds
            var startInterval = psStart
            var memory = row.rssKilobytes * 1024
            var footprint: UInt64?
            var threads: Int?
            var cpu = row.cpuPercent
            var hasLibprocTask = false
            var bsdStart: TimeInterval?

            var bsd = proc_bsdinfo()
            let bsdSize = Int32(MemoryLayout<proc_bsdinfo>.size)
            if proc_pidinfo(row.pid, PROC_PIDTBSDINFO, 0, &bsd, bsdSize) == bsdSize {
                bsdStart = TimeInterval(bsd.pbi_start_tvsec) + TimeInterval(bsd.pbi_start_tvusec) / 1_000_000
            }
            var task = proc_taskinfo()
            let taskSize = Int32(MemoryLayout<proc_taskinfo>.size)
            if proc_pidinfo(row.pid, PROC_PIDTASKINFO, 0, &task, taskSize) == taskSize {
                hasLibprocTask = true
                memory = task.pti_resident_size
                threads = Int(task.pti_threadnum)
                var rusage = rusage_info_current()
                // proc_pid_rusage 的参数是 rusage_info_t *（即 void * 缓冲区指针）；
                // 必须把 &rusage 重新绑定为 rusage_info_t? 再传入，否则内核会写到指针变量本身。
                let rc: Int32 = withUnsafeMutablePointer(to: &rusage) { pointer in
                    pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { rebound in
                        proc_pid_rusage(row.pid, RUSAGE_INFO_CURRENT, rebound)
                    }
                }
                if rc == 0, rusage.ri_phys_footprint > 0 {
                    footprint = rusage.ri_phys_footprint
                }
            }
            if let bsdStart { startInterval = bsdStart }

            if hasLibprocTask {
                let cpuNanos = task.pti_total_user &+ task.pti_total_system
                let prev = lock.withLock { previous[row.pid] }
                if let prev, abs(prev.start - startInterval) < 1.0 {
                    let dt = nowInterval - prev.at
                    if dt > 0.01 {
                        let delta = cpuNanos >= prev.cpuNanos ? cpuNanos - prev.cpuNanos : 0
                        // pti_total_user / pti_total_system 单位为纳秒。
                        cpu = Double(delta) / 1_000_000_000.0 / dt * 100.0
                    }
                }
                newPrevious[row.pid] = (start: startInterval, cpuNanos: cpuNanos, at: nowInterval)
            }

            let owned = row.uid == UInt32(ownUID)
            let reason = ProcessGuard.protectionReason(pid: row.pid, name: name, ownPID: ownPID)
            let architecture = architectureReader.architecture(
                forProcess: row.pid,
                executablePath: row.commandPath,
                startTime: startInterval
            )
            var sample = ProcessSample(
                pid: row.pid,
                parentPID: row.ppid,
                name: name,
                commandPath: row.commandPath,
                user: row.user,
                uid: row.uid,
                cpuPercent: max(0, cpu),
                memoryBytes: memory,
                footprintBytes: footprint,
                threadCount: threads,
                startTime: Date(timeIntervalSince1970: startInterval),
                isOwnedByCurrentUser: owned,
                isProtected: reason != nil,
                protectionReason: reason,
                architecture: architecture.architecture,
                isTranslated: architecture.isTranslated
            )
            sample.uid = row.uid
            samples.append(sample)
        }
        lock.withLock {
            previous = newPrevious
        }
        return samples
    }

    /// 采集单个进程（PID 复用校验用）。不存在返回 nil。
    public func sampleSingle(pid: Int32) async -> ProcessSample? {
        let args = ["-p", String(pid), "-o", "pid=,ppid=,uid=,user=,%cpu=,rss=,etime=,comm="]
        guard let result = try? await executor.run(.ps, args, timeout: 5), result.succeeded else { return nil }
        let rows = PSOutputParser.parseRows(result.stdout)
        guard let row = rows.first(where: { $0.pid == pid }) else { return nil }
        let name = PSOutputParser.displayName(forCommand: row.commandPath, pid: pid)
        let reason = ProcessGuard.protectionReason(pid: pid, name: name, ownPID: ownPID)
        let startTime = Date().timeIntervalSince1970 - row.elapsedSeconds
        let architecture = architectureReader.architecture(forProcess: pid, executablePath: row.commandPath, startTime: startTime)
        return ProcessSample(
            pid: row.pid,
            parentPID: row.ppid,
            name: name,
            commandPath: row.commandPath,
            user: row.user,
            uid: row.uid,
            cpuPercent: row.cpuPercent,
            memoryBytes: row.rssKilobytes * 1024,
            startTime: Date(timeIntervalSince1970: startTime),
            isOwnedByCurrentUser: row.uid == UInt32(ownUID),
            isProtected: reason != nil,
            protectionReason: reason,
            architecture: architecture.architecture,
            isTranslated: architecture.isTranslated
        )
    }
}

extension PSOutputParser {
    static func argumentsForPS() -> [String] {
        ProcessSampler.psArguments
    }
}
