// SBCharts.swift — Sparkline / 实时折线 / 环形仪表 / 存储条 / 信道拥塞图（DESIGN-SYSTEM §6.13；MOTION-SPEC §4.7）
// 评审修订：实时图表只在首次可见时做一次性描线（500–600 ms）；实时追加直接更新，不做长描线/持续补间。

import SwiftUI

// MARK: - Sparkline（Canvas 绘制：避免 GeometryReader 在栅格卡片中触发布局协商）

struct SBSparkline: View {
    let values: [Double]
    var height: CGFloat = 32
    var lineWidth: CGFloat = 1.6
    var accentPoint: Bool = true
    var isActive: Bool = true
    /// 固定纵轴量程（RSSI / 内存 / CPU 等有物理范围的指标）；nil 时按样本 min-max。
    var valueRange: ClosedRange<Double>? = nil
    /// 固定采样槽位数：少量样本靠右排列，不再把 2–3 个点拉伸铺满整宽。
    var capacity: Int? = nil

    @State private var progress: CGFloat = 0
    @State private var hasDrawn = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme

    private var normalized: [Double] {
        guard !values.isEmpty else { return [] }
        let minV = valueRange?.lowerBound ?? values.min()!
        let maxV = valueRange?.upperBound ?? values.max()!
        guard maxV > minV else { return values.map { _ in 0.5 } }
        return values.map { min(1, max(0, ($0 - minV) / (maxV - minV))) }
    }

