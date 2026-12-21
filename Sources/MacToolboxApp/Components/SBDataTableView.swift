// SBDataTableView.swift — AppKit 岛：NSTableView 行渲染（进程表原型，v0.8 Batch 3）
//
// 设计边界（PRD/领队口径）：
// - 只做「行渲染 + 点击选中 + 右键菜单」；排序、分页、筛选、检查器仍由 SwiftUI 与现有 rows 驱动。
// - 纯 AppKit 单元格（NSTableCellView / NSView 自绘），**不使用 NSHostingView**；固定行高，单元格复用。
// - 点击只写选中（不滚动）；只有外部跳转（命令面板 / 总览 Top 5）才 scrollRowToVisible。
// - 颜色全部取自 DesignTokens（动态 NSColor，随浅/深色切换）；图标取 SBAppIconStore 的 72px 缩略图。

import SwiftUI
import AppKit

// MARK: - 行数据（调用方算好文案，AppKit 只负责画）

enum SBDataTableTint: Equatable {
    case primary, secondary, tertiary, warning, info, success, disabled
}

struct SBDataTableRow: Identifiable, Equatable {
    let id: Int32
    var appBundlePath: String?
    var appName: String
    var name: String
    var symbol: String
    var pidText: String
    /// 0…100（单核可超 100，条宽按 100% 截断）。
    var cpuPercent: Double
    var cpuText: String
    var memoryText: String
    var archText: String?
    var archTint: SBDataTableTint = .secondary
    var networkText: String?
    var networkTint: SBDataTableTint = .primary
    var userText: String?
    var isProtected: Bool = false
    var isSuspended: Bool = false
    var appTip: String?
    var nameTip: String?
    var archTip: String?
    var networkTip: String?
    var userTip: String?
    var executablePath: String?
}

enum SBDataTableMenuAction: Equatable {
    case details
    case copyPID
    case copyName
    case revealInFinder
}

// MARK: - 表格视图

struct SBDataTableView: NSViewRepresentable {
    var rows: [SBDataTableRow]
    /// 宽表：显示架构 / 网络 / 用户三列（与 SwiftUI 表头同一断点 1040 pt）。
    var wide: Bool
    var selectedID: Int32?
    /// 外部跳转：滚到该行并选中（点击行不会触发）。
    var revealID: Int32?
    /// 外部跳转的高亮闪烁（0.8 s 后自动消失）。
    var flashID: Int32?
    /// 翻页 / 筛选后回到表格顶部。
    var scrollTopToken: Int = 0
    var accessibilityLabel: String = "进程列表"
    /// 表格真实宽度回传（列断点用；窗口放大时 SwiftUI 的 background GeometryReader 不保证重发）。
    var onWidthChange: (CGFloat) -> Void = { _ in }
    /// SwiftUI 容器宽度：弹性名称列在 `updateNSView` 里按它设定（布局期不碰列宽，避免布局递归）。
    var containerWidth: CGFloat? = nil
    var onSelect: (Int32) -> Void
    var onMenuAction: (SBDataTableMenuAction, Int32) -> Void

    static let rowHeight: CGFloat = 32
    /// 跨页面重建保留同一张 NSTableView：切回进程页不再重新创建列/行视图（只 reload 一次）。
    private static var cachedTable: SBAppKitTableView?

    // 列宽与 SwiftUI 表头一一对应（表头仍在 SwiftUI 侧渲染）。
    static let appWidth: CGFloat = 156
    static let pidWidth: CGFloat = 56
    static let cpuWidth: CGFloat = 96
    static let memoryWidth: CGFloat = 88
    static let archWidth: CGFloat = 118
    static let networkWidth: CGFloat = 168
    static let userWidth: CGFloat = 92

