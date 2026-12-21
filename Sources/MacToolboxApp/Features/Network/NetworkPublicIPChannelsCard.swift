// NetworkPublicIPChannelsCard.swift — 网络 · 诊断 · 公网出口双通道（ND-03）。
//
// 单次点击并发查两条通道：`proxied` 跟随系统代理、`direct` 显式禁用代理（`connectionProxyDictionary = [:]`）。
// 两栏各自展示 IP / 来源 / 失败原因，底部给交叉结论（不同=确实走代理）。未点击时零网络请求。

import SwiftUI
import MacToolboxCore

struct NetworkPublicIPChannelsCard: View {
    @EnvironmentObject private var store: ToolboxStore

var body: some View {
    SBCard(overline: "公网出口 IP · 双通道对照（当前通道 / 直连）", padding: SBSpace.s5, spacing: SBSpace.s3) {
        HStack(alignment: .center, spacing: SBSpace.s3) {
            Text(store.publicIPChannels == nil
                 ? "尚未查询。两栏各查一次，出口不同即说明当前确实经代理 / VPN。"
                 : "上次查询 \(SBFormat.time(store.publicIPChannels?.queriedAt ?? Date()))")
                .font(SBFont.caption).foregroundStyle(SBColor.text.tertiary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: SBSpace.s2)
            SBButton(title: store.publicIPChannels == nil ? "查询两栏出口" : "重新查询",
                     systemImage: "globe", kind: .secondary, size: .small,
                     isLoading: isLoadingChannels, isEnabled: !isLoadingChannels) {
                sbRun { await store.queryPublicIPChannels() }
            }
            .accessibilityIdentifier("publicip-query-channels")
        }
        HStack(alignment: .top, spacing: SBSpace.s3) {
            channelColumn(title: "当前通道", subtitle: "跟随系统代理 / VPN",
                          state: store.publicIPChannels?.proxied ?? .idle,
                          identifier: "publicip-channel-proxied")
            channelColumn(title: "直连", subtitle: "显式禁用系统代理",
                          state: store.publicIPChannels?.direct ?? .idle,
                          identifier: "publicip-channel-direct")
        }
        if let verdict = channelsVerdict {
            SBInlineBanner(kind: verdict.kind, title: verdict.title, message: verdict.message)
        }
        Text("默认不自动查询：只有点击按钮才发起 HTTPS 请求。单栏按 api.ipify.org → icanhazip.com → ip.sb 依次降级，全部失败时如实写明逐源原因，不编造 IP。")
            .font(SBFont.caption).foregroundStyle(SBColor.text.tertiary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

private var isLoadingChannels: Bool {
    guard let channels = store.publicIPChannels else { return false }
    return channels.direct == .loading || channels.proxied == .loading
}

/// 单栏（当前通道 / 直连）：成功显示 IP + 来源 + 时间；失败显示原因，不吞掉。
private func channelColumn(title: String, subtitle: String, state: PublicIPState, identifier: String) -> some View {
    VStack(alignment: .leading, spacing: SBSpace.s2) {
        HStack(spacing: SBSpace.s2) {
            Text(title).font(SBFont.bodyMedium).foregroundStyle(SBColor.text.primary)
            SBStatusBadge(text: channelBadgeText(state), kind: channelBadgeKind(state), compact: true)
        }
        Text(subtitle).font(SBFont.caption).foregroundStyle(SBColor.text.tertiary)
        switch state {
        case .idle:
            Text("尚未查询").font(SBFont.body).foregroundStyle(SBColor.text.secondary)
        case .loading:
            HStack(spacing: SBSpace.s2) {
                ProgressView().controlSize(.small)
                Text("查询中…").font(SBFont.caption).foregroundStyle(SBColor.text.secondary)
            }
        case .success(let ip, let provider, let queriedAt):
            // IPv6 全量最长 39 字符：960 窄栏（内容宽约 280pt）下必须整串可见，不能截断成「…」（IP 截断即无法核对）。
            // 按长度选字号（v6 用 monoS 刚好整串放得下）；万一仍超宽则中间省略、保留首尾。
            Text(ip).font(ip.contains(":") ? SBFont.monoS : SBFont.monoM).monospacedDigit()
                .foregroundStyle(SBColor.text.primary)
                .textSelection(.enabled)
                .lineLimit(1).truncationMode(.middle)
            Text("来源 \(provider) · \(SBFormat.time(queriedAt))")
                .font(SBFont.caption).foregroundStyle(SBColor.text.tertiary)
        case .unavailable(let reason):
            Text("查询失败").font(SBFont.bodyMedium).foregroundStyle(SBColor.status.warning.text)
            Text(reason).font(SBFont.caption).foregroundStyle(SBColor.text.secondary)
                .fixedSize(horizontal: false, vertical: true).lineLimit(4)
        }
        Spacer(minLength: 0)
    }
    .frame(maxWidth: .infinity, minHeight: 92, alignment: .topLeading)
    .padding(SBSpace.s3)
    .background(SBColor.bg.sunken, in: RoundedRectangle(cornerRadius: SBRadius.md, style: .continuous))
    .overlay {
        RoundedRectangle(cornerRadius: SBRadius.md, style: .continuous)
            .strokeBorder(SBColor.border.hairline, lineWidth: 1)
    }
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier(identifier)
}

private func channelBadgeText(_ state: PublicIPState) -> String {
    switch state {
    case .idle: return "未查询"
    case .loading: return "查询中"
    case .success: return "已获取"
    case .unavailable: return "不可用"
    }
}

private func channelBadgeKind(_ state: PublicIPState) -> SBStatusKind {
    switch state {
    case .idle: return .neutral
    case .loading: return .info
    case .success: return .success
    case .unavailable: return .warning
    }
}

/// 两栏交叉结论：不同 → 确实走代理；相同 → 直连；单边失败 → 只给能判断的部分；两边失败 → 别猜。
private var channelsVerdict: (kind: SBStatusKind, title: String, message: String)? {
    guard let channels = store.publicIPChannels, !isLoadingChannels else { return nil }
    let direct = channels.direct
    let proxied = channels.proxied
    switch (direct, proxied) {
    case (.success(let directIP, _, _), .success(let proxiedIP, _, _)):
        if directIP == proxiedIP {
            return (.success, "两栏出口相同 · 当前为直连",
                    "直连与当前通道都返回 \(directIP)：代理 / VPN 未改变出口（或原本就是直连）。")
        }
        // 一栏 v4、一栏 v6 时字符串差异不一定代表走了代理（源站返回的地址族可能不同）：不得下"确实走代理"的结论。
        if InputValidator.isValidIPv6(directIP) != InputValidator.isValidIPv6(proxiedIP) {
            return (.info, "两栏出口不同（地址族不同）",
                    "当前通道 \(proxiedIP) ≠ 直连 \(directIP)，且两侧地址族不同：差异可能来自代理 / VPN，也可能仅来自解析到的地址族不同，请结合系统代理配置判断。")
        }
        return (.info, "两栏出口不同 · 当前经代理 / VPN",
                "当前通道 \(proxiedIP) ≠ 直连 \(directIP)：当前请求确实从代理 / VPN 出口出去。")
    case (.unavailable(let reason), .success(let proxiedIP, _, _)):
        return (.warning, "仅当前通道成功",
                "直连查询失败（\(InputValidator.sanitizeForLog(reason, maxLength: 160))）；当前通道出口 \(proxiedIP)，无法据此判断是否走代理。")
    case (.success(let directIP, _, _), .unavailable(let reason)):
        return (.warning, "仅直连成功",
                "当前通道查询失败（\(InputValidator.sanitizeForLog(reason, maxLength: 160))）；直连出口 \(directIP)，当前出口未知。")
    case (.unavailable, .unavailable):
        return (.danger, "两栏都失败",
                "两条通道都拿不到公网出口：可能外网不通，或主备源均不可用。逐栏原因见上。")
    default:
        return nil
    }
}
}
