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
    /// 单个 root 的枚举预算（`find` 子进程硬超时）。超时 = 整类跳过并记入 `timedOutCategories`。
    public let rootTimeout: TimeInterval
    /// 单个目录型 root 的体积测量预算（`du` 子进程硬超时）。超时 = 条目保留、体积未知并记入 `unsizedCategories`。
    public let sizingTimeout: TimeInterval
    private let trashOverride: TrashOperation?
    private let runningBundleIDsOverride: (@Sendable () -> Set<String>)?
    private let mountDetectorOverride: (@Sendable () async -> MountedImageInfo)?

    public init(
        executor: any SystemCommandExecuting = SafeProcessRunner.shared,
        fileManager: FileManager = .default,
        roots: DiskCleanupRoots = .system,
        staleAfter: TimeInterval = 7 * 86_400,
        rootTimeout: TimeInterval = 2.5,
        sizingTimeout: TimeInterval = 6,
        trash: TrashOperation? = nil,
        runningBundleIDs: (@Sendable () -> Set<String>)? = nil,
        mountDetector: (@Sendable () async -> MountedImageInfo)? = nil
    ) {
        self.executor = executor
        self.fileManager = fileManager
        self.roots = roots
        self.staleAfter = staleAfter
        self.rootTimeout = rootTimeout
        self.sizingTimeout = sizingTimeout
        self.trashOverride = trash
        self.runningBundleIDsOverride = runningBundleIDs
        self.mountDetectorOverride = mountDetector
    }

    // MARK: - 扫描

    public func scan(now: Date = Date()) async -> DiskCleanupScanResult {
        let mounts = await detectMounts()
        // NSWorkspace 在当前调用上下文取快照，文件遍历再切后台。
        let running = (runningBundleIDsOverride ?? Self.runningBundleIdentifiers)()
        let snapshot = await buildScan(now: now, mounts: mounts, running: running)
        return DiskCleanupScanResult(
            items: snapshot.items,
            scannedAt: now,
            inaccessiblePaths: snapshot.inaccessible,
            deniedCategories: snapshot.deniedCategories,
            mountDetectionDegraded: mounts.degraded,
            timedOutCategories: snapshot.timedOutCategories,
            unsizedCategories: snapshot.unsizedCategories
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
        let timedOutCategories: [DiskCleanupCategory]
        let unsizedCategories: [DiskCleanupCategory]
    }

    private final class Collector {
        var items: [DiskCleanupItem] = []
        var inaccessible: [String] = []
        var deniedCategories: Set<DiskCleanupCategory> = []
        var timedOutCategories: Set<DiskCleanupCategory> = []
        var unsizedCategories: Set<DiskCleanupCategory> = []

        func deny(_ category: DiskCleanupCategory, _ path: String) {
            deniedCategories.insert(category)
            inaccessible.append(InputValidator.sanitizeForLog(path, maxLength: 300))
        }

        /// 枚举超时：整类跳过（不再产出该类的任何条目）。
        func timeOut(_ category: DiskCleanupCategory) {
            timedOutCategories.insert(category)
        }

        /// 体积测量超时：条目保留、体积未知。
        func markUnsized(_ category: DiskCleanupCategory) {
            unsizedCategories.insert(category)
        }

        /// 合并单个 root 的产物（固定顺序调用，集合运算无关顺序，条目随后统一排序）。
        func merge(_ part: RootScan) {
            items.append(contentsOf: part.items)
            inaccessible.append(contentsOf: part.inaccessible)
            deniedCategories.formUnion(part.deniedCategories)
            timedOutCategories.formUnion(part.timedOutCategories)
            unsizedCategories.formUnion(part.unsizedCategories)
        }
    }

    /// 单个 root 的扫描产物（值类型）：并发扫描时每个 root 独占一个 `Collector`，
    /// 跨任务只传递这份不可变快照，从而不共享任何可变状态。
    private struct RootScan: Sendable {
        let items: [DiskCleanupItem]
        let inaccessible: [String]
        let deniedCategories: Set<DiskCleanupCategory>
        let timedOutCategories: Set<DiskCleanupCategory>
        let unsizedCategories: Set<DiskCleanupCategory>

        init(_ collector: Collector) {
            items = collector.items
            inaccessible = collector.inaccessible
            deniedCategories = collector.deniedCategories
            timedOutCategories = collector.timedOutCategories
            unsizedCategories = collector.unsizedCategories
        }
    }

    /// 单个 root 的时间预算。所有阻塞操作都在 `find`/`du` 子进程里，剩余预算耗尽即视为超时。
    private struct RootBudget {
        let deadline: Date

        init(timeout: TimeInterval) {
            deadline = Date().addingTimeInterval(max(0, timeout))
        }

        /// 剩余预算；已耗尽返回 nil。
        func remaining() -> TimeInterval? {
            let left = deadline.timeIntervalSinceNow
            return left > 0.05 ? left : nil
        }
    }

    /// 一级子目录候选 + 由 `du` 预测量的体积（度量不可用时为 nil）。
    private struct CacheEntry: Sendable {
        let url: URL
        let allocatedBytes: UInt64?
    }

    private func buildScan(now: Date, mounts: MountedImageInfo, running: Set<String>) async -> ScanSnapshot {
        // AU-20：4 个清理根目录互不依赖 → 各自独立 Collector 并发扫描（每根仍是自己的 RootBudget/取消口径），
        // 再按固定 root 顺序合并；最终排序本身是全序，所以条目与集合结果与串行扫描逐字段一致。
        async let installers = scanInstallerRoot(roots.downloads, category: .installers, now: now, mounts: mounts)
        async let trashed = scanInstallerRoot(roots.trash, category: .trash, now: now, mounts: mounts)
        async let derivedData = scanXcodeDerivedData(now: now, mounts: mounts, running: running)
        async let caches = scanUserCaches(now: now, mounts: mounts, running: running)
        let collector = Collector()
        // 固定 order 合并：并发只是重叠等待，不改变任何 root 内部的记录顺序。
        collector.merge(await installers)
        collector.merge(await trashed)
        collector.merge(await derivedData)
        collector.merge(await caches)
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
            deniedCategories: DiskCleanupCategory.allCases.filter { collector.deniedCategories.contains($0) },
            timedOutCategories: DiskCleanupCategory.allCases.filter { collector.timedOutCategories.contains($0) },
            unsizedCategories: DiskCleanupCategory.allCases.filter { collector.unsizedCategories.contains($0) }
        )
    }

    // MARK: 有界枚举（子进程 + 硬超时）

    /// 安装包：`find` 子进程枚举（固定参数、无 shell），超时整类跳过。
    private func scanInstallerRoot(_ root: URL, category: DiskCleanupCategory, now: Date, mounts: MountedImageInfo) async -> RootScan {
        // 每个 root 独立预算：枚举超时只跳过该类别，不阻塞其它 root（t5：~/Downloads 的 open 层会无限阻塞）。
        let collector = Collector()
        let budget = RootBudget(timeout: rootTimeout)
        guard let urls = await enumerateInstallerPaths(root, category: category, budget: budget, collector: collector) else {
            return RootScan(collector)
        }
        // lstat/体积在主线程之外完成；数量由 find 输出决定，已被预算截住。
        let outcome = await Self.runOffMain {
            self.makeInstallerItems(urls, category: category, now: now, mounts: mounts)
        }
        collector.items.append(contentsOf: outcome.items)
        for path in outcome.deniedPaths { collector.deny(category, path) }
        return RootScan(collector)
    }

    private func enumerateInstallerPaths(_ root: URL, category: DiskCleanupCategory, budget: RootBudget, collector: Collector) async -> [URL]? {
        guard let remaining = budget.remaining() else {
            collector.timeOut(category)
            return nil
        }
        let result: CommandResult
        do {
            result = try await executor.run(.find, Self.installerFindArguments(root: root), timeout: remaining)
        } catch {
            collector.deny(category, root.path)
            return nil
        }
        if result.timedOut {
            collector.timeOut(category)
            return nil
        }
        recordEnumerationFailure(result, category: category, root: root, collector: collector)
        // 非零退出也可能是「部分目录不可读」：已打印的结果仍然可用。
        return Self.parseNULSeparatedPaths(result.stdout)
    }

    /// `DerivedData/*` 一级子目录（每个构建缓存一个条目），不向下递归找候选。
    private func scanXcodeDerivedData(now: Date, mounts: MountedImageInfo, running: Set<String>) async -> RootScan {
        let collector = Collector()
        let budget = RootBudget(timeout: rootTimeout)
        guard let entries = await enumerateFirstLevelEntries(roots.xcodeDerivedData, category: .xcodeDerivedData, budget: budget, collector: collector) else {
            return RootScan(collector)
        }
        let items = await Self.runOffMain {
            self.makeDirectoryItems(entries, category: .xcodeDerivedData, running: running, now: now, mounts: mounts)
        }
        collector.items.append(contentsOf: items)
        return RootScan(collector)
    }

    /// `~/Library/Caches/*` 一级子目录（不递归）；排除开发者缓存（Homebrew/SwiftPM/pip/npm 等）。
    private func scanUserCaches(now: Date, mounts: MountedImageInfo, running: Set<String>) async -> RootScan {
        let collector = Collector()
        let budget = RootBudget(timeout: rootTimeout)
        guard let entries = await enumerateFirstLevelEntries(roots.userCaches, category: .userCaches, budget: budget, collector: collector) else {
            return RootScan(collector)
        }
        let included = entries.filter { Self.isIncludedCacheDirectory($0.url.lastPathComponent) }
        let items = await Self.runOffMain {
            self.makeDirectoryItems(included, category: .userCaches, running: running, now: now, mounts: mounts)
        }
        collector.items.append(contentsOf: items)
        return RootScan(collector)
    }

    /// 一级子目录（含符号链接，不递归）：`find` 列名 + `du -d 1` 量体积，两个子进程各有硬超时。
    private func enumerateFirstLevelEntries(_ root: URL, category: DiskCleanupCategory, budget: RootBudget, collector: Collector) async -> [CacheEntry]? {
        guard let remaining = budget.remaining() else {
            collector.timeOut(category)
            return nil
        }
        let listing: CommandResult
        do {
            listing = try await executor.run(.find, Self.firstLevelFindArguments(root: root), timeout: remaining)
        } catch {
            collector.deny(category, root.path)
            return nil
        }
        if listing.timedOut {
            collector.timeOut(category)
            return nil
        }
        recordEnumerationFailure(listing, category: category, root: root, collector: collector)
        let urls = Self.parseNULSeparatedPaths(listing.stdout).filter { !Self.isDenied(Self.canonicalPath(of: $0)) }
        guard !urls.isEmpty else { return [] }

        // 体积用独立的 `du` 预算：57 GB 的 Caches 需 40s+，超时则保留条目、体积标记为未测（不拖死扫描）。
        let sizing = RootBudget(timeout: sizingTimeout)
        guard let sizingBudget = sizing.remaining() else {
            collector.markUnsized(category)
            return urls.map { CacheEntry(url: $0, allocatedBytes: nil) }
        }
        do {
            let result = try await executor.run(.du, Self.duArguments(root: root), timeout: sizingBudget)
            if result.timedOut {
                // du 是流式输出：被 kill 前已完成的子目录仍带真实体积。
                collector.markUnsized(category)
                let partial = Self.parseDuSizes(result.stdout, root: root)
                return urls.map { CacheEntry(url: $0, allocatedBytes: partial[Self.canonicalPath(of: $0)]) }
            }
            recordEnumerationFailure(result, category: category, root: root, collector: collector)
            let sizes = Self.parseDuSizes(result.stdout, root: root)
            return urls.map { CacheEntry(url: $0, allocatedBytes: sizes[Self.canonicalPath(of: $0)]) }
        } catch {
            collector.markUnsized(category)
            return urls.map { CacheEntry(url: $0, allocatedBytes: nil) }
        }
    }

    private func recordEnumerationFailure(_ result: CommandResult, category: DiskCleanupCategory, root: URL, collector: Collector) {
        guard result.exitCode != 0 else { return }
        let stderr = result.stderr
        if stderr.localizedCaseInsensitiveContains("permission denied")
            || stderr.localizedCaseInsensitiveContains("operation not permitted") {
            collector.deny(category, root.path)
        }
        // 目录不存在等其他非零退出：静默跳过（既不是权限问题也不是超时）。
    }

    private struct InstallerOutcome: Sendable {
        let items: [DiskCleanupItem]
        let deniedPaths: [String]
    }

    private func makeInstallerItems(_ urls: [URL], category: DiskCleanupCategory, now: Date, mounts: MountedImageInfo) -> InstallerOutcome {
        var items: [DiskCleanupItem] = []
        var denied: [String] = []
        items.reserveCapacity(urls.count)
        for url in urls {
            guard !Self.isDenied(Self.canonicalPath(of: url)) else { continue }
            guard let values = try? url.resourceValues(forKeys: Set(Self.itemKeys)) else {
                denied.append(url.path)
                items.append(unreadableItem(url: url, category: category))
                continue
            }
            if values.isSymbolicLink == true {
                items.append(makeItem(url: url, category: category, isSymbolicLink: true, now: now, mounts: mounts, runningApp: nil))
                continue
            }
            guard values.isDirectory != true else { continue }
            items.append(makeItem(url: url, category: category, isSymbolicLink: false, now: now, mounts: mounts, runningApp: nil, values: values))
        }
        return InstallerOutcome(items: items, deniedPaths: denied)
    }

    private func makeDirectoryItems(_ entries: [CacheEntry], category: DiskCleanupCategory, running: Set<String>, now: Date, mounts: MountedImageInfo) -> [DiskCleanupItem] {
        entries.map { entry in
            let isLink = isSymbolicLink(entry.url)
            var runningApp: String?
            if !isLink {
                switch category {
                case .xcodeDerivedData:
                    runningApp = running.contains("com.apple.dt.Xcode") ? "Xcode" : nil
                case .userCaches:
                    let name = entry.url.lastPathComponent
                    runningApp = running.contains(name) ? name : nil
                default:
                    runningApp = nil
                }
            }
            let sizeOverride = entry.allocatedBytes.map { (logical: $0, allocated: $0) }
            return makeItem(url: entry.url, category: category, isSymbolicLink: isLink, now: now, mounts: mounts, runningApp: runningApp, sizeOverride: sizeOverride)
        }
    }

    private func isSymbolicLink(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink ?? false
    }

    // MARK: 子进程参数与解析（纯函数，可单测）

    /// 安装包枚举的最大深度（`find -maxdepth`）。深于此的安装包不再纳入，避免遍历整棵目录树。
    public static let installerMaxDepth = 4

    /// 固定参数、无 shell、绝对 root：`( -type f -o -type l )` 保留符号链接供 UI 标「跳过」。
    static func installerFindArguments(root: URL) -> [String] {
        var args = ["-x", root.standardizedFileURL.path, "-maxdepth", "\(installerMaxDepth)"]
        args.append(contentsOf: ["(", "-type", "f", "-o", "-type", "l", ")"])
        args.append("(")
        for (index, ext) in installerExtensions.sorted().enumerated() {
            if index > 0 { args.append("-o") }
            args.append(contentsOf: ["-name", "*." + ext])
        }
        args.append(")")
        args.append("-print0")
        return args
    }

    /// `find -x`：NUL 分隔的绝对路径。root 先解析软链，否则软链过去的 DerivedData/Caches 枚举不到子项。
    static func firstLevelFindArguments(root: URL) -> [String] {
        ["-x", canonicalPath(of: root), "-maxdepth", "1", "-mindepth", "1", "(", "-type", "d", "-o", "-type", "l", ")", "-print0"]
    }

    static func duArguments(root: URL) -> [String] {
        ["-d", "1", "-k", canonicalPath(of: root)]
    }

    /// `find -print0`：NUL 分隔的绝对路径。
    static func parseNULSeparatedPaths(_ output: String) -> [URL] {
        output.split(separator: "\0", omittingEmptySubsequences: true)
            .map { URL(fileURLWithPath: String($0)) }
    }

    /// `du -d 1 -k`：`<KB>\t<绝对路径>`；只保留 root 的直接子项（root 自身那行丢弃）。
    static func parseDuSizes(_ output: String, root: URL) -> [String: UInt64] {
        let rootPath = canonicalPath(of: root)
        var sizes: [String: UInt64] = [:]
        for line in output.split(separator: "\n") {
            guard let tab = line.firstIndex(of: "\t"), let kilobytes = UInt64(line[..<tab]) else { continue }
            // du 按传入的 root 原样回显路径（软链前缀不解析）：先规范化再比较前缀，否则软链目录的体积恒为 0。
            let path = canonicalPath(of: URL(fileURLWithPath: String(line[line.index(after: tab)...])))
            guard path.hasPrefix(rootPath + "/") else { continue }
            sizes[path] = kilobytes * 1_024
        }
        return sizes
    }

    private func makeItem(
        url: URL,
        category: DiskCleanupCategory,
        isSymbolicLink: Bool,
        now: Date,
        mounts: MountedImageInfo,
        runningApp: String?,
        values: URLResourceValues? = nil,
        sizeOverride: (logical: UInt64, allocated: UInt64)? = nil
    ) -> DiskCleanupItem {
        let values = values ?? (try? url.resourceValues(forKeys: Set(Self.itemKeys)))
        let canonical = Self.canonicalPath(of: url)
        let modified = values?.contentModificationDate
        // 符号链接不计子项体积：不跟随、不 stat 目标。
        // 目录体积由 `du` 预测量（递归 FileManager 遍历会被卡住的目录拖死）；未测到则记 0 并标记 unsized。
        let size: (logical: UInt64, allocated: UInt64)
        if isSymbolicLink {
            size = (0, 0)
        } else if let sizeOverride {
            size = sizeOverride
        } else {
            size = fileSizes(url)
        }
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

    /// 单文件逻辑/分配大小。目录体积改由 `du` 子进程预测量（原递归遍历会被卡住的目录无限阻塞）。
    private func fileSizes(_ url: URL) -> (logical: UInt64, allocated: UInt64) {
        let keys: [URLResourceKey] = [.fileSizeKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey]
        guard let values = try? url.resourceValues(forKeys: Set(keys)) else { return (0, 0) }
        return Self.byteSizes(values)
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
        // ① canonical 前缀 / Deny-List 先于存在性判断：越界是安全原因，不该被「已变化」掩盖
        //   （不存在的越界路径同样应报 outsideWhitelist，而不是 changedSinceScan）。
        let canonical = Self.canonicalPath(of: url)
        guard Self.isWithin(canonical, roots: canonicalRoots) else { return .skipped(.outsideWhitelist) }
        guard !Self.isDenied(canonical) else { return .skipped(.outsideWhitelist) }
        // ② 扫描后被删除：不算失败，按「扫描后已变更」跳过（目标目录不会有任何变化）。
        guard fileManager.fileExists(atPath: url.path) else { return .skipped(.changedSinceScan) }
        guard let values = try? url.resourceValues(forKeys: Set(Self.itemKeys)) else {
            return .failed(reason: "无法读取文件状态")
        }
        // ③ 非符号链接
        if values.isSymbolicLink == true { return .skipped(.symbolicLink) }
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