    private enum ColumnID {
        static let app = NSUserInterfaceItemIdentifier("app")
        static let name = NSUserInterfaceItemIdentifier("name")
        static let pid = NSUserInterfaceItemIdentifier("pid")
        static let cpu = NSUserInterfaceItemIdentifier("cpu")
        static let memory = NSUserInterfaceItemIdentifier("memory")
        static let arch = NSUserInterfaceItemIdentifier("arch")
        static let network = NSUserInterfaceItemIdentifier("network")
        static let user = NSUserInterfaceItemIdentifier("user")
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSScrollView {
        let coordinator = context.coordinator
        let isReused = Self.cachedTable != nil
        let table = Self.cachedTable ?? SBAppKitTableView()
        Self.cachedTable = table
        table.removeFromSuperview()
        table.headerView = nil
        table.rowHeight = Self.rowHeight
        table.intercellSpacing = .zero
        table.style = .plain
        table.gridStyleMask = []
        table.backgroundColor = .clear
        table.selectionHighlightStyle = .none
        table.allowsEmptySelection = true
        table.allowsMultipleSelection = false
        table.allowsColumnReordering = false
        table.allowsColumnResizing = false
        table.columnAutoresizingStyle = .noColumnAutoresizing
        table.focusRingType = .none
        table.dataSource = coordinator
        table.delegate = coordinator
        table.menuProvider = { [weak coordinator] row in coordinator?.menu(forRow: row) }
        table.target = coordinator
        table.action = #selector(Coordinator.handleRowAction(_:))
        table.setAccessibilityLabel(accessibilityLabel)
        table.setAccessibilityRole(.table)

        if !isReused {
            for column in Self.makeColumns() { table.addTableColumn(column) }
        }

        let scroll = SBAppKitTableScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay   // 不占布局宽度：否则滚动条显隐会让弹性列宽反复抖动
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.hasHorizontalScroller = false
        scroll.contentInsets = NSEdgeInsets(top: 0, left: 12, bottom: 0, right: 12)
        scroll.nameColumn = table.tableColumn(withIdentifier: ColumnID.name)
        scroll.tableWidthProvider = { [weak table] in table?.tableColumns.reduce(CGFloat(0)) { $0 + ($1.isHidden ? 0 : $1.width) } ?? 0 }
        scroll.onWidthChange = { [weak coordinator] width in coordinator?.reportWidth(width) }

        coordinator.tableView = table
        coordinator.rows = rows
        coordinator.applyWide(wide, to: table)
        if let containerWidth, containerWidth >= 200 {
            coordinator.setNameColumnWidth(containerWidth - 24, in: table)   // 24 = 左右 contentInsets
        }
        coordinator.onSelect = onSelect
        coordinator.onMenuAction = onMenuAction
        table.reloadData()
        coordinator.syncSelection(selectedID, in: table)
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        let coordinator = context.coordinator
        guard let table = coordinator.tableView else { return }
        coordinator.onSelect = onSelect
        coordinator.onMenuAction = onMenuAction
        coordinator.onWidthChange = onWidthChange
        coordinator.applyWide(wide, to: table)
        if let containerWidth, containerWidth >= 200 {
            coordinator.setNameColumnWidth(containerWidth - 24, in: table)   // 24 = 左右 contentInsets
        }
        table.menuProvider = { [weak coordinator] row in coordinator?.menu(forRow: row) }
        table.target = coordinator
        table.action = #selector(Coordinator.handleRowAction(_:))

        if coordinator.rows != rows {
            coordinator.rows = rows
            // 50 行整表重载（NSTableView 只重建可见 cell）；滚动位置保持不变。
            table.reloadData()
        }
        coordinator.syncSelection(selectedID, in: table)

        if let revealID, coordinator.lastRevealID != revealID,
           let index = rows.firstIndex(where: { $0.id == revealID }) {
            coordinator.lastRevealID = revealID
            table.scrollRowToVisible(index)
        }
        if coordinator.lastScrollTopToken != scrollTopToken {
            coordinator.lastScrollTopToken = scrollTopToken
            table.scroll(NSPoint(x: 0, y: 0))
        }
        if flashID == nil { coordinator.lastFlashID = nil }   // 同一 PID 连续跳转也能再次闪烁
        if let flashID, coordinator.lastFlashID != flashID,
           let index = rows.firstIndex(where: { $0.id == flashID }) {
            coordinator.lastFlashID = flashID
            (table.rowView(atRow: index, makeIfNecessary: false) as? SBDataTableRowView)?.flash()
        }
    }

