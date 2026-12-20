// SBNetworkInterfacesView.swift — AppKit 岛：网络接口卡片网格（v0.8 t29）
//
// 边界：只替换「卡片网格」——头栏、分页栏、空态 / 骨架仍由 SwiftUI 渲染。
// 外层页面自带 ScrollView，所以这里的 NSCollectionView **不滚动**（固定高度，由外层滚动）；
// 列数 / 高度 / item 宽度全部由 SwiftUI 传入（AppKit 布局期不反算，避免布局递归）。
// 卡片是纯 AppKit 视图（NSTextField / NSButton / 自绘徽章），不使用 NSHostingView。

import SwiftUI
import AppKit

// MARK: - 卡片数据

struct SBNetworkCardModel: Identifiable, Equatable {
    let id: String
    var name: String
    var typeText: String
    var ipText: String
    var cidrText: String?
    var stateText: String
    var isConnected: Bool
    var isDefaultRoute: Bool
    var isVPN: Bool
    /// 网关 / MTU / MAC / IPv6 合并后的 2–3 行文本。
    var detailLines: [String]
    var ipv6Full: String?
    var ipv6Display: String?
    var copyIPPayload: String?
    var tooltip: String
}

// MARK: - 网格视图

struct SBNetworkInterfacesView: NSViewRepresentable {
    var cards: [SBNetworkCardModel]
    var itemHeight: CGFloat = 220
    var spacing: CGFloat = 12
    /// 列数与内容高度由 AppKit 按真实可用宽度算好后回传（SwiftUI 只用来定 frame 高度）。
    var onLayout: (_ columns: Int, _ height: CGFloat) -> Void = { _, _ in }
    var onCopyIP: (String) -> Void
    var onCopyJSON: (String) -> Void
    var onCopyIPv6: (String) -> Void
    /// 真实宽度回传：列数断点用它（SwiftUI 的 background preference 放大窗口时可能不触发）。
    var onWidthChange: (CGFloat) -> Void = { _ in }

