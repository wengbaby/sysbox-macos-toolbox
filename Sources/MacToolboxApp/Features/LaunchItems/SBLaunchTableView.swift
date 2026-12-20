// SBLaunchTableView.swift — AppKit 岛：启动项表（L1 迁移，基于 SBDataTableView 模式）
//
// 边界（与进程表同一套约束）：
// - 只做行渲染 / 复选 / 点击 / 开关 / 菜单；筛选、六来源分段、分页、批量删除、抽屉仍由 LaunchItemsView 驱动。
// - 纯 AppKit 单元格（NSTableCellView / NSButton / NSSwitch 自绘布局），**不使用 NSHostingView**；固定行高 44，单元格复用。
// - 点击行只写选中（打开抽屉），不滚动；翻页/筛选由 SwiftUI 侧的 scrollTopToken 回顶。
// - 颜色全部取自 DesignTokens（动态 NSColor）；图标复用 SBAppIconStore 的 72px 缓存。

import SwiftUI
import AppKit

// MARK: - 行数据

struct SBLaunchTableRow: Identifiable, Equatable {
    let id: String
    var displayName: String
    var label: String
    var symbol: String
    var bundlePath: String?
    var scopeText: String
    var stateText: String
    var stateTint: SBDataTableTint
    var pidText: String
    var isChecked: Bool
    var isFocused: Bool
    var isLocked: Bool
    var canToggle: Bool
    var isActive: Bool
    var plistPath: String
    var tooltip: String?
}

enum SBLaunchTableAction: Equatable {
    case open
    case reveal
    case copyPath
    case exportPlist
    case toggle
    case trash
}

// MARK: - 表格视图

struct SBLaunchTableView: NSViewRepresentable {
    var rows: [SBLaunchTableRow]
    var focusedID: String?
    var scrollTopToken: Int = 0
    var accessibilityLabel: String = "启动项列表"
    var containerWidth: CGFloat? = nil
    var onWidthChange: (CGFloat) -> Void = { _ in }
    var onCheck: (String, Bool) -> Void
    var onAction: (SBLaunchTableAction, String) -> Void

    static let rowHeight: CGFloat = 44

    private enum ColumnID {
        static let check = NSUserInterfaceItemIdentifier("check")
        static let name = NSUserInterfaceItemIdentifier("name")
        static let scope = NSUserInterfaceItemIdentifier("scope")
        static let state = NSUserInterfaceItemIdentifier("state")
        static let pid = NSUserInterfaceItemIdentifier("pid")
        static let toggle = NSUserInterfaceItemIdentifier("toggle")
        static let more = NSUserInterfaceItemIdentifier("more")
    }

    private static let checkWidth: CGFloat = 36
    private static let scopeWidth: CGFloat = 96
    private static let stateWidth: CGFloat = 90
    private static let pidWidth: CGFloat = 64
    private static let toggleWidth: CGFloat = 48
    private static let moreWidth: CGFloat = 36

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSScrollView {
        let coordinator = context.coordinator
        let table = NSTableView()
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
        table.setAccessibilityLabel(accessibilityLabel)

        for column in Self.makeColumns() { table.addTableColumn(column) }

        let scroll = SBLaunchTableScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.hasHorizontalScroller = false
        scroll.contentInsets = NSEdgeInsets(top: 0, left: 12, bottom: 0, right: 12)
        scroll.nameColumn = table.tableColumn(withIdentifier: ColumnID.name)
        scroll.onWidthChange = { [weak coordinator] width in coordinator?.reportWidth(width) }

        coordinator.tableView = table
        coordinator.rows = rows
        coordinator.onCheck = onCheck
        coordinator.onAction = onAction
        coordinator.onWidthChange = onWidthChange
        table.reloadData()
        coordinator.syncFocus(focusedID, in: table)
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        let coordinator = context.coordinator
        guard let table = coordinator.tableView else { return }
        coordinator.onCheck = onCheck
        coordinator.onAction = onAction
        coordinator.onWidthChange = onWidthChange
        if let containerWidth, containerWidth >= 200 {
            coordinator.setNameColumnWidth(containerWidth - 24, in: table)
        }
        if coordinator.rows != rows {
            coordinator.rows = rows
            table.reloadData()
        }
        coordinator.syncFocus(focusedID, in: table)
        if coordinator.lastScrollTopToken != scrollTopToken {
            coordinator.lastScrollTopToken = scrollTopToken
            table.scroll(NSPoint(x: 0, y: 0))
        }
    }

