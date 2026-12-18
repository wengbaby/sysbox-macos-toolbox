import Foundation

// MARK: - 接口计数器（getifaddrs AF_LINK）

public struct InterfaceCounters: Sendable, Equatable {
    public let name: String
    public let bytesIn: UInt32
    public let bytesOut: UInt32
    public let packetsIn: UInt32
    public let packetsOut: UInt32
    public let isUp: Bool
    public let isRunning: Bool
    public let isLoopback: Bool
    public let mtu: Int

    public init(name: String, bytesIn: UInt32, bytesOut: UInt32, packetsIn: UInt32 = 0, packetsOut: UInt32 = 0, isUp: Bool, isRunning: Bool, isLoopback: Bool = false, mtu: Int = 0) {
        self.name = name
        self.bytesIn = bytesIn
        self.bytesOut = bytesOut
        self.packetsIn = packetsIn
        self.packetsOut = packetsOut
        self.isUp = isUp
        self.isRunning = isRunning
        self.isLoopback = isLoopback
        self.mtu = mtu
    }

    /// 系统级吞吐统计是否计入该接口（排除回环、虚拟隧道与 Apple 无线直连等）。
    public var isCountedInSystemThroughput: Bool {
        guard isUp, !isLoopback else { return false }
        let excludedPrefixes = ["lo", "utun", "awdl", "llw", "gif", "stf", "anpi", "bridge", "ap", "vmenet", "feth"]
        return !excludedPrefixes.contains(where: { name == $0 || name.hasPrefix($0) })
    }
}

// MARK: - 吞吐采样

public struct ThroughputSample: Sendable, Equatable, Identifiable, Codable {
    public let id: UUID
    public let timestamp: Date
    /// 下行（接收）字节/秒。
    public let rxBytesPerSecond: Double
    /// 上行（发送）字节/秒。
    public let txBytesPerSecond: Double
    /// 自采样器创建以来的累计接收字节（按差分累加）。
    public let totalRxBytes: UInt64
    /// 自采样器创建以来的累计发送字节。
    public let totalTxBytes: UInt64
    /// 当前参与统计的接口数量。
    public let interfaceCount: Int

    public init(id: UUID = UUID(), timestamp: Date, rxBytesPerSecond: Double, txBytesPerSecond: Double, totalRxBytes: UInt64, totalTxBytes: UInt64, interfaceCount: Int = 0) {
        self.id = id
        self.timestamp = timestamp
        self.rxBytesPerSecond = rxBytesPerSecond
        self.txBytesPerSecond = txBytesPerSecond
        self.totalRxBytes = totalRxBytes
        self.totalTxBytes = totalTxBytes
        self.interfaceCount = interfaceCount
    }

    public static let zero = ThroughputSample(timestamp: Date(timeIntervalSince1970: 0), rxBytesPerSecond: 0, txBytesPerSecond: 0, totalRxBytes: 0, totalTxBytes: 0)
}

/// 32 位计数器差分（处理回绕与热插拔/重置）。
public enum CounterMath {
    /// 32 位无符号计数器差分。
    /// - 正常递增：直接相减。
    /// - 回绕：previous 位于高半区（> 2^31）且 current 位于低半区（< 2^31）时按 2^32 回绕计算。
    /// - 其他 current < previous 视为接口重置/热插拔，返回 0（重新建立基线）。
    public static func delta32(current: UInt32, previous: UInt32) -> UInt64 {
        if current >= previous {
            return UInt64(current - previous)
        }
        let half = UInt32(0x8000_0000)
        if previous > half && current < half {
            return UInt64(UInt32.max - previous) + 1 + UInt64(current)
        }
        return 0
    }

    /// 64 位计数器差分（溢出/重置保护）。
    public static func delta64(current: UInt64, previous: UInt64) -> UInt64 {
        guard current >= previous else { return 0 }
        let delta = current - previous
        // 明显异常的跳变（超过 1 TiB/s 量级）按重置处理。
        if delta > 1_099_511_627_776 { return 0 }
        return delta
    }
}

/// 系统级吞吐差分器（纯逻辑，可单测）。
public struct ThroughputTracker: Sendable {
    private var previous: [String: InterfaceCounters] = [:]
    private var lastDate: Date?
    private var cumulativeRx: UInt64 = 0
    private var cumulativeTx: UInt64 = 0

    public init() {}

    public mutating func reset() {
        previous = [:]
        lastDate = nil
        cumulativeRx = 0
        cumulativeTx = 0
    }

    public mutating func sample(counters: [InterfaceCounters], at date: Date) -> ThroughputSample {
        let counted = counters.filter { $0.isCountedInSystemThroughput }
        let countedByName = Dictionary(uniqueKeysWithValues: counted.map { ($0.name, $0) })
        defer {
            // 仅保留当前仍存在且参与统计的接口，接口消失即丢弃基线（热插拔）。
            previous = countedByName
            lastDate = date
        }
        guard let last = lastDate else {
            // 首次采样：仅建立基线。
            return ThroughputSample(timestamp: date, rxBytesPerSecond: 0, txBytesPerSecond: 0, totalRxBytes: cumulativeRx, totalTxBytes: cumulativeTx, interfaceCount: counted.count)
        }
        let dt = date.timeIntervalSince(last)
        guard dt > 0.001 else {
            return ThroughputSample(timestamp: date, rxBytesPerSecond: 0, txBytesPerSecond: 0, totalRxBytes: cumulativeRx, totalTxBytes: cumulativeTx, interfaceCount: counted.count)
        }
        var deltaRx: UInt64 = 0
        var deltaTx: UInt64 = 0
        for (name, current) in countedByName {
            guard let old = previous[name] else {
                // 新出现的接口：本次仅建立基线。
                continue
            }
            deltaRx += CounterMath.delta32(current: current.bytesIn, previous: old.bytesIn)
            deltaTx += CounterMath.delta32(current: current.bytesOut, previous: old.bytesOut)
        }
        cumulativeRx += deltaRx
        cumulativeTx += deltaTx
        return ThroughputSample(
            timestamp: date,
            rxBytesPerSecond: Double(deltaRx) / dt,
            txBytesPerSecond: Double(deltaTx) / dt,
            totalRxBytes: cumulativeRx,
            totalTxBytes: cumulativeTx,
            interfaceCount: counted.count
        )
    }
}
