import Foundation
import IOKit

/// AppleSMC 只读风扇读取。
/// Apple Silicon 上 `F0Ac / F0Mn / F0Mx / FNum` 一般无需提权即可读取；读不到时返回明确原因，
/// 绝不返回 0 冒充「风扇停转」。SMC 私有 ABI，键不存在或机型不支持属于正常降级路径。
public enum SMCFanReader {
    public struct FanInfo: Sendable, Equatable {
        public let rpm: [Double]
        public let minimumRPM: Double?
        public let maximumRPM: Double?

        public init(rpm: [Double], minimumRPM: Double?, maximumRPM: Double?) {
            self.rpm = rpm
            self.minimumRPM = minimumRPM
            self.maximumRPM = maximumRPM
        }
    }

    public struct ReadFailure: Error, LocalizedError, Equatable {
        public let reason: String
        public var errorDescription: String? { reason }
    }

    /// 解码 SMC 值（纯函数，可单测）：
    /// - `flt`：IEEE754 单精度，按本机小端存放（实测 M2 Max 的 F0Ac/F0Mn/F0Mx）；
    /// - `fpe2`：大端 14.4 定点（旧机型常见）；
    /// - `ui16` / `ui8`：大端无符号整数。未知类型返回 nil（不猜）。
    public static func decode(dataType: UInt32, bytes: [UInt8]) -> Double? {
        switch fourCCString(dataType) {
        case "flt":
            guard bytes.count == 4 else { return nil }
            let raw = UInt32(bytes[0]) | UInt32(bytes[1]) << 8 | UInt32(bytes[2]) << 16 | UInt32(bytes[3]) << 24
            let value = Double(Float(bitPattern: raw))
            return value.isFinite ? value : nil
        case "fpe2":
            guard bytes.count == 2 else { return nil }
            return Double((UInt16(bytes[0]) << 8) | UInt16(bytes[1])) / 4
        case "ui16":
            guard bytes.count == 2 else { return nil }
            return Double((UInt16(bytes[0]) << 8) | UInt16(bytes[1]))
        case "ui8":
            guard bytes.count == 1 else { return nil }
            return Double(bytes[0])
        default:
            return nil
        }
    }

    public static func fourCCString(_ code: UInt32) -> String {
        let bytes = [UInt8((code >> 24) & 0xFF), UInt8((code >> 16) & 0xFF), UInt8((code >> 8) & 0xFF), UInt8(code & 0xFF)]
        // SMC 类型码是四个字节，短类型（如 "flt"）以 NUL 补齐，比较前去掉尾部 NUL。
        return String(decoding: bytes.prefix(while: { $0 != 0 }), as: UTF8.self).trimmingCharacters(in: .whitespaces)
    }

    /// 读取全部风扇转速与上下限。失败返回带原因的错误。
    public static func readFans() -> Result<FanInfo, ReadFailure> {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else {
            return .failure(ReadFailure(reason: "未发现 AppleSMC 服务（该机型不提供风扇或系统限制）"))
        }
        var connection: io_connect_t = 0
        let opened = IOServiceOpen(service, mach_task_self_, 0, &connection)
        IOObjectRelease(service)
        guard opened == KERN_SUCCESS, connection != 0 else {
            return .failure(ReadFailure(reason: "无法连接 AppleSMC（内核拒绝，错误码 \(opened)）"))
        }
        defer { IOServiceClose(connection) }

        var count = 1
        if case .success(let value) = readKey(connection: connection, key: "FNum"), let number = decode(dataType: value.dataType, bytes: value.bytes) {
            count = min(16, max(0, Int(number.rounded())))
        }
        // FNum 明确为 0 = 该机型无风扇（Mac mini / Mac Studio 等），按「无风扇」上报而不是读取失败。
        if count == 0, case .success = readKey(connection: connection, key: "FNum") {
            return .success(FanInfo(rpm: [], minimumRPM: nil, maximumRPM: nil))
        }
        // FNum 不可读时退回「至少尝试 1 个风扇」：风扇键缺失会自然失败并进入降级。
        let indices = count > 0 ? Array(0..<count) : [0]
        var rpms: [Double] = []
        var minimum: Double?
        var maximum: Double?
        var lastError: String?
        for index in indices {
            switch readKey(connection: connection, key: "F\(index)Ac") {
            case .success(let current):
                guard let rpm = decode(dataType: current.dataType, bytes: current.bytes) else {
                    lastError = "F\(index)Ac 数据类型 \(fourCCString(current.dataType)) 无法解码"
                    continue
                }
                rpms.append(rpm)
            case .failure(let failure):
                lastError = failure.reason
                continue
            }
            if minimum == nil, case .success(let low) = readKey(connection: connection, key: "F\(index)Mn") {
                minimum = decode(dataType: low.dataType, bytes: low.bytes)
            }
            if maximum == nil, case .success(let high) = readKey(connection: connection, key: "F\(index)Mx") {
                maximum = decode(dataType: high.dataType, bytes: high.bytes)
            }
        }
        guard !rpms.isEmpty else {
            return .failure(ReadFailure(reason: lastError ?? "AppleSMC 未提供风扇转速键"))
        }
        return .success(FanInfo(rpm: rpms, minimumRPM: minimum, maximumRPM: maximum))
    }