    var body: some View {
        Canvas { context, size in
            guard size.width > 1, size.height > 1 else { return }
            let norm = normalized
            if norm.count < 2 {
                var baseline = Path()
                baseline.move(to: CGPoint(x: 0, y: size.height - 1))
                baseline.addLine(to: CGPoint(x: size.width, y: size.height - 1))
                context.stroke(baseline, with: .color(SBColor.border.hairline), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                return
            }
            let pts = points(norm, size: size)
            let visible = clipped(pts, fraction: max(0.001, min(1, progress)))
            guard let first = visible.first, let last = visible.last else { return }
            if visible.count > 1 {
                var area = Path()
                area.move(to: CGPoint(x: first.x, y: size.height))
                area.addLine(to: first)
                for p in visible.dropFirst() { area.addLine(to: p) }
                area.addLine(to: CGPoint(x: last.x, y: size.height))
                area.closeSubpath()
                context.fill(area, with: .linearGradient(
                    Gradient(colors: [SBColor.trace.primary.opacity(0.22), .clear]),
                    startPoint: .zero,
                    endPoint: CGPoint(x: 0, y: size.height)))
                var line = Path()
                line.move(to: first)
                for p in visible.dropFirst() { line.addLine(to: p) }
                context.stroke(line, with: .color(SBColor.trace.primary),
                               style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
            }
            if accentPoint, progress > 0.99 {
                let dot = CGRect(x: last.x - 3, y: last.y - 3, width: 6, height: 6)
                context.fill(Path(ellipseIn: dot), with: .color(SBColor.accent.fill))
                context.stroke(Path(ellipseIn: dot.insetBy(dx: -1.5, dy: -1.5)), with: .color(SBColor.bg.surface), lineWidth: 1.5)
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
        .onAppear {
            guard !hasDrawn else { return }
            hasDrawn = true
            if reduceMotion || !isActive { progress = 1 }
            else { withAnimation(SBMotion.chartDraw) { progress = 1 } }
        }
        .onChange(of: reduceMotion) { _, rm in if rm { progress = 1 } }
    }

    private func points(_ norm: [Double], size: CGSize) -> [CGPoint] {
        guard norm.count > 1 else { return [] }
        let slots = max(norm.count, capacity ?? norm.count)
        let stepX = size.width / CGFloat(max(1, slots - 1))
        let startX = size.width - CGFloat(norm.count - 1) * stepX
        return norm.enumerated().map { i, v in
            CGPoint(x: startX + CGFloat(i) * stepX, y: size.height * (1 - CGFloat(max(0, min(1, v)))))
        }
    }

    /// 按进度裁剪折线：取整段 + 最后一段线性插值，实现描线入场且无需 mask/GeometryReader。
    private func clipped(_ pts: [CGPoint], fraction: CGFloat) -> [CGPoint] {
        guard pts.count > 1 else { return pts }
        if fraction >= 0.999 { return pts }
        let maxIndex = CGFloat(pts.count - 1) * fraction
        let full = Int(floor(maxIndex))
        var result = Array(pts.prefix(full + 1))
        let t = maxIndex - CGFloat(full)
        if full + 1 < pts.count, t > 0.001 {
            let a = pts[full], b = pts[full + 1]
            result.append(CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
        }
        return result
    }
}

// MARK: - 实时折线图

struct SBChartSeries: Identifiable {
    var id: String { name }
    var name: String
    var color: Color
    var values: [Double]
    var dashed: Bool = false
    var area: Bool = false
    var symbol: String? = nil

    init(name: String, color: Color, values: [Double], dashed: Bool = false, area: Bool = false) {
        self.name = name; self.color = color; self.values = values; self.dashed = dashed; self.area = area
    }
}

struct SBLineChartView: View {
    let series: [SBChartSeries]
    var timestamps: [Date] = []
    var yMax: Double? = nil
    var height: CGFloat = 180
    var yLabel: (Double) -> String = { String(format: "%.1f", $0) }
    var xLabel: (Date) -> String = { SBFormat.shortTime($0) }
    var accessibilityTitle: String = "实时趋势图"
    var accessibilitySummary: String = ""
    var axisWidth: CGFloat = 52

    @State private var reveal: CGFloat = 0
    @State private var hasDrawn = false
    /// 点位 / Path 按 (revision, 绘图区宽, 高) 缓存：2 s 采样与切页反复求值时不重算（120Hz Batch 1）。
    @State private var plotCache = PlotGeometryCache()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme

    private let bottomInset: CGFloat = 18
    private let topInset: CGFloat = 8

    /// 只缓存不发布：改字段不触发视图更新（key 变化时整体清空）。
    private final class PlotGeometryCache {
        struct Key: Equatable { var revision: Int; var width: CGFloat; var height: CGFloat }
        var key: Key?
        var points: [String: [CGPoint]] = [:]
        var lines: [String: Path] = [:]
        var areas: [String: Path] = [:]

        func prepare(_ key: Key) {
            guard self.key != key else { return }
            self.key = key
            points.removeAll(keepingCapacity: true)
            lines.removeAll(keepingCapacity: true)
            areas.removeAll(keepingCapacity: true)
        }
    }

    /// 数据指纹：序列 id / 点数 / 全部数值 + 显式 yMax（`maxValue` 由它们决定）。
    private var dataRevision: Int {
        var hasher = Hasher()
        hasher.combine(yMax)
        for s in series {
            hasher.combine(s.id)
            hasher.combine(s.values.count)
            hasher.combine(s.dashed)
            hasher.combine(s.area)
            for v in s.values { hasher.combine(v) }
        }
        return hasher.finalize()
    }

    private func cacheKey(plot: CGRect) -> PlotGeometryCache.Key {
        PlotGeometryCache.Key(revision: dataRevision, width: plot.width, height: plot.height)
    }

    private var pointCount: Int { series.map { $0.values.count }.max() ?? 0 }
    private var maxValue: Double {
        if let yMax { return max(0.0001, yMax) }
        let m = series.flatMap { $0.values }.max() ?? 1
        return quantizedMax(m)
    }

    private func quantizedMax(_ m: Double) -> Double {
        guard m > 0 else { return 1 }
        let exp = floor(log10(m))
        let base = pow(10, exp)
        let f = m / base
        let nice: Double
        if f <= 1 { nice = 1 } else if f <= 2 { nice = 2 } else if f <= 5 { nice = 5 } else { nice = 10 }
        return nice * base
    }

    var body: some View {
        GeometryReader { geo in
            let plot = CGRect(x: axisWidth + 6, y: topInset, width: max(10, geo.size.width - axisWidth - 14), height: max(10, geo.size.height - topInset - bottomInset))
            ZStack(alignment: .topLeading) {
                chartBody(plot: plot)
                    // 描线入场只裁折线/网格/轴：悬停浮层在 mask 之外，永不被裁切（PRD §6.5-3）。
                    .mask(alignment: .leading) {
                        GeometryReader { g in
                            Rectangle().frame(width: g.size.width * reveal, height: g.size.height)
                        }
                    }
                // 悬停态独立成层：移动鼠标只重绘本层，折线与渐变区不重算；本层不参与命中测试。
                if pointCount > 1 {
                    SBChartHoverPlane(plot: plot, container: geo.size, timestamps: timestamps,
                                      series: series, maxValue: maxValue, yLabel: yLabel)
                }
            }
        }
        .frame(height: height)
        .onAppear {
            guard !hasDrawn else { return }
            hasDrawn = true
            if reduceMotion { reveal = 1 }
            else { withAnimation(SBMotion.chartDraw) { reveal = 1 } }
        }
        .onChange(of: reduceMotion) { _, rm in if rm { reveal = 1 } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityTitle)
        .accessibilityValue(accessibilitySummary)
    }

    /// 网格 / 折线 / 轴：只随数据与 reveal 变化，不感知悬停。
    private func chartBody(plot: CGRect) -> some View {
        let key = cacheKey(plot: plot)
        plotCache.prepare(key)
        return ZStack(alignment: .topLeading) {
            // Y 轴刻度与水平网格
            ForEach(0..<5, id: \.self) { i in
                let value = maxValue * Double(4 - i) / 4
                let y = plot.minY + plot.height * CGFloat(i) / 4
                Text(yLabel(value))
                    .font(SBFont.overline)
                    .foregroundStyle(SBColor.text.tertiary)
                    .frame(width: axisWidth, alignment: .trailing)
                    .position(x: axisWidth / 2, y: y)
                Path { p in
                    p.move(to: CGPoint(x: plot.minX, y: y))
                    p.addLine(to: CGPoint(x: plot.maxX, y: y))
                }
                .stroke(SBColor.trace.grid(for: scheme), style: StrokeStyle(lineWidth: 1, dash: [2, 4]))
            }

            // 序列（点位与 Path 命中缓存后直接复用，只有数据/尺寸变化才重算）
            ForEach(Array(series.enumerated()), id: \.element.id) { _, s in
                let pts = cachedPoints(for: s, plot: plot, key: key)
                if s.area, pts.count > 1 {
                    cachedArea(for: s, points: pts, plot: plot)
                        .fill(LinearGradient(colors: [s.color.opacity(0.22), Color.clear], startPoint: .top, endPoint: .bottom))
                        .opacity(reveal > 0.02 ? 1 : 0)
                }
                cachedLine(for: s, points: pts)
                    .trim(from: 0, to: reveal)
                    .stroke(s.color, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round, dash: s.dashed ? [5, 3] : []))
            }

            // X 轴标签
            if let first = timestamps.first, let last = timestamps.last, pointCount > 1 {
                Text(xLabel(first)).font(SBFont.overline).foregroundStyle(SBColor.text.tertiary)
                    .position(x: plot.minX + 16, y: plot.maxY + 11)
                Text(xLabel(last)).font(SBFont.overline).foregroundStyle(SBColor.text.tertiary)
                    .position(x: plot.maxX - 16, y: plot.maxY + 11)
                if pointCount > 4 {
                    let mid = timestamps[timestamps.count / 2]
                    Text(xLabel(mid)).font(SBFont.overline).foregroundStyle(SBColor.text.tertiary)
                        .position(x: plot.midX, y: plot.maxY + 11)
                }
            }
        }
        .frame(width: plot.maxX + 8, height: plot.maxY + bottomInset, alignment: .topLeading)
    }

    private func cachedPoints(for s: SBChartSeries, plot: CGRect, key: PlotGeometryCache.Key) -> [CGPoint] {
        if let hit = plotCache.points[s.id] { return hit }
        let pts = points(for: s.values, in: plot)
        plotCache.points[s.id] = pts
        return pts
    }

    private func cachedLine(for s: SBChartSeries, points pts: [CGPoint]) -> Path {
        if let hit = plotCache.lines[s.id] { return hit }
        let p = linePath(points: pts)
        plotCache.lines[s.id] = p
        return p
    }

    private func cachedArea(for s: SBChartSeries, points pts: [CGPoint], plot: CGRect) -> Path {
        if let hit = plotCache.areas[s.id] { return hit }
        let p = areaPath(points: pts, in: plot)
        plotCache.areas[s.id] = p
        return p
    }

    private func points(for values: [Double], in plot: CGRect) -> [CGPoint] {
        guard values.count > 1 else { return [] }
        return values.enumerated().map { i, v in
            let x = plot.minX + plot.width * CGFloat(i) / CGFloat(values.count - 1)
            let y = plot.maxY - plot.height * CGFloat(min(1, max(0, v / maxValue)))
            return CGPoint(x: x, y: y)
        }
    }

    private func linePath(points: [CGPoint]) -> Path {
        var p = Path()
        guard let first = points.first else { return p }
        p.move(to: first)
        for pt in points.dropFirst() { p.addLine(to: pt) }
        return p
    }

    private func areaPath(points: [CGPoint], in plot: CGRect) -> Path {
        var p = Path()
        guard let first = points.first, let last = points.last else { return p }
        p.move(to: CGPoint(x: first.x, y: plot.maxY))
        p.addLine(to: first)
        for pt in points.dropFirst() { p.addLine(to: pt) }
        p.addLine(to: CGPoint(x: last.x, y: plot.maxY))
        p.closeSubpath()
        return p
    }

}

// MARK: - 悬停层（十字准线 / 圆点 / 浮层）

/// 悬停态与折线本体隔离：归一化 X 持久保存，2s 采样刷新后按最近点重新吸附（不清空、不闪烁）；
/// 绘制的十字线 / 圆点 / 浮层全部 `allowsHitTesting(false)`，不会抢走 hover 事件；
/// 浮层在 X > 70% 时翻到竖线左侧，Y 钳制在容器内。
private struct SBChartHoverPlane: View {
    let plot: CGRect
    let container: CGSize
    let timestamps: [Date]
    let series: [SBChartSeries]
    let maxValue: Double
    let yLabel: (Double) -> String

    @State private var normalizedX: Double? = nil

    private let cardWidth: CGFloat = 188
    /// 浮层高度估算（时间行 + 每序列一行）：只用于在容器内钳制位置，不参与布局。
    private var cardHeight: CGFloat { 29 + CGFloat(series.count) * 18 }

    private var pointCount: Int { series.map { $0.values.count }.max() ?? 0 }

    /// 最近点吸附：X 是比例而非索引，样本平移 / 窗口切换后自动落在合法区间，无需重置。
    private var hoverIndex: Int? {
        guard let normalizedX else { return nil }
        return snappedIndex(normalizedX)
    }

    private func snappedIndex(_ normalized: Double) -> Int? {
        guard pointCount > 1 else { return nil }
        return min(pointCount - 1, max(0, Int((normalized * Double(pointCount - 1)).rounded())))
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let loc):
                        let rel = Double((loc.x - plot.minX) / max(1, plot.width))
                        let candidate = min(1, max(0, rel))
                        // 高频节流：十字线与浮层位置只取决于吸附点，点未变就不写 state（扫掠一次 ≈ 数据点数次重绘）。
                        if normalizedX == nil || snappedIndex(candidate) != hoverIndex {
                            normalizedX = candidate
                        }
                    case .ended:
                        normalizedX = nil
                    }
                }
            if let idx = hoverIndex {
                crosshair(index: idx)
                    .allowsHitTesting(false)
                card(index: idx)
                    .position(x: cardX(anchor: anchorX(idx)), y: cardY)
                    .allowsHitTesting(false)
            }
        }
        .frame(width: container.width, height: container.height)
        .transaction { $0.animation = nil }   // 跟随指针即时定位，无补间 → 无闪烁
    }