    static let itemIdentifier = NSUserInterfaceItemIdentifier("SBNetworkCardItem")

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSScrollView {
        let coordinator = context.coordinator
        let layout = NSCollectionViewFlowLayout()
        layout.minimumInteritemSpacing = spacing
        layout.minimumLineSpacing = spacing
        layout.sectionInset = NSEdgeInsets(top: 0, left: 0, bottom: 0, right: 0)

        let collection = SBNetworkCollectionView()
        collection.collectionViewLayout = layout
        collection.desiredItemHeight = itemHeight
        collection.itemSpacing = spacing
        collection.isSelectable = false
        collection.backgroundColors = [.clear]
        collection.register(SBNetworkCardItem.self, forItemWithIdentifier: Self.itemIdentifier)
        collection.dataSource = coordinator
        collection.setAccessibilityLabel("网络接口卡片")

        let scroll = SBNetworkGridScrollView()
        collection.translatesAutoresizingMaskIntoConstraints = false
        scroll.documentView = collection
        NSLayoutConstraint.activate([
            collection.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor),
            collection.trailingAnchor.constraint(equalTo: scroll.contentView.trailingAnchor),
            collection.topAnchor.constraint(equalTo: scroll.contentView.topAnchor),
            collection.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor)
        ])
        scroll.hasVerticalScroller = false
        scroll.hasHorizontalScroller = false
        scroll.verticalScrollElasticity = .none
        scroll.horizontalScrollElasticity = .none
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.autohidesScrollers = true
        scroll.onWidthChange = { [weak coordinator] _ in coordinator?.reportLayout() }
        coordinator.onLayout = onLayout

        coordinator.collectionView = collection
        coordinator.layout = layout

        coordinator.cards = cards
        coordinator.onCopyIP = onCopyIP
        coordinator.onCopyJSON = onCopyJSON
        coordinator.onCopyIPv6 = onCopyIPv6
        coordinator.applyGeometry(itemHeight: itemHeight, spacing: spacing)
        collection.reloadData()
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        let coordinator = context.coordinator
        coordinator.onCopyIP = onCopyIP
        coordinator.onCopyJSON = onCopyJSON
        coordinator.onCopyIPv6 = onCopyIPv6
        coordinator.onLayout = onLayout
        coordinator.applyGeometry(itemHeight: itemHeight, spacing: spacing)
        if coordinator.cards != cards {
            coordinator.cards = cards
            coordinator.collectionView?.reloadData()
            coordinator.reportLayout()
        }
    }

    // MARK: - Coordinator

    @MainActor
    final class Coordinator: NSObject, NSCollectionViewDataSource {
        var cards: [SBNetworkCardModel] = []
        weak var collectionView: NSCollectionView?
        var layout: NSCollectionViewFlowLayout?
        var onCopyIP: (String) -> Void = { _ in }
        var onCopyJSON: (String) -> Void = { _ in }
        var onCopyIPv6: (String) -> Void = { _ in }
        var onLayout: ((Int, CGFloat) -> Void)?

        func applyGeometry(itemHeight: CGFloat, spacing: CGFloat) {
            guard let collection = collectionView, let flow = collection.collectionViewLayout as? NSCollectionViewFlowLayout else { return }
            if abs(flow.minimumInteritemSpacing - spacing) > 0.5 {
                flow.minimumInteritemSpacing = spacing
                flow.minimumLineSpacing = spacing
            }
            guard let cardCollection = collection as? SBNetworkCollectionView else { return }
            cardCollection.desiredItemHeight = itemHeight
            cardCollection.itemSpacing = spacing
            cardCollection.needsLayout = true
            reportLayout()
        }

        /// 读真实布局结果（列数 / itemSize / 内容高度）回传 SwiftUI。
        func reportLayout() {
            guard let collection = collectionView as? SBNetworkCollectionView,
                  let flow = collection.collectionViewLayout as? NSCollectionViewFlowLayout,
                  flow.itemSize.width > 1, !cards.isEmpty else { return }
            let columns = collection.currentColumns
            let height = flow.collectionViewContentSize.height
            guard columns > 0, height > 1 else { return }
            onLayout?(columns, height)
        }

        func collectionView(_ collectionView: NSCollectionView, numberOfItemsInSection section: Int) -> Int {
            cards.count
        }

        func collectionView(_ collectionView: NSCollectionView, itemForRepresentedObjectAt indexPath: IndexPath) -> NSCollectionViewItem {
            let item = collectionView.makeItem(withIdentifier: SBNetworkInterfacesView.itemIdentifier, for: indexPath)
            guard let card = item as? SBNetworkCardItem, indexPath.item < cards.count else { return item }
            let model = cards[indexPath.item]
            card.configure(model: model,
                           onCopyIP: { [weak self] payload in self?.onCopyIP(payload) },
                           onCopyJSON: { [weak self] id in self?.onCopyJSON(id) },
                           onCopyIPv6: { [weak self] text in self?.onCopyIPv6(text) })
            return card
        }
    }
}

/// 固定高度、禁滚动的网格容器：只负责把真实宽度上报给 SwiftUI（列数 / 高度由 SwiftUI 算）。
final class SBNetworkGridScrollView: NSScrollView {
    var onWidthChange: ((CGFloat) -> Void)?

    override func layout() {
        super.layout()
        // 只上报可见宽度；documentView 的宽高由 Auto Layout（钉在 clip view + 内容高度约束）决定。
        onWidthChange?(contentView.bounds.width)
    }
}


// MARK: - 自绘集合视图（按真实宽度决定列数 / itemSize）

final class SBNetworkCollectionView: NSCollectionView {
    var desiredItemHeight: CGFloat = 220
    var itemSpacing: CGFloat = 12
    /// 最近一次布局算出的列数（回传给 SwiftUI 定 frame 高度）。
    private(set) var currentColumns: Int = 4

