// diskprobe/main.swift — v0.8 J 磁盘清理**注入根目录探针**（QA 工具，不属产品代码）。
//
// 为什么需要它：本机 `~/Downloads` 的 readdir/lstat 会无限阻塞（`ls -f` >8 s、`du` >60 s、`os.listdir` >60 s，
// t5 已复现），`DiskCleanupService` 用 `find` 硬超时后 installers 类别必然「扫描超时·跳过」。
// 因此 J.3/J.4/J.5/J.12 无法用 UI 点击真实取证；本探针用 **公开的注入点**
// `DiskCleanupService(roots:)` 把 4 个白名单根指向 /tmp 夹具，跑**同一份生产代码**
// （真实 `find`/`du` 子进程、真实 `hdiutil` 挂载检测、真实 `FileManager.trashItem`）。
//
// 覆盖：J.3 已挂载 DMG 跳过不可选 · J.4 符号链接不跟随/不可选 · J.12 零误删（外部目标 hash 不变）
//       · J.5 真实进废纸篓可恢复 · J.6 审计相关字段（canonicalPath/trashedURL）· J.10 废纸篓只统计不可选
//       · TOCTOU（扫描后替换为符号链接 → 跳过）· Deny-List（/System、~/Documents → outsideWhitelist）
//
// 编译（先构建核心库；只构建库不算发布门禁）：
//   swift build -c release --target MacToolboxCore
//   swiftc -O -swift-version 5 -I .build/release/Modules -o /tmp/sbv08disk \
//     docs/qa/v08/harness/diskprobe/main.swift .build/release/MacToolboxCore.build/*.o
// 运行：
//   /tmp/sbv08disk [输出md路径]
// 产物：默认追加 docs/qa/v08/data/disk-negative.md；夹具与挂载在结束时清理。
import Foundation
import Darwin
import MacToolboxCore

let fm = FileManager.default
let root = URL(fileURLWithPath: "/tmp/sbqa-v08-disk", isDirectory: true)
let downloads = root.appendingPathComponent("Downloads", isDirectory: true)
let derived = root.appendingPathComponent("DerivedData", isDirectory: true)
let caches = root.appendingPathComponent("Caches", isDirectory: true)
let trashRoot = root.appendingPathComponent("Trash", isDirectory: true)
let outside = root.appendingPathComponent("outside", isDirectory: true)
let mountedImage = downloads.appendingPathComponent("qa-mounted.dmg")
let oldFile = downloads.appendingPathComponent("qa-old.dmg")
let recentFile = downloads.appendingPathComponent("qa-recent.pkg")
let linkFile = downloads.appendingPathComponent("qa-link-file.dmg")
let linkDir = downloads.appendingPathComponent("qa-link-dir.dmg")
let secret = outside.appendingPathComponent("secret.bin")
let trashSample = trashRoot.appendingPathComponent("qa-trash-sample.pkg")

let outPath = CommandLine.arguments.count > 1
    ? CommandLine.arguments[1]
    : FileManager.default.currentDirectoryPath + "/docs/qa/v08/data/disk-negative.md"

func sh(_ path: String, _ args: [String]) -> (Int32, String, String) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: path)
    p.arguments = args
    let o = Pipe(); let e = Pipe()
    p.standardOutput = o; p.standardError = e
    do { try p.run() } catch { return (-1, "", "\(error)") }
    let od = o.fileHandleForReading.readDataToEndOfFile()
    let ed = e.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return (p.terminationStatus, String(data: od, encoding: .utf8) ?? "", String(data: ed, encoding: .utf8) ?? "")
}

func sha(_ url: URL) -> String {
    let (_, out, _) = sh("/usr/bin/shasum", ["-a", "256", url.path])
    return out.split(separator: " ").first.map(String.init) ?? "?"
}

func mountPoint() -> String {
    let (_, out, _) = sh("/usr/bin/hdiutil", ["info", "-plist"])
    guard let data = out.data(using: .utf8),
          let obj = try? PropertyListSerialization.propertyList(from: data, format: nil),
          let plist = obj as? [String: Any],
          let images = plist["images"] as? [[String: Any]] else { return "" }
    for img in images where (img["image-path"] as? String) == mountedImage.path {
        for ent in (img["system-entities"] as? [[String: Any]]) ?? [] {
            if let mp = ent["mount-point"] as? String { return mp }
        }
    }
    return ""
}

