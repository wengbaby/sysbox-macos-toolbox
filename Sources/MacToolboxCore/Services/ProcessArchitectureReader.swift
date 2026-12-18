import Foundation
import Darwin

/// Mach-O 头解析结果：可执行文件包含的架构切片（不等于进程实际运行架构）。
public struct MachOArchitectureInfo: Sendable, Equatable {
    /// 去重后的架构（按文件中的顺序）。
    public let architectures: [ProcessArchitecture]
    public let isUniversal: Bool

    public init(architectures: [ProcessArchitecture], isUniversal: Bool) {
        self.architectures = architectures
        self.isUniversal = isUniversal
    }

    /// 结合宿主架构选出实际运行的切片：宿主架构优先，否则 arm64，最后首个可用切片。
    public func primary(for host: ProcessArchitecture) -> ProcessArchitecture {
        if host != .unknown, architectures.contains(host) { return host }
        if architectures.contains(.arm64) { return .arm64 }
        return architectures.first ?? .unknown
    }
}

/// 解析 Mach-O / Universal (FAT) 头（纯逻辑，可单测）。
public enum MachOHeaderParser {
    private static let cpuTypeARM64: UInt32 = 0x0100_000C
    private static let cpuTypeARM64_32: UInt32 = 0x0200_000C
    private static let cpuTypeX86_64: UInt32 = 0x0100_0007

    public static func architecture(forCPUTType cputype: Int32) -> ProcessArchitecture {
        switch UInt32(bitPattern: cputype) {
        case cpuTypeARM64, cpuTypeARM64_32: return .arm64
        case cpuTypeX86_64: return .x86_64
        default: return .unknown
        }
    }

    public static func parse(_ data: Data) -> MachOArchitectureInfo? {
        guard data.count >= 8, let magic = u32(data, 0, bigEndian: false) else { return nil }
        var cpuTypes: [Int32] = []
        switch magic {
        case 0xfeedfacf, 0xfeedface:
            // 64/32 位小端 Thin Mach-O
            if let value = u32(data, 4, bigEndian: false) { cpuTypes.append(Int32(bitPattern: value)) }
        case 0xcffaedfe, 0xcefaedfe:
            // 64/32 位大端 Thin Mach-O
            if let value = u32(data, 4, bigEndian: true) { cpuTypes.append(Int32(bitPattern: value)) }
        case 0xbebafeca:
            // 32 位 Universal：fat_header 为大端；magic 以小端读取时为 0xbebafeca
            guard let count = u32(data, 4, bigEndian: true), count > 0, count <= 64 else { return nil }
            for index in 0..<Int(count) {
                let offset = 8 + index * 20
                guard let value = u32(data, offset, bigEndian: true) else { break }
                cpuTypes.append(Int32(bitPattern: value))
            }
        case 0xbfbafeca:
            // 64 位 Universal
            guard let count = u32(data, 4, bigEndian: true), count > 0, count <= 64 else { return nil }
            for index in 0..<Int(count) {
                let offset = 8 + index * 32
                guard let value = u32(data, offset, bigEndian: true) else { break }
                cpuTypes.append(Int32(bitPattern: value))
            }
        default:
            return nil
        }
        var architectures: [ProcessArchitecture] = []
        for cpuType in cpuTypes {
            let architecture = architecture(forCPUTType: cpuType)
            guard architecture != .unknown, !architectures.contains(architecture) else { continue }
            architectures.append(architecture)
        }
        guard !architectures.isEmpty else { return nil }
        return MachOArchitectureInfo(architectures: architectures, isUniversal: architectures.count > 1)
    }

    // MARK: 安全读取

    private static func u32(_ data: Data, _ offset: Int, bigEndian: Bool) -> UInt32? {
        guard offset >= 0, offset + 4 <= data.count else { return nil }
        let base = data.startIndex + offset
        let b0 = UInt32(data[base])
        let b1 = UInt32(data[base + 1])
        let b2 = UInt32(data[base + 2])
        let b3 = UInt32(data[base + 3])
        if bigEndian {
            return (b0 << 24) | (b1 << 16) | (b2 << 8) | b3
        }
        return b0 | (b1 << 8) | (b2 << 16) | (b3 << 24)
    }
}

/// 读取进程实际运行架构：
/// 1. `proc_pidinfo(PROC_PIDARCHINFO)`（当前用户自有进程最准确、无额外进程）；
/// 2. 失败时 `sysctl KERN_PROC_PID` 的 `P_TRANSLATED` 位判断 Rosetta，非翻译进程即宿主架构；
/// 3. 再失败时按可执行文件 Mach-O 头（按路径 + mtime + size 缓存）回退，避免每 2 s 重复读文件；
/// 4. 全部失败返回 `.unknown`（不伪造）。
public final class ProcessArchitectureReader: @unchecked Sendable {
    private static let translatedFlag: UInt32 = 0x0002_0000

