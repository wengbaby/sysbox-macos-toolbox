// AccessAuditView.swift — 权限与审计（⌘8）：权限中心 + 本地操作审计日志（DESIGN-SYSTEM §8.9；GL-04）

import SwiftUI
import AppKit
import MacToolboxCore

private enum AccessTab: String, CaseIterable, Identifiable {
    case permissions = "权限"
    case audit = "审计"
    var id: String { rawValue }
}

struct AccessAuditView: View {
    @EnvironmentObject private var store: ToolboxStore
    @Environment(SBToastCenter.self) private var toasts
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var searchText = ""
    @State private var moduleFilter: String = "全部模块"
    @State private var resultFilter: String = "全部结果"
    @State private var preview: SBPreviewPayload? = nil
    @State private var confirm: SBConfirmRequest? = nil
    @State private var didLoad = false
    @State private var focusSearchFlag = false
    @State private var didRestorePageState = false
    /// 审计分页（PRD P1-3）：默认 20 条/页，20 / 50 / 100。
    @State private var pager = SBPager(pageSize: 10, page: 1, pageSizes: [10, 20, 50])
    @State private var expandedEntryID: AuditEntry.ID? = nil
    /// 授权自检结果（核心层只读探测：账户 / 签名形态 / 定位 / FDA / 授权模式）。
    @State private var health: PrivilegeHealthReport? = nil
    @State private var isSelfChecking = false
    @State private var showHealthDetails = false
    @State private var showCapabilityTable = false
    @State private var tab: AccessTab = .permissions

    private var moduleOptions: [String] {
        ["全部模块"] + Array(Set(store.auditEntries.map { sbDisplayModule($0.module) })).sorted()
    }

    private var resultOptions: [String] {
        ["全部结果"] + AuditResult.allCasesForFilter.map(\.displayName)
    }

    private var filtered: [AuditEntry] {
        var list = Array(store.auditEntries.reversed())
        if moduleFilter != "全部模块" { list = list.filter { sbDisplayModule($0.module) == moduleFilter } }
        if resultFilter != "全部结果" { list = list.filter { $0.result.displayName == resultFilter } }
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !q.isEmpty {
            list = list.filter {
                $0.action.lowercased().contains(q) || $0.target.lowercased().contains(q) || $0.module.lowercased().contains(q)
                || ($0.detail ?? "").lowercased().contains(q) || $0.result.displayName.contains(q)
            }
        }
        return list
    }

    private var pageRows: [AuditEntry] {
        Array(pager.clamped(total: filtered.count).slice(filtered))
    }

    var body: some View {
        VStack(spacing: 0) {
            // 二级头（44 pt，R2.2）：权限中心说明 + 重新检测（统一组件 SBPageSubheader）。
            SBPageSubheader {
                SBSubheaderText(text: "权限中心 · 隐私授权独立于写入权限分级；状态来自本机探测，打开系统设置后返回会自动刷新")
            } right: {
                SBButton(title: "重新检测", systemImage: "arrow.clockwise", kind: .ghost, size: .small) {
                    sbRun { await runSelfCheck() }
                }
            }
            SBPageScroll(spacing: SBSpace.s4) {
                HStack {
                    SBSegmentedTabs(options: AccessTab.allCases.map { SBSegmentedOption(id: $0, title: $0.rawValue) }, selection: $tab)
                        .frame(width: 220)
                    Spacer(minLength: 0)
                }
                if tab == .permissions {
                    permissionSection
                } else {
                    auditSection
                }
            }
        }
        .task {
            guard !didLoad else { return }
            didLoad = true
            await runSelfCheck()
        }
        .onAppear {
            guard !didRestorePageState else { return }
            didRestorePageState = true
            searchText = app.accessSearchText
            moduleFilter = app.accessModuleFilter
            resultFilter = app.accessResultFilter
        }
        .onDisappear {
            app.accessSearchText = searchText
            app.accessModuleFilter = moduleFilter
            app.accessResultFilter = resultFilter
        }
        .onChange(of: appSearchToken) { _, _ in focusSearchFlag = true }
        .onChange(of: appRefreshToken) { _, _ in sbRun { await runSelfCheck() } }
        // 搜索 / 筛选变化回第 1 页并收起展开行（PRD E.4）。
        .onChange(of: searchText) { _, _ in resetPage() }
        .onChange(of: moduleFilter) { _, _ in resetPage() }
        .onChange(of: resultFilter) { _, _ in resetPage() }
        .sheet(item: $preview) { payload in
            SBTextPreviewSheet(title: payload.title, subtitle: payload.subtitle, systemImage: payload.systemImage, text: payload.text)
        }
        .sheet(item: $confirm) { request in SBConfirmSheet(request: request) }
    }

