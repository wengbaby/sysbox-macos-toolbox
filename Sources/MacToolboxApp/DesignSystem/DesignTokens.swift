// DesignTokens.swift — SysBox 设计令牌（DESIGN-SYSTEM §2 / §3 / §4）
// 原始 hex 只允许出现在本文件；业务视图一律引用 SBColor / SBFont / SBSpace / SBRadius / SBShadow。

import SwiftUI
import AppKit

// MARK: - Hex 基础

extension NSColor {
    convenience init(sbHex hex: UInt32, alpha: CGFloat = 1) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: alpha)
    }
}

extension Color {
    /// 成对定义浅色 / 深色值；AppKit 桥接视图与 SwiftUI 共用同一组令牌。
    static func sb(light: UInt32, dark: UInt32, alpha: CGFloat = 1) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return NSColor(sbHex: isDark ? dark : light, alpha: alpha)
        })
    }

    /// 独立 sRGB 颜色（按 colorScheme 手工叠加透明层时使用）。
    init(sbHex hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }
}

// MARK: - 语义颜色令牌

enum SBColor {

    enum bg {
        static let canvas   = Color.sb(light: 0xF1F0EC, dark: 0x121416)
        static let surface  = Color.sb(light: 0xFBFAF7, dark: 0x1A1D20)
        static let elevated = Color.sb(light: 0xFFFFFF, dark: 0x22262A)
        static let sunken   = Color.sb(light: 0xE8E6E0, dark: 0x0C0E10)
        static let sidebarFallback = Color.sb(light: 0xECEAE4, dark: 0x17191C)
        static let hover    = Color.sb(light: 0x191B1D, dark: 0xF2F0EA, alpha: 0.05)
        static let pressed  = Color.sb(light: 0x191B1D, dark: 0xF2F0EA, alpha: 0.09)
        static let scrim    = Color.sb(light: 0x0B0C0D, dark: 0x000000, alpha: 0.42)
    }

    enum border {
        static let hairline = Color.sb(light: 0xDCD9D1, dark: 0x2C3136)
        static let strong   = Color.sb(light: 0xC9C5BB, dark: 0x3D444B)
        static let control  = Color.sb(light: 0x85817A, dark: 0x6E767D)
    }

    enum text {
        static let primary   = Color.sb(light: 0x191B1D, dark: 0xF2F0EA)
        static let secondary = Color.sb(light: 0x4E555B, dark: 0xA8B0B6)
        static let tertiary  = Color.sb(light: 0x60686E, dark: 0x8A939A)
        static let disabled  = Color.sb(light: 0x9AA0A5, dark: 0x5B646B)
        static let onAccent  = Color.sb(light: 0x1A1208, dark: 0x1A1208)
        static let inverse   = Color.sb(light: 0xFBFAF7, dark: 0xFBFAF7)
    }

    enum accent {
        static let fill     = Color.sb(light: 0xF2711C, dark: 0xF2711C)
        static let hover    = Color.sb(light: 0xFF8F45, dark: 0xFF8F45)
        static let pressed  = Color.sb(light: 0xD95A0E, dark: 0xD95A0E)
        static let text     = Color.sb(light: 0xB5470B, dark: 0xFFAA6B)
        static let focusRing = Color.sb(light: 0xB5470B, dark: 0xFFAA6B)
        /// 原生 switch 的 tint：使用固定 sRGB（而非动态 NSColor），避免 macOS 26 在非 key 窗口
        /// 或动态颜色解析路径下把开态轨道退化成中性灰（设计验收 DR-01）。
        static let switchTint = Color(sbHex: 0xF2711C)
        /// 可交互卡片 hover 描边：浅 #F2711C @40%，深 #FF8F45 @40%
        static let border   = Color.sb(light: 0xF2711C, dark: 0xFF8F45, alpha: 0.40)
        /// 可交互卡片按下底色（浅琥珀 8% / 深琥珀 10%）
        static let tintBg   = Color.sb(light: 0xF2711C, dark: 0xFF8F45, alpha: 0.09)

        /// 选中底：叠在 bg.surface 上；浅 12%，深 16%
        static func selection(for scheme: ColorScheme) -> Color {
            Color(sbHex: 0xF2711C, opacity: scheme == .dark ? 0.16 : 0.12)
        }
        /// 卡片 hover 光晕：浅 #FF8F45 @10%，深 @14%
        static func glow(for scheme: ColorScheme) -> Color {
            Color(sbHex: 0xFF8F45, opacity: scheme == .dark ? 0.14 : 0.10)
        }
    }