    override func layout() {
        super.layout()
        guard let flow = collectionViewLayout as? NSCollectionViewFlowLayout else { return }
        let width = bounds.width
        guard width > 1 else { return }
        let columns = width >= 1060 ? 4 : (width >= 800 ? 3 : (width >= 540 ? 2 : 1))
        currentColumns = columns
        let itemWidth = floor(max(120, (width - itemSpacing * CGFloat(columns - 1)) / CGFloat(columns)))
        let target = NSSize(width: itemWidth, height: desiredItemHeight)
        if abs(flow.itemSize.width - target.width) > 0.5 || abs(flow.itemSize.height - target.height) > 0.5 {
            flow.itemSize = target
            flow.invalidateLayout()
        }
    }
}

// MARK: - 卡片（纯 AppKit）

final class SBNetworkCardItem: NSCollectionViewItem {
    private let dot = SBNetworkDotView()
    private let nameLabel = NSTextField(labelWithString: "")
    private let typeLabel = NSTextField(labelWithString: "")
    private let routeBadge = SBNetworkBadge(text: "默认路由", tint: .accent)
    private let vpnBadge = SBNetworkBadge(text: "VPN 隧道", tint: .info)
    private let ipLabel = NSTextField(labelWithString: "")
    private let cidrLabel = NSTextField(labelWithString: "")
    private let stateLabel = NSTextField(labelWithString: "")
    private let detail1 = NSTextField(labelWithString: "")
    private let detail2 = NSTextField(labelWithString: "")
    private let ipv6Label = NSTextField(labelWithString: "")
    private let copyIPButton = NSButton()
    private let copyJSONButton = NSButton()

    private var card: NSView!
    private var onCopyIP: ((String) -> Void)?
    private var onCopyJSON: ((String) -> Void)?
    private var onCopyIPv6: ((String) -> Void)?
    private var model: SBNetworkCardModel?
    private var trackingArea: NSTrackingArea?
    private var hovered = false {
        didSet { if hovered != oldValue { card.needsDisplay = true } }
    }

