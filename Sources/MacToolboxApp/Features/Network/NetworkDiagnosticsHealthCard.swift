// NetworkDiagnosticsHealthCard.swift — 网络 · 诊断 · 一键网络体检（ND-01 + NR-04 主卡）。
//
// 只读展示 `store.networkHealth`：6 层状态胶囊 + 逐层细节 + 总耗时 + 根因，异常时给出**主推荐修复按钮**
// （由根因映射到 NR-03 的具体动作）。体检只在用户点击时触发，可取消；取消不留半成品。

import SwiftUI
import MacToolboxCore

struct NetworkDiagnosticsHealthCard: View {
    @EnvironmentObject private var store: ToolboxStore

    /// 点「推荐修复」时把动作交给父视图：切到「网络修复」分段并高亮该卡片。
    var onRecommend: (NetworkRepairAction) -> Void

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
        .accessibilityIdentifier("health-card")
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
            if let action = recommendedAction {
                SBButton(title: "推荐修复：\(action.title)", systemImage: "wrench.and.screwdriver",
                         kind: .primary, size: .small) {
                    onRecommend(action)
                }
                .accessibilityIdentifier("health-recommend")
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
                            Text(String(format: "%.0f ms", layer.durationMs)).font(SBFont.monoBadge)
                                .foregroundStyle(SBColor.text.tertiary)
                        }
                        Text(layer.summary).font(SBFont.caption).foregroundStyle(SBColor.text.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        ForEach(layer.details.prefix(3), id: \.self) { detail in
                            Text("· \(detail)").font(SBFont.caption).foregroundStyle(SBColor.text.tertiary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 5)
                .accessibilityIdentifier("health-layer-\(layer.layer.rawValue)")
                if index < report.layers.count - 1 { SBDivider() }
            }
        }
    }

    private func footer(_ report: NetworkHealthReport) -> some View {
        VStack(alignment: .leading, spacing: SBSpace.s2) {
            if !report.recommendations.isEmpty {
                Text("建议修复：\(report.recommendations.map(\.displayName).joined(separator: "、"))")
                    .font(SBFont.caption).foregroundStyle(SBColor.text.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text("体检全程只读（不写系统、不改设置）；修复动作需在「网络修复」分段单独确认。")
                .font(SBFont.caption).foregroundStyle(SBColor.text.tertiary)
        }
    }

    // MARK: - 映射

    /// 主推荐动作：按根因取最轻的一档（分级不越级）。
    private var recommendedAction: NetworkRepairAction? {
        guard let report = store.networkHealth, report.overall != .healthy else { return nil }
        switch report.rootCauses.first {
        case .deadProxy: return .clearDeadProxy
        case .fakeIPDNSResidue, .orphanTunnelRoute: return .tunnelExit
        case .physicalOffline: return .renewDHCP
        case .httpsBlocked: return .flushDNSCache
        default: return nil
        }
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
