// DiskCleanupSection.swift — 磁盘清理 v1（验收 §4.10 J.1–J.14）
// 只读扫描 4 类白名单 → 勾选 → 二次确认 → 逐项 FileManager.trashItem 移入废纸篓；
// 「清空废纸篓…」是独立动作 + 独立强确认（永久删除、不可恢复），不进入批量路径。
// 全程不接特权 helper：0 管理员授权弹窗；每项一条审计（原路径 + 废纸篓路径 + 结果 + 耗时）。

import SwiftUI
import AppKit
import MacToolboxCore

struct DiskCleanupSection: View {
    @EnvironmentObject private var store: ToolboxStore
    @Environment(SBToastCenter.self) private var toasts

    @State private var service = DiskCleanupService()
    @State private var phase: Phase = .idle
    @State private var result: DiskCleanupScanResult? = nil
    /// 勾选项：canonicalPath（白名单复核也用这个键）。
    @State private var selected: Set<String> = []
    @State private var scanTask: Task<Void, Never>? = nil
    @State private var scanStartedAt: Date? = nil
    @State private var isBusy = false
    @State private var confirm: SBConfirmRequest? = nil
    @State private var lastSummary: String? = nil
    /// 每类默认只渲染前 20 行，避免 371 行 AX 节点把 footprint 推到 200MB+。
    @State private var expandedCategories: Set<DiskCleanupCategory> = []

    private enum Phase: Equatable {
        case idle
        case scanning
        case scanned
        case failed(String)
    }

    // MARK: - 派生状态

    private var items: [DiskCleanupItem] { result?.items ?? [] }
    private var selectedItems: [DiskCleanupItem] { items.filter { $0.isSelectable && selected.contains($0.canonicalPath) } }
    private var selectedBytes: UInt64 { selectedItems.reduce(UInt64(0)) { $0 + $1.allocatedBytes } }
    private var trashItems: [DiskCleanupItem] { result?.items(in: .trash) ?? [] }
    private var trashBytes: UInt64 { trashItems.reduce(UInt64(0)) { $0 + $1.allocatedBytes } }
    /// 枚举超时被整类跳过（该类没有任何 item，不能当成「没有文件」）。
    private var timedOut: [DiskCleanupCategory] { result?.timedOutCategories ?? [] }
    /// 条目已列出但体积没测完（`du` 超时）：条目仍可勾选，合计偏小。
    private var unsized: [DiskCleanupCategory] { result?.unsizedCategories ?? [] }
    private var unsizedNames: String { unsized.map(\.displayName).joined(separator: "、") }
    private static let unsizedLabel = "未测"

    private func isTimedOut(_ category: DiskCleanupCategory) -> Bool { timedOut.contains(category) }
    private func isUnsized(_ category: DiskCleanupCategory) -> Bool { unsized.contains(category) }

    /// 超时披露文案：安装包要明确「没检查完 ≠ 没有文件」（Downloads 卡死是本机已知情况）。
    private func timedOutReason(_ category: DiskCleanupCategory) -> String {
        switch category {
        case .installers:
            return "\(category.displayName)（~/Downloads）：扫描超时已跳过，本轮没有检查完，不代表没有可清理的安装包。"
        default:
            return "\(category.displayName)：扫描超时已跳过，本轮没有检查完。"
        }
    }

    /// 类别体积：未测完的类别用 `≥` 前缀，不把 0/部分值说成准确值。
    private func categorySizeText(_ total: UInt64, _ category: DiskCleanupCategory) -> String {
        isUnsized(category) ? "≥ \(bytesText(total))" : bytesText(total)
    }

    /// 条目体积：未测类别里 0 B 是「没测到」，不是「真的 0」。
    private func itemSizeText(_ item: DiskCleanupItem) -> String {
        isUnsized(item.category) && item.allocatedBytes == 0 ? Self.unsizedLabel : bytesText(item.allocatedBytes)
    }

