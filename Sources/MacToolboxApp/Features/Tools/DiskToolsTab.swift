// DiskToolsTab.swift — 系统工具 · 磁盘（AU2-05 从 ToolsView 拆出，纯移动不改行为）
// 存储卡 + 其他卷 + 大文件扫描 + 磁盘清理入口；扫描可取消，受保护目录未授权时跳过并说明。

import SwiftUI
import AppKit
import MacToolboxCore


struct LargeFileItem: Identifiable, Hashable {
    let id: String
    let url: URL
    let bytes: Int64
}

enum SBDiskScanState: Equatable {
    case idle
    case scanning(scanned: Int)
    case done(files: [LargeFileItem], scanned: Int, skipped: Int)
    case failed(String)
}

struct DiskToolsTab: View {
    @EnvironmentObject private var store: ToolboxStore
    @Environment(SBToastCenter.self) private var toasts
    @State private var scanState: SBDiskScanState = .idle
    @State private var scanTask: Task<Void, Never>? = nil

    private var primary: DiskVolumeInfo? {
        store.diskVolumes.first(where: { $0.mountPath == "/" }) ?? store.diskVolumes.first(where: { $0.isInternal }) ?? store.diskVolumes.first
    }

    private var others: [DiskVolumeInfo] {
        store.diskVolumes.filter { $0.id != primary?.id }
    }