    private static func makeColumns() -> [NSTableColumn] {
        func make(_ id: NSUserInterfaceItemIdentifier, _ width: CGFloat) -> NSTableColumn {
            let column = NSTableColumn(identifier: id)
            column.width = width
            column.minWidth = width
            column.maxWidth = width
            column.resizingMask = []
            return column
        }
        let name = NSTableColumn(identifier: ColumnID.name)
        name.minWidth = 180
        name.maxWidth = 4000
        name.resizingMask = []
        return [
            make(ColumnID.app, appWidth),
            name,
            make(ColumnID.pid, pidWidth),
            make(ColumnID.cpu, cpuWidth),
            make(ColumnID.memory, memoryWidth),
            make(ColumnID.arch, archWidth),
            make(ColumnID.network, networkWidth),
            make(ColumnID.user, userWidth)
        ]
    }

    // MARK: - Coordinator

    @MainActor
    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate {
        var rows: [SBDataTableRow] = []
        weak var tableView: SBAppKitTableView?
        var onSelect: (Int32) -> Void = { _ in }
        var onMenuAction: (SBDataTableMenuAction, Int32) -> Void = { _, _ in }
        var onWidthChange: (CGFloat) -> Void = { _ in }
        private var reportedWidth: CGFloat = 0
        private var widthReportScheduled = false

        /// 布局阶段的宽度变化：合并到下一轮主循环再写 SwiftUI 状态（避免「布局中改状态」）。
        func reportWidth(_ width: CGFloat) {
            guard abs(width - reportedWidth) >= 1, !widthReportScheduled else { return }
            reportedWidth = width
            widthReportScheduled = true
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.widthReportScheduled = false
                self.onWidthChange(width)
            }
        }
        var lastRevealID: Int32?
        var lastFlashID: Int32?
        var lastScrollTopToken = 0
        /// 程序化同步选中时抑制回调（避免「同步选中 → 回调 → 再写回」的自激）。
        private var suppressSelectionCallback = false
        /// 已经发过图标请求的包（同一包一屏出现几十次只请求一次）。
        private var requestedIcons: Set<String> = []

        func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

        func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
            SBDataTableRowView()
        }

        private var lastNotifiedPID: Int32?
        private var lastNotifyAt: CFAbsoluteTime = 0

        private func notifySelection(row: Int) {
            guard row >= 0, row < rows.count else { return }
            let pid = rows[row].id
            let now = CFAbsoluteTimeGetCurrent()
            if pid == lastNotifiedPID, now - lastNotifyAt < 0.12 { return }
            lastNotifiedPID = pid
            lastNotifyAt = now
            onSelect(pid)
        }

        func tableViewSelectionDidChange(_ notification: Notification) {
            guard !suppressSelectionCallback,
                  let table = notification.object as? NSTableView else { return }
            notifySelection(row: table.selectedRow)
        }

