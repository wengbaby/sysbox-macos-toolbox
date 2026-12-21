// NetworkRepairSection.swift — 网络 · 诊断 · 网络修复（NR-03）：L1–L4 阶梯修复卡片。
//
// 每张卡片固定四段：风险徽章（等级原文，分级不串味）→ 影响说明 → 可展开的精确命令预览（只读 inspect）
// → 「预检并修复」走 SBConfirmSheet（全部 requiresAdmin，L4 追加 destructive + 输入确认词 + 副作用清单）。
// 执行后自动 6 层复测，展示「修复前 → 修复后」逐层变化；审计与 toast 由 Store 负责。

import SwiftUI
import MacToolboxCore

struct NetworkRepairSection: View {
    @EnvironmentObject private var store: ToolboxStore
    @Environment(SBToastCenter.self) private var toasts

    /// 体检卡推荐过来的动作：高亮这张卡并自动展开命令预览。
    var focusAction: NetworkRepairAction? = nil
    /// 最近一次修复摘要由调用页持有（切走再回来不丢，P2-2）。
    @Binding var outcome: RepairOutcome?

    @State private var confirm: SBConfirmRequest? = nil
    @State private var plans: [NetworkRepairAction: NetworkRepairPlan] = [:]
    @State private var expanded: Set<NetworkRepairAction> = []
    @State private var inspecting: NetworkRepairAction? = nil
    @State private var running: NetworkRepairAction? = nil

    /// 最近一次修复的界面摘要（含复测逐层对比）。审计条目本身由 Store 写。
    struct RepairOutcome: Equatable {
        let action: NetworkRepairAction
        let success: Bool
        let cancelled: Bool
        let message: String
        let before: NetworkHealthOverall?
        let after: NetworkHealthOverall?
        var rows: [NetworkRepairLayerChange] = []
        let commands: [String]