    private func anchorX(_ idx: Int) -> CGFloat {
        plot.minX + plot.width * CGFloat(idx) / CGFloat(max(1, pointCount - 1))
    }

    @ViewBuilder
    private func crosshair(index idx: Int) -> some View {
        let x = anchorX(idx)
        Path { p in
            p.move(to: CGPoint(x: x, y: plot.minY))
            p.addLine(to: CGPoint(x: x, y: plot.maxY))
        }
        .stroke(SBColor.text.tertiary, lineWidth: 1)
        ForEach(series) { s in
            if idx < s.values.count {
                let y = plot.maxY - plot.height * CGFloat(min(1, max(0, s.values[idx] / maxValue)))
                Circle().fill(SBColor.bg.surface).frame(width: 10, height: 10)
                    .overlay(Circle().stroke(s.color, lineWidth: 2))
                    .position(x: x, y: y)
            }
        }
    }

    private func cardX(anchor: CGFloat) -> CGFloat {
        let half = cardWidth / 2
        let flipLeft = (anchor - plot.minX) / max(1, plot.width) > 0.70
        let preferred = flipLeft ? anchor - 10 - half : anchor + 10 + half
        return min(max(preferred, half + 2), max(half + 2, container.width - half - 2))
    }

    private var cardY: CGFloat {
        let half = cardHeight / 2
        return min(max(plot.minY + half + 4, half + 2), max(half + 2, container.height - half - 2))
    }