    override func loadView() {
        let root = SBNetworkCardSurface()
        root.wantsLayer = true
        root.owner = self
        view = root
        card = root

        dot.translatesAutoresizingMaskIntoConstraints = false
        for label in [nameLabel, typeLabel] {
            label.lineBreakMode = .byTruncatingTail
            label.maximumNumberOfLines = 1
            label.translatesAutoresizingMaskIntoConstraints = false
        }
        nameLabel.font = .monospacedSystemFont(ofSize: 13, weight: .semibold)
        nameLabel.textColor = NSColor(SBColor.text.primary)
        typeLabel.font = .systemFont(ofSize: 11)
        typeLabel.textColor = NSColor(SBColor.text.secondary)

        ipLabel.lineBreakMode = .byTruncatingTail
        ipLabel.maximumNumberOfLines = 1
        ipLabel.font = .monospacedDigitSystemFont(ofSize: 19, weight: .semibold)
        ipLabel.textColor = NSColor(SBColor.text.primary)
        ipLabel.translatesAutoresizingMaskIntoConstraints = false
        ipLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        cidrLabel.font = .systemFont(ofSize: 11)
        cidrLabel.textColor = NSColor(SBColor.text.tertiary)
        cidrLabel.translatesAutoresizingMaskIntoConstraints = false
        stateLabel.font = .systemFont(ofSize: 11)
        stateLabel.alignment = .right
        stateLabel.translatesAutoresizingMaskIntoConstraints = false

        for label in [detail1, detail2] {
            label.lineBreakMode = .byTruncatingTail
            label.maximumNumberOfLines = 1
            label.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
            label.textColor = NSColor(SBColor.text.tertiary)
            label.translatesAutoresizingMaskIntoConstraints = false
        }

        ipv6Label.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        ipv6Label.textColor = NSColor(SBColor.text.tertiary)
        ipv6Label.lineBreakMode = .byTruncatingMiddle
        ipv6Label.maximumNumberOfLines = 1
        ipv6Label.translatesAutoresizingMaskIntoConstraints = false
        ipv6Label.addGestureRecognizer(NSClickGestureRecognizer(target: self, action: #selector(copyIPv6)))

        configureButton(copyIPButton, title: "复制 IP", action: #selector(copyIP))
        configureButton(copyJSONButton, title: "复制 JSON", action: #selector(copyJSON))

        let topRow = NSStackView(views: [dot, nameLabel, typeLabel, NSView(), routeBadge, vpnBadge])
        topRow.orientation = .horizontal
        topRow.spacing = 6
        topRow.alignment = .centerY
        topRow.translatesAutoresizingMaskIntoConstraints = false

        let ipRow = NSStackView(views: [ipLabel, cidrLabel, NSView(), stateLabel])
        ipRow.orientation = .horizontal
        ipRow.spacing = 4
        ipRow.alignment = .firstBaseline
        ipRow.translatesAutoresizingMaskIntoConstraints = false

        root.addSubview(topRow)
        root.addSubview(ipRow)
        root.addSubview(detail1)
        root.addSubview(detail2)
        root.addSubview(ipv6Label)
        root.addSubview(copyIPButton)
        root.addSubview(copyJSONButton)

        let pad: CGFloat = 16
        NSLayoutConstraint.activate([
            dot.widthAnchor.constraint(equalToConstant: 8),
            dot.heightAnchor.constraint(equalToConstant: 8),
            topRow.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: pad),
            topRow.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -pad),
            topRow.topAnchor.constraint(equalTo: root.topAnchor, constant: pad),
            ipRow.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: pad),
            ipRow.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -pad),
            ipRow.topAnchor.constraint(equalTo: topRow.bottomAnchor, constant: 10),
            detail1.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: pad),
            detail1.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -pad),
            detail1.topAnchor.constraint(equalTo: ipRow.bottomAnchor, constant: 12),
            detail2.leadingAnchor.constraint(equalTo: detail1.leadingAnchor),
            detail2.trailingAnchor.constraint(equalTo: detail1.trailingAnchor),
            detail2.topAnchor.constraint(equalTo: detail1.bottomAnchor, constant: 4),
            ipv6Label.leadingAnchor.constraint(equalTo: detail1.leadingAnchor),
            ipv6Label.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -pad),
            ipv6Label.topAnchor.constraint(equalTo: detail2.bottomAnchor, constant: 4),
            // 复制按钮靠右、单行（必需压缩优先级，避免被压成竖排）
            copyJSONButton.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -pad),
            copyJSONButton.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -pad),
            copyIPButton.trailingAnchor.constraint(equalTo: copyJSONButton.leadingAnchor, constant: -12),
            copyIPButton.centerYAnchor.constraint(equalTo: copyJSONButton.centerYAnchor)
        ])
    }

    private func configureButton(_ button: NSButton, title: String, action: Selector) {
        button.title = title
        button.isBordered = false
        button.font = .systemFont(ofSize: 11, weight: .medium)
        button.contentTintColor = NSColor(SBColor.text.secondary)
        button.target = self
        button.action = action
        button.translatesAutoresizingMaskIntoConstraints = false
        button.setButtonType(.momentaryChange)
        button.lineBreakMode = .byClipping
        button.setContentCompressionResistancePriority(.required, for: .horizontal)
        button.setContentHuggingPriority(.required, for: .horizontal)
    }

    func configure(model: SBNetworkCardModel,
                   onCopyIP: @escaping (String) -> Void,
                   onCopyJSON: @escaping (String) -> Void,
                   onCopyIPv6: @escaping (String) -> Void) {
        self.model = model
        self.onCopyIP = onCopyIP
        self.onCopyJSON = onCopyJSON
        self.onCopyIPv6 = onCopyIPv6

        dot.tint = model.isConnected ? .success : (model.stateText.hasPrefix("Up") ? .neutral : .disabled)
        nameLabel.stringValue = model.name
        typeLabel.stringValue = model.typeText
        routeBadge.isHidden = !model.isDefaultRoute
        vpnBadge.isHidden = !model.isVPN

        ipLabel.stringValue = model.ipText
        ipLabel.textColor = model.ipText == "—" ? NSColor(SBColor.text.tertiary) : NSColor(SBColor.text.primary)
        cidrLabel.stringValue = model.cidrText ?? ""
        cidrLabel.isHidden = model.cidrText == nil
        stateLabel.stringValue = model.stateText
        stateLabel.textColor = model.isConnected ? NSColor(SBColor.status.success.text) : NSColor(SBColor.text.tertiary)

        detail1.stringValue = model.detailLines.count > 0 ? model.detailLines[0] : ""
        detail2.stringValue = model.detailLines.count > 1 ? model.detailLines[1] : ""
        if let ipv6 = model.ipv6Display {
            ipv6Label.isHidden = false
            ipv6Label.stringValue = "IPv6  " + ipv6
            ipv6Label.toolTip = model.ipv6Full.map { "点击复制完整 IPv6：\($0)" } ?? "点击复制 IPv6"
        } else {
            ipv6Label.isHidden = true
            ipv6Label.toolTip = nil
        }

        copyIPButton.isEnabled = model.copyIPPayload != nil
        copyIPButton.contentTintColor = model.copyIPPayload == nil
            ? NSColor(SBColor.text.disabled)
            : NSColor(SBColor.text.secondary)
        card.toolTip = model.tooltip
        card.needsDisplay = true
    }

    @objc private func copyIP() {
        guard let payload = model?.copyIPPayload else { return }
        onCopyIP?(payload)
    }

    @objc private func copyJSON() {
        guard let id = model?.id else { return }
        onCopyJSON?(id)
    }

    @objc private func copyIPv6() {
        guard let text = model?.ipv6Full, !text.isEmpty else { return }
        onCopyIPv6?(text)
    }
}

