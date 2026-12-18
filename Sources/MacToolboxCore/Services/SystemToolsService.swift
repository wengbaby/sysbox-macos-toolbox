import Foundation
import Darwin

/// 解析 `vm_stat` 输出（纯逻辑）。
public enum VMStatParser {
    public static func parse(_ output: String, swapUsedBytes: Int64? = nil) -> MemoryPressureInfo? {
        var pageSize: Int64 = 16_384
        if let range = output.range(of: #"page size of (\d+)"#, options: .regularExpression) {
            let text = String(output[range])
            if let digits = text.split(whereSeparator: { !$0.isNumber }).last, let size = Int64(digits) {
                pageSize = size
            }
        }
        func pages(_ key: String) -> Int64 {
            for rawLine in output.split(whereSeparator: \.isNewline) {
                let line = String(rawLine)
                guard line.hasPrefix(key) else { continue }
                let digits = line.filter { $0.isNumber }
                return Int64(digits) ?? 0
            }
            return 0
        }
        let free = pages("Pages free:")
        let active = pages("Pages active:")
        let inactive = pages("Pages inactive:")
        let wired = pages("Pages wired down:")
        let compressed = pages("Pages occupied by compressor:")
        guard free + active + inactive + wired > 0 else { return nil }
        return MemoryPressureInfo(pageSize: pageSize, freePages: free, activePages: active, inactivePages: inactive, wiredPages: wired, compressedPages: compressed, swapUsedBytes: swapUsedBytes)
    }
}

public enum SysctlReader {
    public static func string(_ name: String) -> String {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return "" }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return "" }
        let bytes = buffer.prefix(while: { $0 != 0 })
        return String(decoding: bytes, as: UTF8.self)
    }

    public static func int64(_ name: String) -> Int64? {
        var value: Int64 = 0
        var size = MemoryLayout<Int64>.size
        guard sysctlbyname(name, &value, &size, nil, 0) == 0 else { return nil }
        return value
    }

    public static func swapUsage() -> (total: Int64, used: Int64)? {
        var usage = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        guard sysctlbyname("vm.swapusage", &usage, &size, nil, 0) == 0 else { return nil }
        return (Int64(usage.xsu_total), Int64(usage.xsu_used))
    }
}

/// 系统扩展工具数据采集：磁盘容量、系统信息、端口占用、内存压力、电池（含 pmset 降级）。
public final class SystemToolsService: @unchecked Sendable {
    private let executor: any SystemCommandExecuting

    public init(executor: any SystemCommandExecuting = SafeProcessRunner.shared) {
        self.executor = executor
    }

    // MARK: 磁盘

    public func diskVolumes() -> [DiskVolumeInfo] {
        let keys: [URLResourceKey] = [
            .volumeNameKey, .volumeTotalCapacityKey, .volumeAvailableCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey, .volumeIsEncryptedKey,
            .volumeIsRemovableKey, .volumeIsInternalKey, .volumeLocalizedFormatDescriptionKey,
            .volumeIsLocalKey
        ]
        let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys, options: [.skipHiddenVolumes]) ?? []
        var volumes: [DiskVolumeInfo] = []
        for url in urls {
            guard let values = try? url.resourceValues(forKeys: Set(keys)) else { continue }
            let total = Int64(values.volumeTotalCapacity ?? 0)
            guard total > 0 else { continue }
            let available = Int64(values.volumeAvailableCapacity ?? 0)
            let important = values.volumeAvailableCapacityForImportantUsage
            let used = max(0, total - available)
            let name = values.volumeName ?? url.lastPathComponent
            let isInternal = values.volumeIsInternal ?? true
            let isLocal = values.volumeIsLocal ?? true
            guard isLocal else { continue }
            volumes.append(DiskVolumeInfo(
                name: name,
                mountPath: url.path,
                fileSystemName: values.volumeLocalizedFormatDescription,
                totalBytes: total,
                availableBytes: available,
                importantUsageAvailableBytes: important,
                usedBytes: used,
                isEncrypted: values.volumeIsEncrypted,
                isRemovable: values.volumeIsRemovable ?? false,
                isInternal: isInternal,
                snapshotCount: nil,
                note: "APFS 本地快照占用未统计（只读估算，v1.1+ 提供）"
            ))
        }
        return volumes.sorted { lhs, rhs in
            if lhs.isInternal != rhs.isInternal { return lhs.isInternal && !rhs.isInternal }
            return lhs.mountPath < rhs.mountPath
        }
    }

    // MARK: 系统信息

    public func systemInfo() -> SystemInfo {
        let chip = SysctlReader.string("machdep.cpu.brand_string")
        let model = SysctlReader.string("hw.model")
        let memory = UInt64(SysctlReader.int64("hw.memsize") ?? 0)
        let build = SysctlReader.string("kern.osversion")
        let version = ProcessInfo.processInfo.operatingSystemVersion
        let osVersion = "macOS \(version.majorVersion).\(version.minorVersion).\(version.patchVersion)"
        #if arch(arm64)
        let architecture = "arm64"
        #elseif arch(x86_64)
        let architecture = "x86_64"
        #else
        let architecture = "unknown"
        #endif
        return SystemInfo(
            modelIdentifier: model,
            chipName: chip.isEmpty ? model : chip,
            osVersion: osVersion,
            osBuild: build,
            memoryBytes: memory,
            logicalCPUCount: ProcessInfo.processInfo.processorCount,
            hostName: ProcessInfo.processInfo.hostName,
            architecture: architecture,
            uptimeSeconds: ProcessInfo.processInfo.systemUptime
        )
    }

    // MARK: 端口

    public func portBindings() async -> [PortBinding] {
        guard let result = try? await executor.run(.lsof, ["-iTCP", "-sTCP:LISTEN", "-nP"], timeout: 12) else {
            return []
        }
        // lsof 在无匹配时退出码为 1，stdout 为空。
        return LsofParser.parseListenOutput(result.stdout)
    }

    // MARK: 内存压力

    public func memoryPressure() async -> MemoryPressureInfo? {
        guard let result = try? await executor.run(.vmStat, [], timeout: 5), result.succeeded else {
            return nil
        }
        let swap = SysctlReader.swapUsage()?.used
        return VMStatParser.parse(result.stdout, swapUsedBytes: swap)
    }

    // MARK: 电池

    /// 主路径 IOKit；若 IOKit 未提供电池信息则降级解析 `pmset -g batt`。
    public func battery() async -> BatteryInfo {
        let info = BatteryReader.read()
        if info.hasBattery { return info }
        if let result = try? await executor.run(.pmset, ["-g", "batt"], timeout: 5),
           result.succeeded, let parsed = PMSetBatteryParser.parse(result.stdout) {
            return parsed
        }
        return info
    }
}