        /// 点击已选中行不会触发 selectionDidChange；target/action 在 mouseUp 后触发，补开检查器。
        @objc func handleRowAction(_ sender: NSTableView) {
            let row = sender.clickedRow
            guard row >= 0, row < rows.count,
                  sender.selectedRowIndexes == IndexSet(integer: row),
                  let event = NSApp.currentEvent,
                  event.clickCount == 1,
                  event.modifierFlags.intersection([.command, .shift, .control]).isEmpty else { return }
            notifySelection(row: row)
        }

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            guard row < rows.count, let identifier = tableColumn?.identifier else { return nil }
            let item = rows[row]
            let isSelected = tableView.selectedRowIndexes.contains(row)
            switch identifier {
            case ColumnID.app:
                let cell = tableView.dequeueCell(SBAppCell.self)
                cell.configure(item: item, isSelected: isSelected) { [weak self] bundlePath in
                    self?.requestIcon(bundlePath: bundlePath, row: row)
                }
                return cell
            case ColumnID.name:
                let cell = tableView.dequeueCell(SBNameCell.self)
                cell.configure(item: item, isSelected: isSelected)
                return cell
            case ColumnID.pid:
                let cell = tableView.dequeueCell(SBTextCell.self)
                cell.configure(text: item.pidText, font: Self.monoFont, color: .secondary,
                               alignment: .right, tip: nil)
                return cell
            case ColumnID.cpu:
                let cell = tableView.dequeueCell(SBCPUxCell.self)
                cell.configure(percent: item.cpuPercent, text: item.cpuText)
                return cell
            case ColumnID.memory:
                let cell = tableView.dequeueCell(SBTextCell.self)
                cell.configure(text: item.memoryText, font: Self.monoFont, color: .primary,
                               alignment: .right, tip: nil)
                return cell
            case ColumnID.arch:
                let cell = tableView.dequeueCell(SBTextCell.self)
                cell.configure(text: item.archText ?? "—", font: Self.monoFont, color: item.archTint,
                               alignment: .left, tip: item.archTip, leadingInset: 10)
                return cell
            case ColumnID.network:
                let cell = tableView.dequeueCell(SBTextCell.self)
                cell.configure(text: item.networkText ?? "—", font: Self.monoFont, color: item.networkTint,
                               alignment: .right, tip: item.networkTip)
                return cell
            case ColumnID.user:
                let cell = tableView.dequeueCell(SBTextCell.self)
                cell.configure(text: item.userText ?? "—", font: Self.monoFont, color: .secondary,
                               alignment: .right, tip: item.userTip)
                return cell
            default:
                return nil
            }
        }

        func syncSelection(_ id: Int32?, in table: NSTableView) {
            let target = id.flatMap { pid in rows.firstIndex(where: { $0.id == pid }) }
            let current = table.selectedRow
            guard let target else {
                if current >= 0 {
                    suppressSelectionCallback = true
                    table.deselectAll(nil)
                    suppressSelectionCallback = false
                }
                return
            }
            guard current != target else { return }
            suppressSelectionCallback = true
            table.selectRowIndexes(IndexSet(integer: target), byExtendingSelection: false)
            suppressSelectionCallback = false
        }

        /// 弹性名称列 = 容器宽度 − 固定列之和；只在这里改宽度（SwiftUI update 阶段，非布局期）。
        func setNameColumnWidth(_ available: CGFloat, in table: NSTableView) {
            guard let nameColumn = table.tableColumn(withIdentifier: NSUserInterfaceItemIdentifier("name")) else { return }
            let fixed = table.tableColumns.reduce(CGFloat(0)) { partial, column in
                guard column.identifier != nameColumn.identifier, !column.isHidden else { return partial }
                return partial + column.width
            }
            let width = max(180, available - fixed)
            if abs(nameColumn.width - width) > 0.5 {
                nameColumn.width = width
            }
        }

        func applyWide(_ wide: Bool, to table: NSTableView) {
            for id in [NSUserInterfaceItemIdentifier("arch"), .init("network"), .init("user")] {
                table.tableColumn(withIdentifier: id)?.isHidden = !wide
            }
        }

        func menu(forRow row: Int) -> NSMenu? {
            guard row >= 0, row < rows.count else { return nil }
            let item = rows[row]
            let menu = NSMenu()
            func add(_ title: String, _ action: SBDataTableMenuAction, enabled: Bool = true) {
                let entry = NSMenuItem(title: title, action: #selector(handleMenu(_:)), keyEquivalent: "")
                entry.target = self
                entry.representedObject = MenuPayload(action: action, pid: item.id)
                entry.isEnabled = enabled
                menu.addItem(entry)
            }
            add("查看详情", .details)
            menu.addItem(.separator())
            add("复制 PID", .copyPID)
            add("复制进程名", .copyName)
            if item.executablePath != nil {
                menu.addItem(.separator())
                add("在 Finder 中显示", .revealInFinder)
            }
            return menu
        }

        private struct MenuPayload {
            let action: SBDataTableMenuAction
            let pid: Int32
        }

        @objc private func handleMenu(_ sender: NSMenuItem) {
            guard let payload = sender.representedObject as? MenuPayload else { return }
            if payload.action == .details, let table = tableView,
               let index = rows.firstIndex(where: { $0.id == payload.pid }) {
                suppressSelectionCallback = true
                table.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
                suppressSelectionCallback = false
            }
            onMenuAction(payload.action, payload.pid)
        }

        private func requestIcon(bundlePath: String, row: Int) {
            guard !requestedIcons.contains(bundlePath) else { return }
            requestedIcons.insert(bundlePath)
            Task { @MainActor [weak self] in
                let image = await SBAppIconStore.shared.icon(for: bundlePath)
                guard let self else { return }
                if image == nil { self.requestedIcons.remove(bundlePath) }
                guard let table = self.tableView else { return }
                // 只刷应用列：其它列不因图标到达而重排。
                table.reloadData(forRowIndexes: IndexSet(integersIn: 0..<self.rows.count),
                                 columnIndexes: IndexSet(integer: 0))
            }
        }

        static let monoFont = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
    }
}

