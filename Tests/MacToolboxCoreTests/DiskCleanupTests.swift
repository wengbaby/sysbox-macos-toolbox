import XCTest
@testable import MacToolboxCore

// MARK: - 磁盘清理：安全边界与扫描分类

final class DiskCleanupTests: XCTestCase {

    private let fileManager = FileManager.default

    // MARK: 夹具

    private struct Fixtures {
        let base: URL
        let roots: DiskCleanupRoots
    }

    /// 路径归一化比较：`FileManager` 枚举结果会解析 `/var → /private/var`，断言必须按 canonical 路径比。
    private func canonical(_ url: URL) -> String { DiskCleanupService.canonicalPath(of: url) }

    private func makeFixtures() throws -> Fixtures {
        let base = fileManager.temporaryDirectory.appendingPathComponent("sysbox-cleanup-\(UUID().uuidString)", isDirectory: true)
        let roots = DiskCleanupRoots(
            downloads: base.appendingPathComponent("Downloads", isDirectory: true),
            xcodeDerivedData: base.appendingPathComponent("Library/Developer/Xcode/DerivedData", isDirectory: true),
            userCaches: base.appendingPathComponent("Library/Caches", isDirectory: true),
            trash: base.appendingPathComponent(".Trash", isDirectory: true)
        )
        for directory in [roots.downloads, roots.xcodeDerivedData, roots.userCaches, roots.trash] {
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        addTeardownBlock { try? FileManager.default.removeItem(at: base) }
        return Fixtures(base: base, roots: roots)
    }

    @discardableResult
    private func writeFile(_ url: URL, bytes: Int = 2_048, modifiedDaysAgo: Int? = nil) throws -> URL {
        try fileManager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 0x41, count: bytes).write(to: url)
        if let days = modifiedDaysAgo,
           let date = Calendar.current.date(byAdding: .day, value: -days, to: Date()) {
            try fileManager.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
        }
        return url
    }

    private func service(_ roots: DiskCleanupRoots, mounts: MountedImageInfo = .none) -> DiskCleanupService {
        DiskCleanupService(
            roots: roots,
            runningBundleIDs: { [] },
            mountDetector: { mounts }
        )
    }

    // MARK: 扫描分类（J.1）

    func testScanClassifiesWhitelistedItemsOnly() async throws {
        let fixture = try makeFixtures()
        // Downloads：四种安装包扩展名都收，非安装包不收。
        let dmg = try writeFile(fixture.roots.downloads.appendingPathComponent("Tool.dmg"))
        let iso = try writeFile(fixture.roots.downloads.appendingPathComponent("Image.iso"))
        let pkg = try writeFile(fixture.roots.downloads.appendingPathComponent("Installer.pkg"))
        let mpkg = try writeFile(fixture.roots.downloads.appendingPathComponent("Bundle.mpkg"))
        _ = try writeFile(fixture.roots.downloads.appendingPathComponent("notes.txt"))
        // DerivedData：只取一级子目录，不递归到子目录里的文件。
        let derived = fixture.roots.xcodeDerivedData.appendingPathComponent("App-abcdef", isDirectory: true)
        try fileManager.createDirectory(at: derived.appendingPathComponent("Build/nested"), withIntermediateDirectories: true)
        try writeFile(derived.appendingPathComponent("Build/Objects.o"), bytes: 4_096)
        _ = try writeFile(fixture.roots.xcodeDerivedData.appendingPathComponent("loose.txt"))
        // Caches：只取一级子目录，且排除开发者缓存。
        let appCache = fixture.roots.userCaches.appendingPathComponent("com.example.app", isDirectory: true)
        try writeFile(appCache.appendingPathComponent("blob.bin"), bytes: 4_096)
        for excluded in ["Homebrew", "org.swift.swiftpm", "pip"] {
            try fileManager.createDirectory(at: fixture.roots.userCaches.appendingPathComponent(excluded), withIntermediateDirectories: true)
        }
        // 废纸篓：只统计安装包，且不可勾选。
        let trashed = try writeFile(fixture.roots.trash.appendingPathComponent("Old.dmg"))

        let result = await service(fixture.roots).scan()

        XCTAssertEqual(Set(result.items(in: .installers).map { canonical($0.url) }), Set([dmg, iso, pkg, mpkg].map(canonical)))
        XCTAssertEqual(result.items(in: .xcodeDerivedData).map { canonical($0.url) }, [canonical(derived)], "DerivedData 只取一级子目录")
        XCTAssertGreaterThan(result.items(in: .xcodeDerivedData).first?.allocatedBytes ?? 0, 0)
        XCTAssertEqual(result.items(in: .userCaches).map { canonical($0.url) }, [canonical(appCache)], "Caches 一级子目录排除 Homebrew/SwiftPM/pip")
        XCTAssertEqual(result.items(in: .trash).map { canonical($0.url) }, [canonical(trashed)])
        XCTAssertEqual(result.items(in: .trash).first?.isSelectable, false, "废纸篓只统计，不进批量勾选")
        XCTAssertTrue(result.items(in: .installers).allSatisfy(\.isSelectable))
    }

