import Foundation

/// 本地数据位置（`~/Library/Application Support/SysBox/`）。
public enum LocalDataLocation {
    public static func applicationSupportDirectory(fileManager: FileManager = .default) -> URL {
        let base = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("SysBox", isDirectory: true)
    }

    public static func ensureDirectory(_ url: URL, fileManager: FileManager = .default) {
        try? fileManager.createDirectory(at: url, withIntermediateDirectories: true)
    }
}

/// 代理快照与命名方案的本地 JSON 存储（不含任何密码；凭据仅存 Keychain）。
public final class ProxyRepository: @unchecked Sendable {
    public let directory: URL
    private let fileManager: FileManager
    public let maxSnapshots: Int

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

    public func saveSnapshots(_ snapshots: [ProxySnapshot]) {
        save(Array(snapshots.suffix(maxSnapshots)), to: snapshotsURL)
    }

    public func appendSnapshot(_ snapshot: ProxySnapshot) {
        var items = loadSnapshots()
        items.append(snapshot)
        if items.count > maxSnapshots { items = Array(items.suffix(maxSnapshots)) }
        saveSnapshots(items)
    }

    public func loadProfiles() -> [ProxyProfile] {
        load([ProxyProfile].self, from: profilesURL) ?? []
    }

    public func saveProfiles(_ profiles: [ProxyProfile]) {
        save(profiles, to: profilesURL)
    }

    private func load<T: Decodable>(_ type: T.Type, from url: URL) -> T? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(type, from: data)
    }

    private func save<T: Encodable>(_ value: T, to url: URL) {
        LocalDataLocation.ensureDirectory(directory, fileManager: fileManager)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(value) else { return }
        try? data.write(to: url, options: .atomic)
    }
}