    var body: some View {
        SBCard(overline: "磁盘清理 v1 · 用户空间白名单", title: "扫描 4 类可清理位置，复核后移入废纸篓", padding: SBSpace.s5, spacing: SBSpace.s3) {
            header
            content
            footnote
        }
        .sheet(item: $confirm) { request in SBConfirmSheet(request: request) }
        .onDisappear {
            scanTask?.cancel()
            scanTask = nil
        }
    }

    // MARK: - 头部（状态 + 动作）

    private var header: some View {
        HStack(spacing: SBSpace.s2) {
            switch phase {
            case .idle:
                // verbatim：路径里的 ~ 会被 SwiftUI Text 的 Markdown 解析成 ~~删除线~~（两个 ~ 即成对）。
                Text(verbatim: "只读扫描 ~/Downloads 安装包、Xcode DerivedData、~/Library/Caches 一级子目录与废纸篓；扫描本身不移动、不删除任何文件。")
                    .font(SBFont.caption)
                    .foregroundStyle(SBColor.text.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: SBSpace.s2)
                SBButton(title: "开始扫描", systemImage: "magnifyingglass", kind: .secondary, size: .small) { startScan() }
                    .accessibilityIdentifier("disk-cleanup-scan")
            case .scanning:
                ProgressView().controlSize(.small)
                TimelineView(.periodic(from: scanStartedAt ?? Date(), by: 1)) { context in
                    // t12 起每类都有硬超时（枚举 2.5 s / 体积 6 s），不会再「卡住」；如实给出典型耗时。
                    Text("扫描中… 已 \(Int(context.date.timeIntervalSince(scanStartedAt ?? context.date))) s（每类有超时保护，可随时取消；大目录通常 10–15 秒）")
                        .font(SBFont.caption)
                        .foregroundStyle(SBColor.text.secondary)
                        .monospacedDigit()
                }
                Spacer(minLength: SBSpace.s2)
                SBButton(title: "取消", kind: .secondary, size: .small) { cancelScan() }
            case .scanned:
                VStack(alignment: .leading, spacing: 1) {
                    Text(lastSummary ?? scanSummaryLine)
                        .font(SBFont.captionMedium)
                        .foregroundStyle(SBColor.text.secondary)
                        .monospacedDigit()
                    Text("已勾选 \(selectedItems.count) 项 · 估算可移出 \(bytesText(selectedBytes))\(selectedUnsizedHint)")
                        .font(SBFont.caption)
                        .foregroundStyle(selectedItems.isEmpty ? SBColor.text.tertiary : SBColor.text.secondary)
                        .monospacedDigit()
                }
                Spacer(minLength: SBSpace.s2)
                SBButton(title: "重新扫描", systemImage: "arrow.clockwise", kind: .secondary, size: .small, isEnabled: !isBusy) { startScan() }
                    .accessibilityIdentifier("disk-cleanup-rescan")
                SBButton(title: "全部移入废纸篓…", systemImage: "trash", kind: .destructiveGhost, size: .small,
                         isEnabled: !selectedItems.isEmpty && !isBusy,
                         help: selectedItems.isEmpty ? "先勾选要移入废纸篓的项" : "把已勾选的 \(selectedItems.count) 项移入废纸篓（可恢复）") { askTrashSelected() }
                SBButton(title: "清空废纸篓…", systemImage: "trash.slash", kind: .destructiveGhost, size: .small,
                         isEnabled: !trashItems.isEmpty && !isBusy,
                         help: trashBytes > 0 ? "永久删除 \(shortPath(service.roots.trash.path)) 下全部条目（不可恢复）" : "废纸篓为空") { askEmptyTrash() }
            case .failed(let message):
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(SBColor.status.warning.fill)
                Text(message)
                    .font(SBFont.caption)
                    .foregroundStyle(SBColor.text.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: SBSpace.s2)
                SBButton(title: "重试", kind: .secondary, size: .small) { startScan() }
            }
        }
    }

    // MARK: - 主体