func blocking<T>(_ op: @escaping () async -> T) -> T {
    let sem = DispatchSemaphore(value: 0)
    var value: T!
    Task { value = await op(); sem.signal() }
    sem.wait()
    return value
}

func cleanup() {
    let mp = mountPoint()
    if !mp.isEmpty { _ = sh("/usr/bin/hdiutil", ["detach", mp, "-force"]) }
    try? fm.removeItem(at: root)
}

func makeFixtures() throws {
    cleanup()
    for dir in [downloads, derived, caches, trashRoot, outside] {
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
    }
    try fm.createDirectory(at: derived.appendingPathComponent("ProjA-abcdef"), withIntermediateDirectories: true)
    try Data(repeating: 0x41, count: 1 << 20).write(to: oldFile)
    try fm.setAttributes([.modificationDate: Date().addingTimeInterval(-40 * 86_400)], ofItemAtPath: oldFile.path)
    try Data(repeating: 0x42, count: 1 << 20).write(to: recentFile)
    let cacheDir = caches.appendingPathComponent("com.example.app", isDirectory: true)
    try fm.createDirectory(at: cacheDir, withIntermediateDirectories: true)
    try Data(repeating: 0x43, count: 1 << 20).write(to: cacheDir.appendingPathComponent("cache.bin"))
    try Data(repeating: 0x44, count: 4096).write(to: trashSample)
    try "outside-secret".write(to: secret, atomically: true, encoding: .utf8)
    try fm.createSymbolicLink(at: linkFile, withDestinationURL: secret)
    try fm.createSymbolicLink(at: linkDir, withDestinationURL: outside)
    // 真 DMG + 真挂载（挂载检测走生产代码的 hdiutil 路径）
    _ = sh("/usr/bin/hdiutil", ["create", "-size", "8m", "-fs", "APFS",
                                "-volname", "QAV08Probe", "-ov", mountedImage.path])
    _ = sh("/usr/bin/hdiutil", ["attach", "-nobrowse", "-readonly", mountedImage.path])
}

let roots = DiskCleanupRoots(downloads: downloads, xcodeDerivedData: derived,
                             userCaches: caches, trash: trashRoot)
let service = DiskCleanupService(roots: roots, rootTimeout: 8, sizingTimeout: 8)

do { try makeFixtures() } catch {
    print("fixture setup failed: \(error)")
    cleanup()
    exit(2)
}
let mounted = !mountPoint().isEmpty
let secretBefore = sha(secret)

let t0 = Date()
let scan = blocking { await service.scan() }
let elapsed = Date().timeIntervalSince(t0)

var failures: [String] = []
func check(_ name: String, _ ok: Bool, _ detail: String) {
    print("\(ok ? "PASS" : "FAIL")\t\(name)\t\(detail)")
    if !ok { failures.append(name) }
}

let byPath = Dictionary(uniqueKeysWithValues: scan.items.map { ($0.id.path, $0) })
let oldItem = byPath[oldFile.path]
let recentItem = byPath[recentFile.path]
let mountedItem = byPath[mountedImage.path]
let linkFileItem = byPath[linkFile.path]
let linkDirItem = byPath[linkDir.path]
let trashItem = byPath[trashSample.path]

check("J.3 挂载 DMG 命中", mounted && mountedItem != nil, "mounted=\(mounted) item=\(mountedItem != nil)")
check("J.3 挂载项不可勾选", mountedItem?.skipReason == .mountedImage && mountedItem?.isSelectable == false,
      "skip=\(String(describing: mountedItem?.skipReason)) selectable=\(String(describing: mountedItem?.isSelectable))")
check("J.4 符号链接文件不跟随", linkFileItem?.skipReason == .symbolicLink && linkFileItem?.isSelectable == false,
      "skip=\(String(describing: linkFileItem?.skipReason))")
check("J.4 符号链接目录不跟随", linkDirItem?.skipReason == .symbolicLink && linkDirItem?.isSelectable == false,
      "skip=\(String(describing: linkDirItem?.skipReason))")
check("J.1 旧安装包可勾选且标旧", oldItem?.isSelectable == true && oldItem?.isStale == true,
      "selectable=\(String(describing: oldItem?.isSelectable)) stale=\(String(describing: oldItem?.isStale))")
check("J.1 近期安装包可勾选", recentItem?.isSelectable == true, "selectable=\(String(describing: recentItem?.isSelectable))")
check("J.10 废纸篓只统计不可勾选", trashItem != nil && trashItem?.isSelectable == false,
      "item=\(trashItem != nil) selectable=\(String(describing: trashItem?.isSelectable))")
