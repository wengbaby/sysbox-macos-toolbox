import Foundation

// MARK: - 磁盘清理（用户空间白名单 · 只读扫描 → 移入废纸篓）
//
// 范围冻结（验收 §3.2 / J.1）：白名单精确 4 类，不复用 PRD 附录二的 6 类扩展目录。

/// 扫描分类。每一项都对应一个硬编码白名单根目录，不接受运行时新增。
public enum DiskCleanupCategory: String, CaseIterable, Identifiable, Sendable {
    case installers
    case xcodeDerivedData
    case userCaches
    /// `~/.Trash` 只统计体积（「清空废纸篓」是独立动作，不进批量勾选）。
    case trash

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .installers: return "安装包"
        case .xcodeDerivedData: return "Xcode 构建缓存"
        case .userCaches: return "用户缓存"
        case .trash: return "废纸篓"
        }
    }
}

public enum DiskSkipReason: Equatable, Sendable {
    /// 镜像正被挂载（`hdiutil info` 命中）。
    case mountedImage
    /// 符号链接：拒绝跟随，也不允许删除链接指向的内容。
    case symbolicLink
    /// 对应应用正在运行（缓存/构建目录）。
    case appRunning(String)
    /// 读取被 TCC 拒绝，需完全磁盘访问权限。
    case permissionDenied
    case inUse
    /// 执行删除前复核发现已不在白名单根目录内。
    case outsideWhitelist
    /// 扫描到删除之间文件已被删除或替换（存在性 / inode 变化）。
    case changedSinceScan

    public var displayName: String {
        switch self {
        case .mountedImage: return "已挂载 · 跳过"
        case .symbolicLink: return "符号链接 · 跳过"
        case .appRunning(let app): return "\(app) 运行中 · 跳过"
        case .permissionDenied: return "需完全磁盘访问权限"
        case .inUse: return "正在使用 · 跳过"
        case .outsideWhitelist: return "不在白名单内 · 跳过"
        case .changedSinceScan: return "扫描后已变更 · 跳过"
        }
    }
}

public struct DiskCleanupItem: Identifiable, Equatable, Sendable {
    public let id: URL
    public let category: DiskCleanupCategory
    /// 经 `realpath` 规范化后的绝对路径（用于白名单前缀复核）。
    public let canonicalPath: String
    /// 逻辑大小（文件本身；目录为递归合计）。
    public let sizeBytes: UInt64
    /// 实际分配大小（APFS 压缩/稀疏文件下与逻辑大小不同）。
    public let allocatedBytes: UInt64
    public let modifiedAt: Date?
    /// 扫描事实：该项本身是符号链接（不跟随、不计子项体积、不可勾选）。
    public let isSymbolicLink: Bool
    /// 扫描事实：该镜像当前处于挂载状态。
    public let isMounted: Bool
    /// 安装包修改时间超过阈值（默认 7 天），界面可标「旧安装包」。
    public let isStale: Bool
    /// `fileResourceIdentifier`：删除前复核 TOCTOU 替换用；不可得时为 nil（退化为路径复核）。
    public let fileResourceID: Data?
    public var skipReason: DiskSkipReason?

    public init(
        id: URL,
        category: DiskCleanupCategory,
        canonicalPath: String,
        sizeBytes: UInt64,
        allocatedBytes: UInt64,
        modifiedAt: Date? = nil,
        isSymbolicLink: Bool = false,
        isMounted: Bool = false,
        isStale: Bool = false,
        fileResourceID: Data? = nil,
        skipReason: DiskSkipReason? = nil
    ) {
        self.id = id
        self.category = category
        self.canonicalPath = canonicalPath
        self.sizeBytes = sizeBytes
        self.allocatedBytes = allocatedBytes
        self.modifiedAt = modifiedAt
        self.isSymbolicLink = isSymbolicLink
        self.isMounted = isMounted
        self.isStale = isStale
        self.fileResourceID = fileResourceID
        self.skipReason = skipReason
    }

    public var url: URL { id }
    public var displayName: String { id.lastPathComponent }

    /// 废纸篓项与带 skipReason 的项一律不可勾选（挂载/符号链接/运行中/无权读取）。
    public var isSelectable: Bool { category != .trash && skipReason == nil }
}

/// 已挂载磁盘映像。两个集合只用于「多跳过」，任何命中都不会放宽删除条件。
public struct MountedImageInfo: Sendable, Equatable {
    /// `hdiutil info -plist` 的 `image-path`，经 `realpath` 规范化。
    public let canonicalImagePaths: Set<String>
    /// `/Volumes` 下的卷名（hdiutil 超时/失败时的保守兜底：文件名去扩展名后与卷名相等即视为可疑）。
    public let volumeNames: Set<String>
    /// hdiutil 超时/失败 → 挂载检测降级，界面应提示「宁可少删不可误删」。
    public let degraded: Bool

    public init(canonicalImagePaths: Set<String>, volumeNames: Set<String>, degraded: Bool = false) {
        self.canonicalImagePaths = canonicalImagePaths
        self.volumeNames = volumeNames
        self.degraded = degraded
    }