    @ViewBuilder
    private var content: some View {
        switch phase {
        case .idle:
            VStack(alignment: .leading, spacing: SBSpace.s2) {
                categoryHint("安装包", "~/Downloads 内的 .dmg / .iso / .pkg / .mpkg（含「旧安装包」标记）")
                categoryHint("Xcode 构建缓存", "~/Library/Developer/Xcode/DerivedData/*（每个构建缓存一项）")
                categoryHint("用户缓存", "~/Library/Caches 一级子目录（不递归；Homebrew / SwiftPM / pip / npm 等开发者缓存排除）")
                categoryHint("废纸篓", "~/.Trash 内的安装包：只统计体积，不可勾选；清空废纸篓是独立动作")
            }
        case .scanning:
            Text("正在枚举白名单目录并检测已挂载的磁盘映像…")
                .font(SBFont.callout)
                .foregroundStyle(SBColor.text.tertiary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, SBSpace.s2)
        case .failed:
            EmptyView()
        case .scanned:
            scannedContent
        }
    }

    @ViewBuilder
    private var scannedContent: some View {
        if let result {
            if result.mountDetectionDegraded {
                SBInlineBanner(kind: .warning, title: "挂载检测降级",
                               message: "hdiutil 超时或失败，已按卷名兜底匹配；本次只会多跳过、不会多删除。")
            }
            // t12：枚举超时的类别整类没有结果，必须在顶部说清楚「已跳过」，否则会被当成空扫描。
            if !result.timedOutCategories.isEmpty {
                SBInlineBanner(kind: .warning,
                               title: "扫描超时，已跳过：\(result.timedOutCategories.map(\.displayName).joined(separator: "、"))",
                               message: result.timedOutCategories.map(timedOutReason).joined(separator: " "))
            }
            // t12：体积没测完的类别（Caches 的 du 常超时）合计会偏小，但不影响勾选与清理。
            if !result.unsizedCategories.isEmpty {
                SBInlineBanner(kind: .info,
                               title: "部分类别体积未测完（扫描超时）",
                               message: "\(unsizedNames)：条目已列出但体积没测完，标为「未测」或「≥」；条目仍可勾选清理，可回收合计不含未测类别。")
            }
            if !result.deniedCategories.isEmpty {
                SBInlineBanner(kind: .warning, title: "部分目录需完全磁盘访问权限",
                               message: "已跳过：\(result.deniedCategories.map(\.displayName).joined(separator: "、"))。未授权时这些项标记「需完全磁盘访问权限」，不报错、不留假数据。") {
                    SBButton(title: "去设置", systemImage: "arrow.up.right.square", kind: .secondary, size: .small) {
                        store.openSystemSettings(.fullDiskAccess)
                    }
                }
            }
            if result.items.isEmpty {
                SBEmptyState(kind: .noData, title: emptyTitle, message: emptyMessage, maxMessageWidth: 420)
            } else {
                ForEach(DiskCleanupCategory.allCases) { category in
                    categoryBlock(category)
                }
            }
        }
    }

    /// 空结果要区分「目录真的空」与「没扫描成功」：超时/被拒时说人话，不谎称目录为空。
    private var emptyTitle: String {
        timedOut.isEmpty ? "未发现可清理白名单文件" : "本次扫描没有取到可清理项"
    }

    private var emptyMessage: String {
        var parts: [String] = []
        if !timedOut.isEmpty {
            parts.append("\(timedOut.map(\.displayName).joined(separator: "、")) 扫描超时已跳过（本轮没有检查完，不代表目录为空）")
        }
        if !(result?.deniedCategories.isEmpty ?? true) {
            parts.append("\(result?.deniedCategories.map(\.displayName).joined(separator: "、") ?? "") 需完全磁盘访问权限")
        }
        if parts.isEmpty {
            return "4 类白名单目录都是空的，或其中的候选均为符号链接 / 已挂载 / 运行中。清理范围不会扩展到白名单之外。"
        }
        return parts.joined(separator: "；") + "。清理范围不会扩展到白名单之外。"
    }

    /// 扫描摘要：未测完的类别要在合计旁标注，别让偏小的数字看起来是准确值。
    private var scanSummaryLine: String {
        let base = "\(items.count) 项候选 · 可回收 \(bytesText(result?.reclaimableBytes ?? 0))"
        return unsized.isEmpty ? base : base + "（不含未测类别：\(unsizedNames)）"
    }