    public static let hostArchitecture: ProcessArchitecture = {
        var cpuType: Int32 = 0
        var size = MemoryLayout<Int32>.size
        if sysctlbyname("hw.cputype", &cpuType, &size, nil, 0) == 0, cpuType != 0 {
            return MachOHeaderParser.architecture(forCPUTType: cpuType)
        }
        #if arch(arm64)
        return .arm64
        #elseif arch(x86_64)
        return .x86_64
        #else
        return .unknown
        #endif
    }()

    private struct ProcessCacheEntry {
        let startTime: TimeInterval
        let architecture: ProcessArchitecture
        let isTranslated: Bool
    }

    private struct FileCacheEntry {
        let modificationDate: Date?
        let size: UInt64
        let info: MachOArchitectureInfo
    }

    private var processCache: [Int32: ProcessCacheEntry] = [:]
    private var fileCache: [String: FileCacheEntry] = [:]
    private let lock = NSLock()
    private let maxCacheEntries: Int

    public init(maxCacheEntries: Int = 4096) {
        self.maxCacheEntries = max(64, maxCacheEntries)
    }

    public func invalidate() {
        lock.lock()
        processCache.removeAll(keepingCapacity: true)
        fileCache.removeAll(keepingCapacity: true)
        lock.unlock()
    }

    /// - Parameters:
    ///   - pid: 进程 PID。
    ///   - executablePath: 可执行文件绝对路径（`ps` 的 `comm`），非绝对路径时忽略。
    ///   - startTime: 进程启动时间（秒），用于 PID 复用检测；与缓存差异 > 1 s 视为新进程。
    public func architecture(forProcess pid: Int32, executablePath: String?, startTime: TimeInterval) -> (architecture: ProcessArchitecture, isTranslated: Bool) {
        guard pid > 0 else { return (.unknown, false) }
        lock.lock()
        if let cached = processCache[pid], abs(cached.startTime - startTime) < 1.0 {
            lock.unlock()
            return (cached.architecture, cached.isTranslated)
        }
        lock.unlock()

        let host = Self.hostArchitecture
        if let architecture = architectureFromProcInfo(pid: pid) {
            let translated = host == .arm64 && architecture == .x86_64
            cache(pid: pid, startTime: startTime, architecture: architecture, isTranslated: translated)
            return (architecture, translated)
        }
        if let flags = kinfoProcFlags(pid: pid) {
            let translated = (flags & Self.translatedFlag) != 0
            let architecture: ProcessArchitecture = translated ? .x86_64 : host
            if architecture != .unknown {
                cache(pid: pid, startTime: startTime, architecture: architecture, isTranslated: translated)
                return (architecture, translated)
            }
        }
        if let path = executablePath, path.hasPrefix("/"), let info = architectureFromFile(path: path) {
            let architecture = info.primary(for: host)
            let translated = host == .arm64 && architecture == .x86_64
            cache(pid: pid, startTime: startTime, architecture: architecture, isTranslated: translated)
            return (architecture, translated)
        }
        cache(pid: pid, startTime: startTime, architecture: .unknown, isTranslated: false)
        return (.unknown, false)
    }

    // MARK: 读取策略

    private func architectureFromProcInfo(pid: Int32) -> ProcessArchitecture? {
        var info = proc_archinfo()
        let size = Int32(MemoryLayout<proc_archinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDARCHINFO, 0, &info, size) == size, info.p_cputype != 0 else {
            return nil
        }
        return MachOHeaderParser.architecture(forCPUTType: info.p_cputype)
    }

    private func kinfoProcFlags(pid: Int32) -> UInt32? {
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.size
        let result = mib.withUnsafeMutableBufferPointer { buffer -> Int32 in
            guard let base = buffer.baseAddress else { return -1 }
            return sysctl(base, UInt32(buffer.count), &info, &size, nil, 0)
        }
        guard result == 0, size > 0 else { return nil }
        return UInt32(bitPattern: info.kp_proc.p_flag)
    }

    private func architectureFromFile(path: String) -> MachOArchitectureInfo? {
        let fileManager = FileManager.default
        guard let attributes = try? fileManager.attributesOfItem(atPath: path),
              (attributes[.type] as? FileAttributeType) == .typeRegular,
              let size = (attributes[.size] as? NSNumber)?.uint64Value else {
            return nil
        }
        let modificationDate = attributes[.modificationDate] as? Date
        lock.lock()
        if let cached = fileCache[path], cached.modificationDate == modificationDate, cached.size == size {
            lock.unlock()
            return cached.info
        }
        lock.unlock()
        guard let handle = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: 4096), let info = MachOHeaderParser.parse(data) else {
            return nil
        }
        lock.lock()
        if fileCache.count >= maxCacheEntries {
            fileCache.removeAll(keepingCapacity: true)
        }
        fileCache[path] = FileCacheEntry(modificationDate: modificationDate, size: size, info: info)
        lock.unlock()
        return info
    }

    private func cache(pid: Int32, startTime: TimeInterval, architecture: ProcessArchitecture, isTranslated: Bool) {
        lock.lock()
        if processCache.count >= maxCacheEntries {
            processCache.removeAll(keepingCapacity: true)
        }
        processCache[pid] = ProcessCacheEntry(startTime: startTime, architecture: architecture, isTranslated: isTranslated)
        lock.unlock()
    }
}
