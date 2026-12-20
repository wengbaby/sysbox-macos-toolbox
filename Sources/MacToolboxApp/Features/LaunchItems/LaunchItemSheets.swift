// LaunchItemSheets.swift — 启动项的删除确认 / 预览弹窗与删除计划统计。
// AU-19a 纯结构拆分：代码逐字来自 LaunchItemsView.swift，行为/视觉/文案未改。

import SwiftUI
import AppKit
import MacToolboxCore

extension LaunchItemsView {
    // MARK: - 删除（单个 / 选中 / 全部失效）

    /// 删除计划统计（与核心层同一判定，避免 UI 承诺与执行不一致）。
    private func deletionBreakdown(_ items: [LaunchItem]) -> (user: Int, admin: Int, skipped: Int) {
        var user = 0, admin = 0, skipped = 0
        for item in items {
            switch LaunchItemService.deletionPlan(for: item) {
            case .userAgent: user += 1
            case .privileged: admin += 1
            case .skipped: skipped += 1
            }
        }
        return (user, admin, skipped)
    }

    func askDelete(_ items: [LaunchItem]) {
        let unique = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }).values
        let targets = Array(unique)
        guard !targets.isEmpty else { return }
        let plan = deletionBreakdown(targets)
        var impacts: [SBImpactItem] = [
            SBImpactItem(label: "目标数量", value: "\(targets.count) 项（用户级 \(plan.user) · 系统级 \(plan.admin) · 跳过 \(plan.skipped)）"),
            SBImpactItem(label: "示例 plist", value: targets.prefix(3).map(\.plistPath).joined(separator: "\n")),
            SBImpactItem(label: "可逆性", value: "移入废纸篓，可从废纸篓恢复；运行中的服务会先被停止"),
            SBImpactItem(label: "权限级别", value: plan.admin > 0
                         ? "其中 \(plan.admin) 项需要管理员授权（合并为一次系统授权框）"
                         : "当前用户级（应用内预确认）")
        ]
        if plan.skipped > 0 {
            impacts.insert(SBImpactItem(label: "将跳过", value: "\(plan.skipped) 项：/System/Library、com.apple.* 或 SIP 保护项（只读）"), at: 2)
        }
        let title = targets.count == 1
            ? "确定要删除「\(targets[0].displayName)」吗？"
            : "确定要删除所选的 \(targets.count) 个启动项吗？"
        confirm = SBConfirmRequest(
            kind: .danger,
            systemImage: "trash",
            title: title,
            message: "这些启动项对应的 .plist 文件将被移入废纸篓，正在运行的服务将先被停止。"
                + (plan.admin > 0 ? "\n其中包含 \(plan.admin) 个系统/全局项，操作将请求一次管理员密码。" : ""),
            impacts: impacts,
            requiresAdmin: plan.admin > 0,
            confirmCheckTitle: "我已了解，plist 将移入废纸篓（可从废纸篓恢复）",
            confirmTitle: "移入废纸篓",
            destructive: true,
            onConfirm: { [store] in
                let result = await store.deleteLaunchItems(targets, confirmed: true)
                await MainActor.run { reconcile(after: result) }
                if result.isBlocked { return result.summary }
                return result.failed.isEmpty ? nil : result.failed.first?.message
            })
    }

    func askDeleteSelected() {
        askDelete(selectedItems)
    }

    func askDeleteOrphans() {
        let orphans = orphanItems
        guard !orphans.isEmpty else {
            toasts.show(kind: .info, title: "没有可删除的失效启动项", message: "当前列表中没有失效/孤儿项。", mergeKey: "launch-orphans")
            return
        }
        askDelete(orphans)
    }

    /// 删除完成后收敛选择与抽屉（筛选条件保持不变）。
    private func reconcile(after result: BatchActionResult) {
        let removed = Set(result.items.filter { $0.status != .failed }.map(\.id))
        selectedIDs.subtract(removed)
        if let id = drawerID, removed.contains(id) {
            drawerID = nil
            drawerShown = false
        }
        // 筛选状态全是本视图 @State：删除只刷新数据，不重置筛选。
    }
}
