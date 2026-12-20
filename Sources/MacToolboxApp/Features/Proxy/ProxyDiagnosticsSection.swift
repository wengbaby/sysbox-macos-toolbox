// ProxyDiagnosticsSection.swift — 代理只读概览：生效摘要 / 端口预检 / 快照回滚（AU-19b：从 ProxyView.swift 按职责拆出）
// 行为与视觉零变化：仅移动实现，方法体、文案与布局未改；存储状态仍由 ProxyView 持有。

import SwiftUI
import AppKit
import MacToolboxCore

extension ProxyView {

    // MARK: - 生效摘要

    var summaryCard: some View {
        let serviceNames = enabledServices.map(\.name)
        let title: String
        if serviceNames.isEmpty {
            title = "未检测到已启用的网络服务"
        } else if let route = store.defaultRoute?.interfaceName {
            title = "\(serviceNames.count) 个服务已启用 · 默认路由 \(route)"
        } else {
            title = "\(serviceNames.count) 个服务已启用"
        }
        return SBCard(overline: "当前生效", title: title, padding: SBSpace.s5, spacing: SBSpace.s3) {
            if !store.proxyLoaded {
                HStack(spacing: SBSpace.s2) {
                    SBSkeletonBlock(height: 22, width: 120)
                    SBSkeletonBlock(height: 22, width: 120)
                    SBSkeletonBlock(height: 22, width: 100)
                }
            } else {
                HStack(spacing: SBSpace.s2) {
                    protocolChip("HTTP", enabled: currentConfig.http.enabled, value: currentConfig.http.enabled ? "\(currentConfig.http.host):\(currentConfig.http.port)" : "未启用")
                    protocolChip("HTTPS", enabled: currentConfig.https.enabled, value: currentConfig.https.enabled ? "\(currentConfig.https.host):\(currentConfig.https.port)" : "未启用")
                    protocolChip("SOCKS", enabled: currentConfig.socks.enabled, value: currentConfig.socks.enabled ? "\(currentConfig.socks.host):\(currentConfig.socks.port)" : "未启用")
                    protocolChip("PAC", enabled: currentConfig.pacEnabled, value: currentConfig.pacEnabled ? currentConfig.pacURL : "未启用")
                    protocolChip("忽略列表", enabled: !currentConfig.bypassDomains.isEmpty, value: "\(currentConfig.bypassDomains.count) 项")
                    Spacer(minLength: 0)
                }
                Text(summaryFootnote)
                    .font(SBFont.caption)
                    .foregroundStyle(SBColor.text.tertiary)
                HStack(spacing: SBSpace.s2) {
                    SBButton(title: "从当前配置存为方案", systemImage: "plus.square.on.square", kind: .secondary, size: .small,
                             isEnabled: !currentConfig.isDirect,
                             help: currentConfig.isDirect ? "当前为直连，没有可保存的代理配置" : "把当前系统代理配置载入编辑区，确认后保存为命名方案") {
                        captureCurrentConfig()
                    }
                    if !currentConfig.isDirect {
                        SBButton(title: "停用代理", systemImage: "power", kind: .ghost, size: .small,
                                 help: "把所有已启用网络服务恢复为直连（需管理员授权，可回滚）") {
                            askDisableProxy()
                        }
                    }
                    Spacer(minLength: 0)
                }
            }
        }
    }

    var summaryFootnote: String {
        if let profile = activeProfile {
            return "当前配置匹配方案「\(profile.name)」· 生效范围：\(enabledServices.map(\.name).joined(separator: "、"))"
        }
        return currentConfig.isDirect
            ? "直连（未启用任何代理协议）· 生效服务：\(enabledServices.map(\.name).joined(separator: "、"))"
            : "当前配置未匹配任何命名方案（可能是外部写入或手动编辑）· 生效服务：\(enabledServices.map(\.name).joined(separator: "、"))"
    }

