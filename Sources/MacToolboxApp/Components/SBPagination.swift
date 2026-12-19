// SBPagination.swift — 列表底部分页（UI-REDESIGN §2）
// 默认 50 条/页（25/50/100 可选）；页码 1-based，始终钳制在 [1, pageCount]。
// 表格只渲染当前页切片，搜索/筛选/排序变化由调用方重置到第 1 页并滚回顶部。

import SwiftUI
import AppKit
import os

struct SBPager: Equatable {
    /// 每页条数候选；`0` 表示「全部」（不切页）。默认 25 / 50 / 100。
    static let sizes = [25, 50, 100]
    static let all = 0

    var pageSize: Int = 50
    var page: Int = 1
    /// 该列表的可选每页条数（网络接口 12/24/全部、审计 20/50/100、进程 25/50/100）。
    var pageSizes: [Int] = SBPager.sizes

    func pageCount(total: Int) -> Int {
        pageSize <= 0 ? 1 : max(1, (max(0, total) + pageSize - 1) / pageSize)
    }

    /// 越界页（数据变少 / 筛选后）收回到最后一页。
    func clamped(total: Int) -> SBPager {
        var copy = self
        copy.page = min(max(1, page), pageCount(total: total))
        return copy
    }

    func range(total: Int) -> Range<Int> {
        let count = max(0, total)
        guard pageSize > 0 else { return 0..<count }
        let start = min(count, (min(max(1, page), pageCount(total: total)) - 1) * pageSize)
        return start..<min(count, start + pageSize)
    }

    func slice<T>(_ items: [T]) -> ArraySlice<T> {
        items[range(total: items.count)]
    }

    static func sizeLabel(_ size: Int) -> String {
        size <= 0 ? "全部" : "\(size) 条/页"
    }
}

/// 粘性分页栏（40 pt，顶部 1 pt 分隔线）：左侧统计、中间翻页、右侧每页条数。
struct SBPaginationBar: View {
    let total: Int
    let pager: SBPager
    var unit: String = "项"
    /// 左侧统计之后的补充信息（进程页的架构闭合统计 + 上次更新）。
    var extraMeta: String? = nil
    /// ⌘G 聚焦页码框：由菜单快捷键广播递增（验收矩阵 R3.8）。
    var focusTrigger: Int = 0
    let onChange: (SBPager) -> Void

    @State private var pageText = ""
    @FocusState private var pageFocused: Bool

    private var pageCount: Int { pager.pageCount(total: total) }
    private var current: Int { min(max(1, pager.page), pageCount) }
    private var lower: Int { total == 0 ? 0 : (pager.pageSize <= 0 ? 1 : (current - 1) * pager.pageSize + 1) }
    private var upper: Int { pager.pageSize <= 0 ? total : min(total, current * pager.pageSize) }

    /// 翻页 / 换条数：保留 pageSizes 等其余字段。
    private func moved(to page: Int) -> SBPager {
        var next = pager
        next.page = page
        return next
    }

    private func resized(_ size: Int) -> SBPager {
        var next = pager
        next.pageSize = size
        next.page = 1   // 换条数回到第 1 页：保持「从头看」的可预期行为
        return next
    }

    var body: some View {
        HStack(spacing: SBSpace.s2) {
            // 带 extraMeta（进程页：架构闭合 + 上次更新）时，左段只留总数——页码范围由中间分页器表达，
            // 否则 960 窗一条 40 pt 栏放不下三段文字（P2-3）。
            Text(extraMeta == nil ? "共 \(total) \(unit) · 当前第 \(lower)–\(upper) \(unit)" : "共 \(total) \(unit)")
                .font(SBFont.caption)
                .foregroundStyle(SBColor.text.secondary)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.85)

            if let extraMeta {
                Text(extraMeta)
                    .font(SBFont.caption)
                    .foregroundStyle(SBColor.text.tertiary)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }

            Spacer(minLength: SBSpace.s2)

            SBIconButton(systemImage: "chevron.left", label: "上一页",
                         help: "上一页（⌥←）", isEnabled: current > 1) {
                onChange(moved(to: current - 1))
            }
            pageField
            Text("/ 共 \(pageCount) 页")
                .font(SBFont.caption)
                .foregroundStyle(SBColor.text.tertiary)
                .monospacedDigit()
                .fixedSize()
            SBIconButton(systemImage: "chevron.right", label: "下一页",
                         help: "下一页（⌥→）", isEnabled: current < pageCount) {
                onChange(moved(to: current + 1))
            }

            Spacer(minLength: SBSpace.s2)

            Menu {
                ForEach(pager.pageSizes, id: \.self) { size in
                    Button(SBPager.sizeLabel(size)) { onChange(resized(size)) }
                }
            } label: {
                // P2-4：菜单箭头必须可见——`.menuIndicator(.hidden)` 会连系统箭头一起藏掉，
                // 所以自己画 `chevron.up.chevron.down` 并给控件加边界，让「可下拉」一眼可认。
                HStack(spacing: 4) {
                    Text(SBPager.sizeLabel(pager.pageSize))
                        .font(SBFont.caption)
                        .foregroundStyle(SBColor.text.secondary)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(SBColor.text.tertiary)
                }
                .padding(.horizontal, 6)
                .frame(height: 22)
                .background(SBColor.bg.sunken, in: RoundedRectangle(cornerRadius: SBRadius.xs, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: SBRadius.xs, style: .continuous)
                        .strokeBorder(SBColor.border.control, lineWidth: 1)
                }
                .fixedSize()
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("每页条数（" + pager.pageSizes.map { $0 <= 0 ? "全部" : "\($0)" }.joined(separator: " / ") + "）")
            .accessibilityLabel(pager.pageSize <= 0 ? "每页显示全部" : "每页 \(pager.pageSize) 条")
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
        onChange(moved(to: target))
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