    enum trace {
        static let primary    = Color.sb(light: 0x0C8578, dark: 0x2FCBB5)
        static let secondary  = Color.sb(light: 0xB5470B, dark: 0xFF9A52)
        static let tertiary   = Color.sb(light: 0x2E6CA4, dark: 0x7DB7F0)
        static let quaternary = Color.sb(light: 0xB03A5B, dark: 0xF08CA8)
        static let muted      = Color.sb(light: 0x5F6B76, dark: 0x9AA7B2)
        /// 图表网格线：浅 8%，深 10%
        static func grid(for scheme: ColorScheme) -> Color {
            scheme == .dark ? Color(sbHex: 0xF2F0EA, opacity: 0.10)
                            : Color(sbHex: 0x191B1D, opacity: 0.08)
        }
    }

    enum status {
        enum success {
            static let text   = Color.sb(light: 0x1B7A4B, dark: 0x5BD68F)
            static let bg     = Color.sb(light: 0xE4F3EA, dark: 0x123326)
            static let border = Color.sb(light: 0xA9D9BC, dark: 0x1E4D36)
            static let fill   = Color.sb(light: 0x1B7A4B, dark: 0x1F8F5A)
        }
        enum warning {
            static let text   = Color.sb(light: 0x8A5300, dark: 0xF3B94C)
            static let bg     = Color.sb(light: 0xFCF0D7, dark: 0x3A2B0E)
            static let border = Color.sb(light: 0xEBCB8B, dark: 0x5C4516)
            static let fill   = Color.sb(light: 0xB45309, dark: 0xE0A43A)
        }
        enum danger {
            static let text   = Color.sb(light: 0xB3261E, dark: 0xFF7B70)
            static let bg     = Color.sb(light: 0xFBE9E7, dark: 0x3D1714)
            static let border = Color.sb(light: 0xF0B4AE, dark: 0x632621)
            static let fill   = Color.sb(light: 0xB3261E, dark: 0xCC3B33)
        }
        enum info {
            static let text   = Color.sb(light: 0x1C5D99, dark: 0x72B5F2)
            static let bg     = Color.sb(light: 0xE6F0FA, dark: 0x10273B)
            static let border = Color.sb(light: 0xA9C8E8, dark: 0x1D4366)
            static let fill   = Color.sb(light: 0x1C5D99, dark: 0x3E8FD9)
        }
    }
}

// MARK: - 间距 / 圆角

enum SBSpace {
    static let s0_5: CGFloat = 2,  s1: CGFloat = 4,  s1_5: CGFloat = 6
    static let s2: CGFloat = 8,    s2_5: CGFloat = 10, s3: CGFloat = 12
    static let s4: CGFloat = 16,   s5: CGFloat = 20, s6: CGFloat = 24
    static let s8: CGFloat = 32,   s10: CGFloat = 40, s12: CGFloat = 48, s16: CGFloat = 64
}

enum SBRadius {
    static let xs: CGFloat = 4, sm: CGFloat = 6, md: CGFloat = 8
    static let lg: CGFloat = 12, xl: CGFloat = 16
}

// MARK: - 字体

enum SBFont {
    static let readoutXL  = Font.system(size: 34, weight: .semibold).monospacedDigit()
    static let readoutL   = Font.system(size: 26, weight: .semibold).monospacedDigit()
    static let readoutM   = Font.system(size: 19, weight: .semibold).monospacedDigit()
    static let pageTitle  = Font.system(size: 17, weight: .semibold)
    static let dialogTitle = Font.system(size: 17, weight: .semibold)
    static let section    = Font.system(size: 15, weight: .semibold)
    static let body       = Font.system(size: 13, weight: .regular)
    static let bodyStrong = Font.system(size: 13, weight: .semibold)
    static let bodyMedium = Font.system(size: 13, weight: .medium)
    static let button     = Font.system(size: 13, weight: .medium)
    static let buttonStrong = Font.system(size: 13, weight: .semibold)
    static let callout    = Font.system(size: 12, weight: .regular)
    static let caption    = Font.system(size: 11, weight: .regular)
    static let captionMedium = Font.system(size: 11, weight: .medium)
    static let overline   = Font.system(size: 10, weight: .medium, design: .monospaced)
    static let monoM      = Font.system(size: 12, weight: .regular, design: .monospaced)
    static let monoS      = Font.system(size: 11, weight: .regular, design: .monospaced)
    static let monoBadge  = Font.system(size: 11, weight: .semibold, design: .monospaced)
    static let badge      = Font.system(size: 11, weight: .semibold)
    static let unitXL     = Font.system(size: 15, weight: .medium)
    static let unitL      = Font.system(size: 13, weight: .medium)
    static let unitM      = Font.system(size: 12, weight: .medium)
    static let iconButton = Font.system(size: 14, weight: .medium)
}

