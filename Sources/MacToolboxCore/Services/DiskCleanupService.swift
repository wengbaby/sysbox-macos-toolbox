import Foundation
import AppKit

/// 用户空间磁盘清理：白名单只读扫描 → 逐项 `trashItem` 移入废纸篓。
///
/// 安全边界（v1，范围见验收 §3.2 / A2）：
/// - 白名单精确 4 类：`~/Downloads` 安装包、`~/Library/Developer/Xcode/DerivedData/*`（一级子目录）、
///   `~/Library/Caches/*`（一级子目录，不递归）、`~/.Trash`（只统计，不进批量勾选）；
/// - 不跟随符号链接；挂载中的 DMG/ISO 标记为不可选；硬禁删区（J.13）二次拒绝；
/// - 每个待删项在执行前重新复核：仍在白名单前缀内、仍非符号链接、`fileResourceIdentifier` 未变、仍未挂载；
/// - 只调用 `FileManager.trashItem`，无管理员授权、无 root helper；审计由 App 层写入。
public final class DiskCleanupService: @unchecked Sendable {

    /// 废纸篓操作（测试可注入失败实现）。
    public typealias TrashOperation = @Sendable (URL) throws -> URL

    /// 允许删除的安装包扩展名（小写，不含点）。
    public static let installerExtensions: Set<String> = ["dmg", "iso", "pkg", "mpkg"]
    /// 需要挂载检测的磁盘映像扩展名。
    public static let imageExtensions: Set<String> = ["dmg", "iso"]

    /// `~/Library/Caches` 一级子目录中明确排除的开发者缓存（验收 A2 作废的 6 类）。
    public static let excludedCacheDirectories: Set<String> = [
        "Homebrew", "homebrew", "org.swift.swiftpm", "pip", "pip3", "go-build",
        "npm", "_cacache", "yarn", "Yarn", "pnpm", "ms-playwright"
    ]

    /// 硬禁删区（验收 J.13）：绝对路径前缀。
    public static let deniedAbsolutePrefixes: [String] = [
        "/System", "/usr", "/bin", "/sbin", "/Applications", "/Library",
        "/var/lib/docker", "/private/var/lib/docker"
    ]

    /// 硬禁删区（验收 J.13）：相对用户主目录的路径（含 Docker 卷与本地 LLM 模型目录）。
    public static let deniedHomeRelativePrefixes: [String] = [
        "Documents", "Desktop", "Pictures", "Movies",
        "Library/Keychains", "Library/Mail", "Library/Messages", "Library/Safari",
        "Library/Preferences", "Library/Containers", "Library/Group Containers",
        "Library/Application Support/Ollama",
        ".ssh", ".gnupg", ".ollama", ".lmstudio"
    ]

    private static let itemKeys: [URLResourceKey] = [
        .isSymbolicLinkKey, .isDirectoryKey, .isRegularFileKey, .fileResourceIdentifierKey,
        .contentModificationDateKey, .fileSizeKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey
    ]

    private let executor: any SystemCommandExecuting
    private let fileManager: FileManager
    public let roots: DiskCleanupRoots
    /// 安装包「旧」阈值：默认 7 天。
    public let staleAfter: TimeInterval
    private let trashOverride: TrashOperation?
    private let runningBundleIDsOverride: (@Sendable () -> Set<String>)?
    private let mountDetectorOverride: (@Sendable () async -> MountedImageInfo)?

    public init(
        executor: any SystemCommandExecuting = SafeProcessRunner.shared,
        fileManager: FileManager = .default,
        roots: DiskCleanupRoots = .system,
        staleAfter: TimeInterval = 7 * 86_400,
        trash: TrashOperation? = nil,
        runningBundleIDs: (@Sendable () -> Set<String>)? = nil,
        mountDetector: (@Sendable () async -> MountedImageInfo)? = nil
    ) {
        self.executor = executor
        self.fileManager = fileManager
        self.roots = roots
        self.staleAfter = staleAfter
        self.trashOverride = trash
        self.runningBundleIDsOverride = runningBundleIDs
        self.mountDetectorOverride = mountDetector
    }

    // MARK: - 扫描

    public func scan(now: Date = Date()) async -> DiskCleanupScanResult {
        let mounts = await detectMounts()
        // NSWorkspace 在当前调用上下文取快照，文件遍历再切后台。
        let running = (runningBundleIDsOverride ?? Self.runningBundleIdentifiers)()
        let snapshot = await Self.runOffMain { self.buildScan(now: now, mounts: mounts, running: running) }
        return DiskCleanupScanResult(
            items: snapshot.items,
            scannedAt: now,
            inaccessiblePaths: snapshot.inaccessible,
            deniedCategories: snapshot.deniedCategories,
            mountDetectionDegraded: mounts.degraded
        )
    }