    func testStaleInstallerIsMarked() async throws {
        let fixture = try makeFixtures()
        let fresh = try writeFile(fixture.roots.downloads.appendingPathComponent("New.dmg"), modifiedDaysAgo: 1)
        let stale = try writeFile(fixture.roots.downloads.appendingPathComponent("Old.dmg"), modifiedDaysAgo: 30)

        let items = await service(fixture.roots).scan().items
        let byPath = Dictionary(uniqueKeysWithValues: items.map { (canonical($0.url), $0) })
        XCTAssertEqual(byPath[canonical(fresh)]?.isStale, false)
        XCTAssertEqual(byPath[canonical(stale)]?.isStale, true, "超过 7 天阈值标「旧安装包」")
    }

    // MARK: 挂载镜像（J.3）

    func testMountedImageIsSkippedAndNotSelectable() async throws {
        let fixture = try makeFixtures()
        let mounted = try writeFile(fixture.roots.downloads.appendingPathComponent("Mounted.dmg"))
        let free = try writeFile(fixture.roots.downloads.appendingPathComponent("Free.dmg"))
        let mounts = MountedImageInfo(canonicalImagePaths: [canonical(mounted)], volumeNames: [], degraded: false)

        let items = await service(fixture.roots, mounts: mounts).scan().items
        let mountedItem = try XCTUnwrap(items.first { canonical($0.url) == canonical(mounted) })
        let freeItem = try XCTUnwrap(items.first { canonical($0.url) == canonical(free) })
        XCTAssertEqual(mountedItem.skipReason, .mountedImage)
        XCTAssertTrue(mountedItem.isMounted)
        XCTAssertFalse(mountedItem.isSelectable)
        XCTAssertNil(freeItem.skipReason)
        XCTAssertTrue(freeItem.isSelectable)
    }

    func testVolumeNameFallbackDetectsMountedImage() async throws {
        let fixture = try makeFixtures()
        let image = try writeFile(fixture.roots.downloads.appendingPathComponent("SysBox.dmg"))
        // hdiutil 超时降级：/Volumes 里出现同名卷 → 保守跳过。
        let mounts = MountedImageInfo(canonicalImagePaths: [], volumeNames: ["SysBox"], degraded: true)

        let items = await service(fixture.roots, mounts: mounts).scan().items
        XCTAssertEqual(items.first { canonical($0.url) == canonical(image) }?.skipReason, .mountedImage)
    }

