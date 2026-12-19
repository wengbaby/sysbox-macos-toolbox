// AccessAuditView.swift — 权限与审计（⌘8）：权限中心 + 本地操作审计日志（DESIGN-SYSTEM §8.9；GL-04）

import SwiftUI
import AppKit
import MacToolboxCore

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

    var body: some View {
        SBPageScroll(spacing: SBSpace.s4) {
            permissionSection
            auditSection
        }
        .task {
            guard !didLoad else { return }
            didLoad = true
            await store.refreshPermissions()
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
        .onChange(of: appRefreshToken) { _, _ in sbRun { await store.refreshPermissions() } }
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
        VStack(alignment: .leading, spacing: SBSpace.s3) {
            HStack(alignment: .firstTextBaseline) {
                SBOverlineText(text: "权限中心")
                Text("隐私授权独立于写入权限分级；状态来自本机探测，打开系统设置后返回会自动刷新")
                    .font(SBFont.caption).foregroundStyle(SBColor.text.tertiary)
                Spacer()
                SBButton(title: "重新检测", systemImage: "arrow.clockwise", kind: .ghost, size: .small) {
                    sbRun { await store.refreshPermissions() }
                }
            }
            // 2×2 对称网格：避免 3+1 孤立行与长标题（管理员助手 / 过渡态）被裁切。
            LazyVGrid(columns: [GridItem(.flexible(), spacing: SBSpace.s4), GridItem(.flexible(), spacing: SBSpace.s4)], spacing: SBSpace.s4) {
                locationCard
                fdaCard
                administratorCard
                privilegeModelCard
            }
        }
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

    private var administratorCard: some View {
        permissionCard(icon: "lock.shield", title: "管理员助手（SMAppService）", statusText: "过渡态 · 未安装", statusKind: .neutral, statusSymbol: "info.circle.fill",
                       purpose: "用于：系统级启动项 / 代理 / DNS 的受控写入。过渡态改用系统授权对话框（Touch ID / 管理员密码），每次显式授权、不缓存凭据。",
                       note: "当前核心层未部署特权 Helper daemon；系统级 LaunchAgent 与 /System 项为只读。") {
            SBButton(title: "了解受控通道", systemImage: "doc.text", kind: .ghost, size: .small) {
                preview = SBPreviewPayload(title: "受控提权通道说明", systemImage: "lock.shield", text: """
                目标态（v1.0 完整）
                • 单一轻量特权助手，经 SMAppService.daemon 安装并按需唤醒。
                • NSXPCConnection 强类型白名单协议（setDNS / flushDNS / toggleLaunchDaemon / killProcess 等），不提供通用 runShell。
                • 助手校验调用方 audit_token、代码签名、Team ID 与 CDHash；服务端二次校验参数（路径白名单、O_NOFOLLOW、端口范围、PID 身份、信号白名单）。
                • Hardened Runtime + Developer ID 公证与 stapler staple。

                过渡态（本机当前）
                • 未安装特权助手：系统级操作调用 macOS 系统授权对话框（Touch ID / 管理员密码），每次认证、不缓存。
                • 需要管理员动作以参数数组 + 单引号转义经白名单工具执行，不拼接交互式 Shell。
                • 取消授权即视为未发生：不写系统配置、不写快照、审计记为「用户取消」。
                • 无论目标态还是过渡态：不在应用内收集或记录管理员密码；不后台静默重试提权；不提供通用命令输入框。
                """)
            }
        }
    }

    private var privilegeModelCard: some View {
        let isAdmin = store.permissions.isAdminUser
        return permissionCard(icon: isAdmin ? "person.badge.key" : "person", title: "当前账户", statusText: isAdmin ? "管理员账户" : "标准账户", statusKind: isAdmin ? .success : .neutral, statusSymbol: isAdmin ? "checkmark.circle.fill" : "person.fill",
                              purpose: "只读默认可用；用户级写入需应用内预确认；系统级写入调用系统授权对话框（每次认证）；禁止项（PID 0/1、kernel_task、WindowServer 等）不提供入口。",
                              note: "标准账户下只读与用户级写入完整可用；系统级操作仍会弹出管理员认证，不静默失败。") {
            HStack(spacing: 4) {
                SBStatusBadge(text: "只读", kind: .neutral, compact: true)
                SBStatusBadge(text: "用户写入", kind: .info, compact: true)
                SBStatusBadge(text: "系统授权", kind: .warning, compact: true)
                SBStatusBadge(text: "禁止项", kind: .danger, compact: true)
            }
            Spacer(minLength: 0)
        }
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
                         help: "预览脱敏 Markdown，可复制保存") {
                    preview = SBPreviewPayload(title: "导出审计日志（脱敏 Markdown）", subtitle: "\(store.auditEntries.count) 条 · 不含密码 / 凭据 / 环境变量明文", systemImage: "doc.text", text: store.exportAuditLog())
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
            auditTable
            Text("审计日志保存在 ~/Library/Application Support/SysBox/audit-log.jsonl（追加写入，最多 500 条，脱敏）；绝不记录管理员密码、代理密码、环境变量明文或完整敏感命令行。纯只读读取不记录。")
                .font(SBFont.caption).foregroundStyle(SBColor.text.tertiary).fixedSize(horizontal: false, vertical: true)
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
                Text("回滚").frame(width: 84, alignment: .leading)
                Text("授权方式").frame(width: 100, alignment: .leading)
            }
            .font(SBFont.captionMedium)
            .foregroundStyle(SBColor.text.secondary)
            .padding(.horizontal, SBSpace.s3)
            .frame(height: 28)
            Rectangle().fill(SBColor.border.strong).frame(height: 1)
            if filtered.isEmpty {
                if store.auditEntries.isEmpty {
                    SBEmptyState(kind: .noData, title: "还没有操作记录",
                                 message: "所有写操作（代理、DNS、启动项、进程信号、快捷动作）都会留痕在本机；纯只读不记录。",
                                 maxMessageWidth: 380)
                } else {
                    SBEmptyState(kind: .noResults, title: "没有符合条件的审计记录",
                                 message: "当前筛选：\(moduleFilter) · \(resultFilter)\(searchText.isEmpty ? "" : " · 「\(searchText)」")。试着清除筛选。",
                                 primaryTitle: "清除筛选", primaryImage: "xmark.circle",
                                 primaryAction: { moduleFilter = "全部模块"; resultFilter = "全部结果"; searchText = "" },
                                 maxMessageWidth: 380)
                }
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(Array(filtered.enumerated()), id: \.element.id) { index, entry in
                        auditRow(entry)
                        if index < filtered.count - 1 {
                            Rectangle().fill(SBColor.border.hairline).frame(height: 1).padding(.leading, SBSpace.s3)
                        }
                    }
                }
            }
        }
        .background(SBColor.bg.surface)
        .clipShape(RoundedRectangle(cornerRadius: SBRadius.lg, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: SBRadius.lg, style: .continuous).strokeBorder(SBColor.border.hairline, lineWidth: 1))
        .sbShadow(SBShadow.l1(colorScheme))
    }

    private func auditRow(_ entry: AuditEntry) -> some View {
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
                .help(entry.target)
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
                if entry.rollbackState == .rollbackAvailable, let snapshot = snapshot(for: entry) {
                    SBButton(title: "回滚", systemImage: "arrow.uturn.backward", kind: .ghost, size: .small,
                             help: "回滚这条操作写入前的代理快照（需管理员授权）") {
                        askRollback(snapshot)
                    }
                } else if entry.rollbackState == .rollbackAvailable {
                    Label("可回滚", systemImage: "arrow.uturn.backward")
                        .font(SBFont.caption)
                        .foregroundStyle(SBColor.status.info.text)
                        .lineLimit(1)
                        .help("快照已出栈或不属于本机代理快照，仅保留状态记录")
                } else {
                    Text(entry.rollbackState.displayName)
                        .font(SBFont.caption)
                        .foregroundStyle(entry.rollbackState == .rollbackAvailable ? SBColor.status.info.text : SBColor.text.tertiary)
                        .lineLimit(1)
                }
            }
            .frame(width: 84, alignment: .leading)
            Text(entry.authorizationMethod.displayName)
                .font(SBFont.caption).foregroundStyle(SBColor.text.tertiary).lineLimit(1)
                .frame(width: 100, alignment: .leading)
        }
        .padding(.horizontal, SBSpace.s3)
        .frame(height: 36)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(SBFormat.dateTime(entry.timestamp))，\(sbDisplayModule(entry.module))，\(entry.action)，目标 \(entry.target)，结果 \(entry.result.displayName)，回滚 \(entry.rollbackState.displayName)，授权方式 \(entry.authorizationMethod.displayName)")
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
}

extension AuditResult {
    static var allCasesForFilter: [AuditResult] {
        [.success, .failure, .partial, .cancelled, .rolledBack, .degraded]
    }
}