    // MARK: SMC 私有 ABI

    /// 与 C 侧 `SMCKeyData_t` 逐字段一致的 80 字节结构。
    private struct SMCVersion {
        var major: UInt8 = 0
        var minor: UInt8 = 0
        var build: UInt8 = 0
        var reserved: UInt8 = 0
        var release: UInt16 = 0
    }

    private struct SMCPLimitData {
        var version: UInt16 = 0
        var length: UInt16 = 0
        var cpuPLimit: UInt32 = 0
        var gpuPLimit: UInt32 = 0
        var memPLimit: UInt32 = 0
    }

    private struct SMCKeyInfo {
        var dataSize: UInt32 = 0
        var dataType: UInt32 = 0
        var dataAttributes: UInt8 = 0
    }

    private struct SMCKeyData {
        var key: UInt32 = 0
        var version = SMCVersion()
        var pLimitData = SMCPLimitData()
        var keyInfo = SMCKeyInfo()
        var result: UInt16 = 0
        var status: UInt16 = 0
        var data8: UInt8 = 0
        var data32: UInt32 = 0
        var bytes: (UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8) = (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
    }

    private struct SMCValue {
        let dataType: UInt32
        let bytes: [UInt8]
    }

    private static let handleYPC: UInt32 = 2
    private static let commandReadKey: UInt8 = 5
    private static let commandGetKeyInfo: UInt8 = 9

    private static func readKey(connection: io_connect_t, key: String) -> Result<SMCValue, ReadFailure> {
        guard key.utf8.count == 4 else {
            return .failure(ReadFailure(reason: "SMC 键长度不合法：\(key)"))
        }
        var info = SMCKeyData()
        var infoOutput = SMCKeyData()
        var infoSize = MemoryLayout<SMCKeyData>.size
        info.key = fourCC(key)
        info.data8 = commandGetKeyInfo
        let infoResult = IOConnectCallStructMethod(connection, handleYPC, &info, MemoryLayout<SMCKeyData>.size, &infoOutput, &infoSize)
        guard infoResult == KERN_SUCCESS, infoOutput.result == 0, infoOutput.keyInfo.dataSize > 0 else {
            return .failure(ReadFailure(reason: "SMC 键 \(key) 不可读（0x\(String(infoResult, radix: 16))）"))
        }
        let dataSize = min(32, infoOutput.keyInfo.dataSize)
        var request = SMCKeyData()
        var output = SMCKeyData()
        var outputSize = MemoryLayout<SMCKeyData>.size
        request.key = fourCC(key)
        request.keyInfo.dataSize = dataSize
        request.data8 = commandReadKey
        let readResult = IOConnectCallStructMethod(connection, handleYPC, &request, MemoryLayout<SMCKeyData>.size, &output, &outputSize)
        guard readResult == KERN_SUCCESS, output.result == 0 else {
            return .failure(ReadFailure(reason: "SMC 键 \(key) 读取失败（0x\(String(readResult, radix: 16))）"))
        }
        let bytes = withUnsafeBytes(of: output.bytes) { Array($0.prefix(Int(dataSize))) }
        // 数据类型只在 kSMCGetKeyInfo 的响应里返回；kSMCReadKey 的响应不回填 keyInfo。
        return .success(SMCValue(dataType: infoOutput.keyInfo.dataType, bytes: bytes))
    }

    private static func fourCC(_ key: String) -> UInt32 {
        var value: UInt32 = 0
        for byte in key.utf8.prefix(4) {
            value = (value << 8) | UInt32(byte)
        }
        return value
    }
}