    private static func makeColumns() -> [NSTableColumn] {
        func fixed(_ id: NSUserInterfaceItemIdentifier, _ width: CGFloat) -> NSTableColumn {
            let column = NSTableColumn(identifier: id)
            column.width = width
            column.minWidth = width
            column.maxWidth = width
            column.resizingMask = []
            return column
        }
        let name = NSTableColumn(identifier: ColumnID.name)
        name.minWidth = 240
        name.maxWidth = 4000
        name.resizingMask = []
        return [
            fixed(ColumnID.check, checkWidth),
            name,
            fixed(ColumnID.scope, scopeWidth),
            fixed(ColumnID.state, stateWidth),
            fixed(ColumnID.pid, pidWidth),
            fixed(ColumnID.toggle, toggleWidth),
            fixed(ColumnID.more, moreWidth)
        ]
    }

    // MARK: - Coordinator

    @MainActor
    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate {
        var rows: [SBLaunchTableRow] = []
        weak var tableView: NSTableView?
        var onCheck: (String, Bool) -> Void = { _, _ in }
        var onAction: (SBLaunchTableAction, String) -> Void = { _, _ in }
        var onWidthChange: (CGFloat) -> Void = { _ in }
        var lastScrollTopToken = 0
        private var suppressFocusCallback = false
        private var reportedWidth: CGFloat = 0
        private var widthReportScheduled = false
        private var requestedIcons: Set<String> = []

        func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

        func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
            let view = SBLaunchRowView()
            view.rowFocused = tableView.selectedRowIndexes.contains(row)
            if row < rows.count { view.locked = rows[row].isLocked }
            return view
        }

        func tableViewSelectionDidChange(_ notification: Notification) {
            guard !suppressFocusCallback, let table = notification.object as? NSTableView else { return }
            let row = table.selectedRow
            guard row >= 0, row < rows.count else { return }
            onAction(.open, rows[row].id)
        }

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            guard row < rows.count, let identifier = tableColumn?.identifier else { return nil }
            let item = rows[row]
            switch identifier {
            case ColumnID.check:
                let cell = tableView.dequeueCell(SBLaunchCheckCell.self)
                cell.configure(item: item) { [weak self] isOn in
                    self?.onCheck(item.id, isOn)
                }
                return cell
            case ColumnID.name:
                let cell = tableView.dequeueCell(SBLaunchNameCell.self)
                cell.configure(item: item) { [weak self] bundlePath in
                    self?.requestIcon(bundlePath: bundlePath)
                }
                return cell
            case ColumnID.scope:
                let cell = tableView.dequeueCell(SBTextCell.self)
                cell.configure(text: item.scopeText, font: .systemFont(ofSize: 11),
                               color: .secondary, alignment: .left, tip: item.scopeText)
                return cell
            case ColumnID.state:
                let cell = tableView.dequeueCell(SBLaunchStateCell.self)
                cell.configure(text: item.stateText, tint: item.stateTint)
                return cell
            case ColumnID.pid:
                let cell = tableView.dequeueCell(SBTextCell.self)
                cell.configure(text: item.pidText, font: .monospacedDigitSystemFont(ofSize: 11, weight: .regular),
                               color: .tertiary, alignment: .right, tip: nil)
                return cell
            case ColumnID.toggle:
                let cell = tableView.dequeueCell(SBLaunchSwitchCell.self)
                cell.configure(item: item) { [weak self] in
                    self?.onAction(.toggle, item.id)
                }
                return cell
            case ColumnID.more:
                let cell = tableView.dequeueCell(SBLaunchMoreCell.self)
                cell.configure(item: item) { [weak self] action in
                    self?.onAction(action, item.id)
                }
                return cell
            default:
                return nil
            }
        }

        /// 抽屉焦点：只同步选中态，不滚动。
        func syncFocus(_ id: String?, in table: NSTableView) {
            let target = id.flatMap { target in rows.firstIndex(where: { $0.id == target }) }
            let current = table.selectedRow
            guard let target else {
                if current >= 0 {
                    suppressFocusCallback = true
                    table.deselectAll(nil)
                    suppressFocusCallback = false
                }
                return
            }
            guard current != target else { return }
            suppressFocusCallback = true
            table.selectRowIndexes(IndexSet(integer: target), byExtendingSelection: false)
            suppressFocusCallback = false
        }

        func setNameColumnWidth(_ available: CGFloat, in table: NSTableView) {
            guard let nameColumn = table.tableColumn(withIdentifier: NSUserInterfaceItemIdentifier("name")) else { return }
            let fixed = table.tableColumns.reduce(CGFloat(0)) { partial, column in
                guard column.identifier != nameColumn.identifier, !column.isHidden else { return partial }
                return partial + column.width
            }
            let width = max(240, available - fixed)
            if abs(nameColumn.width - width) > 0.5 { nameColumn.width = width }
        }

        /// 布局阶段只上报宽度（改列宽会重新触发布局，t21 已踩过递归坑）。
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

        private func requestIcon(bundlePath: String) {
            guard !requestedIcons.contains(bundlePath) else { return }
            requestedIcons.insert(bundlePath)
            Task { @MainActor [weak self] in
                _ = await SBAppIconStore.shared.icon(for: bundlePath)
                guard let self, let table = self.tableView else { return }
                table.reloadData(forRowIndexes: IndexSet(integersIn: 0..<self.rows.count),
                                 columnIndexes: IndexSet(integer: 1))
            }
        }
    }
}