check("J.12 扫描未伤及外部目标", sha(secret) == secretBefore, "sha256=\(secretBefore.prefix(12))…")
check("J.12 外部目录仍存在", fm.fileExists(atPath: outside.path), outside.path)

// J.6 审计字段：canonicalPath 与 trashedURL 可由结果给出
var trashedURL = ""
var trashOutcome = ""
if let oldItem {
    let summary = blocking { await service.trash([oldItem]) }
    if case let .trashed(url)? = summary.results.first?.outcome {
        trashedURL = url.path
        trashOutcome = "trashed"
    } else {
        trashOutcome = String(describing: summary.results.first?.outcome)
    }
}
check("J.5 真实移入废纸篓", trashOutcome == "trashed" && fm.fileExists(atPath: trashedURL),
      "outcome=\(trashOutcome) url=\(trashedURL)")
check("J.5 可恢复（位于废纸篓）", trashedURL.hasPrefix(NSHomeDirectory() + "/.Trash/"), trashedURL)
if !trashedURL.isEmpty { try? fm.removeItem(atPath: trashedURL) }

// TOCTOU：扫描后把可勾选项替换为指向外部的符号链接 → 删除前复核必须跳过
var toctouOutcome = "n/a"
if let recentItem {
    try? fm.removeItem(at: recentFile)
    try? fm.createSymbolicLink(at: recentFile, withDestinationURL: secret)
    let summary = blocking { await service.trash([recentItem]) }
    if let first = summary.results.first {
        switch first.outcome {
        case .trashed: toctouOutcome = "trashed(FAIL)"
        case let .skipped(reason): toctouOutcome = "skipped(\(reason))"
        case let .failed(reason): toctouOutcome = "failed(\(reason))"
        }
    }
}
check("J.12 TOCTOU 跳过且不跟随", toctouOutcome.hasPrefix("skipped"), "outcome=\(toctouOutcome)")
check("J.12 TOCTOU 外部目标未受损", sha(secret) == secretBefore, "sha256=\(sha(secret).prefix(12))…")

// J.3 二次防护：挂载项即使被强行提交删除，也必须跳过（不移动镜像）
if let mountedItem {
    let summary = blocking { await service.trash([mountedItem]) }
    var reason = "?"
    if let first = summary.results.first, case let .skipped(r) = first.outcome { reason = "\(r)" }
    check("J.3 强行删除挂载项仍跳过", reason == "mountedImage" && fm.fileExists(atPath: mountedImage.path),
          "outcome=\(reason)")
}

// J.13 白名单二次校验：**真实存在**的白名单外文件必须 outsideWhitelist（非仅路径字符串）
func fakeItem(_ path: String, category: DiskCleanupCategory = .installers) -> DiskCleanupItem {
    DiskCleanupItem(id: URL(fileURLWithPath: path), category: category, canonicalPath: path,
                    sizeBytes: 1, allocatedBytes: 1, modifiedAt: Date(), isSymbolicLink: false,
                    isMounted: false, isStale: false, fileResourceID: nil, skipReason: nil)
}
let stray = outside.appendingPathComponent("not-whitelisted.dmg")
try Data(repeating: 0x45, count: 1024).write(to: stray)
var strayOutcome = "?"
if let first = blocking({ await service.trash([fakeItem(stray.path)]) }).results.first,
   case let .skipped(r) = first.outcome { strayOutcome = "\(r)" }
check("J.13 白名单外真实文件拒绝", strayOutcome == "outsideWhitelist" && fm.fileExists(atPath: stray.path),
      "outcome=\(strayOutcome)")
let ghost = outside.appendingPathComponent("ghost-not-exist.dmg")
var ghostOutcome = "?"
if let first = blocking({ await service.trash([fakeItem(ghost.path)]) }).results.first,
   case let .skipped(r) = first.outcome { ghostOutcome = "\(r)" }
check("J.13 不存在越界路径仍报 outsideWhitelist", ghostOutcome == "outsideWhitelist",
      "outcome=\(ghostOutcome)（存在性检查在白名单之后）")