    // MARK: - 移入废纸篓

    /// 逐项移入废纸篓：每项独立返回 `trashed / skipped / failed`，单项失败不影响其余项。
    public func trash(_ items: [DiskCleanupItem], mounts: MountedImageInfo? = nil) async -> DiskCleanupTrashSummary {
        let detected: MountedImageInfo
        if let mounts {
            detected = mounts
        } else {
            detected = await detectMounts()
        }
        // 每次执行都重算白名单根的 canonical 路径：根目录本身也可能是符号链接。
        let results = await Self.runOffMain { self.trashSync(items, mounts: detected) }
        return DiskCleanupTrashSummary(results: results)
    }

    // MARK: - 挂载检测

    /// `hdiutil info -plist`（只读，3s 超时）+ `/Volumes` 卷名兜底。两条通道都只增加跳过项。
    public func mountedImages(timeout: TimeInterval = 3) async -> MountedImageInfo {
        var canonical: Set<String> = []
        var degraded = false
        do {
            let result = try await executor.run(.hdiutil, ["info", "-plist"], timeout: timeout)
            if result.succeeded, let data = result.stdout.data(using: .utf8) {
                canonical = Self.parseMountedImagePaths(data)
            } else {
                // 超时/非零退出：挂载集合未知，降级为卷名启发式，宁可少删不可误删。
                degraded = true
            }
        } catch {
            degraded = true
        }
        return MountedImageInfo(
            canonicalImagePaths: canonical,
            volumeNames: Self.mountedVolumeNames(fileManager: fileManager),
            degraded: degraded
        )
    }