    func protocolChip(_ name: String, enabled: Bool, value: String) -> some View {
        HStack(spacing: 6) {
            Circle()
                .fill(enabled ? SBColor.accent.fill : Color.clear)
                .overlay(Circle().strokeBorder(enabled ? SBColor.accent.fill : SBColor.border.control, lineWidth: 1.2))
                .frame(width: 7, height: 7)
            Text(name).font(SBFont.captionMedium).foregroundStyle(enabled ? SBColor.text.primary : SBColor.text.secondary)
            Text(value)
                .font(SBFont.monoS)
                .foregroundStyle(enabled ? SBColor.text.primary : SBColor.text.tertiary)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .padding(.horizontal, SBSpace.s2_5)
        .frame(height: 28)
        .background(SBColor.bg.sunken, in: RoundedRectangle(cornerRadius: SBRadius.md, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: SBRadius.md, style: .continuous).strokeBorder(SBColor.border.hairline, lineWidth: 1))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(name)：\(enabled ? value : "未启用")")
    }

    @ViewBuilder var probeLine: some View {
        if probing {
            HStack(spacing: 6) {
                ProgressView().controlSize(.mini)
                Text("端口预检中…（超时 300 ms）").font(SBFont.caption).foregroundStyle(SBColor.text.tertiary)
            }
        } else if let probe = probeResult {
            let portText = probeTarget().map { ":\($0.port)" } ?? ""
            HStack(spacing: 6) {
                Image(systemName: probe.isReachable ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                Text(probe.isReachable ? "端口 \(portText) \(probe.summary)" : "端口 \(portText) \(probe.summary) · 仍可保存并稍后启用")
                Spacer(minLength: 0)
            }
            .font(SBFont.caption)
            .foregroundStyle(probe.isReachable ? SBColor.status.success.text : SBColor.status.warning.text)
        }
    }

    // MARK: - 端口预检

    func probeTarget() -> (host: String, port: Int)? {
        if draft.http.enabled { return (draft.http.host, draft.http.port) }
        if draft.socks.enabled { return (draft.socks.host, draft.socks.port) }
        if draft.https.enabled {
            if httpsSameAsHttp { return (draft.http.host, draft.http.port) }
            return (draft.https.host, draft.https.port)
        }
        return nil
    }

    func scheduleProbe() {
        probeTask?.cancel()
        guard let target = probeTarget(), InputValidator.isValidHost(target.host), InputValidator.isValidPort(target.port) else {
            probeResult = nil
            probing = false
            return
        }
        let host = target.host, port = target.port
        probeResult = nil
        probing = true
        probeTask = Task {
            try? await Task.sleep(for: .milliseconds(320))
            guard !Task.isCancelled else { return }
            let result = await SBPortProbe.probe(host: host, port: port)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                probeResult = result
                probing = false
            }
        }
    }
    // MARK: - 快照与回滚

    var snapshotsCard: some View {
        SBCard(overline: "快照与回滚", title: "修改前自动留档 · 回读校验", padding: SBSpace.s5, spacing: SBSpace.s3) {
            HStack {
                Text("共 \(store.proxySnapshots.count) 个快照 · 每次切换或编辑自动入栈")
                    .font(SBFont.caption)
                    .foregroundStyle(SBColor.text.tertiary)
                Spacer()
                SBButton(title: "恢复上一快照", systemImage: "arrow.uturn.backward", kind: .secondary, size: .small,
                         isEnabled: !store.proxySnapshots.isEmpty,
                         help: store.proxySnapshots.isEmpty ? "还没有可回滚的快照" : "回滚最近一次代理修改，成功后该快照出栈") {
                    askRollbackLast()
                }
            }
            if sortedSnapshots.isEmpty {
                Text("暂无快照。首次切换或编辑后将自动保存修改前状态。")
                    .font(SBFont.callout)
                    .foregroundStyle(SBColor.text.tertiary)
                    .padding(.vertical, SBSpace.s2)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(sortedSnapshots.prefix(12).enumerated()), id: \.element.id) { index, snapshot in
                        snapshotRow(snapshot)
                        if index < min(12, sortedSnapshots.count) - 1 {
                            SBDivider()
                        }
                    }
                }
            }
        }
    }

    func snapshotRow(_ snapshot: ProxySnapshot) -> some View {
        let rolled = rolledBackIDs.contains(snapshot.id)
        return HStack(spacing: SBSpace.s3) {
            Text(SBFormat.time(snapshot.createdAt))
                .font(SBFont.monoS)
                .foregroundStyle(SBColor.text.tertiary)
                .frame(width: 60, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(snapshot.reason)
                    .font(SBFont.body)
                    .foregroundStyle(SBColor.text.primary)
                    .lineLimit(1)
                Text("\(snapshot.services.joined(separator: "、")) · \(snapshot.summary)")
                    .font(SBFont.caption)
                    .foregroundStyle(SBColor.text.tertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: SBSpace.s2)
            if rolled {
                SBStatusBadge(text: "已回滚", kind: .info, systemImage: "checkmark.circle.fill", compact: true)
            } else {
                SBButton(title: "回滚到此", systemImage: "arrow.uturn.backward", kind: .secondary, size: .small,
                         help: "恢复该快照中的服务代理配置并回读校验") {
                    askRollback(snapshot)
                }
            }
        }
        .frame(minHeight: 42)
    }

    func snapshotImpacts(_ snapshot: ProxySnapshot) -> [SBImpactItem] {
        var partLines: [String] = []
        for (service, config) in snapshot.configurations.sorted(by: { $0.key < $1.key }) {
            partLines.append("\(service)：\(configSummaryLine(config))")
        }
        return [
            SBImpactItem(label: "快照时间", value: SBFormat.dateTime(snapshot.createdAt)),
            SBImpactItem(label: "快照原因", value: snapshot.reason),
            SBImpactItem(label: "涉及服务", value: snapshot.services.joined(separator: "、")),
            SBImpactItem(label: "恢复内容", value: partLines.isEmpty ? snapshot.summary : partLines.joined(separator: "；")),
            SBImpactItem(label: "可逆性", value: "回滚前同样会自动保存当前快照；失败时保留原配置")
        ]
    }

    func askRollback(_ snapshot: ProxySnapshot) {
        confirm = SBConfirmRequest(
            kind: .warning,
            systemImage: "arrow.uturn.backward",
            title: "回滚到快照「\(snapshot.reason)」？",
            message: "将把快照中记录的代理配置（含关闭态与空值）写回对应网络服务，并回读校验。",
            impacts: snapshotImpacts(snapshot),
            requiresAdmin: true,
            confirmTitle: "授权并回滚",
            onConfirm: { [store] in
                let result = await store.rollbackToSnapshot(snapshot, confirmed: true)
                if result.success {
                    await MainActor.run { _ = rolledBackIDs.insert(snapshot.id) }
                    return nil
                }
                if result.message.contains("取消") { return nil }
                return result.message
            })
    }

    func askRollbackLast() {
        guard let last = store.proxySnapshots.last else { return }
        confirm = SBConfirmRequest(
            kind: .warning,
            systemImage: "arrow.uturn.backward",
            title: "恢复上一快照？",
            message: "将回滚最近一次代理修改（\(last.reason)），成功后该快照会从回滚栈移出。",
            impacts: snapshotImpacts(last),
            requiresAdmin: true,
            confirmTitle: "授权并恢复",
            onConfirm: { [store] in
                let result = await store.rollbackLastProxyChange(confirmed: true)
                if result.success {
                    await MainActor.run { _ = rolledBackIDs.insert(last.id) }
                    return nil
                }
                if result.message.contains("取消") { return nil }
                return result.message
            })
    }
}
