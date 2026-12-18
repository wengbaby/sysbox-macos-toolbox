// SBMotion.swift — SysBox 动效令牌（MOTION-SPEC §2）
// 所有 withAnimation / .animation 调用都经由 SBMotion.resolve 或显式 reduceMotion 三元判断。

import SwiftUI

enum SBMotion {
    // MARK: 时长（秒）
    enum Duration {
        static let instant: TimeInterval = 0
        static let micro: TimeInterval = 0.08
        static let fast: TimeInterval = 0.14
        static let standard: TimeInterval = 0.20
        static let moderate: TimeInterval = 0.28
        static let slow: TimeInterval = 0.36
        static let deliberate: TimeInterval = 0.48
        static let chart: TimeInterval = 0.60
    }

    // MARK: 曲线
    static let standard   = Animation.timingCurve(0.20, 0.00, 0.00, 1.00, duration: Duration.standard)
    static let enter      = Animation.timingCurve(0.05, 0.70, 0.10, 1.00, duration: Duration.standard)
    static let exit       = Animation.timingCurve(0.30, 0.00, 0.70, 0.20, duration: Duration.fast)
    static let linear     = Animation.linear(duration: Duration.standard)
    static let chartDraw  = Animation.timingCurve(0.16, 1.00, 0.30, 1.00, duration: Duration.chart)
    static let chartLive  = Animation.easeOut(duration: 0.30)
    static let numeric    = Animation.timingCurve(0.20, 0.00, 0.00, 1.00, duration: Duration.moderate)
    static let page       = Animation.timingCurve(0.20, 0.00, 0.00, 1.00, duration: Duration.standard)
    static let hover      = Animation.timingCurve(0.20, 0.00, 0.00, 1.00, duration: 0.18)
    static let hoverOut   = Animation.timingCurve(0.20, 0.00, 0.00, 1.00, duration: Duration.fast)
    static let toastOut   = Animation.timingCurve(0.30, 0.00, 0.70, 0.20, duration: 0.16)
    static let pulse      = Animation.easeOut(duration: 0.32)
    static let shimmer    = Animation.linear(duration: 1.4).repeatForever(autoreverses: false)
    static let breathe    = Animation.easeInOut(duration: 1.6).repeatForever(autoreverses: true)
    static let spin       = Animation.linear(duration: 1.0).repeatForever(autoreverses: false)

    // MARK: 弹簧
    static let press      = Animation.spring(response: 0.24, dampingFraction: 0.72)
    static let snappy     = Animation.spring(response: 0.28, dampingFraction: 0.74)
    static let bouncy     = Animation.spring(response: 0.36, dampingFraction: 0.64)
    static let gentle     = Animation.spring(response: 0.42, dampingFraction: 0.86)
    static let settle     = Animation.spring(response: 0.50, dampingFraction: 0.82)
    static let toastIn    = Animation.spring(response: 0.32, dampingFraction: 0.78)
    static let toastStack = Animation.spring(response: 0.36, dampingFraction: 0.86)
    static let listFilter = Animation.spring(response: 0.34, dampingFraction: 0.86)

    /// 唯一允许的「降级后仍保留」动效：≤ 120 ms 淡入。
    static let reduceFade = Animation.easeOut(duration: 0.10)

    /// 普通动效：减少动态效果时降级为短淡入；循环动效返回 nil。
    static func resolve(_ animation: Animation, reduceMotion: Bool, loops: Bool = false) -> Animation? {
        if reduceMotion { return loops ? nil : reduceFade }
        return animation
    }
}

/// 环境动效作用域：一次性读取 reduceMotion 后提供降级后的动画。
struct SBMotionScope {
    let reduceMotion: Bool
    func callAsFunction(_ base: Animation) -> Animation { reduceMotion ? SBMotion.reduceFade : base }
    func loop(_ base: Animation) -> Animation? { reduceMotion ? nil : base }
}