// MARK: - 调色（DesignTokens → 动态 NSColor）

@MainActor
enum SBTableTheme {
    static var textPrimary: NSColor { NSColor(SBColor.text.primary) }
    static var textSecondary: NSColor { NSColor(SBColor.text.secondary) }
    static var textTertiary: NSColor { NSColor(SBColor.text.tertiary) }
    static var danger: NSColor { NSColor(SBColor.status.warning.text) }
    static var info: NSColor { NSColor(SBColor.status.info.text) }
    static var hairline: NSColor { NSColor(SBColor.border.hairline) }
    static var hover: NSColor { NSColor(SBColor.bg.hover) }
    static var accentBar: NSColor { NSColor(SBColor.accent.text) }
    static var cpuTrack: NSColor { NSColor(SBColor.trace.primary).withAlphaComponent(0.14) }
    static var cpuFill: NSColor { NSColor(SBColor.trace.primary) }
    static var flash: NSColor { NSColor(SBColor.accent.fill).withAlphaComponent(0.12) }

    static func selection(appearance: NSAppearance) -> NSColor {
        let scheme: ColorScheme = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? .dark : .light
        return NSColor(SBColor.accent.selection(for: scheme))
    }

    static func color(_ tint: SBDataTableTint) -> NSColor {
        switch tint {
        case .primary: return textPrimary
        case .secondary: return textSecondary
        case .tertiary: return textTertiary
        case .warning: return danger
        case .info: return info
        case .success: return NSColor(SBColor.status.success.text)
        case .disabled: return NSColor(SBColor.text.disabled)
        }
    }

    /// 状态圆点用 fill 色（与 SwiftUI 行的圆点一致）。
    static func dotColor(_ tint: SBDataTableTint) -> NSColor {
        switch tint {
        case .success: return NSColor(SBColor.status.success.fill)
        case .warning: return NSColor(SBColor.status.warning.fill)
        default: return color(tint)
        }
    }
}

// MARK: - NSScrollView（弹性名称列）

final class SBAppKitTableScrollView: NSScrollView {
    var nameColumn: NSTableColumn?
    var tableWidthProvider: (() -> CGFloat)?
    var onWidthChange: ((CGFloat) -> Void)?

    override func layout() {
        super.layout()
        // 只上报宽度，不在布局期改列宽：改列宽会重新触发布局，形成递归（实测窗口缩放后进程异常退出）。
        onWidthChange?(bounds.width - contentInsets.left - contentInsets.right)
    }
}

// MARK: - NSTableView（右键菜单按行）

final class SBAppKitTableView: NSTableView {
    var menuProvider: ((Int) -> NSMenu?)?

