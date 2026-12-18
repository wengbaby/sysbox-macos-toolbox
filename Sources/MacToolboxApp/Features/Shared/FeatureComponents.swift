// FeatureComponents.swift — 页面共用小组件（键值行 / 分区标题 / 页面滚动容器 / 进程类型图标）

import SwiftUI
import AppKit
import MacToolboxCore

/// 页面滚动容器：content 区统一内边距（左右 24 / 上 20 / 下 24）。
struct SBPageScroll<Content: View>: View {
    var spacing: CGFloat = SBSpace.s4
    @ViewBuilder var content: () -> Content
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: spacing) {
                content()
            }
            .padding(.horizontal, SBSpace.s6)
            .padding(.top, SBSpace.s5)
            .padding(.bottom, SBSpace.s6)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(SBColor.bg.canvas)
    }
}

/// 键值行：标签（11 pt tertiary，固定宽）+ 值（mono 12 pt primary，可选中）。
struct SBKVRow: View {
    let label: String
    let value: String
    var labelWidth: CGFloat = 84
    var mono: Bool = true
    var valueColor: Color = SBColor.text.primary
    var selectable: Bool = true

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: SBSpace.s2) {
            Text(label)
                .font(SBFont.caption)
                .foregroundStyle(SBColor.text.tertiary)
                .frame(width: labelWidth, alignment: .leading)
                .lineLimit(1)
            Text(value.isEmpty ? "—" : value)
                .font(mono ? SBFont.monoM : SBFont.body)
                .foregroundStyle(valueColor)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
                .lineLimit(selectable ? nil : 1)
            Spacer(minLength: 0)
        }
    }
}

/// 卡片内的小分区标题（Overline + 可选计数）。
struct SBSubHeading: View {
    let text: String
    var trailing: String? = nil
    var body: some View {
        HStack(spacing: SBSpace.s2) {
            Text(text)
                .font(SBFont.overline)
                .textCase(.uppercase)
                .tracking(0.8)
                .foregroundStyle(SBColor.text.tertiary)
            if let trailing {
                Text(trailing).font(SBFont.caption).foregroundStyle(SBColor.text.tertiary)
            }
            Spacer(minLength: 0)
        }
    }
}

/// 复制到剪贴板并返回是否成功（Toast 由调用方决定是否显示）。
@MainActor
func sbCopyToPasteboard(_ text: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
}

/// 进程类型符号（按名称粗分类，仅视觉辅助；不承载状态语义）。
func sbProcessSymbol(for name: String) -> String {
    let n = name.lowercased()
    if n.hasPrefix("kernel") || n.hasPrefix("launchd") || n.contains("daemon") || n.hasPrefix("mds") || n.hasPrefix("WindowServer".lowercased()) && n == "windowserver" {
        return "gearshape"
    }
    if n.contains("terminal") || n.contains("iterm") || n.contains("zsh") || n.contains("bash") || n.contains("ssh") {
        return "terminal"
    }
    if n.contains("finder") { return "face.smiling" }
    return "app"
}

/// 把开关类调用收口成异步 Task，避免在视图 body 内直接写 async。
@MainActor
func sbRun(_ action: @escaping @MainActor () async -> Void) {
    Task { await action() }
}

/// 只读预览 Sheet 的数据载荷（导出 / 差异 / 日志末尾）。
struct SBPreviewPayload: Identifiable {
    let id = UUID()
    var title: String
    var subtitle: String? = nil
    var systemImage: String = "doc.text"
    var text: String
}

/// 读取文本文件末尾约 maxBytes 字节（最多 200 行），用于日志预览；失败返回 nil。
func sbReadLogTail(path: String, maxBytes: Int = 64 * 1024, maxLines: Int = 200) -> String? {
    guard let handle = FileHandle(forReadingAtPath: path) else { return nil }
    defer { try? handle.close() }
    let size = (try? handle.seekToEnd()) ?? 0
    let start = size > UInt64(maxBytes) ? size - UInt64(maxBytes) : 0
    try? handle.seek(toOffset: start)
    let data = (try? handle.readToEnd()) ?? Data()
    guard var text = String(data: data, encoding: .utf8) else { return nil }
    if start > 0, let firstBreak = text.firstIndex(of: "\n") {
        text = String(text[text.index(after: firstBreak)...])
    }
    let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
    return lines.suffix(maxLines).joined(separator: "\n")
}

/// 读取 plist 文件文本（用于导出备份 / 预览）；非文本返回 nil。
func sbReadTextFile(path: String, maxBytes: Int = 512 * 1024) -> String? {
    guard let attrs = try? FileManager.default.attributesOfItem(atPath: path),
          let size = attrs[.size] as? NSNumber, size.intValue <= maxBytes else { return nil }
    return try? String(contentsOfFile: path, encoding: .utf8)
}