    /// 纯函数：解析 `hdiutil info -plist` 中的 `images[].image-path`，规范化后去重。
    public static func parseMountedImagePaths(_ data: Data) -> Set<String> {
        guard let plist = (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? [String: Any],
              let images = plist["images"] as? [[String: Any]] else { return [] }
        var paths: Set<String> = []
        for image in images {
            guard let path = image["image-path"] as? String, !path.isEmpty else { continue }
            paths.insert(canonicalPath(of: URL(fileURLWithPath: path)))
        }
        return paths
    }

    private static func mountedVolumeNames(fileManager: FileManager) -> Set<String> {
        Set((try? fileManager.contentsOfDirectory(atPath: "/Volumes")) ?? [])
    }

    // MARK: - 路径工具

    /// 规范化路径：`standardized` + 解析符号链接（缺失路径退化为标准化结果）。
    public static func canonicalPath(of url: URL) -> String {
        url.standardizedFileURL.resolvingSymlinksInPath().path
    }

    /// 严格前缀判定：`/a/b` 命中 `/a/b` 与 `/a/b/c`，不命中 `/a/bc`。
    public static func isWithin(_ path: String, roots: [String]) -> Bool {
        roots.contains { root in
            let prefix = root.hasSuffix("/") ? root : root + "/"
            return path == root || path.hasPrefix(prefix)
        }
    }

    /// 硬禁删区判定（验收 J.13）。白名单根之外的第二道闸：即便候选混进白名单也拒绝。
    public static func isDenied(_ path: String, home: String = NSHomeDirectory()) -> Bool {
        var prefixes = deniedAbsolutePrefixes
        prefixes.append(contentsOf: deniedHomeRelativePrefixes.map { home + "/" + $0 })
        if isWithin(path, roots: prefixes) { return true }
        // 任意层级的版本库与符号表归档：`.git` / `.xcarchive`。
        let components = path.split(separator: "/", omittingEmptySubsequences: true)
        return components.contains { $0 == ".git" || $0.hasSuffix(".xcarchive") }
    }

    /// `~/Library/Caches` 一级子目录中不排除的目录名（bundle-id 形状与其它通用缓存）。
    public static func isIncludedCacheDirectory(_ name: String) -> Bool {
        !name.isEmpty && !name.hasPrefix(".") && !excludedCacheDirectories.contains(name)
    }

    /// 运行中应用的 bundle id 集合（用于缓存/构建目录的「运行中」提示）。
    public static func runningBundleIdentifiers() -> Set<String> {
        Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
    }

    /// 默认废纸篓实现：只走 `trashItem`，永不 `removeItem`。
    public static func fileManagerTrash(_ url: URL) throws -> URL {
        var resulting: NSURL?
        try FileManager.default.trashItem(at: url, resultingItemURL: &resulting)
        return (resulting as URL?) ?? url
    }

    // MARK: - 扫描实现（后台执行）

    private struct ScanSnapshot: Sendable {
        let items: [DiskCleanupItem]
        let inaccessible: [String]
        let deniedCategories: [DiskCleanupCategory]
    }

    private final class Collector {
        var items: [DiskCleanupItem] = []
        var inaccessible: [String] = []
        var deniedCategories: Set<DiskCleanupCategory> = []

        func deny(_ category: DiskCleanupCategory, _ path: String) {
            deniedCategories.insert(category)
            inaccessible.append(InputValidator.sanitizeForLog(path, maxLength: 300))
        }
    }

    private func buildScan(now: Date, mounts: MountedImageInfo, running: Set<String>) -> ScanSnapshot {
        let collector = Collector()
        scanInstallerRoot(roots.downloads, category: .installers, now: now, mounts: mounts, collector: collector)
        scanInstallerRoot(roots.trash, category: .trash, now: now, mounts: mounts, collector: collector)
        scanXcodeDerivedData(now: now, mounts: mounts, running: running, collector: collector)
        scanUserCaches(now: now, mounts: mounts, running: running, collector: collector)
        // 稳定排序：分类 → 分配大小降序 → 路径，避免每次刷新跳序。
        let order = Dictionary(uniqueKeysWithValues: DiskCleanupCategory.allCases.enumerated().map { ($1, $0) })
        let items = collector.items.sorted { lhs, rhs in
            let left = order[lhs.category] ?? 0
            let right = order[rhs.category] ?? 0
            if left != right { return left < right }
            if lhs.allocatedBytes != rhs.allocatedBytes { return lhs.allocatedBytes > rhs.allocatedBytes }
            return lhs.canonicalPath < rhs.canonicalPath
        }
        return ScanSnapshot(
            items: items,
            inaccessible: collector.inaccessible,
            deniedCategories: DiskCleanupCategory.allCases.filter { collector.deniedCategories.contains($0) }
        )
    }

    /// 安装包：按扩展名收集文件；符号链接记录为跳过项，不跟随、不计体积。
    private func scanInstallerRoot(_ root: URL, category: DiskCleanupCategory, now: Date, mounts: MountedImageInfo, collector: Collector) {
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: root.path, isDirectory: &isDirectory), isDirectory.boolValue else { return }
        guard let enumerator = fileManager.enumerator(
            at: root,
            includingPropertiesForKeys: Self.itemKeys,
            options: [.skipsHiddenFiles, .skipsPackageDescendants],
            errorHandler: { url, _ in
                collector.deny(category, url.path)
                return true
            }
        ) else { return }

        for case let url as URL in enumerator {
            let values = try? url.resourceValues(forKeys: Set(Self.itemKeys))
            guard Self.installerExtensions.contains(url.pathExtension.lowercased()) else {
                // 非候选：符号链接目录整枝跳过，避免枚举穿透到白名单外。
                if values?.isSymbolicLink == true { enumerator.skipDescendants() }
                continue
            }
            if values?.isSymbolicLink == true {
                enumerator.skipDescendants()
                collector.items.append(makeItem(url: url, category: category, isSymbolicLink: true, now: now, mounts: mounts, runningApp: nil))
                continue
            }
            guard values?.isDirectory != true else { continue }
            guard let values else {
                collector.deny(category, url.path)
                collector.items.append(unreadableItem(url: url, category: category))
                continue
            }
            if Self.isDenied(Self.canonicalPath(of: url)) { continue }
            collector.items.append(makeItem(url: url, category: category, isSymbolicLink: false, now: now, mounts: mounts, runningApp: nil, values: values))
        }
    }

    /// `DerivedData/*` 一级子目录（每个构建缓存一个条目），不向下递归找候选。
    private func scanXcodeDerivedData(now: Date, mounts: MountedImageInfo, running: Set<String>, collector: Collector) {
        let xcode = running.contains("com.apple.dt.Xcode") ? "Xcode" : nil
        for child in firstLevelDirectories(of: roots.xcodeDerivedData, category: .xcodeDerivedData, collector: collector) {
            let isLink = isSymbolicLink(child)
            collector.items.append(makeItem(url: child, category: .xcodeDerivedData, isSymbolicLink: isLink, now: now, mounts: mounts, runningApp: isLink ? nil : xcode))
        }
    }

