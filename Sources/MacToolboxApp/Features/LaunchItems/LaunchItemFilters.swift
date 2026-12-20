// LaunchItemFilters.swift — 启动项列表壳：二级头 / 来源分段 / 登录项条（不含表格与动作）。
// AU-19.1 纯结构移动：代码逐字来自 LaunchItemsView.swift，行为/视觉/文案未改。

import SwiftUI
import AppKit
import MacToolboxCore

extension LaunchItemsView {
    // MARK: - 顶部控制区（二级头 + 筛选条，均 44 pt）

    /// 二级头（44 pt）：左侧来源说明 + 四类来源分段，右侧刷新（统一组件 SBPageSubheader）。
    var scopeSubheader: some View {
        SBPageSubheader {
            SBSubheaderText(text: "六类来源 · 共 \(store.launchItems.count) 项 · 失效 \(counts.orphans)")
            // P2-1：960 最小窗（内容宽 728）放不下 6 个标签 → 降级为紧凑下拉，禁止换行 / 挤压裁切。
            if pageWidth >= 880 {
                SBSegmentedTabs(options: scopeOptions,
                                selection: scopeBinding)
            } else {
                Picker("来源", selection: scopeBinding) {
                    ForEach(scopeOptions, id: \.id) { option in
                        Text(option.title).tag(option.id)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .frame(width: 148)
                .help("按来源筛选启动项（窄窗紧凑下拉）")
            }
        } right: {
            SBIconButton(systemImage: "arrow.clockwise", label: "刷新启动项",
                         help: "重新枚举六类来源（⌘R）") {
                sbRun { await store.refreshLaunchItems() }
            }
        }
    }

    private var scopeBinding: Binding<String> {
        Binding(get: { scopeFilter?.rawValue ?? "all" },
                set: { scopeFilter = LaunchItemScope(rawValue: $0) })
    }

    private var scopeOptions: [SBSegmentedOption<String>] {
        var options: [SBSegmentedOption<String>] = [SBSegmentedOption(id: "all", title: "全部")]
        for scope in LaunchItemScope.allCases {
            options.append(SBSegmentedOption(id: scope.rawValue, title: scopeShortName(scope)))
        }
        return options
    }

    func scopeShortName(_ scope: LaunchItemScope) -> String {
        switch scope {
        case .userAgent: return "用户 Agent"
        case .globalAgent: return "全局 Agent"
        case .globalDaemon: return "全局 Daemon"
        case .systemAgent: return "系统 Agent"
        case .systemDaemon: return "系统 Daemon"
        }
    }

    // MARK: - 登录项（SysBox 自身，SMAppService）

    var loginItemStrip: some View {
        HStack(spacing: SBSpace.s2) {
            Image(systemName: "arrow.right.circle")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(SBColor.text.tertiary)
            Text("SysBox 登录项")
                .font(SBFont.captionMedium)
                .foregroundStyle(SBColor.text.secondary)
            SBStatusBadge(text: store.loginItemStatus.displayName, kind: loginKind, systemImage: loginSymbol, compact: true)
            Text("仅本 App 自身登录项；第三方登录项由系统「登录项与后台项目」管理")
                .font(SBFont.caption)
                .foregroundStyle(SBColor.text.tertiary)
                .lineLimit(1)
            Spacer(minLength: SBSpace.s2)
            if store.loginItemStatus == .enabled || store.loginItemStatus == .requiresApproval {
                SBLinkButton(title: "注销") { sbRun { _ = await store.unregisterLoginItem() } }
            } else {
                SBLinkButton(title: "注册") { sbRun { _ = await store.registerLoginItem() } }
            }
            SBLinkButton(title: "系统设置") { store.openLoginItemsSettings() }
        }
        .padding(.horizontal, SBSpace.s3)
        .frame(height: 34)
        .background(SBColor.bg.surface)
        .clipShape(RoundedRectangle(cornerRadius: SBRadius.md, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: SBRadius.md, style: .continuous)
            .strokeBorder(SBColor.border.hairline, lineWidth: 1))
        .padding(.bottom, SBSpace.s2_5)
    }

    private var loginKind: SBStatusKind {
        switch store.loginItemStatus {
        case .enabled: return .success
        case .requiresApproval: return .warning
        case .notRegistered, .notFound, .unknown: return .neutral
        }
    }

    private var loginSymbol: String? {
        switch store.loginItemStatus {
        case .enabled: return "checkmark.circle.fill"
        case .requiresApproval: return "exclamationmark.triangle.fill"
        default: return "minus.circle"
        }
    }
}