    var body: some View {
        SBPageScroll(spacing: SBSpace.s4) {
            if let disk = primary {
                storageCard(disk)
            } else {
                SBEmptyState(kind: .noData, title: "尚未读取到磁盘卷信息",
                             message: "卷容量来自 URLResourceValues；请点击刷新重试。",
                             primaryTitle: "重新读取", primaryImage: "arrow.clockwise",
                             primaryAction: { sbRun { await store.refreshSystem() } })
            }
            if !others.isEmpty {
                SBCard(overline: "其他卷", title: "\(others.count) 个卷", padding: SBSpace.s4, spacing: SBSpace.s2_5) {
                    VStack(spacing: 0) {
                        ForEach(Array(others.enumerated()), id: \.element.id) { index, vol in
                            HStack(spacing: SBSpace.s2) {
                                Image(systemName: vol.isRemovable ? "externaldrive" : "internaldrive")
                                    .font(.system(size: 12, weight: .medium)).foregroundStyle(SBColor.text.secondary).frame(width: 16)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(vol.name).font(SBFont.bodyMedium).foregroundStyle(SBColor.text.primary).lineLimit(1)
                                    Text(vol.mountPath).font(SBFont.monoS).foregroundStyle(SBColor.text.tertiary).lineLimit(1).truncationMode(.middle)
                                }
                                Spacer(minLength: SBSpace.s2)
                                Text("\(SBFormat.bytesInt(vol.usedBytes)) / \(SBFormat.bytesInt(vol.totalBytes))")
                                    .font(SBFont.monoS).foregroundStyle(SBColor.text.secondary)
                                if vol.isRemovable { SBStatusBadge(text: "可移除", kind: .neutral, compact: true) }
                                if vol.isEncrypted == true { SBStatusBadge(text: "已加密", kind: .info, systemImage: "lock.fill", compact: true) }
                            }
                            .frame(height: 36)
                            if index < others.count - 1 { SBDivider() }
                        }
                    }
                }
            }
            largeFileCard
            DiskCleanupSection()
            SBInlineBanner(kind: .info, title: "清理边界（不静默删除）",
                           message: "SysBox 不会在后台静默删除文件，也不提供通用 shell 清理；受保护目录的读取受「完全磁盘访问」授权约束，未授权时扫描会跳过并说明。")
        }
        .onDisappear {
            scanTask?.cancel()
            scanTask = nil
        }
    }

    private func storageCard(_ disk: DiskVolumeInfo) -> some View {
        let total = Double(max(1, disk.totalBytes))
        let used = Double(disk.usedBytes)
        let purgeable = Double(disk.purgeableBytes)
        let usedPct = used / total * 100
        return SBCard(overline: "存储概览 · \(disk.name)", title: "\(disk.mountPath) · \(disk.fileSystemName ?? "—")", padding: SBSpace.s5, spacing: SBSpace.s3) {
            SBStorageBar(usedFraction: used / total, purgeableFraction: purgeable / total, height: 14)
            HStack(spacing: SBSpace.s4) {
                legendDot(SBColor.trace.primary, "已用", SBFormat.bytesInt(disk.usedBytes))
                legendDot(SBColor.trace.primary.opacity(0.40), "可清除（估算）", SBFormat.bytesInt(disk.purgeableBytes))
                legendDot(SBColor.bg.sunken, "立即可用", SBFormat.bytesInt(disk.availableBytes))
                legendDot(SBColor.bg.sunken.opacity(0.6), "总容量", SBFormat.bytesInt(disk.totalBytes))
                Spacer(minLength: 0)
            }
            HStack(spacing: SBSpace.s4) {
                SBReadout(value: SBFormat.bytesInt(disk.usedBytes), unit: "/ \(SBFormat.bytesInt(disk.totalBytes))", size: .m)
                SBStatusBadge(text: "已用 \(SBFormat.percent(usedPct))",
                              kind: usedPct >= 92 ? .danger : (usedPct >= 85 ? .warning : .neutral),
                              compact: true)
                if let snapshots = disk.snapshotCount {
                    SBStatusBadge(text: "本地快照 \(snapshots) 个", kind: .neutral, systemImage: "clock.arrow.circlepath", compact: true)
                }
                if disk.isEncrypted == true {
                    SBStatusBadge(text: "已加密", kind: .info, systemImage: "lock.fill", compact: true)
                }
                Spacer(minLength: 0)
            }
            Text("口径：实际已用 = 总容量 − 立即可用；「可清除」来自系统 volumeAvailableCapacityForImportantUsageKey（含可清除估算）。APFS 快照占用未单独统计。可清除为估算值，释放量以系统回收结果为准。")
                .font(SBFont.caption)
                .foregroundStyle(SBColor.text.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func legendDot(_ color: Color, _ name: String, _ value: String) -> some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 1.5).fill(color).frame(width: 10, height: 8)
                .overlay(RoundedRectangle(cornerRadius: 1.5).strokeBorder(SBColor.border.hairline, lineWidth: 0.5))
            Text(name).font(SBFont.caption).foregroundStyle(SBColor.text.secondary)
            Text(value).font(SBFont.monoBadge).foregroundStyle(SBColor.text.primary)
        }
    }

    // MARK: 大文件扫描（只读）

    private var downloadsURL: URL {
        FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Downloads")
    }

    private var largeFileCard: some View {
        SBCard(overline: "大文件扫描（只读）", title: "扫描 ~/Downloads 中 ≥ 50 MB 的文件", padding: SBSpace.s5, spacing: SBSpace.s3) {
            HStack(spacing: SBSpace.s2) {
                switch scanState {
                case .idle:
                    Text("只读枚举文件大小，不移动、不删除任何文件；受保护目录自动跳过。")
                        .font(SBFont.caption).foregroundStyle(SBColor.text.secondary)
                    Spacer()
                    SBButton(title: "开始扫描", systemImage: "magnifyingglass", kind: .secondary, size: .small) { startScan() }
                case .scanning(let scanned):
                    ProgressView().controlSize(.small)
                    Text("扫描中… 已检查 \(scanned) 个文件")
                        .font(SBFont.caption).foregroundStyle(SBColor.text.secondary).monospacedDigit()
                    Spacer()
                    SBButton(title: "取消", kind: .secondary, size: .small) { cancelScan() }
                case .done(let files, let scanned, let skipped):
                    VStack(alignment: .leading, spacing: 1) {
                        Text("扫描完成：\(files.count) 个 ≥ 50 MB · 共检查 \(scanned) 个文件" + (skipped > 0 ? " · 跳过 \(skipped) 个无权限目录" : ""))
                            .font(SBFont.captionMedium).foregroundStyle(SBColor.text.secondary)
                        Text("仅列出最大的前 20 个；点击「显示」在 Finder 中定位。")
                            .font(SBFont.caption).foregroundStyle(SBColor.text.tertiary)
                    }
                    Spacer()
                    SBButton(title: "重新扫描", systemImage: "arrow.clockwise", kind: .secondary, size: .small) { startScan() }
                case .failed(let message):
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(SBColor.status.warning.fill)
                    Text(message).font(SBFont.caption).foregroundStyle(SBColor.text.secondary).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    SBButton(title: "重试", kind: .secondary, size: .small) { startScan() }
                }
            }
            if case .done(let files, _, _) = scanState {
                if files.isEmpty {
                    Text("在 ~/Downloads 中未发现 ≥ 50 MB 的文件。")
                        .font(SBFont.callout).foregroundStyle(SBColor.text.tertiary)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, SBSpace.s2)
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(files.enumerated()), id: \.element.id) { index, item in
                            HStack(spacing: SBSpace.s2) {
                                Text(item.url.lastPathComponent)
                                    .font(SBFont.body).foregroundStyle(SBColor.text.primary).lineLimit(1).truncationMode(.middle)
                                Spacer(minLength: SBSpace.s2)
                                Text(SBFormat.bytesInt(item.bytes))
                                    .font(SBFont.monoBadge).foregroundStyle(SBColor.text.primary).monospacedDigit()
                                SBButton(title: "显示", systemImage: "folder", kind: .ghost, size: .small) {
                                    NSWorkspace.shared.activateFileViewerSelecting([item.url])
                                }
                            }
                            .frame(height: 30)
                            if index < files.count - 1 { SBDivider() }
                        }
                    }
                }
            }
        }
    }

    private func startScan() {
        cancelScan()
        let root = downloadsURL
        scanState = .scanning(scanned: 0)
        scanTask = Task {
            let outcome = await SBDiskScanner.scan(root: root, minBytes: 50 * 1024 * 1024, limit: 20) { scanned in
                Task { @MainActor in
                    if case .scanning = scanState { scanState = .scanning(scanned: scanned) }
                }
            }
            guard !Task.isCancelled else { return }
            await MainActor.run {
                switch outcome {
                case .success(let result):
                    scanState = .done(files: result.files, scanned: result.scanned, skipped: result.skippedDirectories)
                case .failure(let error):
                    scanState = .failed(error.localizedDescription)
                }
            }
        }
    }

    private func cancelScan() {
        scanTask?.cancel()
        scanTask = nil
        if case .scanning = scanState { scanState = .idle }
    }

}