// MARK: - 阴影

struct SBShadowLayer {
    let color: Color
    let radius: CGFloat
    let x: CGFloat
    let y: CGFloat
}

enum SBShadow {
    static func l1(_ scheme: ColorScheme) -> [SBShadowLayer] {
        // 单层 E1：少一次离屏阴影合成，降低卡片每 tick 重绘成本（QA D-01 实测优化）。
        scheme == .dark
        ? [.init(color: Color.black.opacity(0.28), radius: 4, x: 0, y: 2)]
        : [.init(color: Color(sbHex: 0x1A1C1E, opacity: 0.06), radius: 5, x: 0, y: 2)]
    }
    static func l2(_ scheme: ColorScheme) -> [SBShadowLayer] {
        scheme == .dark
        ? [.init(color: Color.black.opacity(0.45), radius: 18, x: 0, y: 8)]
        : [.init(color: Color(sbHex: 0x1A1C1E, opacity: 0.07), radius: 4, x: 0, y: 2),
           .init(color: Color(sbHex: 0x1A1C1E, opacity: 0.09), radius: 16, x: 0, y: 6)]
    }
    static func l3(_ scheme: ColorScheme) -> [SBShadowLayer] {
        scheme == .dark
        ? [.init(color: Color.black.opacity(0.55), radius: 28, x: 0, y: 12)]
        : [.init(color: Color(sbHex: 0x1A1C1E, opacity: 0.10), radius: 10, x: 0, y: 4),
           .init(color: Color(sbHex: 0x1A1C1E, opacity: 0.08), radius: 24, x: 0, y: 8)]
    }
    static func l4(_ scheme: ColorScheme) -> [SBShadowLayer] {
        scheme == .dark
        ? [.init(color: Color.black.opacity(0.65), radius: 56, x: 0, y: 28)]
        : [.init(color: Color.black.opacity(0.24), radius: 48, x: 0, y: 24),
           .init(color: Color(sbHex: 0x1A1C1E, opacity: 0.10), radius: 12, x: 0, y: 4)]
    }
    static func glow(_ scheme: ColorScheme) -> SBShadowLayer {
        .init(color: SBColor.accent.glow(for: scheme), radius: scheme == .dark ? 20 : 18, x: 0, y: 0)
    }
}

extension View {
    func sbShadow(_ layers: [SBShadowLayer]) -> some View {
        self.modifier(SBShadowModifier(layers: layers))
    }
}

private struct SBShadowModifier: ViewModifier {
    let layers: [SBShadowLayer]
    func body(content: Content) -> some View {
        layers.reduce(AnyView(content)) { view, l in
            AnyView(view.shadow(color: l.color, radius: l.radius, x: l.x, y: l.y))
        }
    }
}

// MARK: - 通用修饰