// MARK: - 滚动视图（弹性名称列）

final class SBLaunchTableScrollView: NSScrollView {
    var nameColumn: NSTableColumn?
    var onWidthChange: ((CGFloat) -> Void)?

    override func layout() {
        super.layout()
        onWidthChange?(bounds.width - contentInsets.left - contentInsets.right)
    }
}

// MARK: - 行视图

final class SBLaunchRowView: NSTableRowView {
    var rowFocused = false {
        didSet { if rowFocused != oldValue { needsDisplay = true } }
    }
    var locked = false {
        didSet { if locked != oldValue { needsDisplay = true } }
    }
    private var hovered = false {
        didSet { if hovered != oldValue { needsDisplay = true } }
    }
    private var trackingArea: NSTrackingArea?

    override var isEmphasized: Bool {
        get { true }
        set {}
    }

    override func drawBackground(in dirtyRect: NSRect) {
        if rowFocused {
            SBTableTheme.selection(appearance: effectiveAppearance).setFill()
            bounds.fill()
        } else if hovered {
            SBTableTheme.hover.setFill()
            bounds.fill()
        }
        if locked {
            NSColor(SBColor.bg.sunken).withAlphaComponent(0.35).setFill()
            bounds.fill()
        }
    }

    override func drawSeparator(in dirtyRect: NSRect) {
        SBTableTheme.hairline.setFill()
        NSRect(x: 44, y: 0, width: max(0, bounds.width - 44), height: 1).fill()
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

// MARK: - 复选列

final class SBLaunchCheckCell: SBDataTableCell {
    private let button = NSButton()
    private var onToggle: ((Bool) -> Void)?
    private var rowID: String?

    override func setup() {
        button.setButtonType(.toggle)
        button.isBordered = false
        button.imagePosition = .imageOnly
        button.imageScaling = .scaleProportionallyDown
        button.target = self
        button.action = #selector(toggle)
        button.translatesAutoresizingMaskIntoConstraints = false
        addSubview(button)
        NSLayoutConstraint.activate([
            button.centerXAnchor.constraint(equalTo: centerXAnchor),
            button.centerYAnchor.constraint(equalTo: centerYAnchor),
            button.widthAnchor.constraint(equalToConstant: 18),
            button.heightAnchor.constraint(equalToConstant: 18)
        ])
    }

    func configure(item: SBLaunchTableRow, onToggle: @escaping (Bool) -> Void) {
        rowID = item.id
        self.onToggle = onToggle
        button.state = item.isChecked ? .on : .off
        button.image = Self.square(item.isChecked)
        button.contentTintColor = item.isChecked ? NSColor(SBColor.accent.text) : SBTableTheme.textTertiary
        button.toolTip = item.isChecked ? "取消选择 \(item.displayName)" : "选择 \(item.displayName)"
        button.setAccessibilityLabel("选择 \(item.displayName)")
        button.setAccessibilityValue(item.isChecked ? "已选中" : "未选中")
    }

    @objc private func toggle() {
        let isOn = button.state == .on
        button.image = Self.square(isOn)
        button.contentTintColor = isOn ? NSColor(SBColor.accent.text) : SBTableTheme.textTertiary
        onToggle?(isOn)
    }

    private static func square(_ checked: Bool) -> NSImage? {
        let name = checked ? "checkmark.square.fill" : "square"
        let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .medium)
        return NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config)
    }
}

