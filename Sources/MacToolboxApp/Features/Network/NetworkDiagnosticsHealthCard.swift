// NetworkDiagnosticsHealthCard.swift — 网络 · 诊断 · 一键网络体检（ND-01 + NR-04 主卡）。
//
// 只读展示 `store.networkHealth`：6 层状态胶囊 + 逐层细节 + 总耗时 + 根因，异常时给出推荐修复按钮。
// 推荐**完全来自 Core 的 `report.recommendedRepair`**（不再按 rootCauses 自行推断）；没有对应 NR-03 动作的建议
// （如 `restoreDHCPDNS`）不出按钮，只在页脚明示。体检只在用户点击时触发，可取消；取消不留半成品。

import SwiftUI
import MacToolboxCore

struct NetworkDiagnosticsHealthCard: View {
    @EnvironmentObject private var store: ToolboxStore

    /// 点「推荐修复」时把动作交给父视图：切到「网络修复」分段并高亮该卡片。
    var onRecommend: (NetworkRepairAction) -> Void

    /// 展开过长细节的层（默认每个层只显示前 3 条并明示「还有 N 条」）。
    @State private var expandedLayers: Set<Int> = []

    var body: some View {
        SBCard(overline: "一键网络体检 · 6 层全链路 · 只读", padding: SBSpace.s5, spacing: SBSpace.s3) {
            HStack(alignment: .center, spacing: SBSpace.s3) {
                statusBlock
                Spacer(minLength: SBSpace.s2)
                controls
            }
            if let report = store.networkHealth {
                layers(report)
                if !report.summary.isEmpty {
                    Text(report.summary).font(SBFont.caption).foregroundStyle(SBColor.text.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                footer(report)
            } else if !store.isCheckingNetworkHealth {
                Text("尚未体检。点击「开始体检」依次检查接口/IP、路由与 TUN 残留、系统代理、DNS 双通道、网关与 HTTPS，约 1 秒。")
                    .font(SBFont.caption).foregroundStyle(SBColor.text.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let error = store.networkHealthError {
                SBInlineBanner(kind: .warning, title: "体检失败", message: error)
            }
        }
    }

    // MARK: - 状态与控制

    private var statusBlock: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: SBSpace.s2) {
                if store.isCheckingNetworkHealth {
                    ProgressView().controlSize(.small)
                    Text("体检中…").font(SBFont.bodyMedium).foregroundStyle(SBColor.text.primary)
                } else if let report = store.networkHealth {
                    SBStatusBadge(text: report.overall.displayName, kind: overallKind(report.overall),
                                  systemImage: overallSymbol(report.overall))
                    Text(report.generatedAt == .distantPast ? "" : SBFormat.time(report.generatedAt))
                        .font(SBFont.monoS).foregroundStyle(SBColor.text.tertiary)
                    Text(String(format: "耗时 %.0f ms", report.durationMs))
                        .font(SBFont.monoS).foregroundStyle(SBColor.text.tertiary)
                } else {
                    SBStatusBadge(text: "未体检", kind: .neutral)
                }
            }
            if let report = store.networkHealth, !store.isCheckingNetworkHealth {
                Text(causeLine(report)).font(SBFont.caption).foregroundStyle(SBColor.text.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var controls: some View {
        HStack(spacing: SBSpace.s2) {
            if store.isCheckingNetworkHealth {
                SBButton(title: "取消", kind: .secondary, size: .small) { store.cancelNetworkHealth() }
                    .accessibilityIdentifier("health-cancel")
            } else {
                SBButton(title: store.networkHealth == nil ? "开始体检" : "重新体检",
                         systemImage: "stethoscope", kind: .secondary, size: .small) {
                    sbRun { await store.runNetworkHealth() }
                }
                .accessibilityIdentifier("health-run")
            }
            // 推荐按钮由 Core 的 `recommendedRepair` 派生：动作名取自建议（不另起名字），最多两个。
            ForEach(Array(executableRecommendations.prefix(2).enumerated()), id: \.offset) { index, item in
                SBButton(title: "推荐修复：\(item.suggestion.displayName)",
                         systemImage: "wrench.and.screwdriver",
                         kind: index == 0 ? .primary : .secondary, size: .small) {
                    onRecommend(item.action)
                }
                .accessibilityIdentifier(index == 0 ? "health-recommend" : "health-recommend-\(index + 1)")
            }
        }
    }

    // MARK: - 6 层

    private func layers(_ report: NetworkHealthReport) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(report.layers.enumerated()), id: \.element.id) { index, layer in
                HStack(alignment: .top, spacing: SBSpace.s2) {
                    SBStatusBadge(text: layer.status.displayName, kind: layerKind(layer.status), compact: true)
                        .frame(width: 62, alignment: .leading)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: SBSpace.s2) {
                            Text(layer.layer.displayName).font(SBFont.bodyMedium).foregroundStyle(SBColor.text.primary)
                                .accessibilityIdentifier("health-layer-\(layer.layer.rawValue)")
                            Text(String(format: "%.0f ms", layer.durationMs)).font(SBFont.monoBadge)
                                .foregroundStyle(SBColor.text.tertiary)
                        }
                        Text(layer.summary).font(SBFont.caption).foregroundStyle(SBColor.text.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        // 不再静默截断：默认 3 条 + 「还有 N 条」可展开（整层细节都保留在数据里）。
                        let expanded = expandedLayers.contains(layer.layer.rawValue)
                        ForEach(expanded ? layer.details : Array(layer.details.prefix(3)), id: \.self) { detail in
                            Text("· \(detail)").font(SBFont.caption).foregroundStyle(SBColor.text.tertiary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        if layer.details.count > 3 {
                            let hidden = layer.details.count - 3
                            SBButton(title: expanded ? "收起细节" : "还有 \(hidden) 条细节…",
                                     systemImage: expanded ? "chevron.up" : "chevron.down",
                                     kind: .ghost, size: .small) {
                                if expanded { expandedLayers.remove(layer.layer.rawValue) } else { expandedLayers.insert(layer.layer.rawValue) }
                            }
                            .accessibilityIdentifier("health-details-\(layer.layer.rawValue)")
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 5)
                if index < report.layers.count - 1 { SBDivider() }
            }
        }
    }

    private func footer(_ report: NetworkHealthReport) -> some View {
        VStack(alignment: .leading, spacing: SBSpace.s1_5) {
            if !executableRecommendations.isEmpty {
                // 与按钮同名同序，避免「按钮一个动作、页脚另一串建议」的对不上。
                Text("建议修复：\(executableRecommendations.map(\.suggestion.displayName).joined(separator: "、"))")
                    .font(SBFont.caption).foregroundStyle(SBColor.text.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !nonExecutableRecommendations.isEmpty {
                Text("另有建议（无单独动作，需在修复段按层级选择）：\(nonExecutableRecommendations.map(\.displayName).joined(separator: "、"))")
                    .font(SBFont.caption).foregroundStyle(SBColor.text.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if report.overall != .healthy && report.recommendedRepair.isEmpty {
                Text("Core 本次未给出自动修复建议（该故障不适合一键修复），请按上方逐层结论排查。")
                    .font(SBFont.caption).foregroundStyle(SBColor.text.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text("体检全程只读（不写系统、不改设置）；修复动作需在「网络修复」分段单独确认。")
                .font(SBFont.caption).foregroundStyle(SBColor.text.tertiary)
        }
    }

    // MARK: - 映射

    /// Core 建议 → NR-03 动作（唯一一处映射；`nil` 表示该建议没有对应的单独动作）。
    static func action(for suggestion: NetworkRepairSuggestion) -> NetworkRepairAction? {
        switch suggestion {
        case .clearDeadProxy: return .clearDeadProxy
        case .flushDNSCache: return .flushDNSCache
        case .tunExitRepair: return .tunnelExit
        case .renewDHCP: return .renewDHCP
        case .resetActiveInterface: return .restartNetworkService
        case .restartNetworkServices: return .restartNetworkStack
        case .restoreDHCPDNS: return nil   // 属于 L2 一键修复组合，没有独立动作
        }
    }

    /// 可执行推荐（顺序即 Core 的优先级，最多取前两个出按钮）。
    private var executableRecommendations: [(suggestion: NetworkRepairSuggestion, action: NetworkRepairAction)] {
        guard let report = store.networkHealth, report.overall != .healthy else { return [] }
        return report.recommendedRepair.compactMap { suggestion in
            Self.action(for: suggestion).map { (suggestion, $0) }
        }
    }

    /// 没有对应动作的建议（只在页脚明示，不做成死按钮）。
    private var nonExecutableRecommendations: [NetworkRepairSuggestion] {
        guard let report = store.networkHealth, report.overall != .healthy else { return [] }
        return report.recommendedRepair.filter { Self.action(for: $0) == nil }
    }

    private func causeLine(_ report: NetworkHealthReport) -> String {
        let causes = report.rootCauses.isEmpty ? "—" : report.rootCauses.map(\.displayName).joined(separator: "、")
        return "根因：\(causes)"
    }

    private func overallKind(_ overall: NetworkHealthOverall) -> SBStatusKind {
        switch overall {
        case .healthy: return .success
        case .degraded: return .warning
        case .offline: return .danger
        }
    }

    private func overallSymbol(_ overall: NetworkHealthOverall) -> String {
        switch overall {
        case .healthy: return "checkmark.circle.fill"
        case .degraded: return "exclamationmark.triangle.fill"
        case .offline: return "xmark.octagon.fill"
        }
    }

    private func layerKind(_ status: NetworkLayerStatus) -> SBStatusKind {
        switch status {
        case .ok: return .success
        case .warning: return .warning
        case .critical: return .danger
        case .skipped: return .neutral
        }
    }
}