/// 只读大文件扫描器（Task.detached 后台枚举；取消经 withTaskCancellationHandler 桥接；跳过不可读条目并计数）。
enum SBDiskScanner {
    struct Result {
        let files: [LargeFileItem]
        let scanned: Int
        let skippedDirectories: Int
    }

    /// detached 任务不继承外层取消信号：取消标志与跳过计数由 Core 的 `DiskScanControl` 在两处共享。
    static func scan(root: URL, minBytes: Int64, limit: Int, progress: @escaping @Sendable (Int) -> Void) async -> Swift.Result<Result, Error> {
        let control = DiskScanControl()
        return await withTaskCancellationHandler(operation: {
            await Task.detached(priority: .utility) {
                enumerateSynchronously(root: root, minBytes: minBytes, limit: limit, control: control, progress: progress)
            }.value
        }, onCancel: {
            control.cancel()
        })
    }

    /// 同步枚举实现（在 detached task 中运行；不含 await，避免在异步上下文使用同步迭代器）。
    private static func enumerateSynchronously(root: URL, minBytes: Int64, limit: Int, control: DiskScanControl, progress: @Sendable (Int) -> Void) -> Swift.Result<Result, Error> {
        guard FileManager.default.fileExists(atPath: root.path) else {
            return .failure(NSError(domain: "SysBox.DiskScan", code: 1, userInfo: [NSLocalizedDescriptionKey: "目录不存在：\(root.path)"]))
        }
        let keys: [URLResourceKey] = [.isRegularFileKey, .fileSizeKey, .isDirectoryKey, .totalFileAllocatedSizeKey]
        guard let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles, .skipsPackageDescendants], errorHandler: { _, _ in
            control.noteSkipped()
            return true
        }) else {
            return .failure(NSError(domain: "SysBox.DiskScan", code: 2, userInfo: [NSLocalizedDescriptionKey: "无法创建目录枚举器（权限不足）"]))
        }
        var scanned = 0
        var found: [LargeFileItem] = []
        var lastReport = 0
        while let object = enumerator.nextObject() {
            if control.isCancelled { break }
            guard let url = object as? URL else { continue }
            do {
                let values = try url.resourceValues(forKeys: Set(keys))
                if values.isDirectory == true { continue }
                if values.isRegularFile == true {
                    scanned += 1
                    let size = Int64(values.totalFileAllocatedSize ?? values.fileSize ?? 0)
                    if size >= minBytes {
                        found.append(LargeFileItem(id: url.path, url: url, bytes: size))
                    }
                    if scanned - lastReport >= 200 {
                        lastReport = scanned
                        progress(scanned)
                    }
                }
            } catch {
                control.noteSkipped()
            }
        }
        if control.isCancelled { return .failure(CancellationError()) }
        progress(scanned)
        let top = found.sorted { $0.bytes > $1.bytes }.prefix(limit)
        return .success(Result(files: Array(top), scanned: scanned, skippedDirectories: control.skipped))
    }
}
