// BatterySensorsTabs.swift — 系统工具 · 电池 + 传感器（AU2-05 从 ToolsView 拆出，纯移动不改行为）
// 电池读数来自 IOKit / pmset；传感器不可用时必须给出原因，绝不填 0。

import SwiftUI
import MacToolboxCore

struct BatteryToolsTab: View {
    @EnvironmentObject private var store: ToolboxStore

    var body: some View {
        SBPageScroll(spacing: SBSpace.s4) {
            if let battery = store.battery {
                if battery.hasBattery {
                    batteryContent(battery)
                } else {
                    SBEmptyState(kind: .hardware, title: "未检测到内置电池",
                                 message: battery.note ?? "当前为交流供电模式，电池信息不可用。",
                                 primaryTitle: "重新读取", primaryImage: "arrow.clockwise",
                                 primaryAction: { sbRun { await store.refreshSystem() } })
                }
            } else {
                VStack(alignment: .leading, spacing: SBSpace.s3) {
                    SBSkeletonBlock(height: 22, width: 160)
                    SBSkeletonBlock(height: 120)
                    SBSkeletonBlock(height: 14, width: 240)
                }
                .sbCardSurface(padding: SBSpace.s5)
                .accessibilityLabel("正在读取电池信息")
            }
        }
    }