    private func card(index: Int) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            if index < timestamps.count {
                Text(SBFormat.time(timestamps[index])).font(SBFont.overline).foregroundStyle(SBColor.text.tertiary)
            }
            ForEach(series) { s in
                if index < s.values.count {
                    HStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 1).fill(s.color).frame(width: 8, height: 3)
                        Text(s.name).font(SBFont.caption).foregroundStyle(SBColor.text.secondary)
                        Spacer(minLength: 6)
                        Text(yLabel(s.values[index])).font(SBFont.monoBadge).foregroundStyle(SBColor.text.primary)
                    }
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(width: cardWidth, alignment: .leading)
        .background(SBColor.bg.elevated, in: RoundedRectangle(cornerRadius: SBRadius.md, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: SBRadius.md, style: .continuous).strokeBorder(SBColor.border.hairline, lineWidth: 1))
        .shadow(color: Color.black.opacity(0.18), radius: 12, x: 0, y: 4)
    }
}

/// 图例项：色块 + 名称 + 当前值。
struct SBChartLegendItem: View {
    let color: Color
    let name: String
    var value: String? = nil
    var dashed: Bool = false

    var body: some View {
        HStack(spacing: 6) {
            if dashed {
                Path { p in p.move(to: CGPoint(x: 0, y: 1.5)); p.addLine(to: CGPoint(x: 14, y: 1.5)) }
                    .stroke(color, style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [4, 3]))
                    .frame(width: 14, height: 3)
            } else {
                RoundedRectangle(cornerRadius: 1.5).fill(color).frame(width: 12, height: 3)
            }
            Text(name).font(SBFont.callout).foregroundStyle(SBColor.text.secondary)
            if let value {
                Text(value).font(SBFont.monoBadge).foregroundStyle(SBColor.text.primary).monospacedDigit()
            }
        }
    }
}