    /// `~/Library/Caches/*` 一级子目录（不递归）；排除开发者缓存（Homebrew/SwiftPM/pip/npm 等）。
    private func scanUserCaches(now: Date, mounts: MountedImageInfo, running: Set<String>, collector: Collector) {
        for child in firstLevelDirectories(of: roots.userCaches, category: .userCaches, collector: collector) {
            let name = child.lastPathComponent
            guard Self.isIncludedCacheDirectory(name) else { continue }
            let isLink = isSymbolicLink(child)
            let runningApp = !isLink && running.contains(name) ? name : nil
            collector.items.append(makeItem(url: child, category: .userCaches, isSymbolicLink: isLink, now: now, mounts: mounts, runningApp: runningApp))
        }
    }

    /// 一级子目录（不递归、不解引用符号链接）；读取失败记为「需完全磁盘访问」。
    private func firstLevelDirectories(of root: URL, category: DiskCleanupCategory, collector: Collector) -> [URL] {
        do {
            let children = try fileManager.contentsOfDirectory(
                at: root,
                includingPropertiesForKeys: Self.itemKeys,
                options: [.skipsHiddenFiles, .skipsPackageDescendants]
            )
            return children
                .filter { url in
                    let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
                    // 符号链接单独作为「已跳过」项列出，而不是静默消失（J.4）。
                    return values?.isSymbolicLink == true || values?.isDirectory == true
                }
                .filter { !Self.isDenied(Self.canonicalPath(of: $0)) }
                .sorted { $0.lastPathComponent < $1.lastPathComponent }
        } catch {
            // 目录不存在 = 正常（未装 Xcode / 无缓存）；存在但读不了 = 需 FDA。
            if fileManager.fileExists(atPath: root.path) { collector.deny(category, root.path) }
            return []
        }
    }

    private func isSymbolicLink(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink ?? false
    }

    private func makeItem(
        url: URL,
        category: DiskCleanupCategory,
        isSymbolicLink: Bool,
        now: Date,
        mounts: MountedImageInfo,
        runningApp: String?,
        values: URLResourceValues? = nil
    ) -> DiskCleanupItem {
        let values = values ?? (try? url.resourceValues(forKeys: Set(Self.itemKeys)))
        let canonical = Self.canonicalPath(of: url)
        let modified = values?.contentModificationDate
        let isDirectory = values?.isDirectory ?? false
        // 符号链接不计子项体积：不跟随、不 stat 目标。
        let size = isSymbolicLink ? (logical: UInt64(0), allocated: UInt64(0)) : measure(url, isDirectory: isDirectory)
        let isMounted = !isSymbolicLink
            && Self.imageExtensions.contains(url.pathExtension.lowercased())
            && mounts.isMounted(canonicalPath: canonical, fileName: url.lastPathComponent)
        let isStale = category == .installers && (modified.map { now.timeIntervalSince($0) > staleAfter } ?? false)
        var skipReason: DiskSkipReason?
        if isSymbolicLink { skipReason = .symbolicLink }
        else if isMounted { skipReason = .mountedImage }
        else if let runningApp { skipReason = .appRunning(runningApp) }
        return DiskCleanupItem(
            id: url,
            category: category,
            canonicalPath: canonical,
            sizeBytes: size.logical,
            allocatedBytes: size.allocated,
            modifiedAt: modified,
            isSymbolicLink: isSymbolicLink,
            isMounted: isMounted,
            isStale: isStale,
            fileResourceID: Self.resourceIdentifierData(values?.fileResourceIdentifier),
            skipReason: skipReason
        )
    }

    private func unreadableItem(url: URL, category: DiskCleanupCategory) -> DiskCleanupItem {
        DiskCleanupItem(
            id: url,
            category: category,
            canonicalPath: Self.canonicalPath(of: url),
            sizeBytes: 0,
            allocatedBytes: 0,
            fileResourceID: nil,
            skipReason: .permissionDenied
        )
    }