// MARK: - 名称列（18pt 图标 + 友好名 / Label 两行）

final class SBLaunchNameCell: SBDataTableCell {
    private let icon = NSImageView()
    private let title = NSTextField(labelWithString: "")
    private let lock = NSImageView()
    private let subtitle = NSTextField(labelWithString: "")

    override func setup() {
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.imageScaling = .scaleProportionallyUpOrDown
        title.font = .systemFont(ofSize: 13, weight: .semibold)
        title.textColor = SBTableTheme.textPrimary
        title.lineBreakMode = .byTruncatingTail
        title.maximumNumberOfLines = 1
        title.translatesAutoresizingMaskIntoConstraints = false
        title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        lock.translatesAutoresizingMaskIntoConstraints = false
        lock.imageScaling = .scaleProportionallyUpOrDown
        lock.image = SBAppCell.symbolImage("lock.fill")
        lock.contentTintColor = SBTableTheme.textTertiary
        subtitle.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        subtitle.textColor = SBTableTheme.textTertiary
        subtitle.lineBreakMode = .byTruncatingMiddle
        subtitle.maximumNumberOfLines = 1
        subtitle.translatesAutoresizingMaskIntoConstraints = false
        subtitle.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        addSubview(icon)
        addSubview(title)
        addSubview(lock)
        addSubview(subtitle)
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: leadingAnchor),
            icon.centerYAnchor.constraint(equalTo: centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 18),
            icon.heightAnchor.constraint(equalToConstant: 18),
            title.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 8),
            title.topAnchor.constraint(equalTo: topAnchor, constant: 7),
            title.trailingAnchor.constraint(lessThanOrEqualTo: lock.leadingAnchor, constant: -4),
            lock.centerYAnchor.constraint(equalTo: title.centerYAnchor),
            lock.widthAnchor.constraint(equalToConstant: 8),
            lock.heightAnchor.constraint(equalToConstant: 10),
            subtitle.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            subtitle.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 1),
            subtitle.trailingAnchor.constraint(equalTo: trailingAnchor)
        ])
    }

    func configure(item: SBLaunchTableRow, requestIcon: @escaping (String) -> Void) {
        title.stringValue = item.displayName
        subtitle.stringValue = item.label
        lock.isHidden = !item.isLocked
        toolTip = item.tooltip
        setAccessibilityLabel("\(item.displayName)，\(item.stateText)")
        if let path = item.bundlePath, let cached = SBAppIconStore.shared.cachedIcon(for: path) {
            icon.image = cached
            icon.contentTintColor = nil
        } else {
            icon.image = SBAppCell.symbolImage(item.symbol)
            icon.contentTintColor = SBTableTheme.textSecondary
            if let path = item.bundlePath { requestIcon(path) }
        }
    }
}

// MARK: - 状态列（圆点 + 文字）

final class SBLaunchStateCell: SBDataTableCell {
    private let dot = SBLaunchDotView()
    private let label = NSTextField(labelWithString: "")

