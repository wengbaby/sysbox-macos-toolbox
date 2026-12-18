// SBEnvironment.swift — 应用级环境值（窗口活跃 / 降低透明度回退等）

import SwiftUI

private struct SBWindowActiveKey: EnvironmentKey {
    static let defaultValue: Bool = true
}

extension EnvironmentValues {
    /// 主窗口是否活跃且未被遮挡（由 AppActivityMonitor 更新）；false 时暂停循环动画与骨架微光。
    var sbWindowActive: Bool {
        get { self[SBWindowActiveKey.self] }
        set { self[SBWindowActiveKey.self] = newValue }
    }
}