    override func menu(for event: NSEvent) -> NSMenu? {
        let point = convert(event.locationInWindow, from: nil)
        let row = self.row(at: point)
        guard row >= 0 else { return nil }
        return menuProvider?(row)
    }
}

extension NSTableView {
    func dequeueCell<T: SBDataTableCell>(_ type: T.Type) -> T {
        let identifier = NSUserInterfaceItemIdentifier(String(describing: type))
        if let reused = makeView(withIdentifier: identifier, owner: nil) as? T { return reused }
        let cell = T()
        cell.identifier = identifier
        return cell
    }
}

// MARK: - 行视图（自绘选中 / 悬停 / 闪烁 / 分隔线）

final class SBDataTableRowView: NSTableRowView {
    override var isSelected: Bool {
        didSet { if isSelected != oldValue { needsDisplay = true } }
    }
    private var hovered = false {
        didSet { if hovered != oldValue { needsDisplay = true } }
    }
    private var flashActive = false {
        didSet { needsDisplay = true }
    }
    private var trackingArea: NSTrackingArea?

    override var isEmphasized: Bool {
        get { true }
        set {}   // 选中色自绘，不被系统强调态覆盖
    }

    func flash() {
        flashActive = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            self?.flashActive = false
        }
    }

    override func drawBackground(in dirtyRect: NSRect) {
        if isSelected {
            SBTableTheme.selection(appearance: effectiveAppearance).setFill()
            bounds.fill()
        } else if hovered {
            SBTableTheme.hover.setFill()
            bounds.fill()
        }
        if flashActive {
            SBTableTheme.flash.setFill()
            bounds.fill()
        }
        // 选中胶囊：画在名称列左缘（与 SwiftUI 行同位置）
        if isSelected, let table = hostingTableView() {
            let column = table.column(withIdentifier: NSUserInterfaceItemIdentifier("name"))
            if column >= 0, table.tableColumns.indices.contains(column) {
                let x = table.rect(ofColumn: column).minX
                let bar = NSRect(x: x, y: (bounds.height - 16) / 2, width: 3, height: 16)
                SBTableTheme.accentBar.setFill()
                NSBezierPath(roundedRect: bar, xRadius: 1.5, yRadius: 1.5).fill()
            }
        }
    }

    override func drawSeparator(in dirtyRect: NSRect) {
        SBTableTheme.hairline.setFill()
        NSRect(x: 40, y: 0, width: max(0, bounds.width - 40), height: 1).fill()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(rect: .zero,
                                  options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                                  owner: self)
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) { hovered = true }
    override func mouseExited(with event: NSEvent) { hovered = false }
}

private extension Int {
    var nonNegative: Bool { self >= 0 }
}

extension NSView {
    /// 向上找到宿主 NSTableView（单元格复用场景没有直接的 table 引用）。
    func hostingTableView() -> NSTableView? {
        var view: NSView? = self
        while let current = view {
            if let table = current as? NSTableView { return table }
            view = current.superview
        }
        return nil
    }
}

// MARK: - 单元格基类

class SBDataTableCell: NSTableCellView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setup()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setup()
    }

    func setup() {}

    func makeLabel() -> NSTextField {
        let label = NSTextField(labelWithString: "")
        label.lineBreakMode = .byTruncatingTail
        label.maximumNumberOfLines = 1
        label.cell?.truncatesLastVisibleLine = true
        label.translatesAutoresizingMaskIntoConstraints = false
        return label
    }
}

// MARK: - 应用列（18×18 图标 + 应用名）

final class SBAppCell: SBDataTableCell {
    private let icon = NSImageView()
    private let label = NSTextField(labelWithString: "")
    private var lastAppName = ""
    private var lastSymbol: String?
    private var lastBundlePath: String?

