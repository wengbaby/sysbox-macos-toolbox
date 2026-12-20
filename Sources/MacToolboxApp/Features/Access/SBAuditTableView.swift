// SBAuditTableView.swift — 审计日志的 AppKit 表格岛（A1）
// 10 行/页，纯 AppKit 文本 cell（不包 NSHostingView）；点击选中，详情由 SwiftUI 在表下渲染。

import SwiftUI
import AppKit

struct SBAuditTableRow: Identifiable, Equatable {
    let id: UUID
    var time: String
    var module: String
    var action: String
    var target: String
    var result: String
    var resultTint: SBDataTableTint
    var tip: String
}

struct SBAuditTableView: NSViewRepresentable {
    var rows: [SBAuditTableRow]
    var selectedID: UUID?
    var onSelect: (UUID) -> Void

    private enum Col {
        static let time = NSUserInterfaceItemIdentifier("time")
        static let module = NSUserInterfaceItemIdentifier("module")
        static let action = NSUserInterfaceItemIdentifier("action")
        static let target = NSUserInterfaceItemIdentifier("target")
        static let result = NSUserInterfaceItemIdentifier("result")
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSScrollView {
        let table = NSTableView()
        table.headerView = nil
        table.rowHeight = 32
        table.intercellSpacing = .zero
        table.style = .plain
        table.gridStyleMask = []
        table.backgroundColor = .clear
        table.selectionHighlightStyle = .regular
        table.allowsEmptySelection = true
        table.allowsMultipleSelection = false
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        table.focusRingType = .none
        table.dataSource = context.coordinator
        table.delegate = context.coordinator
        table.setAccessibilityLabel("操作审计日志")

        func add(_ id: NSUserInterfaceItemIdentifier, _ title: String, _ width: CGFloat) {
            let c = NSTableColumn(identifier: id)
            c.title = title
            c.width = width
            c.minWidth = min(width, 56)
            table.addTableColumn(c)
        }
        add(Col.time, "时间", 104)
        add(Col.module, "模块", 88)
        add(Col.action, "操作", 260)
        add(Col.target, "目标对象", 320)
        add(Col.result, "结果", 96)

        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = false
        scroll.hasHorizontalScroller = false
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.contentInsets = NSEdgeInsets(top: 0, left: 12, bottom: 0, right: 12)

        context.coordinator.tableView = table
        context.coordinator.rows = rows
        context.coordinator.onSelect = onSelect
        table.reloadData()
        context.coordinator.syncSelection(selectedID, in: table)
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        let c = context.coordinator
        c.onSelect = onSelect
        if c.rows != rows {
            c.rows = rows
            c.tableView?.reloadData()
        }
        c.syncSelection(selectedID, in: c.tableView)
    }

    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate {
        var rows: [SBAuditTableRow] = []
        weak var tableView: NSTableView?
        var onSelect: ((UUID) -> Void)?
        private var suppress = false

        func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            guard row < rows.count, let id = tableColumn?.identifier else { return nil }
            let item = rows[row]
            let cell = tableView.dequeueCell(SBTextCell.self)
            switch id {
            case Col.time:
                cell.configure(text: item.time, font: .monospacedDigitSystemFont(ofSize: 10, weight: .regular),
                               color: .tertiary, alignment: .left, tip: item.time)
            case Col.module:
                cell.configure(text: item.module, font: .systemFont(ofSize: 10, weight: .medium),
                               color: .secondary, alignment: .left, tip: item.module)
            case Col.action:
                cell.configure(text: item.action, font: .systemFont(ofSize: 12),
                               color: .primary, alignment: .left, tip: item.tip)
            case Col.target:
                cell.configure(text: item.target, font: .monospacedSystemFont(ofSize: 10, weight: .regular),
                               color: .secondary, alignment: .left, tip: item.tip)
            case Col.result:
                cell.configure(text: item.result, font: .systemFont(ofSize: 10, weight: .medium),
                               color: item.resultTint, alignment: .left, tip: item.result)
            default:
                return nil
            }
            return cell
        }

        func tableViewSelectionDidChange(_ notification: Notification) {
            guard !suppress, let table = notification.object as? NSTableView else { return }
            let row = table.selectedRow
            guard row >= 0, row < rows.count else { return }
            onSelect?(rows[row].id)
        }

        func syncSelection(_ id: UUID?, in table: NSTableView?) {
            guard let table else { return }
            let target = id.flatMap { value in rows.firstIndex(where: { $0.id == value }) }
            guard let target else {
                if table.selectedRow >= 0 {
                    suppress = true; table.deselectAll(nil); suppress = false
                }
                return
            }
            guard table.selectedRow != target else { return }
            suppress = true
            table.selectRowIndexes(IndexSet(integer: target), byExtendingSelection: false)
            suppress = false
        }
    }
}