    /// 已勾选项里含未测类别时，估算值同样要标注。
    private var selectedUnsizedHint: String {
        let hit = DiskCleanupCategory.allCases.filter { category in
            unsized.contains(category) && selectedItems.contains { $0.category == category }
        }
        return hit.isEmpty ? "" : "（含未测体积：\(hit.map(\.displayName).joined(separator: "、"))）"
    }

    @ViewBuilder
    private func categoryBlock(_ category: DiskCleanupCategory) -> some View {
        let rows = result?.items(in: category) ?? []
        if isTimedOut(category) {
            // 超时类整类没有 item：仍占一行，明确「已跳过」，避免看起来像该类不存在。
            HStack(spacing: SBSpace.s2) {
                Image(systemName: "clock.badge.exclamationmark")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(SBColor.status.warning.text)
                    .frame(width: 16)
                Text(category.displayName)
                    .font(SBFont.captionMedium)
                    .foregroundStyle(SBColor.text.primary)
                Text("扫描超时 · 已跳过 · 0 项")
                    .font(SBFont.caption)
                    .foregroundStyle(SBColor.status.warning.text)
                Spacer(minLength: SBSpace.s2)
                Text("未测")
                    .font(SBFont.monoBadge)
                    .foregroundStyle(SBColor.text.tertiary)
            }
            .frame(height: 30)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(category.displayName)：扫描超时已跳过，本轮未检查。\(timedOutReason(category))")
        } else if !rows.isEmpty {
            let selectable = rows.filter(\.isSelectable)
            let allOn = !selectable.isEmpty && selectable.allSatisfy { selected.contains($0.canonicalPath) }
            let total = rows.reduce(UInt64(0)) { $0 + $1.allocatedBytes }
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: SBSpace.s2) {
                    if category == .trash {
                        Image(systemName: "trash").font(.system(size: 12, weight: .medium))
                            .foregroundStyle(SBColor.text.secondary).frame(width: 16)
                        Text("\(category.displayName) · \(rows.count) 项").font(SBFont.captionMedium).foregroundStyle(SBColor.text.primary)
                        Text("只统计体积 · 不可勾选（清空废纸篓为独立动作）").font(SBFont.caption).foregroundStyle(SBColor.text.tertiary)
                    } else {
                        SBCheckbox(title: "\(category.displayName) · \(rows.count) 项", isOn: allOn,
                                   help: allOn ? "取消全选该分类" : "全选该分类（含跳过项不可勾选）",
                                   isEnabled: !selectable.isEmpty && !isBusy) { on in
                            setCategory(category, selected: on)
                        }
                    }
                    if isUnsized(category) {
                        SBStatusBadge(text: "体积未测", kind: .warning, compact: true)
                            .help("体积扫描超时（du 6 s 上限）：条目已列出，仍可勾选清理；可回收合计不含这些体积。")
                    }
                    Spacer(minLength: SBSpace.s2)
                    Text(categorySizeText(total, category)).font(SBFont.monoBadge).foregroundStyle(SBColor.text.secondary).monospacedDigit()
                }
                .frame(height: 30)
                SBDivider()
                let visible = expandedCategories.contains(category) ? rows : Array(rows.prefix(20))
                ForEach(visible) { item in
                    itemRow(item)
                }
                if rows.count > 20 {
                    Button(expandedCategories.contains(category) ? "收起（仅显示前 20 项）" : "显示全部 \(rows.count) 项") {
                        if expandedCategories.contains(category) {
                            expandedCategories.remove(category)
                        } else {
                            expandedCategories.insert(category)
                        }
                    }
                    .buttonStyle(.plain)
                    .font(SBFont.caption)
                    .foregroundStyle(SBColor.accent.text)
                    .padding(.leading, 26)
                    .frame(height: 28)
                }
            }
        }
    }

    private func itemRow(_ item: DiskCleanupItem) -> some View {
        // 348 行会同时求值：体积文案只算一次（原来在 Text / 颜色 / help 里各算一遍）。
        let sizeText = itemSizeText(item)
        return HStack(spacing: SBSpace.s2) {
            if item.isSelectable {
                SBCheckbox(title: item.displayName, isOn: selected.contains(item.canonicalPath), isEnabled: !isBusy, showLabel: false) { on in
                    if on { selected.insert(item.canonicalPath) } else { selected.remove(item.canonicalPath) }
                }
            } else {
                Image(systemName: item.skipReason == .symbolicLink ? "link" : (item.category == .trash ? "trash" : "nosign"))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(SBColor.text.tertiary)
                    .frame(width: 16)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(item.displayName)
                    .font(SBFont.body)
                    .foregroundStyle(item.isSelectable ? SBColor.text.primary : SBColor.text.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(item.canonicalPath)
                    .font(SBFont.monoS)
                    .foregroundStyle(SBColor.text.tertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(item.canonicalPath)
            }
            Spacer(minLength: SBSpace.s2)
            if item.isStale { SBStatusBadge(text: "旧安装包", kind: .neutral, compact: true) }
            if let reason = item.skipReason {
                SBStatusBadge(text: reason.displayName,
                              kind: reason == .permissionDenied ? .warning : .neutral,
                              systemImage: reason == .mountedImage ? "externaldrive.badge.exclamationmark" : nil,
                              compact: true)
            }
            Text(sizeText)
                .font(SBFont.monoBadge)
                .foregroundStyle(sizeText == Self.unsizedLabel ? SBColor.text.tertiary : SBColor.text.secondary)
                .monospacedDigit()
                .frame(minWidth: 68, alignment: .trailing)
                .help(sizeText == Self.unsizedLabel ? "体积扫描超时，未测到该条目大小；不影响勾选与清理。" : "分配大小（allocatedBytes）")
            SBButton(title: "显示", systemImage: "folder", kind: .ghost, size: .small, help: "在 Finder 中定位") {
                NSWorkspace.shared.activateFileViewerSelecting([item.url])
            }
        }
        .frame(minHeight: 34)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(item.displayName)，\(sizeText)\(item.skipReason.map { "，\($0.displayName)" } ?? "")")
    }

    private func categoryHint(_ title: String, _ detail: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: SBSpace.s2) {
            Text(title).font(SBFont.captionMedium).foregroundStyle(SBColor.text.primary).frame(width: 92, alignment: .leading)
            Text(verbatim: detail).font(SBFont.caption).foregroundStyle(SBColor.text.tertiary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var footnote: some View {
        Text(verbatim: "同卷移入废纸篓需清空废纸篓后释放可用空间；符号链接不跟随、不计子项体积、不可勾选；已挂载的磁盘映像与应用运行中的缓存一律跳过。全程只调用 FileManager.trashItem（废纸篓「放回原处」可恢复），不接特权助手、不弹管理员授权、不后台静默删除。")
            .font(SBFont.caption)
            .foregroundStyle(SBColor.text.tertiary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func shortPath(_ path: String) -> String {
        let home = NSHomeDirectory()
        return path.hasPrefix(home) ? "~" + path.dropFirst(home.count) : path
    }

    private func bytesText(_ value: UInt64) -> String {
        SBFormat.bytesInt(Int64(clamping: value))
    }

    // MARK: - 扫描

    private func startScan() {
        scanTask?.cancel()
        phase = .scanning
        scanStartedAt = Date()
        lastSummary = nil
        let service = self.service
        scanTask = Task {
            let scanned = await service.scan()
            guard !Task.isCancelled else { return }
            await MainActor.run {
                result = scanned
                selected = []
                scanStartedAt = nil
                phase = .scanned
            }
        }
    }

    private func cancelScan() {
        scanTask?.cancel()
        scanTask = nil
        scanStartedAt = nil
        phase = result == nil ? .idle : .scanned
        toasts.show(kind: .info, title: "已取消扫描", message: "未执行任何文件操作。", mergeKey: "disk-scan-cancel")
    }

    private func setCategory(_ category: DiskCleanupCategory, selected on: Bool) {
        for item in result?.items(in: category) ?? [] where item.isSelectable {
            if on { selected.insert(item.canonicalPath) } else { selected.remove(item.canonicalPath) }
        }
    }

    // MARK: - 移入废纸篓（批量路径只调 trashItem）

    private func askTrashSelected() {
        let targets = selectedItems
        guard !targets.isEmpty else { return }
        let perCategory = Dictionary(grouping: targets, by: \.category)
            .map { "\($0.key.displayName) \($0.value.count) 项" }
            .sorted()
            .joined(separator: " · ")
        let bytes = targets.reduce(UInt64(0)) { $0 + $1.allocatedBytes }
        var impacts: [SBImpactItem] = [
            SBImpactItem(label: "类别 / 数量", value: perCategory),
            SBImpactItem(label: "估算可移出", value: bytesText(bytes)),
            SBImpactItem(label: "释放时机", value: "同卷移入废纸篓需清空废纸篓后释放可用空间"),
            SBImpactItem(label: "授权", value: "用户级写入 · 应用内预确认（不弹管理员授权）")
        ]
        // t12：未测完体积的类别必须在确认框里披露，否则「估算可移出」会被当成准确值。
        let unsizedHit = DiskCleanupCategory.allCases.filter { category in
            unsized.contains(category) && targets.contains { $0.category == category }
        }
        if !unsizedHit.isEmpty {
            impacts.insert(SBImpactItem(label: "体积口径",
                                        value: "\(unsizedHit.map(\.displayName).joined(separator: "、")) 体积未测（扫描超时），估算可移出偏小；移入废纸篓本身不受影响"),
                           at: 2)
        }
        confirm = SBConfirmRequest(
            kind: .warning,
            systemImage: "trash",
            title: "将 \(targets.count) 项移入废纸篓？",
            message: "只调用 FileManager.trashItem 移入废纸篓，不永久删除；移动后可在废纸篓中「放回原处」恢复。",
            impacts: impacts,
            confirmCheckTitle: "我已复核以上类别、数量与体积",
            confirmTitle: "移入废纸篓",
            destructive: true,
            onConfirm: { await performTrash(targets) })
    }

    private func performTrash(_ targets: [DiskCleanupItem]) async -> String? {
        isBusy = true
        defer { isBusy = false }
        let started = Date()
        let trashSummary = await service.trash(targets)
        let elapsedMs = max(1, Int(Date().timeIntervalSince(started) * 1000))
        let perItemMs = max(1, elapsedMs / max(1, trashSummary.results.count))
        // J.6：每项一条审计（原路径 + 废纸篓路径 + 结果 + 耗时）。
        for outcome in trashSummary.results {
            audit(outcome, action: "移入废纸篓", durationMs: perItemMs)
        }
        await refreshAfterChange()
        let text = "成功 \(trashSummary.trashedCount) 项，跳过 \(trashSummary.skippedCount) 项"
            + (trashSummary.failedCount > 0 ? "，失败 \(trashSummary.failedCount) 项" : "")
            + " · \(bytesText(trashSummary.reclaimedBytes)) 已移入废纸篓"
        lastSummary = text
        toasts.show(kind: trashSummary.failedCount > 0 ? .warning : .info,
                    title: "磁盘清理完成", message: text, mergeKey: "disk-cleanup")
        return trashSummary.failedCount > 0 ? text : nil
    }

    // MARK: - 清空废纸篓（独立动作 + 独立强确认）

    /// 这是**真实**的永久删除：逐个 `removeItem` + 每项一条审计 + 不可恢复强确认（验收 J.10）。
    /// 之所以在 UI 层：核心层 `DiskCleanupService` 只允许 `trashItem`（永不 removeItem），
    /// 永久删除的唯一出口就在这里，不进入批量路径、不接特权助手。
    private func askEmptyTrash() {
        let scanned = trashItems.count
        confirm = SBConfirmRequest(
            kind: .danger,
            systemImage: "trash.slash",
            title: "永久清空废纸篓？",
            message: "清空后不可恢复：SysBox 会对 \(shortPath(service.roots.trash.path)) 下的每个条目执行永久删除（不经过废纸篓，也无法「放回原处」）。此动作不属于批量清理，需单独确认。",
            impacts: [
                SBImpactItem(label: "扫描命中的安装包", value: "\(scanned) 项 · \(bytesText(trashBytes))（仅供参考，清空范围是废纸篓全部条目）"),
                SBImpactItem(label: "可逆性", value: "不可恢复"),
                SBImpactItem(label: "授权", value: "用户级目录操作；~/.Trash 通常需完全磁盘访问权限")
            ],
            confirmCheckTitle: "我了解清空后不可恢复",
            confirmTitle: "清空废纸篓",
            destructive: true,
            onConfirm: { await performEmptyTrash() })
    }

    private func performEmptyTrash() async -> String? {
        isBusy = true
        defer { isBusy = false }
        let fm = FileManager.default
        let entries = Self.trashEntries(at: service.roots.trash)
        guard !entries.isEmpty else {
            let text = "未能读取废纸篓内容（可能需完全磁盘访问权限）"
            lastSummary = text
            return text
        }
        var removed = 0
        var failures: [String] = []
        for url in entries {
            let started = Date()
            do {
                try fm.removeItem(at: url)
                removed += 1
                audit(url: url, action: "清空废纸篓（永久删除）", result: .success,
                      detail: "永久删除，不可恢复", trashedPath: nil,
                      durationMs: max(1, Int(Date().timeIntervalSince(started) * 1000)))
            } catch {
                failures.append(url.lastPathComponent)
                audit(url: url, action: "清空废纸篓（永久删除）", result: .failure,
                      detail: error.localizedDescription, trashedPath: nil,
                      durationMs: max(1, Int(Date().timeIntervalSince(started) * 1000)))
            }
        }
        await refreshAfterChange()
        let text = "已永久删除 \(removed) 项"
            + (failures.isEmpty ? "" : "，\(failures.count) 项失败（多为需要完全磁盘访问权限）")
        lastSummary = text
        toasts.show(kind: failures.isEmpty ? .info : .warning, title: "清空废纸篓", message: text, mergeKey: "disk-empty-trash")
        return failures.isEmpty ? nil : text
    }

    private static func trashEntries(at trash: URL) -> [URL] {
        (try? FileManager.default.contentsOfDirectory(at: trash, includingPropertiesForKeys: nil, options: [])) ?? []
    }

    // MARK: - 刷新与审计

    private func refreshAfterChange() async {
        let rescanned = await service.scan()
        await MainActor.run {
            result = rescanned
            selected = []
            phase = .scanned
        }
        // 局部刷新磁盘摘要（存储概览卡片）。
        await store.refreshSystem()
    }

    private func audit(_ outcome: DiskCleanupTrashResult, action: String, durationMs: Int) {
        switch outcome.outcome {
        case .trashed(let trashedURL):
            audit(url: outcome.item.url, action: action, result: .success,
                  detail: "可恢复：废纸篓「放回原处」", trashedPath: trashedURL.path, durationMs: durationMs)
        case .skipped(let reason):
            audit(url: outcome.item.url, action: action, result: .degraded,
                  detail: "跳过：\(reason.displayName)", trashedPath: nil, durationMs: durationMs)
        case .failed(let reason):
            audit(url: outcome.item.url, action: action, result: .failure,
                  detail: reason, trashedPath: nil, durationMs: durationMs)
        }
    }

    private func audit(url: URL, action: String, result: AuditResult, detail: String, trashedPath: String?, durationMs: Int) {
        guard store.settings.auditLoggingEnabled else { return }
        store.auditLogger.log(
            module: "D7 磁盘清理",
            action: action,
            target: url.path,
            result: result,
            rollbackState: .notApplicable,
            privilegeLevel: .L1,
            authorizationMethod: .userPreconfirmation,
            detail: detail,
            fullTargetPath: url.path,
            trashedURLPath: trashedPath,
            durationMs: durationMs
        )
    }
}