// MARK: - 环形仪表

struct SBGaugeRing: View {
    let progress: Double          // 0...1
    var valueText: String
    var unit: String? = nil
    var caption: String? = nil
    var size: CGFloat = 116
    var lineWidth: CGFloat = 8
    var color: Color = SBColor.trace.primary

    @State private var shown: CGFloat = 0
    @State private var hasAppeared = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: SBSpace.s2) {
            ZStack {
                Circle().stroke(SBColor.bg.sunken, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                Circle()
                    .trim(from: 0, to: max(0.001, min(1, shown)))
                    .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                VStack(spacing: 1) {
                    SBReadout(value: valueText, unit: unit, size: size < 100 ? .m : .l, valueColor: SBColor.text.primary)
                }
            }
            .frame(width: size, height: size)
            if let caption {
                Text(caption).font(SBFont.caption).foregroundStyle(SBColor.text.tertiary).multilineTextAlignment(.center)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(valueText + (unit ?? ""))
        .onAppear {
            guard !hasAppeared else { return }
            hasAppeared = true
            if reduceMotion { shown = CGFloat(progress) }
            else { withAnimation(SBMotion.chartDraw) { shown = CGFloat(progress) } }
        }
        .onChange(of: progress) { _, newValue in
            guard hasAppeared else { return }
            if reduceMotion { shown = CGFloat(newValue) }
            else { withAnimation(.easeOut(duration: 0.24)) { shown = CGFloat(newValue) } }
        }
    }
}

// MARK: - 堆叠存储条（Canvas：无 GeometryReader，避免卡片内布局协商）

struct SBStorageBar: View {
    let usedFraction: Double        // 实际已用
    let purgeableFraction: Double   // 可清除（相对总量）
    var height: CGFloat = 12
    var showHatch: Bool = true
    @Environment(\.colorScheme) private var scheme

    /// 容量阈值：≥85% 琥珀、≥92% 朱砂红（亮/暗共用同一语义）。
    private var barColor: Color {
        if usedFraction >= 0.92 { return SBColor.status.danger.fill }
        if usedFraction >= 0.85 { return SBColor.status.warning.fill }
        return SBColor.trace.primary
    }

    var body: some View {
        Canvas { context, size in
            guard size.width > 1, size.height > 1 else { return }
            let h = min(height, size.height)
            let y = (size.height - h) / 2
            let radius = h / 2
            let track = Path(roundedRect: CGRect(x: 0, y: y, width: size.width, height: h), cornerRadius: radius, style: .continuous)
            context.fill(track, with: .color(SBColor.bg.sunken))

            let spacing: CGFloat = 2
            let usable = max(0, size.width - spacing)
            let used = CGFloat(max(0, min(1, usedFraction)))
            let purge = CGFloat(max(0, min(1 - Double(used), purgeableFraction)))
            let usedW = usable * used
            let purgeW = usable * purge

            if usedW > 0.5 {
                let rect = CGRect(x: 0, y: y, width: usedW, height: h)
                context.fill(Path(roundedRect: rect, cornerRadius: radius, style: .continuous), with: .color(barColor))
            }
            if purgeW > 0.5 {
                let rect = CGRect(x: usedW + spacing, y: y, width: purgeW, height: h)
                let clip = Path(roundedRect: rect, cornerRadius: radius, style: .continuous)
                context.drawLayer { layer in
                    layer.clip(to: clip)
                    layer.fill(clip, with: .color(barColor.opacity(0.40)))
                    if showHatch {
                        var x = rect.minX - h
                        while x < rect.maxX + h {
                            var hatch = Path()
                            hatch.move(to: CGPoint(x: x, y: rect.maxY))
                            hatch.addLine(to: CGPoint(x: x + h, y: rect.minY))
                            layer.stroke(hatch, with: .color(SBColor.bg.surface.opacity(0.65)), lineWidth: 1.2)
                            x += 4
                        }
                    }
                }
            }
        }
        .frame(height: height + 2)
        .accessibilityHidden(true)
    }
}

// MARK: - 信道拥塞图（Wi-Fi）

struct SBChannelAP: Identifiable, Equatable {
    let id: String
    var ssid: String?
    var bssid: String
    var channel: Int
    var widthMHz: Int
    var rssi: Int
    var isCurrent: Bool
    var security: String?
}

enum SBWiFiBand: String, CaseIterable, Hashable {
    case ghz2_4 = "2.4 GHz"
    case ghz5 = "5 GHz"
    case ghz6 = "6 GHz"
    var displayName: String { rawValue }
    var shortName: String {
        switch self { case .ghz2_4: return "2.4 GHz"; case .ghz5: return "5 GHz"; case .ghz6: return "6 GHz" }
    }
}

struct SBChannelChart: View {
    let aps: [SBChannelAP]
    let band: SBWiFiBand
    var height: CGFloat = 220

    @State private var grown = false
    @State private var hoveredID: String? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme

    private let minDBM: Double = -90
    private let maxDBM: Double = -30

    var body: some View {
        GeometryReader { geo in
            // top 留出 22 pt：避免 "dBm" 单位与 −30 刻度标签重叠（QA D-05）
            let left: CGFloat = 46, bottom: CGFloat = 30, top: CGFloat = 22, right: CGFloat = 10
            let plot = CGRect(x: left, y: top, width: max(10, geo.size.width - left - right), height: max(10, geo.size.height - top - bottom))
            ZStack(alignment: .topLeading) {
                // 网格
                ForEach([-30, -50, -70, -90], id: \.self) { dbm in
                    let y = yPos(Double(dbm), plot: plot)
                    Text("\(dbm)").font(SBFont.overline).foregroundStyle(SBColor.text.tertiary)
                        .frame(width: left - 8, alignment: .trailing)
                        .position(x: (left - 8) / 2, y: y)
                    Path { p in p.move(to: CGPoint(x: plot.minX, y: y)); p.addLine(to: CGPoint(x: plot.maxX, y: y)) }
                        .stroke(SBColor.trace.grid(for: scheme), style: StrokeStyle(lineWidth: 1, dash: [2, 4]))
                }
                Text("dBm").font(SBFont.overline).foregroundStyle(SBColor.text.tertiary)
                    .position(x: 18, y: 8)
                // 信道刻度
                ForEach(channelTicks, id: \.self) { ch in
                    let x = xPos(Double(ch), plot: plot)
                    Text(verbatim: "\(ch)").font(SBFont.overline).foregroundStyle(SBColor.text.tertiary)
                        .position(x: x, y: plot.maxY + 12)
                }
                // AP 柱
                ForEach(Array(aps.enumerated()), id: \.element.id) { index, ap in
                    let rawCenterX = xPos(Double(ap.channel), plot: plot)
                    // MHz → 信道跨度：5 MHz / 信道，再除以当前频段轴跨度（Ponytail P1-3）。
                    let rawWidth = max(5, CGFloat(ap.widthMHz) / 5 / channelSpan * plot.width)
                    // 频宽包络按 plot 左右边界裁剪，避免 80/160 MHz 柱越界到卡片内边距（QA D-05）
                    let rawLeft = rawCenterX - rawWidth / 2
                    let leftEdge = max(plot.minX, rawLeft)
                    let rightEdge = min(plot.maxX, rawLeft + rawWidth)
                    let barWidth = max(0, rightEdge - leftEdge)
                    let centerX = leftEdge + barWidth / 2
                    let topY = yPos(Double(ap.rssi), plot: plot)
                    let barHeight = max(2, plot.maxY - topY)
                    let isHovered = hoveredID == ap.id
                    ZStack(alignment: .top) {
                        if ap.isCurrent {
                            RoundedRectangle(cornerRadius: 2, style: .continuous)
                                .fill(SBColor.accent.fill.opacity(isHovered ? 0.95 : 0.82))
                                .overlay(RoundedRectangle(cornerRadius: 2, style: .continuous).strokeBorder(SBColor.accent.pressed, lineWidth: 1))
                            Image(systemName: "triangle.fill")
                                .font(.system(size: 7, weight: .bold))
                                .foregroundStyle(SBColor.accent.fill)
                                .rotationEffect(.degrees(180))
                                .offset(y: -8)
                        } else {
                            RoundedRectangle(cornerRadius: 2, style: .continuous)
                                .fill(SBColor.trace.primary.opacity(index.hasEvenParity ? 0.28 : 0.16))
                                .overlay(RoundedRectangle(cornerRadius: 2, style: .continuous).strokeBorder(SBColor.trace.primary.opacity(0.85), lineWidth: 1))
                        }
                    }
                    .frame(width: barWidth, height: barHeight)
                    .scaleEffect(y: grown ? 1 : 0.001, anchor: .bottom)
                    .position(x: centerX, y: plot.maxY - barHeight / 2)
                    .opacity(barWidth < 0.5 ? 0 : 1)
                    .onHover { inside in hoveredID = inside ? ap.id : (hoveredID == ap.id ? nil : hoveredID) }
                    .zIndex(isHovered ? 5 : 1)
                }
                if let hovered = aps.first(where: { $0.id == hoveredID }) {
                    apTooltip(hovered)
                        .position(x: min(max(xPos(Double(hovered.channel), plot: plot), plot.minX + 104), plot.maxX - 104),
                                  y: max(44, yPos(Double(hovered.rssi), plot: plot) - 46))
                        .zIndex(10)
                }
            }
        }
        .frame(height: height)
        .onAppear {
            guard !grown else { return }
            if reduceMotion { grown = true }
            else { withAnimation(.easeOut(duration: 0.36)) { grown = true } }
        }
        .onChange(of: band) { _, _ in
            grown = false
            if reduceMotion { grown = true }
            else { withAnimation(.easeOut(duration: 0.36)) { grown = true } }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(band.displayName) 信道拥塞图")
        .accessibilityValue(accessibilitySummary)
    }

    private var channelSpan: CGFloat {
        switch band {
        // 与 xPos 的轴跨度一致：2.4G 1–15、5G 32–177、6G 1–233。
        case .ghz2_4: return 14
        case .ghz5: return 145
        case .ghz6: return 232
        }
    }

    private var channelTicks: [Int] {
        switch band {
        case .ghz2_4: return [1, 6, 11, 14]
        case .ghz5: return [36, 64, 100, 149, 177]
        case .ghz6: return [1, 65, 129, 193]
        }
    }

    private func xPos(_ channel: Double, plot: CGRect) -> CGFloat {
        switch band {
        case .ghz2_4: return plot.minX + plot.width * CGFloat((channel - 1) / 14)
        case .ghz5: return plot.minX + plot.width * CGFloat((channel - 32) / 145)
        case .ghz6: return plot.minX + plot.width * CGFloat((channel - 1) / 232)
        }
    }

    private func yPos(_ dbm: Double, plot: CGRect) -> CGFloat {
        let clamped = max(minDBM, min(maxDBM, dbm))
        let f = (clamped - minDBM) / (maxDBM - minDBM)
        return plot.maxY - plot.height * CGFloat(f)
    }

    private var accessibilitySummary: String {
        guard !aps.isEmpty else { return "未扫描到该频段的 AP" }
        let current = aps.first(where: { $0.isCurrent })
        return "\(band.displayName) 共 \(aps.count) 个 AP，本机信道 \(current?.channel ?? 0)，RSSI \(current.map { SBFormat.rssi($0.rssi) } ?? "未知")"
    }

    private func apTooltip(_ ap: SBChannelAP) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(ap.ssid ?? "隐藏网络").font(SBFont.bodyStrong).foregroundStyle(SBColor.text.primary)
            Text(ap.bssid).font(SBFont.monoS).foregroundStyle(SBColor.text.secondary)
            Text("信道 \(ap.channel) · \(ap.widthMHz) MHz · \(SBFormat.rssi(ap.rssi))").font(SBFont.caption).foregroundStyle(SBColor.text.secondary)
            if let sec = ap.security, !sec.isEmpty {
                Text(sec).font(SBFont.caption).foregroundStyle(SBColor.text.tertiary)
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .frame(minWidth: 168, alignment: .leading)
        .background(SBColor.bg.elevated, in: RoundedRectangle(cornerRadius: SBRadius.md, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: SBRadius.md, style: .continuous).strokeBorder(SBColor.border.hairline, lineWidth: 1))
        .shadow(color: Color.black.opacity(0.18), radius: 12, x: 0, y: 4)
    }
}

private extension Int {
    var hasEvenParity: Bool { self % 2 == 0 }
}