    override func setup() {
        dot.translatesAutoresizingMaskIntoConstraints = false
        label.font = .systemFont(ofSize: 11)
        label.lineBreakMode = .byTruncatingTail
        label.maximumNumberOfLines = 1
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(dot)
        addSubview(label)
        NSLayoutConstraint.activate([
            dot.leadingAnchor.constraint(equalTo: leadingAnchor),
            dot.centerYAnchor.constraint(equalTo: centerYAnchor),
            dot.widthAnchor.constraint(equalToConstant: 6),
            dot.heightAnchor.constraint(equalToConstant: 6),
            label.leadingAnchor.constraint(equalTo: dot.trailingAnchor, constant: 5),
            label.trailingAnchor.constraint(equalTo: trailingAnchor),
            label.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
    }

    func configure(text: String, tint: SBDataTableTint) {
        label.stringValue = text
        label.textColor = SBTableTheme.color(tint)
        dot.fill = SBTableTheme.dotColor(tint)
        setAccessibilityLabel(text)
    }
}

final class SBLaunchDotView: NSView {
    var fill: NSColor = .clear {
        didSet { needsDisplay = true }
    }

    override func draw(_ dirtyRect: NSRect) {
        fill.setFill()
        NSBezierPath(ovalIn: bounds).fill()
    }
}

// MARK: - 开关列

final class SBLaunchSwitchCell: SBDataTableCell {
    private let toggle = NSSwitch()
    private var onToggle: (() -> Void)?

    override func setup() {
        toggle.controlSize = .mini
        toggle.target = self
        toggle.action = #selector(fire)
        toggle.translatesAutoresizingMaskIntoConstraints = false
        addSubview(toggle)
        NSLayoutConstraint.activate([
            toggle.centerXAnchor.constraint(equalTo: centerXAnchor),
            toggle.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
    }

    func configure(item: SBLaunchTableRow, onToggle: @escaping () -> Void) {
        self.onToggle = onToggle
        toggle.state = item.isActive ? .on : .off
        toggle.isEnabled = item.canToggle
        toggle.toolTip = item.canToggle
            ? "启用 / 禁用（launchctl，跨重启生效）"
            : (item.isLocked ? "系统锁定 · 只读" : "系统级项请在系统设置 / launchctl 中启停")
        toggle.setAccessibilityLabel("启用 \(item.displayName)")
    }

    @objc private func fire() {
        guard toggle.isEnabled else { return }
        onToggle?()
    }
}

// MARK: - 更多动作列

final class SBLaunchMoreCell: SBDataTableCell {
    private let button = NSButton()
    private var item: SBLaunchTableRow?
    private var onAction: ((SBLaunchTableAction) -> Void)?

    override func setup() {
        button.isBordered = false
        button.imagePosition = .imageOnly
        button.image = SBAppCell.symbolImage("ellipsis")
        button.contentTintColor = SBTableTheme.textSecondary
        button.target = self
        button.action = #selector(showMenu)
        button.translatesAutoresizingMaskIntoConstraints = false
        addSubview(button)
        NSLayoutConstraint.activate([
            button.centerXAnchor.constraint(equalTo: centerXAnchor),
            button.centerYAnchor.constraint(equalTo: centerYAnchor),
            button.widthAnchor.constraint(equalToConstant: 24),
            button.heightAnchor.constraint(equalToConstant: 24)
        ])
    }

    func configure(item: SBLaunchTableRow, onAction: @escaping (SBLaunchTableAction) -> Void) {
        self.item = item
        self.onAction = onAction
        button.setAccessibilityLabel("更多动作")
    }

    @objc private func showMenu() {
        guard let item, let onAction else { return }
        let menu = NSMenu()
        func add(_ title: String, _ action: SBLaunchTableAction, enabled: Bool = true) {
            let entry = NSMenuItem(title: title, action: #selector(handle(_:)), keyEquivalent: "")
            entry.target = self
            entry.representedObject = action.rawValue
            entry.isEnabled = enabled
            menu.addItem(entry)
        }
        add("查看详情", .open)
        add("在 Finder 中显示", .reveal)
        add("复制 plist 路径", .copyPath)
        add("导出 plist 备份", .exportPlist)
        if item.canToggle {
            menu.addItem(.separator())
            add(item.isActive ? "禁用并停止（bootout）" : "启用（bootstrap）", .toggle)
            menu.addItem(.separator())
            add("移入废纸篓…", .trash)
        }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.height + 2), in: button)
    }

    @objc private func handle(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let action = SBLaunchTableAction(rawValue: raw) else { return }
        onAction?(action)
    }
}

extension SBLaunchTableAction {
    init?(rawValue: String) {
        switch rawValue {
        case "open": self = .open
        case "reveal": self = .reveal
        case "copyPath": self = .copyPath
        case "exportPlist": self = .exportPlist
        case "toggle": self = .toggle
        case "trash": self = .trash
        default: return nil
        }
    }

    var rawValue: String {
        switch self {
        case .open: return "open"
        case .reveal: return "reveal"
        case .copyPath: return "copyPath"
        case .exportPlist: return "exportPlist"
        case .toggle: return "toggle"
        case .trash: return "trash"
        }
    }
}