    /// 逻辑/分配大小。目录递归合计；不进入符号链接，不计特殊文件。
    private func measure(_ url: URL, isDirectory: Bool) -> (logical: UInt64, allocated: UInt64) {
        let keys: [URLResourceKey] = [.isSymbolicLinkKey, .isRegularFileKey, .fileSizeKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey]
        if !isDirectory {
            guard let values = try? url.resourceValues(forKeys: Set(keys)) else { return (0, 0) }
            return Self.byteSizes(values)
        }
        var logical: UInt64 = 0
        var allocated: UInt64 = 0
        // 度量阶段包含隐藏文件与 bundle 内部（只读；删的是整个目录，不能少算）。
        guard let enumerator = fileManager.enumerator(at: url, includingPropertiesForKeys: keys, options: [], errorHandler: { _, _ in true }) else {
            return (0, 0)
        }
        for case let child as URL in enumerator {
            guard let values = try? child.resourceValues(forKeys: Set(keys)) else { continue }
            if values.isSymbolicLink == true {
                enumerator.skipDescendants()
                continue
            }
            guard values.isRegularFile == true else { continue }
            let size = Self.byteSizes(values)
            logical &+= size.logical
            allocated &+= size.allocated
        }
        return (logical, allocated)
    }

    private static func byteSizes(_ values: URLResourceValues) -> (logical: UInt64, allocated: UInt64) {
        let logical = UInt64(max(0, values.fileSize ?? 0))
        let allocated = UInt64(max(0, values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? values.fileSize ?? 0))
        return (logical, allocated)
    }

    // MARK: - 执行实现（后台执行）

    private func trashSync(_ items: [DiskCleanupItem], mounts: MountedImageInfo) -> [DiskCleanupTrashResult] {
        let roots = roots.deletableRootPaths.map { Self.canonicalPath(of: URL(fileURLWithPath: $0)) }
        return items.map { item in
            DiskCleanupTrashResult(item: item, outcome: trashOutcome(for: item, mounts: mounts, canonicalRoots: roots))
        }
    }

    /// 删除前四联复核：canonical 前缀 / 非符号链接 / `fileResourceIdentifier` 未变 / 不在最新挂载集。
    private func trashOutcome(for item: DiskCleanupItem, mounts: MountedImageInfo, canonicalRoots: [String]) -> DiskCleanupTrashOutcome {
        // 废纸篓项与扫描期已判定的不可选项一律跳过。
        guard item.isSelectable else { return .skipped(item.skipReason ?? .inUse) }
        let url = item.url
        // 扫描后被删除：不算失败，按「扫描后已变更」跳过（目标目录不会有任何变化）。
        guard fileManager.fileExists(atPath: url.path) else { return .skipped(.changedSinceScan) }
        guard let values = try? url.resourceValues(forKeys: Set(Self.itemKeys)) else {
            return .failed(reason: "无法读取文件状态")
        }
        if values.isSymbolicLink == true { return .skipped(.symbolicLink) }
        let canonical = Self.canonicalPath(of: url)
        guard Self.isWithin(canonical, roots: canonicalRoots) else { return .skipped(.outsideWhitelist) }
        guard !Self.isDenied(canonical) else { return .skipped(.outsideWhitelist) }
        if let scannedID = item.fileResourceID,
           let currentID = Self.resourceIdentifierData(values.fileResourceIdentifier),
           currentID != scannedID {
            return .skipped(.changedSinceScan)
        }
        if Self.imageExtensions.contains(url.pathExtension.lowercased()),
           mounts.isMounted(canonicalPath: canonical, fileName: url.lastPathComponent) {
            return .skipped(.mountedImage)
        }
        do {
            let trashedURL = try (trashOverride ?? Self.fileManagerTrash)(url)
            return .trashed(trashedURL: trashedURL)
        } catch {
            return .failed(reason: Self.failureReason(error))
        }
    }

    private static func failureReason(_ error: Error) -> String {
        let nsError = error as NSError
        if nsError.domain == NSCocoaErrorDomain, nsError.code == NSFileWriteNoPermissionError {
            return "需要完全磁盘访问权限"
        }
        return InputValidator.sanitizeForLog(nsError.localizedDescription, maxLength: 200)
    }

    private static func resourceIdentifierData(_ identifier: Any?) -> Data? {
        switch identifier {
        case let data as Data: return data
        case let string as String: return Data(string.utf8)
        default:
            // NSFileSystemFileNumber / UUID 之类：用描述文本做等值比较即可，不需要语义。
            guard let identifier else { return nil }
            return Data(String(describing: identifier).utf8)
        }
    }

    private func detectMounts() async -> MountedImageInfo {
        if let mountDetectorOverride { return await mountDetectorOverride() }
        return await mountedImages()
    }

    /// 文件遍历/删除放到后台队列，避免阻塞调用方（尤其主线程）。
    private static func runOffMain<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: work())
            }
        }
    }
}