        var recovered: Bool? { after.map { $0 == .healthy } }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: SBSpace.s3) {
            header
            if let outcome { outcomeCard(outcome) }
            ForEach(NetworkRepairAction.allCases) { action in
                card(for: action)
            }
            footnote
        }
        .sheet(item: $confirm) { request in SBConfirmSheet(request: request) }
        .onChange(of: focusAction) { _, action in
            guard let action else { return }
            expanded.insert(action)
            sbRun { await inspect(action) }
        }
    }

    // MARK: - 头部

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("分层修复：由轻到重，先可逆后重启").font(SBFont.bodyMedium).foregroundStyle(SBColor.text.primary)
            Text("每个动作都会先公示将执行的命令，再走管理员授权；执行后自动复测。演示模式下所有动作被拦截，不会写系统。")
                .font(SBFont.caption).foregroundStyle(SBColor.text.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - 单张卡片

    private func card(for action: NetworkRepairAction) -> some View {
        let plan = plans[action]
        let isBusy = running == action
        return VStack(alignment: .leading, spacing: SBSpace.s2_5) {
            HStack(spacing: SBSpace.s2) {
                SBStatusBadge(text: action.level.displayName, kind: levelKind(action.level), compact: true)
                Text(action.title).font(SBFont.bodyMedium).foregroundStyle(SBColor.text.primary)
                Spacer(minLength: SBSpace.s2)
                SBStatusBadge(text: action.riskText, kind: riskKind(action.level),
                              systemImage: action.level == .l1 ? "checkmark.shield" : "exclamationmark.triangle", compact: true)
            }
            Text(action.detail).font(SBFont.caption).foregroundStyle(SBColor.text.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if !action.sideEffects.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(action.sideEffects, id: \.self) { effect in
                        HStack(alignment: .top, spacing: 4) {
                            Text("·").font(SBFont.caption).foregroundStyle(SBColor.text.tertiary)
                            Text(effect).font(SBFont.caption).foregroundStyle(SBColor.text.tertiary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
            HStack(spacing: SBSpace.s2) {
                SBButton(title: expanded.contains(action) ? "收起命令预览" : "展开命令预览",
                         systemImage: "terminal", kind: .ghost, size: .small,
                         isLoading: inspecting == action) {
                    sbRun { await togglePreview(action) }
                }
                .accessibilityIdentifier("repair-preview-\(action.rawValue)")
                Spacer(minLength: SBSpace.s2)
                SBButton(title: isBusy ? "修复中…" : "预检并修复",
                         systemImage: action.level == .l4 ? "bolt.trianglebadge.exclamationmark" : "wrench.and.screwdriver",
                         kind: action.level == .l4 ? .destructive : .secondary,
                         size: .small, isLoading: isBusy, isEnabled: running == nil && !store.isDemoMode) {
                    sbRun { await prepare(action) }
                }
                .accessibilityIdentifier("repair-run-\(action.rawValue)")
            }
            if store.isDemoMode {
                Text("演示模式：本卡片仅展示示例数据，不会执行任何真实命令。")
                    .font(SBFont.caption).foregroundStyle(SBColor.text.tertiary)
            }
            if expanded.contains(action), let plan {
                previewBlock(plan)
            }
        }
        .padding(SBSpace.s3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(SBColor.bg.sunken, in: RoundedRectangle(cornerRadius: SBRadius.md, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: SBRadius.md, style: .continuous)
                .strokeBorder(focusAction == action ? SBColor.accent.border : SBColor.border.hairline,
                              lineWidth: focusAction == action ? 1.5 : 1)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("repair-card-\(action.rawValue)")
    }

    private func previewBlock(_ plan: NetworkRepairPlan) -> some View {
        VStack(alignment: .leading, spacing: SBSpace.s2) {
            if let blocked = plan.blockedReason {
                SBInlineBanner(kind: .danger, title: "无法执行", message: blocked)
            }
            if let conflict = plan.conflictWarning {
                SBInlineBanner(kind: .warning, title: "先退出代理 / VPN 客户端", message: conflict)
            }
            if plan.isEmpty {
                Text(plan.notes.first ?? "没有需要执行的步骤（当前状态已符合预期）。")
                    .font(SBFont.caption).foregroundStyle(SBColor.text.secondary)
            } else {
                SBWell {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("将执行 \(plan.commands.count) 条命令（单批次，一次管理员授权）")
                            .font(SBFont.overline).foregroundStyle(SBColor.text.tertiary)
                        ForEach(plan.preview, id: \.self) { line in
                            Text(line).font(SBFont.monoS).foregroundStyle(SBColor.text.primary)
                                .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            if !plan.affectedServices.isEmpty {
                Text("影响的服务：\(plan.affectedServices.joined(separator: "、"))")
                    .font(SBFont.caption).foregroundStyle(SBColor.text.tertiary)
            }
            ForEach(plan.notes, id: \.self) { note in
                Text("· \(note)").font(SBFont.caption).foregroundStyle(SBColor.text.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: - 最近一次修复摘要

    private func outcomeCard(_ outcome: RepairOutcome) -> some View {
        let kind: SBStatusKind = outcome.cancelled ? .neutral : (outcome.recovered == false ? .warning : .success)
        let title: String
        if outcome.cancelled {
            title = "已取消 · 未修改任何系统设置"
        } else if outcome.recovered == true {
            title = "已恢复上网"
        } else if outcome.recovered == false {
            title = "仍异常 · 建议排查物理路由器 / 系统设置"
        } else {
            title = outcome.success ? "命令已执行 · 复测未完成" : "修复未成功"
        }
        return VStack(alignment: .leading, spacing: SBSpace.s2) {
            HStack(spacing: SBSpace.s2) {
                SBStatusBadge(text: outcome.action.level.displayName, kind: levelKind(outcome.action.level), compact: true)
                Text("最近一次修复 · \(outcome.action.title)").font(SBFont.bodyMedium).foregroundStyle(SBColor.text.primary)
                Spacer(minLength: SBSpace.s2)
                SBStatusBadge(text: title, kind: kind, compact: true)
            }
            Text(outcome.message).font(SBFont.caption).foregroundStyle(SBColor.text.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if !outcome.rows.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(outcome.rows.enumerated()), id: \.element.id) { index, row in
                        HStack(spacing: SBSpace.s2) {
                            Text(row.layer.displayName).font(SBFont.caption).foregroundStyle(SBColor.text.secondary)
                                .frame(width: 120, alignment: .leading)
                            Text(row.before?.displayName ?? "—").font(SBFont.monoS).foregroundStyle(SBColor.text.tertiary)
                            Image(systemName: "arrow.right").font(.system(size: 9)).foregroundStyle(SBColor.text.tertiary)
                            Text(row.after?.displayName ?? "—").font(SBFont.monoS)
                                .foregroundStyle(row.changed ? SBColor.accent.text : SBColor.text.secondary)
                            Spacer(minLength: 0)
                        }
                        .frame(height: 22)
                        if index < outcome.rows.count - 1 { SBDivider() }
                    }
                }
            }
            if !outcome.commands.isEmpty {
                Text("已执行：\(outcome.commands.joined(separator: " ; "))")
                    .font(SBFont.monoS).foregroundStyle(SBColor.text.tertiary)
                    .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(SBSpace.s3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(kind.bg, in: RoundedRectangle(cornerRadius: SBRadius.md, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: SBRadius.md, style: .continuous).strokeBorder(kind.border, lineWidth: 1)
        }
        .accessibilityIdentifier("repair-outcome")
    }

    private var footnote: some View {
        Text("不提供「全部修复」一键连招：每次只执行一个动作，避免把小问题放大成全网中断。")
            .font(SBFont.caption).foregroundStyle(SBColor.text.tertiary)
    }

    // MARK: - 流程

    private func togglePreview(_ action: NetworkRepairAction) async {
        if expanded.contains(action) {
            expanded.remove(action)
            return
        }
        expanded.insert(action)
        await inspect(action)
    }

    private func inspect(_ action: NetworkRepairAction) async {
        inspecting = action
        let plan = await store.inspectNetworkRepair(action, before: store.networkHealth)
        plans[action] = plan
        inspecting = nil
    }

    /// 预检 → 组装预确认请求（NR-03.3：全部 requiresAdmin；L4 追加 destructive/确认词/副作用）。
    private func prepare(_ action: NetworkRepairAction) async {
        await inspect(action)
        guard let plan = plans[action] else { return }
        if plan.isBlocked {
            toasts.show(kind: .warning, title: "无法执行 \(action.title)", message: plan.blockedReason, mergeKey: "repair-blocked")
            return
        }
        if plan.isEmpty {
            toasts.show(kind: .info, title: "没有需要修复的项", message: plan.notes.first, mergeKey: "repair-empty")
            return
        }
        let before = store.networkHealth ?? plan.beforeReport
        confirm = SBConfirmRequest(
            kind: action.level == .l4 ? .danger : .warning,
            systemImage: action.level == .l4 ? "bolt.trianglebadge.exclamationmark" : "wrench.and.screwdriver",
            title: "\(action.title) · \(action.level.displayName)",
            message: action.detail,
            impacts: impactItems(for: action, plan: plan),
            requiresAdmin: action.requiresAdmin,
            confirmCheckTitle: action.confirmCheckTitle,
            confirmTitle: action.level == .l4 ? "确认重启网络服务" : "执行修复",
            destructive: action.level.requiresCriticalWarning,
            footnote: "执行后按 \(String(format: "%.1f", action.level.settleSeconds)) s 收敛并自动复测；全过程写入本地审计。",
            onConfirm: { await execute(action, plan: plan, before: before) }
        )
    }

    private func impactItems(for action: NetworkRepairAction, plan: NetworkRepairPlan) -> [SBImpactItem] {
        var items: [SBImpactItem] = [SBImpactItem(label: "等级", value: "\(action.level.displayName) · \(action.riskText)")]
        // NR-02：冲突进程（仍在跑的代理 / VPN 客户端）也必须进确认面板，不能只躺在预览卡里。
        if let conflict = plan.conflictWarning {
            items.append(SBImpactItem(label: "冲突", value: conflict))
        }
        for (index, effect) in action.sideEffects.enumerated() {
            items.append(SBImpactItem(label: index == 0 ? "影响" : " ", value: effect))
        }
        if !plan.affectedServices.isEmpty {
            items.append(SBImpactItem(label: "服务", value: plan.affectedServices.joined(separator: "、")))
        }
        if !plan.affectedInterfaces.isEmpty {
            items.append(SBImpactItem(label: "接口", value: plan.affectedInterfaces.joined(separator: "、")))
        }
        items.append(SBImpactItem(label: "命令", value: "\(plan.commands.count) 条，单批次一次授权"))
        return items
    }

    /// 执行并复测：`onConfirm` 返回非 nil 时 Sheet 保留并展示该文案。
    private func execute(_ action: NetworkRepairAction, plan: NetworkRepairPlan, before: NetworkHealthReport?) async -> String? {
        running = action
        defer { running = nil }
        let result = await store.repairNetwork(plan)
        let cancelled = result.message.contains("取消")
        if cancelled {
            outcome = RepairOutcome(action: action, success: false, cancelled: true, message: result.message,
                                    before: before?.overall, after: before?.overall, commands: [])
            return nil
        }
        // 复测：Store 内部已复测一次（写审计），这里再取一次最新报告用于「修复前 vs 修复后」逐层展示。
        await store.runNetworkHealth()
        let after = store.networkHealth
        var rows: [NetworkRepairLayerChange] = []
        if let before {
            for layer in NetworkDiagnosticsLayer.allCases {
                rows.append(NetworkRepairLayerChange(layer: layer, before: before.layer(layer)?.status,
                                                     after: after?.layer(layer)?.status))
            }
        }
        outcome = RepairOutcome(action: action, success: result.success, cancelled: false, message: result.message,
                                before: before?.overall, after: after?.overall,
                                rows: rows, commands: plan.preview)
        return result.success ? nil : (result.detail ?? result.message)
    }

    // MARK: - 徽章配色（全部取 DesignTokens）

    private func levelKind(_ level: NetworkRepairLevel) -> SBStatusKind {
        switch level {
        case .l1: return .success
        case .l2: return .info
        case .l3: return .warning
        case .l4: return .danger
        }
    }

    private func riskKind(_ level: NetworkRepairLevel) -> SBStatusKind {
        switch level {
        case .l1: return .success
        case .l2: return .info
        case .l3: return .warning
        case .l4: return .danger
        }
    }
}
