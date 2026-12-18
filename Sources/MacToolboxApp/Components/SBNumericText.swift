// SBNumericText.swift — 核心读数数字滚动（MOTION-SPEC §4.6；评审：仅用于 ≤4–6 个核心大读数）

import SwiftUI

struct SBNumericText: View {
    let value: Double
    var fractionDigits: Int = 1
    var unit: String? = nil
    var size: SBReadout.Size = .xl
    /// 采样频率 > 2 Hz（0.5 s 调试模式）时关闭滚动。
    var rollEnabled: Bool = true
    var valueColor: Color = SBColor.text.primary

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(value, format: .number.precision(.fractionLength(fractionDigits)))
                .font(size.valueFont)
                .monospacedDigit()
                .foregroundStyle(valueColor)
                .contentTransition((reduceMotion || !rollEnabled) ? .identity : .numericText(value: value))
                .animation((reduceMotion || !rollEnabled) ? nil : SBMotion.numeric, value: value)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            if let unit, !unit.isEmpty {
                Text(unit)
                    .font(size.unitFont)
                    .foregroundStyle(SBColor.text.tertiary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
