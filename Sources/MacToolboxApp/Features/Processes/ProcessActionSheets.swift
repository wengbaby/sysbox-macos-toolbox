// ProcessActionSheets.swift — 进程挂起 / 终止的确认弹窗。
// AU-19a 纯结构拆分：代码逐字来自 ProcessesView.swift，行为/视觉/文案未改。

import SwiftUI
import MacToolboxCore

extension ProcessesView {
    func askSuspend(_ sample: ProcessSample) {
        let owned = sample.isOwnedByCurrentUser
        confirm = SBConfirmRequest(
            kind: .warning,
            systemImage: "pause.fill",
            title: "挂起 \(sample.name)？",
            message: "将向 PID \(sample.pid) 发送 SIGSTOP 暂停进程；可随时在检查器中「恢复」（SIGCONT）。进程会保留当前内存与状态，但不再响应。",
            impacts: [
                SBImpactItem(label: "目标进程", value: "\(sample.name)（PID \(sample.pid)，\(sample.user)）"),
                SBImpactItem(label: "发送信号", value: "SIGSTOP（暂停，不可被进程忽略）"),
                SBImpactItem(label: "可执行文件", value: sample.commandPath.isEmpty ? "—" : sample.commandPath),
                SBImpactItem(label: "可逆性", value: "是，可发送 SIGCONT 立即恢复运行"),
                SBImpactItem(label: "权限级别", value: owned ? "当前用户自有进程（用户级操作）" : "其他用户 / root 进程：可能被系统拒绝，不会绕过授权")
            ],
            requiresAdmin: false,
            confirmTitle: "挂起 \(sample.name)",
            onConfirm: { [store] in
                let result = await store.suspendProcess(sample)
                return result.success ? nil : result.message
            })
    }

    func askTerminate(_ sample: ProcessSample, force: Bool) {
        let signal = force ? "SIGKILL" : "SIGTERM"
        let requiresAdmin = !sample.isOwnedByCurrentUser
        var impacts: [SBImpactItem] = [
            SBImpactItem(label: "目标进程", value: "\(sample.name)（PID \(sample.pid)，\(sample.user)）"),
            SBImpactItem(label: "可执行文件", value: sample.commandPath.isEmpty ? "—" : sample.commandPath),
            SBImpactItem(label: "发送信号", value: "\(signal)（\(force ? "强制退出，不可被捕获" : "温和终止，可被捕获")）"),
            SBImpactItem(label: "权限级别", value: requiresAdmin ? "管理员授权（每次认证）" : "当前用户自有进程")
        ]
        let rollbackText = force ? "不可撤销；未保存的数据将丢失" : "不可撤销；进程可选择保存数据后退出"
        impacts.append(SBImpactItem(label: "可逆性", value: rollbackText))
        let request = SBConfirmRequest(
            kind: force ? .danger : .warning,
            systemImage: force ? "xmark.octagon.fill" : "stop.fill",
            title: force ? "强制退出 \(sample.name)？" : "终止进程 \(sample.name)？",
            message: force
                ? "SIGKILL 无法被进程捕获，未保存的数据将丢失；仅在 SIGTERM 无效或进程无响应时使用。"
                : "将向 PID \(sample.pid) 发送 SIGTERM，进程可以保存数据后退出。SIGTERM 不会自动升级为强制退出；若进程未响应，可再次选择「强制退出…」。",
            impacts: impacts,
            requiresAdmin: requiresAdmin,
            confirmCheckTitle: force ? "我已了解，未保存的数据将丢失" : nil,
            confirmTitle: force ? "强制退出 \(sample.name)" : "终止 \(sample.name)",
            destructive: force,
            onConfirm: { [store] in
                let result = await store.terminateProcess(sample, force: force, confirmed: true)
                if result.success { return nil }
                if result.message.contains("取消") { return nil }
                return result.message
            })
        confirm = request
    }
}