    private func batteryContent(_ b: BatteryInfo) -> some View {
        let health = b.healthPercent ?? 0
        let healthColor: Color = health >= 80 ? SBColor.trace.primary : (health >= 60 ? SBColor.status.warning.fill : SBColor.status.danger.fill)
        return Group {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 380), spacing: SBSpace.s4)], spacing: SBSpace.s4) {
                SBCard(overline: "电池健康", padding: SBSpace.s5, spacing: SBSpace.s3) {
                    HStack(alignment: .center, spacing: SBSpace.s5) {
                        SBGaugeRing(progress: health / 100, valueText: "\(Int(health.rounded()))", unit: "%",
                                    caption: "健康度（最大容量 / 设计容量）", size: 132, color: healthColor)
                        VStack(alignment: .leading, spacing: SBSpace.s2) {
                            HStack(spacing: SBSpace.s2) {
                                Text("当前电量").font(SBFont.caption).foregroundStyle(SBColor.text.tertiary)
                                Spacer()
                            }
                            SBReadout(value: "\(b.currentCapacityPercent ?? 0)", unit: "%", size: .xl)
                            HStack(spacing: SBSpace.s1_5) {
                                SBStatusBadge(text: b.isCharging ? "充电中" : (b.isPluggedIn ? "已接电" : "电池供电"),
                                              kind: b.isCharging ? .success : .neutral,
                                              systemImage: b.isCharging ? "bolt.fill" : (b.isPluggedIn ? "powerplug.fill" : "battery.50"), compact: true)
                                SBStatusBadge(text: "状态 \(b.condition)", kind: .neutral, compact: true)
                            }
                            Text("\(b.powerFlowDescription) · 电源来源 \(b.powerSource)")
                                .font(SBFont.caption).foregroundStyle(SBColor.text.secondary)
                        }
                    }
                    if let note = b.note, !note.isEmpty {
                        Text(note).font(SBFont.caption).foregroundStyle(SBColor.text.tertiary).fixedSize(horizontal: false, vertical: true)
                    }
                }
                SBCard(overline: "电池详情 · 只读", padding: SBSpace.s5, spacing: SBSpace.s2_5) {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: SBSpace.s3), GridItem(.flexible(), spacing: SBSpace.s3)], alignment: .leading, spacing: SBSpace.s2_5) {
                        batteryFact("设计容量", b.designCapacitymAh.map { "\($0) mAh" } ?? "—")
                        batteryFact("最大容量", b.maxCapacitymAh.map { "\($0) mAh" } ?? "—")
                        batteryFact("循环次数", b.cycleCount.map { "\($0) 次" } ?? "—")
                        batteryFact("温度", SensorFormatting.temperatureText(b.temperatureCelsius, unit: store.settings.temperatureUnit))
                        batteryFact("系统 Condition", b.systemCondition ?? "—")
                        batteryFact("电压", b.voltageMillivolts.map { String(format: "%.2f V", Double($0) / 1000) } ?? "—")
                        batteryFact("电流", b.amperageMilliamps.map { "\($0) mA" } ?? "—")
                        batteryFact("功率", b.powerWatts.map { String(format: "%.1f W", $0) } ?? "—")
                        batteryFact("采样时间", SBFormat.time(b.sampledAt))
                    }
                    Text("电池数据来自 IOKit / pmset 只读接口；健康度口径为「标称最大容量 ÷ 设计容量」（与系统「最大容量」一致），状态直接采用系统 Condition，不再用 80% 阈值自造结论。本应用不提供充电阈值、SMC 或风扇写入（禁止项）；2 小时趋势图需核心层历史采样支持，当前仅展示实时读数。")
                        .font(SBFont.caption).foregroundStyle(SBColor.text.tertiary).fixedSize(horizontal: false, vertical: true)
                }
            }
            SBInlineBanner(kind: .info, title: "只读与降级说明",
                           message: "健康度、循环次数与温度由系统电源接口提供，缺项显示「—」而不是 0；无内置电池的机型改为显示交流供电说明。")
        }
    }

    private func batteryFact(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(SBFont.overline).foregroundStyle(SBColor.text.tertiary)
            Text(value).font(SBFont.monoM).foregroundStyle(SBColor.text.primary).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - 传感器（真实读数；不可用必须给原因，绝不填 0）

struct SensorsToolsTab: View {
    @EnvironmentObject private var store: ToolboxStore

    private var snapshot: SensorSnapshot { store.sensors }

    var body: some View {
        SBPageScroll(spacing: SBSpace.s4) {
            headerCard
            temperatureCard
            fanCard
            if let note = snapshot.note, !note.isEmpty {
                SBInlineBanner(kind: .info, title: "采样说明", message: note)
            }
            if let info = store.systemInfo {
                machineCard(info)
            }
        }
        .task { await store.refreshSensors() }
    }

    // MARK: 概览

    private var headerCard: some View {
        SBCard(overline: "传感器 · IOHID 温度 + AppleSMC 风扇", title: "真实读数，不可用即标注原因",
               padding: SBSpace.s4, spacing: SBSpace.s2_5) {
            HStack(alignment: .firstTextBaseline, spacing: SBSpace.s2) {
                SBStatusBadge(text: snapshot.isAnyAvailable ? "有可用读数" : "当前不可用",
                              kind: snapshot.isAnyAvailable ? .success : .warning,
                              systemImage: snapshot.isAnyAvailable ? "thermometer.medium" : "exclamationmark.triangle.fill",
                              compact: true)
                Text("采样时间 \(SBFormat.time(snapshot.sampledAt))")
                    .font(SBFont.monoS)
                    .foregroundStyle(SBColor.text.tertiary)
                Spacer(minLength: SBSpace.s2)
                SBButton(title: "重新采样", systemImage: "arrow.clockwise", kind: .secondary, size: .small,
                         help: "重新读取温度与风扇（HID + SMC，只读）") {
                    sbRun { await store.refreshSensors() }
                }
            }
        }
    }

    // MARK: 温度

    private var temperatureCard: some View {
        SBCard(overline: "01 · 温度", title: "SoC / GPU / 电池（按通道聚合）", padding: SBSpace.s5, spacing: SBSpace.s3) {
            sensorRow("CPU 温度", symbol: "cpu", reading: snapshot.cpuTemperature, aggregation: "最高")
            Rectangle().fill(SBColor.border.hairline).frame(height: 1)
            sensorRow("GPU 温度", symbol: "rectangle.on.rectangle", reading: snapshot.gpuTemperature, aggregation: "最高")
            Rectangle().fill(SBColor.border.hairline).frame(height: 1)
            sensorRow("电池温度", symbol: "battery.75", reading: snapshot.batteryTemperature)
            if !snapshot.cpuTemperature.isAvailable || !snapshot.gpuTemperature.isAvailable {
                Text("温度来自 IOKit HID 私有事件系统（IOHIDEventSystemClient）；该接口未导出或机型未暴露对应传感器时读取不到，界面显示「—」与具体原因，不填 0。")
                    .font(SBFont.caption)
                    .foregroundStyle(SBColor.text.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: 风扇

    private var fanCard: some View {
        let fan = snapshot.fanRPM
        return SBCard(overline: "02 · 风扇", title: snapshot.fanCount > 1 ? "\(snapshot.fanCount) 个风扇 · 转速区间" : "风扇转速",
                      padding: SBSpace.s5, spacing: SBSpace.s3) {
            sensorRow("当前转速", symbol: "fan", reading: fan)
            if fan.isAvailable, let low = snapshot.fanMinimumRPM, let high = snapshot.fanMaximumRPM {
                SBKVRow(label: "转速区间", value: "\(Int(low.rounded()))–\(Int(high.rounded())) RPM")
            }
            if snapshot.fanCount > 1 {
                SBKVRow(label: "风扇数量", value: "\(snapshot.fanCount)")
            }
            if !fan.isAvailable {
                Text(fan.reason ?? "AppleSMC 未暴露风扇转速")
                    .font(SBFont.caption)
                    .foregroundStyle(SBColor.status.warning.text)
                    .fixedSize(horizontal: false, vertical: true)
            } else if let value = fan.value, value < 1 {
                Text("风扇已停转（硬件上报 0 RPM，非占位值）")
                    .font(SBFont.caption)
                    .foregroundStyle(SBColor.text.tertiary)
            }
        }
    }

    // MARK: 单行读数

    /// 温度按设置单位显示；其余通道沿用核心层文案（RPM / 停转）。
    private func sensorText(_ reading: SensorReading) -> String {
        guard reading.isAvailable else { return "—" }
        if reading.unit == .celsius { return SensorFormatting.temperatureText(reading.value, unit: store.settings.temperatureUnit) }
        return reading.displayText
    }

    private func sensorRow(_ title: String, symbol: String, reading: SensorReading, aggregation: String = "平均") -> some View {
        HStack(alignment: .firstTextBaseline, spacing: SBSpace.s2) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(SBColor.text.tertiary)
                .frame(width: 18, alignment: .leading)
            Text(title)
                .font(SBFont.body)
                .foregroundStyle(SBColor.text.primary)
            Spacer(minLength: SBSpace.s2)
            if reading.isAvailable {
                Text(sensorText(reading))
                    .font(SBFont.monoM)
                    .foregroundStyle(SBColor.text.primary)
                    .monospacedDigit()
                if reading.sourceCount > 1 {
                    Text("\(aggregation) \(reading.sourceCount) 路")
                        .font(SBFont.caption)
                        .foregroundStyle(SBColor.text.tertiary)
                }
            } else {
                Text("—")
                    .font(SBFont.monoM)
                    .foregroundStyle(SBColor.text.disabled)
                Text(reading.reason ?? reading.availability.displayName)
                    .font(SBFont.caption)
                    .foregroundStyle(SBColor.status.warning.text)
                    .lineLimit(2)
                    .multilineTextAlignment(.trailing)
            }
        }
        .frame(minHeight: 24)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(title)
        .accessibilityValue(reading.isAvailable ? sensorText(reading) : "不可用，\(reading.reason ?? "原因未知")")
    }

    // MARK: 本机信息

    private func machineCard(_ info: SystemInfo) -> some View {
        SBCard(overline: "本机信息 · 传感器适配参考", title: "\(info.chipName) · \(info.modelIdentifier)",
               padding: SBSpace.s5, spacing: SBSpace.s2_5) {
            SBKVRow(label: "系统版本", value: "\(info.osVersion)（\(info.osBuild)）")
            SBKVRow(label: "架构", value: info.architecture)
            SBKVRow(label: "逻辑核心", value: "\(info.logicalCPUCount)")
            SBKVRow(label: "物理内存", value: SBFormat.bytes(Double(info.memoryBytes)))
            SBKVRow(label: "主机名", value: info.hostName)
            SBKVRow(label: "运行时长", value: SBFormat.duration(info.uptimeSeconds))
        }
    }
}