    func testParseMountedImagesFromPlist() throws {
        let plist = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
            <key>images</key>
            <array>
                <dict><key>image-path</key><string>/tmp/A.dmg</string></dict>
                <dict><key>image-path</key><string>/tmp/B.dmg</string></dict>
                <dict><key>disk-images</key><array/></dict>
            </array>
        </dict>
        </plist>
        """
        let paths = DiskCleanupService.parseMountedImagePaths(Data(plist.utf8))
        XCTAssertEqual(paths, ["/tmp/A.dmg", "/tmp/B.dmg"])
        XCTAssertTrue(DiskCleanupService.parseMountedImagePaths(Data("not a plist".utf8)).isEmpty)
    }

    func testMountDetectionDegradesWhenHdiutilUnavailable() async {
        let service = DiskCleanupService(executor: ThrowingExecutor())
        let mounts = await service.mountedImages()
        XCTAssertTrue(mounts.degraded, "hdiutil 不可用时降级为卷名启发式")
        XCTAssertTrue(mounts.canonicalImagePaths.isEmpty)
    }

    // MARK: 符号链接（J.4）

    func testSymbolicLinkIsSkippedWithoutFollowingTarget() async throws {
        let fixture = try makeFixtures()
        let external = try writeFile(fixture.base.appendingPathComponent("outside/Real.dmg"), bytes: 8_192)
        let link = fixture.roots.downloads.appendingPathComponent("Link.dmg")
        try fileManager.createSymbolicLink(at: link, withDestinationURL: external)

        let items = await service(fixture.roots).scan().items
        let linkItem = try XCTUnwrap(items.first { canonical($0.url) == canonical(link) })
        XCTAssertTrue(linkItem.isSymbolicLink)
        XCTAssertEqual(linkItem.skipReason, .symbolicLink)
        XCTAssertEqual(linkItem.allocatedBytes, 0, "符号链接不计子项体积")
        XCTAssertFalse(linkItem.isSelectable)

        let summary = await service(fixture.roots).trash([linkItem])
        XCTAssertEqual(summary.skippedCount, 1)
        XCTAssertTrue(fileManager.fileExists(atPath: external.path), "链接目标必须原样保留")
    }

    func testSymlinkedCacheDirectoryIsListedAsSkipped() async throws {
        let fixture = try makeFixtures()
        let external = fixture.base.appendingPathComponent("cache-target", isDirectory: true)
        try fileManager.createDirectory(at: external, withIntermediateDirectories: true)
        let link = fixture.roots.userCaches.appendingPathComponent("com.example.link")
        try fileManager.createSymbolicLink(at: link, withDestinationURL: external)

        let items = await service(fixture.roots).scan().items
        let item = try XCTUnwrap(items.first { $0.url.lastPathComponent == "com.example.link" })
        XCTAssertEqual(item.skipReason, .symbolicLink)
        XCTAssertEqual(item.allocatedBytes, 0)
        XCTAssertFalse(item.isSelectable)
    }

    // MARK: 废纸篓执行（J.5 / J.8 / J.12）

    func testTrashReportsPerItemAndDegradesOnFailure() async throws {
        let fixture = try makeFixtures()
        let good = try writeFile(fixture.roots.downloads.appendingPathComponent("Good.dmg"))
        let denied = try writeFile(fixture.roots.downloads.appendingPathComponent("Denied.dmg"))
        let scanned = await service(fixture.roots).scan().items
        let goodItem = try XCTUnwrap(scanned.first { canonical($0.url) == canonical(good) })
        let deniedItem = try XCTUnwrap(scanned.first { canonical($0.url) == canonical(denied) })

        let service = DiskCleanupService(
            roots: fixture.roots,
            trash: { url in
                if url.lastPathComponent == "Denied.dmg" {
                    throw NSError(domain: NSCocoaErrorDomain, code: NSFileWriteNoPermissionError)
                }
                let fakeTrash = url.deletingLastPathComponent().appendingPathComponent("trashed-\(url.lastPathComponent)")
                try FileManager.default.moveItem(at: url, to: fakeTrash)
                return fakeTrash
            },
            runningBundleIDs: { [] },
            mountDetector: { .none }
        )

        let summary = await service.trash([goodItem, deniedItem])
        XCTAssertEqual(summary.trashedCount, 1)
        XCTAssertEqual(summary.failedCount, 1, "单项失败不中断其余项")
        XCTAssertEqual(summary.skippedCount, 0)
        XCTAssertFalse(fileManager.fileExists(atPath: good.path))

        let failure = try XCTUnwrap(summary.results.first { canonical($0.item.url) == canonical(denied) }?.outcome)
        guard case .failed(let reason) = failure else {
            return XCTFail("应为 failed，实际 \(failure)")
        }
        XCTAssertEqual(reason, "需要完全磁盘访问权限", "权限错误降级为可读提示，不抛异常")
    }

    func testTrashSkipsItemDeletedAfterScan() async throws {
        let fixture = try makeFixtures()
        let file = try writeFile(fixture.roots.downloads.appendingPathComponent("Gone.dmg"))
        let service = service(fixture.roots)
        let scanned = await service.scan().items
        let item = try XCTUnwrap(scanned.first { canonical($0.url) == canonical(file) })
        try fileManager.removeItem(at: file)

        let summary = await service.trash([item])
        XCTAssertEqual(summary.skippedCount, 1)
        guard case .skipped(let reason) = try XCTUnwrap(summary.results.first?.outcome) else {
            return XCTFail("应为 skipped")
        }
        XCTAssertEqual(reason, .changedSinceScan)
    }

    func testTrashRejectsItemReplacedSinceScan() async throws {
        let fixture = try makeFixtures()
        let file = try writeFile(fixture.roots.downloads.appendingPathComponent("Swapped.dmg"))
        let service = service(fixture.roots)
        let scanned = await service.scan().items
        let scannedItem = try XCTUnwrap(scanned.first { canonical($0.url) == canonical(file) })
        // 模拟 inode 变化：手工换一个与磁盘不一致的 resource identifier。
        let item = DiskCleanupItem(
            id: scannedItem.url,
            category: scannedItem.category,
            canonicalPath: scannedItem.canonicalPath,
            sizeBytes: scannedItem.sizeBytes,
            allocatedBytes: scannedItem.allocatedBytes,
            isSymbolicLink: false,
            isMounted: false,
            isStale: false,
            fileResourceID: Data("stale-identifier".utf8),
            skipReason: nil
        )

        let summary = await service.trash([item])
        guard case .skipped(let reason) = try XCTUnwrap(summary.results.first?.outcome) else {
            return XCTFail("应为 skipped")
        }
        XCTAssertEqual(reason, .changedSinceScan)
        XCTAssertTrue(fileManager.fileExists(atPath: file.path), "父目录/文件被替换时不得删除")
    }

    func testTrashRejectsPathOutsideWhitelist() async throws {
        let fixture = try makeFixtures()
        let outside = try writeFile(fixture.base.appendingPathComponent("elsewhere/Outside.dmg"))
        let item = DiskCleanupItem(
            id: outside,
            category: .installers,
            canonicalPath: canonical(outside),
            sizeBytes: 2_048,
            allocatedBytes: 2_048
        )

        let summary = await service(fixture.roots).trash([item])
        guard case .skipped(let reason) = try XCTUnwrap(summary.results.first?.outcome) else {
            return XCTFail("应为 skipped")
        }
        XCTAssertEqual(reason, .outsideWhitelist)
        XCTAssertTrue(fileManager.fileExists(atPath: outside.path))
    }

    /// QA（t8）观察：不存在的越界路径曾返回 `.changedSinceScan`。越界是安全原因，必须先于存在性判定。
    func testOutsideWhitelistWinsOverChangedSinceScan() async throws {
        let fixture = try makeFixtures()
        let outside = fixture.base.appendingPathComponent("elsewhere/Missing.dmg")
        try fileManager.createDirectory(at: outside.deletingLastPathComponent(), withIntermediateDirectories: true)
        let item = DiskCleanupItem(
            id: outside,
            category: .installers,
            canonicalPath: canonical(outside),
            sizeBytes: 1_024,
            allocatedBytes: 1_024
        )

        let summary = await service(fixture.roots).trash([item])
        guard case .skipped(let reason) = try XCTUnwrap(summary.results.first?.outcome) else {
            return XCTFail("应为 skipped")
        }
        XCTAssertEqual(reason, .outsideWhitelist, "不存在的越界路径也必须报「不在白名单内」，不能被「扫描后已变更」掩盖")

        // 白名单内但已被删除 → 仍是 changedSinceScan（不是越界）。
        let deleted = try writeFile(fixture.roots.downloads.appendingPathComponent("Gone.dmg"))
        let scanned = await service(fixture.roots).scan().items
        let deletedItem = try XCTUnwrap(scanned.first { canonical($0.url) == canonical(deleted) })
        try fileManager.removeItem(at: deleted)
        let second = await service(fixture.roots).trash([deletedItem])
        guard case .skipped(let deletedReason) = try XCTUnwrap(second.results.first?.outcome) else {
            return XCTFail("应为 skipped")
        }
        XCTAssertEqual(deletedReason, .changedSinceScan)
    }

    func testServiceHandsOnlyTheURLToTrashImplementation() async throws {
        // 除注入的 trash 闭包外不存在第二条删除路径。
        let fixture = try makeFixtures()
        let file = try writeFile(fixture.roots.downloads.appendingPathComponent("Only.dmg"))
        let recorder = URLBox()
        let service = DiskCleanupService(
            roots: fixture.roots,
            trash: { url in
                recorder.value = url
                return url
            },
            runningBundleIDs: { [] },
            mountDetector: { .none }
        )
        let scanned = await service.scan().items
        let item = try XCTUnwrap(scanned.first { canonical($0.url) == canonical(file) })
        _ = await service.trash([item])
        XCTAssertEqual(recorder.value.map(canonical), canonical(file))
        XCTAssertTrue(fileManager.fileExists(atPath: file.path), "注入实现未移动文件，文件仍在——说明服务没有第二条删除路径")
    }

    // MARK: 运行态提示（J.11）

    func testRunningAppMarksCachesAndDerivedData() async throws {
        let fixture = try makeFixtures()
        let cache = fixture.roots.userCaches.appendingPathComponent("com.example.app", isDirectory: true)
        try fileManager.createDirectory(at: cache, withIntermediateDirectories: true)
        let derived = fixture.roots.xcodeDerivedData.appendingPathComponent("App-build", isDirectory: true)
        try fileManager.createDirectory(at: derived, withIntermediateDirectories: true)

        let service = DiskCleanupService(
            roots: fixture.roots,
            runningBundleIDs: { ["com.apple.dt.Xcode", "com.example.app"] },
            mountDetector: { .none }
        )
        let items = await service.scan().items
        XCTAssertEqual(items.first { canonical($0.url) == canonical(cache) }?.skipReason, .appRunning("com.example.app"))
        XCTAssertEqual(items.first { canonical($0.url) == canonical(derived) }?.skipReason, .appRunning("Xcode"))
    }

    // MARK: 硬禁删区（J.13）

    func testDenyListRejectsAllProtectedPaths() {
        let home = "/Users/tester"
        let denied = [
            "/System/Library/CoreServices",
            "/usr/local/bin/tool",
            "/bin/sh",
            "/Applications/SysBox.app",
            home + "/Documents/report.pages",
            home + "/Desktop/Installer.dmg",
            home + "/Pictures/photo.png",
            home + "/Movies/clip.mov",
            home + "/Library/Keychains/login.keychain-db",
            home + "/Library/Mail",
            home + "/Library/Messages",
            home + "/Library/Safari",
            home + "/Library/Preferences/com.apple.finder.plist",
            home + "/Library/Containers/com.example.app",
            home + "/.ssh/id_ed25519",
            home + "/project/.git/config",
            home + "/build/App.xcarchive/Info.plist",
            "/var/lib/docker/volumes",
            "/private/var/lib/docker/volumes",
            home + "/.ollama/models"
        ]
        for path in denied {
            XCTAssertTrue(DiskCleanupService.isDenied(path, home: home), "禁删区漏判：\(path)")
        }
        // 白名单内的正常候选不受影响。
        XCTAssertFalse(DiskCleanupService.isDenied(home + "/Downloads/Tool.dmg", home: home))
        XCTAssertFalse(DiskCleanupService.isDenied(home + "/Library/Caches/com.example.app", home: home))
        XCTAssertFalse(DiskCleanupService.isDenied(home + "/Library/Developer/Xcode/DerivedData/App-abc", home: home))
    }

    func testScanNeverEmitsDeniedPath() async throws {
        let fixture = try makeFixtures()
        // 用 `.git` 组件把候选送进禁删区（白名单根内也能构造出来）。
        let deniedFile = try writeFile(fixture.roots.downloads.appendingPathComponent("repo/.git/pack.dmg"))
        let allowed = try writeFile(fixture.roots.downloads.appendingPathComponent("Keep.dmg"))

        let items = await service(fixture.roots).scan().items
        XCTAssertFalse(items.contains { canonical($0.url) == canonical(deniedFile) }, "禁删区不得进入可删清单")
        XCTAssertTrue(items.contains { canonical($0.url) == canonical(allowed) })
    }

    // MARK: 路径与缓存目录判定

    func testIsWithinUsesPathBoundary() {
        XCTAssertTrue(DiskCleanupService.isWithin("/a/b/c", roots: ["/a/b"]))
        XCTAssertTrue(DiskCleanupService.isWithin("/a/b", roots: ["/a/b"]))
        XCTAssertFalse(DiskCleanupService.isWithin("/a/bc", roots: ["/a/b"]), "同名前缀不能误判")
    }

    func testCacheDirectoryInclusion() {
        XCTAssertTrue(DiskCleanupService.isIncludedCacheDirectory("com.apple.Safari"))
        XCTAssertTrue(DiskCleanupService.isIncludedCacheDirectory("Google"))
        XCTAssertFalse(DiskCleanupService.isIncludedCacheDirectory("Homebrew"))
        XCTAssertFalse(DiskCleanupService.isIncludedCacheDirectory("org.swift.swiftpm"))
        XCTAssertFalse(DiskCleanupService.isIncludedCacheDirectory("pip"))
        XCTAssertFalse(DiskCleanupService.isIncludedCacheDirectory(".hidden"))
    }
}

private final class URLBox: @unchecked Sendable {
    var value: URL?
}
