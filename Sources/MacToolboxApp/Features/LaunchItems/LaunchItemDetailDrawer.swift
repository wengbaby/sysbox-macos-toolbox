// LaunchItemDetailDrawer.swift — 启动项详情抽屉（只读详情 + 行内动作）。
// AU-19a 纯结构拆分：代码逐字来自 LaunchItemsView.swift，行为/视觉/文案未改。

import SwiftUI
import AppKit
import MacToolboxCore

extension LaunchItemsView {
    // MARK: - 抽屉

    func drawerBody(_ item: LaunchItem) -> some View {
        VStack(spacing: 0) {
            drawerHeader(item)
            Rectangle().fill(SBColor.border.hairline).frame(height: 1)
            ScrollView {
                VStack(alignment: .leading, spacing: SBSpace.s4) {
                    statusSection(item)
                    Rectangle().fill(SBColor.border.hairline).frame(height: 1)
                    fieldsSection(item)
                    Rectangle().fill(SBColor.border.hairline).frame(height: 1)
                    filesSection(item)
                    if item.scope != .userAgent {
                        SBInlineBanner(kind: .info,
                                       title: item.isSystemLocked ? "系统锁定 · 只读（SIP 保护）" : "系统级启动项 · 需要管理员授权",
                                       message: item.isSystemLocked
                                       ? "位于 /System/Library 的启动项受 SIP 保护；SysBox 不提供启停或删除入口，仅可查看、复制与导出备份。"
                                       : "位于 /Library 的启动项删除时会合并为一次管理员授权；启停仍请在系统设置或 launchctl 中操作。")
                    }
                }
                .padding(SBSpace.s5)
            }
            Rectangle().fill(SBColor.border.hairline).frame(height: 1)
            drawerActions(item)
        }
        .frame(width: 344)
        .frame(maxHeight: .infinity)
        .background(SBColor.bg.surface)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .strokeBorder(SBColor.border.hairline, lineWidth: 1))
        .shadow(color: Color.black.opacity(0.18), radius: 24, x: -6, y: 0)
    }

    private func drawerHeader(_ item: LaunchItem) -> some View {
        HStack(alignment: .top, spacing: SBSpace.s2_5) {
            Image(systemName: item.isSystemLocked ? "gearshape.2" : "gearshape")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(SBColor.text.secondary)
                .frame(width: 28, height: 28)
                .background(SBColor.bg.sunken, in: RoundedRectangle(cornerRadius: SBRadius.sm, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(item.displayName)
                    .font(SBFont.section)
                    .foregroundStyle(SBColor.text.primary)
                    .lineLimit(2)
                    .truncationMode(.tail)
                HStack(spacing: SBSpace.s1_5) {
                    SBStatusBadge(text: item.stateSummary, kind: stateKind(item), systemImage: stateSymbol(item), compact: true)
                    if item.isSystemLocked {
                        SBStatusBadge(text: "系统锁定 · 只读", kind: .neutral, systemImage: "lock.fill", compact: true)
                    } else if item.scope != .userAgent {
                        SBStatusBadge(text: "需管理员", kind: .warning, systemImage: "lock.shield", compact: true)
                    }
                }
            }
            Spacer(minLength: SBSpace.s2)
            Button { closeDrawer() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(SBColor.text.secondary)
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.cancelAction)   // Esc 关闭
            .help("关闭（Esc）")
            .accessibilityLabel("关闭详情")
        }
        .padding(SBSpace.s5)
    }

    private func statusSection(_ item: LaunchItem) -> some View {
        VStack(alignment: .leading, spacing: SBSpace.s2_5) {
            SBOverlineText(text: "01 · 状态")
            SBKVRow(label: "来源", value: item.scope.displayName)
            SBKVRow(label: "状态", value: item.state.displayName)
            SBKVRow(label: "PID", value: item.pid.map { "\($0)" } ?? "—")
            SBKVRow(label: "上次退出码", value: item.lastExitCode.map { "\($0)" } ?? "—")
            SBKVRow(label: "已禁用", value: item.isDisabled ? "是" : "否")
            SBKVRow(label: "失效 / 孤儿", value: item.isOrphaned ? "是" : "否")
            SBKVRow(label: "属主", value: item.owner)
            SBKVRow(label: "签名", value: signatureText(item),
                    valueColor: signatureIsWarning(item) ? SBColor.status.warning.text : SBColor.text.primary)
            SBKVRow(label: "plist 修改", value: item.plistModifiedAt.map { SBFormat.dateTime($0) } ?? "—")
            if let note = item.note, !note.isEmpty {
                Text(note).font(SBFont.caption).foregroundStyle(SBColor.text.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func signatureText(_ item: LaunchItem) -> String {
        signatureCache[item.id] ?? item.signingStatus ?? "待核验（点击下方「核验签名」）"
    }

    private func signatureIsWarning(_ item: LaunchItem) -> Bool {
        let s = signatureText(item)
        return s.contains("无效") || s.contains("未签名") || s.contains("不存在")
    }

    private func fieldsSection(_ item: LaunchItem) -> some View {
        VStack(alignment: .leading, spacing: SBSpace.s2_5) {
            SBOverlineText(text: "02 · 关键字段")
            SBKVRow(label: "Label", value: item.label)
            SBKVRow(label: "Program", value: item.programPath ?? "—")
            if !item.programArguments.isEmpty {
                SBKVRow(label: "参数", value: item.programArguments.joined(separator: " "))
            }
            SBKVRow(label: "RunAtLoad", value: item.runAtLoad ? "true" : "false")
            SBKVRow(label: "KeepAlive", value: item.keepAlive ? "true" : "false")
            if let interval = item.startInterval { SBKVRow(label: "StartInterval", value: "\(interval) s") }
            if let cal = item.startCalendarIntervalDescription { SBKVRow(label: "日历定时", value: cal) }
            if let out = item.standardOutPath { SBKVRow(label: "标准输出", value: out) }
            if let err = item.standardErrorPath { SBKVRow(label: "标准错误", value: err) }
            if let wd = item.workingDirectory { SBKVRow(label: "工作目录", value: wd) }
            if !item.environmentVariableNames.isEmpty {
                SBKVRow(label: "环境变量名", value: item.environmentVariableNames.joined(separator: ", "))
            }
        }
    }

    private func filesSection(_ item: LaunchItem) -> some View {
        VStack(alignment: .leading, spacing: SBSpace.s2_5) {
            HStack {
                SBOverlineText(text: "03 · 关联文件")
                Spacer()
                SBLinkButton(title: "复制 plist 路径") { handle(.copyPath, item: item) }
            }
            SBWell {
                Text(item.plistPath)
                    .font(SBFont.monoM)
                    .foregroundStyle(SBColor.text.primary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: SBSpace.s2) {
                SBButton(title: "在 Finder 中显示", systemImage: "folder", kind: .ghost, size: .small) {
                    handle(.reveal, item: item)
                }
                SBButton(title: "核验签名", systemImage: "checkmark.seal", kind: .ghost, size: .small) {
                    sbRun {
                        let status = await store.verifySignature(for: item)
                        await MainActor.run { signatureCache[item.id] = status }
                    }
                }
            }
            if let logPath = item.standardOutPath ?? item.standardErrorPath, !logPath.isEmpty {
                SBLinkButton(title: "查看日志末尾 200 行") { previewLogTail(item, path: logPath) }
            }
        }
    }

    private func drawerActions(_ item: LaunchItem) -> some View {
        let userWritable = item.scope == .userAgent && !item.isSystemLocked
        let isActive = item.state == .running || item.state == .loaded
        return VStack(alignment: .leading, spacing: SBSpace.s2_5) {
            HStack(spacing: SBSpace.s2) {
                if userWritable {
                    if isActive {
                        SBButton(title: "禁用并停止", systemImage: "stop.fill", kind: .secondary, size: .small,
                                 help: "launchctl disable + bootout：本次停止且重启后不再自启动") {
                            toggle(item, enabled: false)
                        }
                    } else {
                        SBButton(title: "启用", systemImage: "play.fill", kind: .secondary, size: .small,
                                 help: "launchctl enable + bootstrap 重新加载该用户级 LaunchAgent") {
                            toggle(item, enabled: true)
                        }
                    }
                }
                SBButton(title: "导出 plist", systemImage: "square.and.arrow.up", kind: .ghost, size: .small,
                         isEnabled: FileManager.default.isReadableFile(atPath: item.plistPath),
                         help: "以只读预览展示 plist 内容，可复制保存为备份") {
                    handle(.exportPlist, item: item)
                }
                Spacer(minLength: 0)
            }
            if userWritable {
                Rectangle().fill(SBColor.status.danger.border).frame(height: 1).padding(.top, SBSpace.s1)
                SBOverlineText(text: "危险操作", color: SBColor.status.danger.text)
                HStack(spacing: SBSpace.s2) {
                    SBButton(title: "移入废纸篓…", systemImage: "trash", kind: .destructiveGhost, size: .small,
                             help: "删除该用户级 LaunchAgent plist；可从废纸篓恢复") {
                        askDelete([item])
                    }
                    Spacer(minLength: 0)
                }
            } else {
                Text(item.isSystemLocked
                     ? "系统锁定项（SIP 保护）：不提供启停、禁用或删除入口。"
                     : "系统级项：启停在系统设置 / launchctl 中操作；删除将请求一次管理员授权。")
                    .font(SBFont.caption)
                    .foregroundStyle(SBColor.text.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(SBSpace.s5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(SBColor.bg.surface)
    }
}
