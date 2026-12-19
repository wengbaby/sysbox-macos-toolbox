import Foundation

/// 本地数据位置（`~/Library/Application Support/SysBox/`）。
public enum LocalDataLocation {
    public static func applicationSupportDirectory(fileManager: FileManager = .default) -> URL {
        let base = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("SysBox", isDirectory: true)
    }

    public static func ensureDirectory(_ url: URL, fileManager: FileManager = .default) {
        do {
            try fileManager.createDirectory(at: url, withIntermediateDirectories: true)
            // 0700：同机其他本地账户不得读取本地快照/方案/审计文件（可能含代理地址与令牌）。
            try? fileManager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
        } catch {
            // 目录已存在或创建失败由调用方的写入结果统一暴露。
        }
    }

    /// 将文件权限收紧为 0600（仅属主可读写）。不支持 POSIX 权限的卷上失败可忽略。
    public static func restrictFilePermissions(_ url: URL, fileManager: FileManager = .default) {
        try? fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}

/// 代理快照与命名方案的本地 JSON 存储（不含任何密码；凭据仅存 Keychain）。
public final class ProxyRepository: @unchecked Sendable {
    public let directory: URL
    private let fileManager: FileManager
    public let maxSnapshots: Int
    /// 最近一次落盘失败的原因（成功时清空）。调用方据此向用户暴露真实结果，而不是静默丢弃。
    public private(set) var lastPersistenceError: String?

    public init(directory: URL = LocalDataLocation.applicationSupportDirectory(), fileManager: FileManager = .default, maxSnapshots: Int = 20) {
        self.directory = directory
        self.fileManager = fileManager
        self.maxSnapshots = maxSnapshots
    }

    private var snapshotsURL: URL { directory.appendingPathComponent("proxy-snapshots.json") }
    private var profilesURL: URL { directory.appendingPathComponent("proxy-profiles.json") }

    public func loadSnapshots() -> [ProxySnapshot] {
        load([ProxySnapshot].self, from: snapshotsURL) ?? []
    }

    @discardableResult
    public func saveSnapshots(_ snapshots: [ProxySnapshot]) -> Bool {
        save(Array(snapshots.suffix(maxSnapshots)), to: snapshotsURL)
    }

    @discardableResult
    public func appendSnapshot(_ snapshot: ProxySnapshot) -> Bool {
        var items = loadSnapshots()
        items.append(snapshot)
        if items.count > maxSnapshots { items = Array(items.suffix(maxSnapshots)) }
        return saveSnapshots(items)
    }

    public func loadProfiles() -> [ProxyProfile] {
        load([ProxyProfile].self, from: profilesURL) ?? []
    }

    @discardableResult
    public func saveProfiles(_ profiles: [ProxyProfile]) -> Bool {
        save(profiles, to: profilesURL)
    }

    private func load<T: Decodable>(_ type: T.Type, from url: URL) -> T? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(type, from: data)
    }

    @discardableResult
    private func save<T: Encodable>(_ value: T, to url: URL) -> Bool {
        LocalDataLocation.ensureDirectory(directory, fileManager: fileManager)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data: Data
        do {
            data = try encoder.encode(value)
        } catch {
            lastPersistenceError = "编码失败：\(error.localizedDescription)"
            return false
        }
        do {
            try data.write(to: url, options: .atomic)
            LocalDataLocation.restrictFilePermissions(url, fileManager: fileManager)
            lastPersistenceError = nil
            return true
        } catch {
            lastPersistenceError = "写入 \(url.lastPathComponent) 失败：\(error.localizedDescription)"
            return false
        }
    }
}