    override func setup() {
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.wantsLayer = true
        label.lineBreakMode = .byTruncatingTail
        label.maximumNumberOfLines = 1
        label.translatesAutoresizingMaskIntoConstraints = false
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        addSubview(icon)
        addSubview(label)
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: leadingAnchor),
            icon.centerYAnchor.constraint(equalTo: centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 18),
            icon.heightAnchor.constraint(equalToConstant: 18),
            label.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 6),
            label.trailingAnchor.constraint(equalTo: trailingAnchor),
            label.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
    }

    func configure(item: SBDataTableRow, isSelected: Bool, requestIcon: @escaping (String) -> Void) {
        if item.appName != lastAppName {
            lastAppName = item.appName
            label.stringValue = item.appName
            label.font = .systemFont(ofSize: 13)
            label.textColor = SBTableTheme.textSecondary
            toolTip = item.appTip
            setAccessibilityLabel(item.appTip ?? item.appName)
        }

        if let path = item.appBundlePath, let cached = SBAppIconStore.shared.cachedIcon(for: path) {
            if lastBundlePath != path || lastSymbol != nil {
                lastBundlePath = path; lastSymbol = nil
                icon.image = cached
                icon.contentTintColor = nil
            }
        } else if let path = item.appBundlePath {
            // 不在主线程同步问 LaunchServices；先占位，异步图标到达后 reload 应用列。
            if lastBundlePath != path || lastSymbol != nil {
                lastBundlePath = path; lastSymbol = item.symbol
                icon.image = Self.symbolImage(item.symbol)
                icon.contentTintColor = SBTableTheme.textSecondary
            }
            requestIcon(path)
        } else {
            if lastSymbol != item.symbol || lastBundlePath != nil {
                lastSymbol = item.symbol; lastBundlePath = nil
                icon.image = Self.symbolImage(item.symbol)
                icon.contentTintColor = SBTableTheme.textSecondary
            }
        }
    }

    static func symbolImage(_ name: String) -> NSImage? {
        let config = NSImage.SymbolConfiguration(pointSize: 11, weight: .medium)
        return NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config)
    }
}

// MARK: - 名称列（选中胶囊由行视图画，这里放锁 / 类型图标 / 名称 / 挂起徽章）

final class SBNameCell: SBDataTableCell {
    private let lock = NSImageView()
    private let label = NSTextField(labelWithString: "")
    private let suspended = NSTextField(labelWithString: "已挂起")
    private var suspendedWidth: NSLayoutConstraint!
    private var lastItemName = ""
    private var lastProtected = false
    private var lastSuspended = false
    private var lastSelected = false

    override func setup() {
        // 选中胶囊占位（行视图绘制 3 pt；这里留出 3+6 的间距）
        lock.translatesAutoresizingMaskIntoConstraints = false
        lock.imageScaling = .scaleProportionallyUpOrDown
        label.lineBreakMode = .byTruncatingTail
        label.maximumNumberOfLines = 1
        label.translatesAutoresizingMaskIntoConstraints = false
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        suspended.font = .systemFont(ofSize: 10, weight: .medium)
        suspended.textColor = SBTableTheme.info
        suspended.drawsBackground = false
        suspended.translatesAutoresizingMaskIntoConstraints = false
        suspended.wantsLayer = true
        suspended.layer?.cornerRadius = 4
        addSubview(lock)
        addSubview(label)
        addSubview(suspended)
        suspendedWidth = suspended.widthAnchor.constraint(equalToConstant: 0)
        NSLayoutConstraint.activate([
            lock.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 9),
            lock.centerYAnchor.constraint(equalTo: centerYAnchor),
            lock.widthAnchor.constraint(equalToConstant: 8),
            lock.heightAnchor.constraint(equalToConstant: 10),
            label.leadingAnchor.constraint(equalTo: lock.trailingAnchor, constant: 6),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            suspended.leadingAnchor.constraint(equalTo: label.trailingAnchor, constant: 6),
            suspended.centerYAnchor.constraint(equalTo: centerYAnchor),
            suspended.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor),
            suspendedWidth
        ])
    }

    func configure(item: SBDataTableRow, isSelected: Bool) {
        if item.name != lastItemName || isSelected != lastSelected {
            lastItemName = item.name
            lastSelected = isSelected
            label.stringValue = item.name
            label.font = .systemFont(ofSize: 13, weight: isSelected ? .semibold : .regular)
            label.textColor = SBTableTheme.textPrimary
            toolTip = item.nameTip
            setAccessibilityLabel(item.nameTip ?? item.name)
        }
        if item.isProtected != lastProtected {
            lastProtected = item.isProtected
            lock.image = item.isProtected ? SBAppCell.symbolImage("lock.fill") : nil
            lock.contentTintColor = SBTableTheme.textTertiary
        }
        if item.isSuspended != lastSuspended {
            lastSuspended = item.isSuspended
            suspended.isHidden = !item.isSuspended
            suspendedWidth.constant = item.isSuspended ? 44 : 0
            suspended.alignment = .center
            suspended.backgroundColor = NSColor(SBColor.status.info.bg)
        }
    }
}

