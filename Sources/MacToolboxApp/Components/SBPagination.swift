// SBPagination.swift — 列表底部分页（UI-REDESIGN §2）
// 默认 50 条/页（25/50/100 可选）；页码 1-based，始终钳制在 [1, pageCount]。
// 表格只渲染当前页切片，搜索/筛选/排序变化由调用方重置到第 1 页并滚回顶部。

import SwiftUI
import AppKit
import os

struct SBPager: Equatable {
    static let sizes = [25, 50, 100]

    var pageSize: Int = 50
    var page: Int = 1

    func pageCount(total: Int) -> Int {
        max(1, (max(0, total) + pageSize - 1) / pageSize)
    }

    /// 越界页（数据变少 / 筛选后）收回到最后一页。
    func clamped(total: Int) -> SBPager {
        var copy = self
        copy.page = min(max(1, page), pageCount(total: total))
        return copy
    }

    func range(total: Int) -> Range<Int> {
        let start = min(max(0, total), (min(max(1, page), pageCount(total: total)) - 1) * pageSize)
        return start..<min(max(0, total), start + pageSize)
    }

    func slice<T>(_ items: [T]) -> ArraySlice<T> {
        items[range(total: items.count)]
    }
}

/// 粘性分页栏（40 pt，顶部 1 pt 分隔线）：左侧统计、中间翻页、右侧每页条数。
struct SBPaginationBar: View {
    let total: Int
    let pager: SBPager
    var unit: String = "项"
    /// ⌘G 聚焦页码框：由菜单快捷键广播递增（验收矩阵 R3.8）。
    var focusTrigger: Int = 0
    let onChange: (SBPager) -> Void

    @State private var pageText = ""
    @FocusState private var pageFocused: Bool

    private var pageCount: Int { pager.pageCount(total: total) }
    private var current: Int { min(max(1, pager.page), pageCount) }
    private var lower: Int { total == 0 ? 0 : (current - 1) * pager.pageSize + 1 }
    private var upper: Int { min(total, current * pager.pageSize) }

    var body: some View {
        HStack(spacing: SBSpace.s2) {
            Text("共 \(total) \(unit) · 当前第 \(lower)–\(upper) \(unit)")
                .font(SBFont.caption)
                .foregroundStyle(SBColor.text.secondary)
                .monospacedDigit()
                .lineLimit(1)

            Spacer(minLength: SBSpace.s2)

            SBIconButton(systemImage: "chevron.left", label: "上一页",
                         help: "上一页（⌥←）", isEnabled: current > 1) {
                onChange(SBPager(pageSize: pager.pageSize, page: current - 1))
            }
            pageField
            Text("/ 共 \(pageCount) 页")
                .font(SBFont.caption)
                .foregroundStyle(SBColor.text.tertiary)
                .monospacedDigit()
                .fixedSize()
            SBIconButton(systemImage: "chevron.right", label: "下一页",
                         help: "下一页（⌥→）", isEnabled: current < pageCount) {
                onChange(SBPager(pageSize: pager.pageSize, page: current + 1))
            }

            Spacer(minLength: SBSpace.s2)

            Menu {
                ForEach(SBPager.sizes, id: \.self) { size in
                    Button("\(size) 条/页") {
                        // 换页大小时回到第 1 页：保持「从头看」的可预期行为。
                        onChange(SBPager(pageSize: size, page: 1))
                    }
                }
            } label: {
                Text("\(pager.pageSize) 条/页")
                    .font(SBFont.caption)
                    .foregroundStyle(SBColor.text.secondary)
                    .fixedSize()
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("每页条数（25 / 50 / 100）")
            .accessibilityLabel("每页 \(pager.pageSize) 条")
        }
        .padding(.horizontal, SBSpace.s3)
        .frame(height: 40)
        .background(SBColor.bg.surface)
        .overlay(alignment: .top) {
            Rectangle().fill(SBColor.border.hairline).frame(height: 1)
        }
        .onAppear { pageText = "\(current)" }
        .onChange(of: current) { _, newValue in
            if !pageFocused { pageText = "\(newValue)" }
        }
        .onChange(of: focusTrigger) { _, _ in
            guard focusTrigger > 0 else { return }
            pageFocused = true
        }
    }

    private var pageField: some View {
        TextField("", text: $pageText)
            .textFieldStyle(.plain)
            .font(SBFont.monoS)
            .multilineTextAlignment(.center)
            .foregroundStyle(SBColor.text.primary)
            .frame(width: 44, height: 22)
            .background(SBColor.bg.sunken, in: RoundedRectangle(cornerRadius: SBRadius.xs, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: SBRadius.xs, style: .continuous)
                    .strokeBorder(pageFocused ? SBColor.accent.focusRing : SBColor.border.hairline, lineWidth: 1)
            }
            .focused($pageFocused)
            .onSubmit(commitPage)
            .onChange(of: pageFocused) { _, focused in
                if !focused { commitPage() }
            }
            .help("输入页码后回车跳转")
            .accessibilityLabel("当前第 \(current) 页，共 \(pageCount) 页")
    }

    private func commitPage() {
        defer { pageText = "\(current)" }
        guard let value = Int(pageText.trimmingCharacters(in: .whitespaces)) else { return }
        let target = min(max(1, value), pageCount)
        guard target != current else { return }
        onChange(SBPager(pageSize: pager.pageSize, page: target))
    }
}

/// ⌥← / ⌥→ 翻页：由「导航」菜单的快捷键广播，页面监听通知（菜单键等价物比本地 NSEvent 监听可靠，
/// 且能在菜单里被用户发现）。
extension Notification.Name {
    static let sbPagerPrev = Notification.Name("sb.pager.prev")
    static let sbPagerNext = Notification.Name("sb.pager.next")
    static let sbPagerFocus = Notification.Name("sb.pager.focus")
}

/// 翻页打点（验收矩阵 R3.5）：成对 `begin`（页码提交）→ `end`（新页首行出现）。
///
/// 口径：只覆盖 App 侧「换页 → 新内容入场」，不含 AX 焦点更新（`AXPress` 的上界由 timedpress 另记）。
/// 页码统一按 `clamped` 后的值打点，避免出现「page=24 / 共 23 页」这类越界读数。
@MainActor
enum SBPagerSignpost {
    static let log = OSLog(subsystem: "com.sysbox.sysbox", category: .pointsOfInterest)

    private static var pending = false

    static func pageChangeBegin(_ pager: SBPager, total: Int) {
        if pending { pageChangeEnd() }
        let clamped = pager.clamped(total: total)
        pending = true
        os_signpost(.begin, log: log, name: "PageChange",
                    "page=%d size=%d pages=%d total=%d",
                    clamped.page, clamped.pageSize, clamped.pageCount(total: total), total)
    }

    static func pageChangeEnd() {
        guard pending else { return }
        pending = false
        os_signpost(.end, log: log, name: "PageChange")
    }
}