    public static let none = MountedImageInfo(canonicalImagePaths: [], volumeNames: [], degraded: false)

    public func isMounted(canonicalPath: String, fileName: String) -> Bool {
        if canonicalImagePaths.contains(canonicalPath) { return true }
        let stem = (fileName as NSString).deletingPathExtension
        return !stem.isEmpty && volumeNames.contains(stem)
    }
}

public struct DiskCleanupScanResult: Sendable, Equatable {
    public let items: [DiskCleanupItem]
    public let scannedAt: Date
    /// 读取被拒的路径（需完全磁盘访问），已脱敏截断。
    public let inaccessiblePaths: [String]
    /// 被拒的类别（UI 在对应分类行内提示「需完全磁盘访问权限 · 去设置」）。
    public let deniedCategories: [DiskCleanupCategory]
    public let mountDetectionDegraded: Bool
    /// 枚举超时被整类跳过的类别（UI 显示「扫描超时，已跳过 X」）。
    /// 每个 root 的枚举在独立子进程里跑并有硬超时，卡住的目录（如 open 层阻塞的 `~/Downloads`）不会拖死整次扫描。
    public let timedOutCategories: [DiskCleanupCategory]
    /// 条目已列出但体积未能测完的类别（`du` 超时）：条目仍可选择，体积显示为 0/部分值。
    public let unsizedCategories: [DiskCleanupCategory]

    public init(
        items: [DiskCleanupItem],
        scannedAt: Date,
        inaccessiblePaths: [String] = [],
        deniedCategories: [DiskCleanupCategory] = [],
        mountDetectionDegraded: Bool = false,
        timedOutCategories: [DiskCleanupCategory] = [],
        unsizedCategories: [DiskCleanupCategory] = []
    ) {
        self.items = items
        self.scannedAt = scannedAt
        self.inaccessiblePaths = inaccessiblePaths
        self.deniedCategories = deniedCategories
        self.mountDetectionDegraded = mountDetectionDegraded
        self.timedOutCategories = timedOutCategories
        self.unsizedCategories = unsizedCategories
    }

    /// 可勾选项的分配大小合计（≈ 移入废纸篓后可回收量；同卷仍需清空废纸篓才真正释放）。
    public var reclaimableBytes: UInt64 {
        items.reduce(UInt64(0)) { $0 + ($1.isSelectable ? $1.allocatedBytes : 0) }
    }

    public func items(in category: DiskCleanupCategory) -> [DiskCleanupItem] {
        items.filter { $0.category == category }
    }
}

public enum DiskCleanupTrashOutcome: Equatable, Sendable {
    case trashed(trashedURL: URL)
    case skipped(DiskSkipReason)
    case failed(reason: String)
}

public struct DiskCleanupTrashResult: Equatable, Sendable {
    public let item: DiskCleanupItem
    public let outcome: DiskCleanupTrashOutcome

    public init(item: DiskCleanupItem, outcome: DiskCleanupTrashOutcome) {
        self.item = item
        self.outcome = outcome
    }

    public var succeeded: Bool {
        if case .trashed = outcome { return true }
        return false
    }
}

public struct DiskCleanupTrashSummary: Equatable, Sendable {
    public let results: [DiskCleanupTrashResult]

    public init(results: [DiskCleanupTrashResult]) {
        self.results = results
    }

    public var trashedCount: Int { results.filter(\.succeeded).count }
    public var failedCount: Int {
        results.filter { if case .failed = $0.outcome { return true } else { return false } }.count
    }
    public var skippedCount: Int {
        results.filter { if case .skipped = $0.outcome { return true } else { return false } }.count
    }
    public var reclaimedBytes: UInt64 {
        results.reduce(UInt64(0)) { $0 + ($1.succeeded ? $1.item.allocatedBytes : 0) }
    }
}

/// 白名单根目录（测试可注入临时目录；生产用 `.system`）。
public struct DiskCleanupRoots: Sendable, Equatable {
    public var downloads: URL
    public var xcodeDerivedData: URL
    public var userCaches: URL
    public var trash: URL

    public init(downloads: URL, xcodeDerivedData: URL, userCaches: URL, trash: URL) {
        self.downloads = downloads
        self.xcodeDerivedData = xcodeDerivedData
        self.userCaches = userCaches
        self.trash = trash
    }

    public static var system: DiskCleanupRoots {
        let home = NSHomeDirectory()
        return DiskCleanupRoots(
            downloads: URL(fileURLWithPath: home + "/Downloads", isDirectory: true),
            xcodeDerivedData: URL(fileURLWithPath: home + "/Library/Developer/Xcode/DerivedData", isDirectory: true),
            userCaches: URL(fileURLWithPath: home + "/Library/Caches", isDirectory: true),
            trash: URL(fileURLWithPath: home + "/.Trash", isDirectory: true)
        )
    }

    /// 允许删除的根（`.trash` 只统计，不在可删清单内）。已是 standardized 路径。
    public var deletableRootPaths: [String] {
        [downloads, xcodeDerivedData, userCaches].map { $0.standardizedFileURL.path }
    }
}