// MARK: - 卡片底（圆角 + 描边 + 悬停 + 阴影）

final class SBNetworkCardSurface: NSView {
    weak var owner: SBNetworkCardItem?

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let path = NSBezierPath(roundedRect: rect, xRadius: SBRadius.lg, yRadius: SBRadius.lg)
        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(isDark ? 0.28 : 0.06)
        shadow.shadowBlurRadius = 4
        shadow.shadowOffset = NSSize(width: 0, height: -1)
        NSGraphicsContext.saveGraphicsState()
        shadow.set()
        NSColor(SBColor.bg.surface).setFill()
        path.fill()
        NSGraphicsContext.restoreGraphicsState()
        NSColor(SBColor.border.hairline).setStroke()
        path.lineWidth = 1
        path.stroke()
    }
}

// MARK: - 状态点 / 徽章

final class SBNetworkDotView: NSView {
    enum Tint { case success, neutral, disabled }

    var tint: Tint = .neutral {
        didSet { needsDisplay = true }
    }

    override func draw(_ dirtyRect: NSRect) {
        switch tint {
        case .success:
            NSColor(SBColor.status.success.fill).setFill()
            NSBezierPath(ovalIn: bounds).fill()
        case .neutral:
            NSColor(SBColor.text.secondary).setFill()
            NSBezierPath(ovalIn: bounds).fill()
        case .disabled:
            NSColor(SBColor.border.control).setStroke()
            let path = NSBezierPath(ovalIn: bounds.insetBy(dx: 0.75, dy: 0.75))
            path.lineWidth = 1.5
            path.stroke()
        }
    }
}

final class SBNetworkBadge: NSView {
    enum Tint { case accent, info }

    private let label = NSTextField(labelWithString: "")
    private let tint: Tint

    init(text: String, tint: Tint) {
        self.tint = tint
        super.init(frame: .zero)
        wantsLayer = true
        label.stringValue = text
        label.font = .systemFont(ofSize: 10, weight: .semibold)
        label.textColor = tint == .accent ? NSColor(SBColor.accent.text) : NSColor(SBColor.status.info.text)
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            heightAnchor.constraint(equalToConstant: 18)
        ])
        layer?.cornerRadius = 9
        layer?.backgroundColor = (tint == .accent
            ? NSColor(SBColor.accent.fill).withAlphaComponent(0.14)
            : NSColor(SBColor.status.info.bg)).cgColor
        setContentHuggingPriority(.required, for: .horizontal)
        setContentCompressionResistancePriority(.required, for: .horizontal)
    }

    required init?(coder: NSCoder) { nil }
}