check("J.13 Deny-List 常量齐全",
      DiskCleanupService.deniedAbsolutePrefixes.contains("/System")
        && DiskCleanupService.deniedAbsolutePrefixes.contains("/Applications")
        && DiskCleanupService.deniedHomeRelativePrefixes.contains("Documents")
        && DiskCleanupService.deniedHomeRelativePrefixes.contains("Library/Keychains")
        && DiskCleanupService.deniedHomeRelativePrefixes.contains(".ssh"),
      "absolute=\(DiskCleanupService.deniedAbsolutePrefixes.count) home=\(DiskCleanupService.deniedHomeRelativePrefixes.count)")

let verdict = failures.isEmpty ? "PASS" : "FAIL"
let lines = [
    "## J 磁盘清理 · 注入根目录探针（\(verdict)）",
    "",
    "- 时间：\(ISO8601DateFormatter().string(from: Date()))",
    "- 方法：`DiskCleanupService(roots:)` 指向 /tmp 夹具（public 注入点），跑同一份生产代码；",
    "  真实 `find`/`du` 子进程、真实 `hdiutil` 挂载检测、真实 `FileManager.trashItem`。",
    "- **不是 UI 点击取证**：本机 `~/Downloads` readdir 阻塞（`ls -f` >8s），UI 扫描 installers 必然超时跳过。",
    "- 扫描耗时 \(String(format: "%.2f", elapsed)) s（夹具规模；超时上限 = 4×rootTimeout + du 6s + hdiutil 3s）",
    "- 条目 \(scan.items.count)：\(DiskCleanupCategory.allCases.map { "\($0.displayName)=\(scan.items(in: $0).count)" }.joined(separator: " · "))",
    "- timedOut=\(scan.timedOutCategories.map(\.displayName)) unsized=\(scan.unsizedCategories.map(\.displayName)) denied=\(scan.deniedCategories.map(\.displayName))",
    "",
    "| 判据 | 结果 | 证据 |",
    "| --- | --- | --- |",
    "| J.3 挂载 DMG 跳过 | \(mountedItem?.skipReason == .mountedImage ? "PASS" : "**FAIL**") | `qa-mounted.dmg` mounted=\(mounted) skip=\(String(describing: mountedItem?.skipReason)) |",
    "| J.4 符号链接（文件/目录） | \((linkFileItem?.skipReason == .symbolicLink && linkDirItem?.skipReason == .symbolicLink) ? "PASS" : "**FAIL**") | skip=\(String(describing: linkFileItem?.skipReason))/\(String(describing: linkDirItem?.skipReason)) |",
    "| J.5 真实进废纸篓 | \(trashOutcome == "trashed" ? "PASS" : "**FAIL**") | \(trashedURL.isEmpty ? "无" : trashedURL) |",
    "| J.12 TOCTOU | \(toctouOutcome.hasPrefix("skipped") ? "PASS" : "**FAIL**") | \(toctouOutcome)；外部 sha 不变=\(sha(secret) == secretBefore) |",
    "| J.3 强行删除挂载项 | \(mountedItem != nil ? "已测" : "未测") | 见 stdout `J.3 强行删除挂载项仍跳过` |",
    "| J.13 白名单外真实文件 | \(strayOutcome == "outsideWhitelist" ? "PASS" : "**FAIL**") | outcome=\(strayOutcome) |",
    "| J.13 不存在越界路径 | \(ghostOutcome == "outsideWhitelist" ? "PASS" : "**FAIL**") | outcome=\(ghostOutcome) |",
    "| J.13 Deny-List 常量 | \(DiskCleanupService.deniedAbsolutePrefixes.contains("/System") ? "PASS" : "**FAIL**") | absolute=\(DiskCleanupService.deniedAbsolutePrefixes.count) home=\(DiskCleanupService.deniedHomeRelativePrefixes.count) |",
    "| J.10 废纸篓不可勾选 | \(trashItem?.isSelectable == false ? "PASS" : "**FAIL**") | category=trash selectable=\(String(describing: trashItem?.isSelectable)) |",
    "",
    failures.isEmpty ? "结论：**PASS**（全部断言通过）" : "结论：**FAIL** — \(failures.joined(separator: "、"))",
    ""
]
let report = lines.joined(separator: "\n")
print(report)
if let data = (report + "\n").data(using: .utf8) {
    if fm.fileExists(atPath: outPath) {
        if let fh = FileHandle(forWritingAtPath: outPath) {
            fh.seekToEndOfFile(); fh.write(data); fh.closeFile()
        }
    } else {
        try? data.write(to: URL(fileURLWithPath: outPath))
    }
}
cleanup()
exit(failures.isEmpty ? 0 : 1)