// MARK: - 文本列

final class SBTextCell: SBDataTableCell {
    private let label = NSTextField(labelWithString: "")
    private var leading: NSLayoutConstraint!
    private var lastText = ""
    private var lastTint: SBDataTableTint?
    private var lastAlignment: NSTextAlignment?
    private var lastTip: String?

    override func setup() {
        label.lineBreakMode = .byTruncatingTail
        label.maximumNumberOfLines = 1
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        leading = label.leadingAnchor.constraint(equalTo: leadingAnchor)
        NSLayoutConstraint.activate([
            leading,
            label.trailingAnchor.constraint(equalTo: trailingAnchor),
            label.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
    }

    func configure(text: String, font: NSFont, color: SBDataTableTint, alignment: NSTextAlignment,
                   tip: String?, leadingInset: CGFloat = 0) {
        if text != lastText {
            lastText = text
            label.stringValue = text
            setAccessibilityLabel(tip ?? text)
        }
        if color != lastTint || alignment != lastAlignment {
            lastTint = color; lastAlignment = alignment
            label.font = font
            label.textColor = SBTableTheme.color(color)
            label.alignment = alignment
        }
        if tip != lastTip {
            lastTip = tip
            toolTip = tip
        }
        if leading.constant != leadingInset { leading.constant = leadingInset }
    }
}

// MARK: - CPU 列（mini 条 + 等宽百分比，全部自绘）

final class SBCPUxCell: SBDataTableCell {
    private let bar = SBCPUxBarView()
    private let label = NSTextField(labelWithString: "")

    override func setup() {
        bar.translatesAutoresizingMaskIntoConstraints = false
        label.font = .monospacedDigitSystemFont(ofSize: 11, weight: .semibold)
        label.textColor = SBTableTheme.textPrimary
        label.alignment = .right
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(bar)
        addSubview(label)
        NSLayoutConstraint.activate([
            bar.trailingAnchor.constraint(equalTo: trailingAnchor),
            bar.centerYAnchor.constraint(equalTo: centerYAnchor),
            bar.widthAnchor.constraint(equalToConstant: 92),
            bar.heightAnchor.constraint(equalToConstant: 14),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            label.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor)
        ])
    }

    private var lastText = ""
    func configure(percent: Double, text: String) {
        bar.fraction = CGFloat(min(1, max(0, percent / 100)))
        if text != lastText {
            lastText = text
            label.stringValue = text
            setAccessibilityLabel("CPU \(text)")
        }
    }
}

final class SBCPUxBarView: NSView {
    var fraction: CGFloat = 0 {
        didSet { if fraction != oldValue { needsDisplay = true } }
    }

    override func draw(_ dirtyRect: NSRect) {
        SBTableTheme.cpuTrack.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 2, yRadius: 2).fill()
        let width = bounds.width * fraction
        guard width > 0.5 else { return }
        SBTableTheme.cpuFill.setFill()
        NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: width, height: bounds.height), xRadius: 2, yRadius: 2).fill()
    }
}