    @Environment(AppModel.self) private var app
    private var appSearchToken: Int { app.searchFocusToken }
    private var appRefreshToken: Int { app.refreshToken }

    // MARK: - 权限卡

    private var permissionSection: some View {
        VStack(alignment: .leading, spacing: SBSpace.s4) {
            // 隐私授权两卡等宽；授权模式收敛为下方整宽状态中心（PRD P1-2，只读、不装 Helper）。
            HStack(alignment: .top, spacing: SBSpace.s4) {
                locationCard
                fdaCard
            }
            privilegeCenterCard
        }
    }

    private func resetPage() {
        pager.page = 1
        expandedEntryID = nil
    }

    private func permissionCard(icon: String, title: String, statusText: String, statusKind: SBStatusKind, statusSymbol: String, purpose: String, note: String? = nil, @ViewBuilder actions: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: SBSpace.s2_5) {
            HStack(spacing: SBSpace.s2) {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(statusKind == .success ? SBColor.status.success.text : (statusKind == .warning ? SBColor.status.warning.text : SBColor.text.secondary))
                    .frame(width: 30, height: 30)
                    .background(SBColor.bg.sunken, in: RoundedRectangle(cornerRadius: SBRadius.md, style: .continuous))
                Text(title).font(SBFont.bodyStrong).foregroundStyle(SBColor.text.primary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: SBSpace.s1)
                SBStatusBadge(text: statusText, kind: statusKind, systemImage: statusSymbol, compact: true)
            }
            Text(purpose)
                .font(SBFont.callout)
                .foregroundStyle(SBColor.text.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let note {
                Text(note).font(SBFont.caption).foregroundStyle(SBColor.text.tertiary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            HStack(spacing: SBSpace.s2) { actions() }
        }
        .padding(SBSpace.s4)
        .frame(maxWidth: .infinity, minHeight: 148, alignment: .topLeading)
        .background(SBColor.bg.surface, in: RoundedRectangle(cornerRadius: SBRadius.lg, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: SBRadius.lg, style: .continuous)
                .strokeBorder(statusKind == .warning ? SBColor.status.warning.border : SBColor.border.hairline, lineWidth: 1)
        }
        .sbShadow(SBShadow.l1(colorScheme))
    }

    @Environment(\.colorScheme) private var colorScheme

    private var locationCard: some View {
        let state = store.permissions.locationAuthorization
        let kind: SBStatusKind = state == .authorized ? .success : (state == .denied || state == .restricted ? .warning : .neutral)
        let symbol = state == .authorized ? "checkmark.circle.fill" : (state == .denied || state == .restricted ? "exclamationmark.triangle.fill" : "questionmark.circle.fill")
        return permissionCard(icon: "location", title: "定位服务", statusText: state.displayName, statusKind: kind, statusSymbol: symbol,
                              purpose: "用于：读取 Wi-Fi 的 SSID / BSSID 与扫描结果。macOS 14 起未授权时系统会对名称脱敏（返回 nil），并非「未连接」。数据只在本机使用。",
                              note: "未授权时 RSSI / Noise / SNR / 信道 / 速率仍正常显示。") {
            SBButton(title: "打开定位设置", systemImage: "arrow.up.right.square", kind: .secondary, size: .small) {
                store.openLocationSettings()
            }
                if state == .notDetermined {
                    SBButton(title: "请求授权", systemImage: "location", kind: .ghost, size: .small) {
                        store.requestLocationAuthorization()
                        toasts.show(kind: .info, title: "已请求定位授权",
                                    message: "请在系统弹窗中允许；随后回到 Wi-Fi 页即可读取网络名称。",
                                    actionTitle: "打开定位设置",
                                    onAction: { store.openLocationSettings() },
                                    mergeKey: "loc-req")
                    }
                }
        }
    }

    private var fdaCard: some View {
        let state = store.permissions.fullDiskAccess
        let kind: SBStatusKind = state == .likelyGranted ? .success : (state == .likelyDenied ? .warning : .neutral)
        let symbol = state == .likelyGranted ? "checkmark.circle.fill" : (state == .likelyDenied ? "exclamationmark.triangle.fill" : "questionmark.circle.fill")
        return permissionCard(icon: "externaldrive.badge.checkmark", title: "完全磁盘访问", statusText: state.displayName, statusKind: kind, statusSymbol: symbol,
                              purpose: "用于：读取受保护目录（如 ~/Library/Mail、其他用户目录）以进行只读扫描。未授权时跳过这些目录并明确标注，不报错、不填假数据。",
                              note: "探测结果仅供参考；修改后需重新检测。") {
            SBButton(title: "打开系统设置", systemImage: "arrow.up.right.square", kind: .secondary, size: .small) {
                store.openSystemSettings(.fullDiskAccess)
            }
        }
    }

    // MARK: - 系统权限与授权模式（状态中心 · 只读）

    /// 只读状态中心：说明「为什么不做持久化 Helper」+ 5 项自检矩阵 + 4 档能力分级（PRD P1-2 / 验收 D.1–D.9）。
    /// 不做 daemon 安装/卸载、不写 XPC、不引导「批准后台项」。
    private var privilegeCenterCard: some View {
        let isAdmin = health?.isAdminUser ?? store.permissions.isAdminUser
        let location = health?.locationStatus ?? store.permissions.locationAuthorization
        let fda = health?.fullDiskAccess ?? store.permissions.fullDiskAccess
        return VStack(alignment: .leading, spacing: SBSpace.s3) {
            HStack(alignment: .center, spacing: SBSpace.s2) {
                Image(systemName: "lock.shield")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(SBColor.text.secondary)
                    .frame(width: 30, height: 30)
                    .background(SBColor.bg.sunken, in: RoundedRectangle(cornerRadius: SBRadius.md, style: .continuous))
                VStack(alignment: .leading, spacing: 1) {
                    Text("系统权限与授权模式")
                        .font(SBFont.bodyStrong)
                        .foregroundStyle(SBColor.text.primary)
                    Text("系统授权对话框模式 · 未部署持久化 Helper")
                        .font(SBFont.caption)
                        .foregroundStyle(SBColor.text.tertiary)
                }
                Spacer(minLength: SBSpace.s2)
                SBStatusBadge(text: health?.signingProfile.displayName ?? "签名自检中…",
                              kind: health?.signingProfile.badgeKind ?? .neutral, systemImage: "signature", compact: true)
                SBStatusBadge(text: "只读状态中心", kind: .neutral, systemImage: "eye", compact: true)
            }

            Text("本构建为 SwiftPM + ad-hoc 本地签名，因此不部署持久化特权 daemon：每次重新编译 CDHash 即变化，SMAppService 的后台项审批与 XPC 代码签名校验会反复失效（安装 → 失效 → 重装）。系统级写入一律走 macOS 系统授权对话框：每次显式授权、不缓存凭据、写前快照 + 写后回读。拿到 Developer ID 与公证后，再以白名单 XPC daemon 替换对话框后端，上层状态与权限模型不变。")
                .font(SBFont.callout)
                .foregroundStyle(SBColor.text.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Rectangle().fill(SBColor.border.hairline).frame(height: 1)

            // 自检/能力表默认收起：审计页首帧不被 9 行状态明细拖慢（性能 A2）。
            DisclosureGroup(isExpanded: $showHealthDetails) {
                VStack(spacing: 2) {
                    checkRow("当前账户角色", value: isAdmin ? "管理员账户" : "标准账户", kind: isAdmin ? .success : .neutral,
                             detail: isAdmin ? "系统级写入仍需逐次授权" : "只读与用户级写入完整可用，系统级仍会弹管理员认证")
                    checkRow("定位服务", value: location.displayName,
                             kind: location == .authorized ? .success : (location == .denied || location == .restricted ? .warning : .neutral),
                             detail: "未授权时 Wi-Fi 名称脱敏，RSSI / 信道仍可读")
                    checkRow("完全磁盘访问", value: fda.displayName,
                             kind: fda == .likelyGranted ? .success : (fda == .likelyDenied ? .warning : .neutral),
                             detail: "影响受保护目录的只读扫描，未授权时跳过并标注")
                    checkRow("签名形态", value: health?.signingProfile.displayName ?? "检测中…",
                             kind: health?.signingProfile.badgeKind ?? .neutral,
                             detail: "ad-hoc 每次重编译 CDHash 变化 → 不部署特权 Helper")
                    checkRow("受控写入通道", value: health?.authorizationMode.displayName ?? "系统授权对话框", kind: .info,
                             detail: "每次显式授权，不缓存凭据、不静默重试")
                }
                .padding(.top, 4)
            } label: {
                Text("授权自检矩阵（5 项）").font(SBFont.captionMedium).foregroundStyle(SBColor.text.secondary)
            }

            DisclosureGroup(isExpanded: $showCapabilityTable) {
                VStack(spacing: 2) {
                    capabilityRow("只读 L0", .neutral, channel: "免授权", detail: "进程 / 网络 / Wi-Fi / 传感器等只读采样")
                    capabilityRow("用户级写入 L1", .info, channel: "应用内预确认", detail: "启动项、代理方案等用户目录写入，可回滚")
                    capabilityRow("系统级写入 L2", .warning, channel: "每次系统授权对话框", detail: "系统代理 / DNS、LaunchDaemon、进程信号；不缓存凭据")
                    capabilityRow("禁止项 L3", .danger, channel: "不提供入口", detail: "PID 0/1、kernel_task、WindowServer、/System")
                }
                .padding(.top, 4)
            } label: {
                Text("能力分级（4 档）").font(SBFont.captionMedium).foregroundStyle(SBColor.text.secondary)
            }

            HStack(spacing: SBSpace.s2) {
                Text(isSelfChecking ? "检测中…" : (health.map { "最近检测：\(SBFormat.dateTime($0.checkedAt))" } ?? "尚未检测"))
                    .font(SBFont.caption)
                    .foregroundStyle(SBColor.text.tertiary)
                    .monospacedDigit()
                Spacer(minLength: SBSpace.s2)
                SBButton(title: "查看说明", systemImage: "doc.text", kind: .ghost, size: .small) {
                    preview = SBPreviewPayload(title: "授权模式说明", systemImage: "lock.shield", text: privilegeModelText)
                }
                SBButton(title: "运行授权自检", systemImage: "arrow.clockwise", kind: .secondary, size: .small, isEnabled: !isSelfChecking) {
                    sbRun { await runSelfCheck() }
                }
            }
        }
        .padding(SBSpace.s4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(SBColor.bg.surface, in: RoundedRectangle(cornerRadius: SBRadius.lg, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: SBRadius.lg, style: .continuous).strokeBorder(SBColor.border.hairline, lineWidth: 1)
        }
        .sbShadow(SBShadow.l1(colorScheme))
    }

    private func checkRow(_ label: String, value: String, kind: SBStatusKind, detail: String) -> some View {
        HStack(spacing: SBSpace.s2) {
            Text(label)
                .font(SBFont.caption)
                .foregroundStyle(SBColor.text.tertiary)
                .frame(width: 96, alignment: .leading)
            SBStatusBadge(text: value, kind: kind, compact: true)
                .frame(width: 116, alignment: .leading)
            Text(detail)
                .font(SBFont.caption)
                .foregroundStyle(SBColor.text.tertiary)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 0)
        }
        .frame(height: 22)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(label)：\(value)")
    }

    private func capabilityRow(_ level: String, _ kind: SBStatusKind, channel: String, detail: String) -> some View {
        HStack(spacing: SBSpace.s2) {
            SBStatusBadge(text: level, kind: kind, compact: true)
                .frame(width: 116, alignment: .leading)
            Text(channel)
                .font(SBFont.caption)
                .foregroundStyle(SBColor.text.primary)
                .frame(width: 132, alignment: .leading)
            Text(detail)
                .font(SBFont.caption)
                .foregroundStyle(SBColor.text.tertiary)
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .frame(height: 22)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(level)：\(channel)，\(detail)")
    }

    private var privilegeModelText: String {
        """
        当前模式：系统授权对话框（未部署持久化 Helper）
        • 系统级写入（系统代理 / DNS、LaunchDaemon、进程信号）每次调用 macOS 系统授权对话框，用户显式同意才执行。
        • 不缓存凭据、不保存密码；取消授权 = 未发生（不写配置、不写快照、审计记「用户取消」）。
        • 需要管理员动作时以参数数组经白名单工具执行，不拼接交互式 Shell；写前快照、写后回读校验。

        为什么 v0.8 不装 SMAppService daemon
        • 本构建为 SwiftPM + ad-hoc 本地签名，没有稳定的 Developer ID / Team ID 与公证。
        • 每次重新编译，代码哈希（CDHash）都会变化，setCodeSigningRequirement 无法建立稳定信任锚点，
          macOS 14+ 上会出现后台项审批失效、XPC 校验拒连与重复提示安装的循环。
        • 因此持久化特权 daemon 代码与 plist 不打入构建产物（安全边界优于形式上的「已安装」）。

        何时升级
        • 取得 Developer ID Application + Notarization 后，在现有 PrivilegeChannel 抽象下新增 SMAppService 实现：
          白名单 XPC 协议、audit_token + Team ID + Hardened Runtime 双向校验、参数二次校验，无缝替换对话框后端。

        能力分级
        • 只读 L0：免授权（进程 / 网络 / Wi-Fi / 传感器采样）。
        • 用户级写入 L1：应用内预确认（启动项、代理方案等用户目录写入，可回滚）。
        • 系统级写入 L2：每次系统授权对话框（不缓存凭据）。
        • 禁止项 L3：PID 0/1、kernel_task、WindowServer、/System 不提供入口。
        """
    }

    // MARK: - 审计日志

    private var auditSection: some View {
        VStack(alignment: .leading, spacing: SBSpace.s3) {
            HStack(alignment: .firstTextBaseline, spacing: SBSpace.s2) {
                SBOverlineText(text: "本地操作审计日志")
                Text("仅在本次会话保留的条目 + 本地 JSONL 追加（上限 500 条）")
                    .font(SBFont.caption).foregroundStyle(SBColor.text.tertiary)
                Spacer(minLength: SBSpace.s2)
                SBButton(title: "导出审计日志", systemImage: "square.and.arrow.up", kind: .secondary, size: .small, isEnabled: !store.auditEntries.isEmpty,
                         help: "预览 Markdown，可复制保存") {
                    preview = SBPreviewPayload(title: "导出审计日志（Markdown）", subtitle: "\(store.auditEntries.count) 条 · 不含密码 / 凭据 / 环境变量明文", systemImage: "doc.text", text: store.exportAuditLog())
                }
                SBButton(title: "清除日志…", systemImage: "trash", kind: .destructiveGhost, size: .small, isEnabled: !store.auditEntries.isEmpty,
                         help: "清除本地审计日志，不可恢复") {
                    askClearLog()
                }
            }
            HStack(spacing: SBSpace.s2) {
                Picker("模块", selection: $moduleFilter) {
                    ForEach(moduleOptions, id: \.self) { Text($0).tag($0) }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .frame(width: 140)
                .accessibilityLabel("按模块筛选")
                Picker("结果", selection: $resultFilter) {
                    ForEach(resultOptions, id: \.self) { Text($0).tag($0) }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .frame(width: 120)
                .accessibilityLabel("按结果筛选")
                SBSearchField(placeholder: "搜索操作 / 目标对象…", text: $searchText, width: 240, focusTrigger: focusSearchFlag) { focusSearchFlag = false }
                Spacer(minLength: SBSpace.s2)
                Text("共 \(store.auditEntries.count) 条 · 显示 \(filtered.count) 条")
                    .font(SBFont.caption).foregroundStyle(SBColor.text.tertiary).monospacedDigit()
            }
            if let writeError = store.auditLogger.lastWriteError {
                SBInlineBanner(kind: .warning, title: "持久化写入受限（仅当前会话保留）", message: writeError)
            }
            auditTable
            Text("审计日志保存在 ~/Library/Application Support/SysBox/audit-log.jsonl（追加写入，最多 500 条）；绝不记录管理员密码、代理密码、环境变量明文或完整敏感命令行。纯只读读取不记录。")
                .font(SBFont.caption).foregroundStyle(SBColor.text.tertiary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var auditRows: [SBAuditTableRow] {
        pageRows.map { e in
            SBAuditTableRow(
                id: e.id,
                time: SBFormat.dateTime(e.timestamp),
                module: sbDisplayModule(e.module),
                action: e.action,
                target: e.target,
                result: e.result.displayName,
                resultTint: auditResultTint(e.result),
                tip: e.detail ?? e.action
            )
        }
    }

    private func auditResultTint(_ result: AuditResult) -> SBDataTableTint {
        switch result {
        case .success: return .success
        case .failure: return .warning
        case .partial, .degraded: return .warning
        case .cancelled: return .disabled
        case .rolledBack: return .info
        }
    }

    private var auditTable: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Text("时间").frame(width: 104, alignment: .leading)
                Text("模块").frame(width: 88, alignment: .leading)
                Text("操作").frame(maxWidth: .infinity, alignment: .leading)
                Text("目标对象").frame(maxWidth: .infinity, alignment: .leading)
                Text("结果").frame(width: 96, alignment: .leading)
            }
            .font(SBFont.captionMedium)
            .foregroundStyle(SBColor.text.secondary)
            .padding(.horizontal, SBSpace.s3)
            .frame(height: 28)
            Rectangle().fill(SBColor.border.strong).frame(height: 1)
            if filtered.isEmpty {
                if store.auditEntries.isEmpty {
                    SBEmptyState(kind: .noData, title: "暂无操作审计记录",
                                 message: "所有写操作（代理、DNS、启动项、进程信号、快捷动作）都会留痕在本机；纯只读不记录。",
                                 maxMessageWidth: 380)
                } else {
                    SBEmptyState(kind: .noResults, title: "没有符合条件的记录",
                                 message: "当前筛选：\(moduleFilter) · \(resultFilter)\(searchText.isEmpty ? "" : " · 「\(searchText)」")。试着清除筛选。",
                                 primaryTitle: "重置筛选", primaryImage: "xmark.circle",
                                 primaryAction: { moduleFilter = "全部模块"; resultFilter = "全部结果"; searchText = "" },
                                 maxMessageWidth: 380)
                }
            } else {
                SBAuditTableView(rows: auditRows, selectedID: expandedEntryID) { id in
                    expandedEntryID = (expandedEntryID == id) ? nil : id
                }
                .frame(height: CGFloat(pageRows.count) * 32)
                if let selected = pageRows.first(where: { $0.id == expandedEntryID }) {
                    auditDetail(selected)
                        .padding(.horizontal, SBSpace.s3)
                        .padding(.bottom, SBSpace.s2)
                }
            }
            // 分页：切页 / 换条数 / 筛选都走 SBPager 钳制（PRD P1-3、验收 E.1/E.4）。
            SBPaginationBar(total: filtered.count, pager: pager.clamped(total: filtered.count), unit: "条") {
                pager = $0
                expandedEntryID = nil
            }
        }
        .background(SBColor.bg.surface)
        .clipShape(RoundedRectangle(cornerRadius: SBRadius.lg, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: SBRadius.lg, style: .continuous).strokeBorder(SBColor.border.hairline, lineWidth: 1))
        .sbShadow(SBShadow.l1(colorScheme))
    }

    private func auditRow(_ entry: AuditEntry) -> some View {
        let expanded = expandedEntryID == entry.id
        return VStack(spacing: 0) {
            HStack(spacing: 0) {
                Text(SBFormat.dateTime(entry.timestamp))
                    .font(SBFont.monoS).foregroundStyle(SBColor.text.tertiary)
                    .frame(width: 104, alignment: .leading)
                Text(sbDisplayModule(entry.module))
                    .font(SBFont.caption).foregroundStyle(SBColor.text.secondary)
                    .lineLimit(1)
                    .padding(.horizontal, 6).frame(height: 18)
                    .background(SBColor.bg.sunken, in: RoundedRectangle(cornerRadius: SBRadius.xs, style: .continuous))
                    .frame(width: 88, alignment: .leading)
                Text(entry.action)
                    .font(SBFont.body).foregroundStyle(SBColor.text.primary).lineLimit(1).truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .help(entry.detail ?? entry.action)
                Text(entry.target)
                    .font(SBFont.monoS).foregroundStyle(SBColor.text.secondary).lineLimit(1).truncationMode(.middle)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .help(entry.fullTargetPath ?? entry.target)
                    .textSelection(.enabled)
                Group {
                    switch entry.result {
                    case .success: SBStatusBadge(text: entry.result.displayName, kind: .success, systemImage: "checkmark.circle.fill", compact: true)
                    case .failure: SBStatusBadge(text: entry.result.displayName, kind: .danger, systemImage: "xmark.octagon.fill", compact: true)
                    case .partial, .degraded: SBStatusBadge(text: entry.result.displayName, kind: .warning, systemImage: "exclamationmark.triangle.fill", compact: true)
                    case .cancelled: SBStatusBadge(text: entry.result.displayName, kind: .neutral, systemImage: "minus.circle", compact: true)
                    case .rolledBack: SBStatusBadge(text: entry.result.displayName, kind: .info, systemImage: "arrow.uturn.backward", compact: true)
                    }
                }
                .frame(width: 96, alignment: .leading)
                Group {
                    Label(entry.rollbackState.displayName, systemImage: entry.rollbackState == .rollbackAvailable ? "arrow.uturn.backward" : "minus")
                        .font(SBFont.caption)
                        .foregroundStyle(entry.rollbackState == .rollbackAvailable ? SBColor.status.info.text : SBColor.text.tertiary)
                        .lineLimit(1)
                }
                .frame(width: 84, alignment: .leading)
                Text(entry.authorizationMethod.displayName)
                    .font(SBFont.caption).foregroundStyle(SBColor.text.tertiary).lineLimit(1)
                    .frame(width: 100, alignment: .leading)
                Image(systemName: expanded ? "chevron.down" : "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(SBColor.text.tertiary)
                    .frame(width: 14, alignment: .trailing)
            }
            .padding(.horizontal, SBSpace.s3)
            .frame(height: 36)
            .contentShape(Rectangle())
            .onTapGesture { expandedEntryID = expanded ? nil : entry.id }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(SBFormat.dateTime(entry.timestamp))，\(sbDisplayModule(entry.module))，\(entry.action)，目标 \(entry.target)，结果 \(entry.result.displayName)，回滚 \(entry.rollbackState.displayName)，授权方式 \(entry.authorizationMethod.displayName)")
            .accessibilityHint(expanded ? "已展开详情" : "点击展开完整目标路径与回滚")
            if expanded {
                auditDetail(entry)
            }
        }
    }

    /// 行内展开（验收 E.5）：完整目标路径（可复制）+ 变更摘要 + 执行耗时 + 回滚（仅可回滚项）。
    private func auditDetail(_ entry: AuditEntry) -> some View {
        let rollbackSnapshot = snapshot(for: entry)
        let fullPath = entry.fullTargetPath ?? entry.target
        return VStack(alignment: .leading, spacing: SBSpace.s2) {
            SBKVRow(label: "完整路径", value: fullPath, labelWidth: 72)
            SBKVRow(label: "变更摘要", value: entry.detail ?? "无变更摘要记录", labelWidth: 72, mono: false)
            if let trashed = entry.trashedURLPath {
                SBKVRow(label: "废纸篓", value: trashed, labelWidth: 72)
            }
            HStack(alignment: .firstTextBaseline, spacing: SBSpace.s4) {
                SBKVRow(label: "执行耗时", value: entry.durationMs.map { "\($0) ms" } ?? "未记录", labelWidth: 72, mono: false)
                SBKVRow(label: "权限等级", value: entry.privilegeLevel.displayName, labelWidth: 72, mono: false)
                SBKVRow(label: "授权方式", value: entry.authorizationMethod.displayName, labelWidth: 72, mono: false)
            }
            HStack(spacing: SBSpace.s2) {
                SBButton(title: "复制完整路径", systemImage: "doc.on.doc", kind: .ghost, size: .small) {
                    sbCopyToPasteboard(fullPath)
                    toasts.show(kind: .info, title: "已复制完整路径", message: fullPath, mergeKey: "copy-audit-path")
                }
                if entry.rollbackState == .rollbackAvailable, let rollbackSnapshot {
                    SBButton(title: "回滚到该快照", systemImage: "arrow.uturn.backward", kind: .secondary, size: .small,
                             help: "回滚这条操作写入前的代理快照（需管理员授权）") {
                        askRollback(rollbackSnapshot)
                    }
                } else if entry.rollbackState == .rollbackAvailable {
                    Label("可回滚 · 快照已出栈或不属于本机代理快照", systemImage: "arrow.uturn.backward")
                        .font(SBFont.caption)
                        .foregroundStyle(SBColor.status.info.text)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, SBSpace.s3)
        .padding(.vertical, SBSpace.s2_5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(SBColor.bg.sunken)
        .accessibilityElement(children: .contain)
    }

    /// 从审计 detail 中解析「修改前快照：<UUID>」；解析不到或快照已出栈时返回 nil（不伪造按钮）。
    private func snapshot(for entry: AuditEntry) -> ProxySnapshot? {
        guard let detail = entry.detail, let range = detail.range(of: "快照：") else { return nil }
        let token = detail[range.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
        guard token.count >= 36, let uuid = UUID(uuidString: String(token.prefix(36))) else { return nil }
        return store.proxySnapshots.first { $0.id == uuid }
    }

    private func askRollback(_ snapshot: ProxySnapshot) {
        confirm = SBConfirmRequest(
            kind: .warning,
            systemImage: "arrow.uturn.backward",
            title: "回滚到代理快照？",
            message: "将把快照中记录的代理配置写回对应网络服务，并回读校验。修改前同样自动保存当前快照。",
            impacts: [
                SBImpactItem(label: "快照时间", value: SBFormat.dateTime(snapshot.createdAt)),
                SBImpactItem(label: "快照原因", value: snapshot.reason),
                SBImpactItem(label: "涉及服务", value: snapshot.services.joined(separator: "、")),
                SBImpactItem(label: "恢复内容", value: snapshot.summary),
                SBImpactItem(label: "可逆性", value: "回滚前自动保存当前快照；失败时保留原配置")
            ],
            requiresAdmin: true,
            confirmTitle: "授权并回滚",
            onConfirm: { [store] in
                let result = await store.rollbackToSnapshot(snapshot, confirmed: true)
                if result.success || result.message.contains("取消") { return nil }
                return result.message
            })
    }

    private func askClearLog() {
        confirm = SBConfirmRequest(
            kind: .danger,
            systemImage: "trash",
            title: "清除全部本地审计日志？",
            message: "将删除本机 ~/Library/Application Support/SysBox/audit-log.jsonl 与当前列表中的全部 \(store.auditEntries.count) 条记录。此操作不可恢复。",
            impacts: [
                SBImpactItem(label: "影响范围", value: "全部 \(store.auditEntries.count) 条审计记录"),
                SBImpactItem(label: "存储位置", value: "~/Library/Application Support/SysBox/audit-log.jsonl"),
                SBImpactItem(label: "可逆性", value: "不可恢复；建议先导出 Markdown 备份")
            ],
            requiresAdmin: false,
            confirmCheckTitle: "我已了解，审计记录将被永久清除",
            confirmTitle: "清除日志",
            destructive: true,
            onConfirm: { [store] in
                await MainActor.run { store.clearAuditLog() }
                return nil
            })
    }

    /// 授权自检：权限快照（账户 / 定位 / FDA）+ 本 App 签名形态；首次进入自动跑一次，不阻塞页面切换。
    private func runSelfCheck() async {
        guard !isSelfChecking else { return }
        isSelfChecking = true
        await store.refreshPermissions()
        health = await PermissionService.privilegeHealth(locationAuthorization: store.permissions.locationAuthorization)
        isSelfChecking = false
    }
}

extension AuditResult {
    static var allCasesForFilter: [AuditResult] {
        [.success, .failure, .partial, .cancelled, .rolledBack, .degraded]
    }
}

private extension SigningProfile {
    var badgeKind: SBStatusKind {
        switch self {
        case .adHocLocal: return .warning
        case .developerID: return .success
        case .unknown: return .neutral
        }
    }
}