extension View {
    /// 2 pt 间隙 + 2.5 pt 焦点环（键盘焦点可见）
    func sbFocusRing(_ focused: Bool, radius: CGFloat = SBRadius.md) -> some View {
        overlay {
            if focused {
                RoundedRectangle(cornerRadius: radius + 3, style: .continuous)
                    .strokeBorder(SBColor.accent.focusRing, lineWidth: 2.5)
                    .padding(-4.5)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
    }

    /// 卡片基底：surface + 连续圆角 + 1 pt hairline + E1
    func sbCardSurface(padding: CGFloat = SBSpace.s4, radius: CGFloat = SBRadius.lg) -> some View {
        self.modifier(SBCardSurfaceModifier(padding: padding, radius: radius))
    }
}

struct SBCardSurfaceModifier: ViewModifier {
    var padding: CGFloat = SBSpace.s4
    var radius: CGFloat = SBRadius.lg
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(SBColor.bg.surface, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(SBColor.border.hairline, lineWidth: contrast == .increased ? 1.5 : 1)
            }
            .sbShadow(SBShadow.l1(scheme))
    }
}

/// Overline 样式（通道编号 / 分组表头）
struct SBOverlineText: View {
    let text: String
    var color: Color = SBColor.text.tertiary
    var body: some View {
        Text(text)
            .font(SBFont.overline)
            .textCase(.uppercase)
            .tracking(0.8)
            .foregroundStyle(color)
            .lineLimit(1)
    }
}

extension View {
    func sbOverline() -> some View {
        self.font(SBFont.overline)
            .textCase(.uppercase)
            .tracking(0.8)
            .foregroundStyle(SBColor.text.tertiary)
    }
}

// MARK: - 读数组合

struct SBReadout: View {
    enum Size { case xl, l, m
        var valueFont: Font {
            switch self { case .xl: return SBFont.readoutXL; case .l: return SBFont.readoutL; case .m: return SBFont.readoutM }
        }
        var unitFont: Font {
            switch self { case .xl: return SBFont.unitXL; case .l: return SBFont.unitL; case .m: return SBFont.unitM }
        }
    }
    let value: String
    var unit: String? = nil
    var size: Size = .xl
    var valueColor: Color = SBColor.text.primary
    var unitColor: Color = SBColor.text.tertiary

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(value)
                .font(size.valueFont)
                .monospacedDigit()
                .foregroundStyle(valueColor)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            if let unit, !unit.isEmpty {
                Text(unit)
                    .font(size.unitFont)
                    .foregroundStyle(unitColor)
                    .lineLimit(1)
            }
        }
    }
}

// MARK: - 数字格式（统一口径）

enum SBFormat {
    /// 进位字节：1.2 MB / 4.2 GB / 84 KB/s
    static func bytes(_ value: Double, suffix: String = "", fraction: Int = 1) -> String {
        let v = max(0, value)
        let units = ["B", "KB", "MB", "GB", "TB"]
        var idx = 0
        var n = v
        while n >= 1024, idx < units.count - 1 { n /= 1024; idx += 1 }
        if idx == 0 { return String(format: "%.0f %@%@", n, units[idx], suffix) }
        return String(format: "%.\(fraction)f %@%@", n, units[idx], suffix)
    }
    static func bytesInt(_ value: Int64, fraction: Int = 1) -> String {
        bytes(Double(value), fraction: fraction)
    }
    static func rate(_ bytesPerSecond: Double) -> String {
        bytes(bytesPerSecond, suffix: "/s")
    }
    static func percent(_ value: Double, fraction: Int = 1) -> String {
        String(format: "%.\(fraction)f%%", value)
    }
    /// 采样间隔统一显示：整数省略小数位（2s / 1s），非整数保留一位（0.5s）。
    static func interval(_ seconds: Double) -> String {
        let text = seconds == seconds.rounded() ? String(Int(seconds)) : String(format: "%.1f", seconds)
        return "\(text)s"
    }
    static func signed(_ value: Double, fraction: Int = 1) -> String {
        let sign = value >= 0 ? "+" : "−"
        return sign + String(format: "%.\(fraction)f", abs(value))
    }
    static func rssi(_ value: Int) -> String {
        // dBm 恒为负值；0 / 正值表示不可用，显示占位而不是伪造 −0 dBm。
        value < 0 ? "−\(abs(value)) dBm" : "—"
    }
    static let timeFormatter: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "zh_CN"); f.dateFormat = "HH:mm:ss"; return f
    }()
    static let shortTimeFormatter: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "zh_CN"); f.dateFormat = "HH:mm"; return f
    }()
    static let dateTimeFormatter: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "zh_CN"); f.dateFormat = "MM-dd HH:mm:ss"; return f
    }()
    static func time(_ date: Date) -> String { timeFormatter.string(from: date) }
    static func shortTime(_ date: Date) -> String { shortTimeFormatter.string(from: date) }
    static func dateTime(_ date: Date) -> String { dateTimeFormatter.string(from: date) }
    static func duration(_ seconds: TimeInterval) -> String {
        if seconds < 1 { return String(format: "%.0f ms", seconds * 1000) }
        if seconds < 60 { return String(format: "%.1f s", seconds) }
        let m = Int(seconds) / 60, s = Int(seconds) % 60
        return "\(m) 分 \(s) 秒"
    }
}
