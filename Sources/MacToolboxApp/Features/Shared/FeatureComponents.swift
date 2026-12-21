// FeatureComponents.swift — 页面共用小组件（键值行 / 分区标题 / 页面滚动容器 / 进程类型图标）

import SwiftUI
import AppKit
import MacToolboxCore
import Darwin

/// 页面滚动容器：content 区统一内边距（左右 24 / 上 20 / 下 24）。
struct SBPageScroll<Content: View>: View {
    var spacing: CGFloat = SBSpace.s4
    /// 可选锚点请求：置为非 nil 时滚到同 `.id` 的目标（随后自动清空）。用于「推荐修复 / 快捷深链 → 修复段」。
    var scrollTarget: Binding<String?>? = nil
    @ViewBuilder var content: () -> Content

    var body: some View {
        if let scrollTarget {
            ScrollViewReader { proxy in
                scrollBody
                    .onChange(of: scrollTarget.wrappedValue) { _, target in
                        guard let target else { return }
                        Task { @MainActor in
                            // 分段切换后目标 id 要到下一帧才上屏：等一拍再滚，避免 scrollTo 落空。
                            try? await Task.sleep(nanoseconds: 60_000_000)
                            withAnimation(SBMotion.snappy) { proxy.scrollTo(target, anchor: .top) }
                            scrollTarget.wrappedValue = nil
                        }
                    }
            }
        } else {
            scrollBody
        }
    }

    private var scrollBody: some View {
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


/// 两卡同高、等宽自适应：宽窗两列拉伸，窄窗退化为单列；高度由自定义 Layout 统一为行内最大值。
struct SBEqualCardPair<L: View, R: View>: View {
    var minColumnWidth: CGFloat = 380
    @ViewBuilder var left: () -> L
    @ViewBuilder var right: () -> R

    var body: some View {
        SBEqualCardLayout(spacing: SBSpace.s4, minColumnWidth: minColumnWidth) {
            left().frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            right().frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
}

/// 两列等宽等高的最小 Layout：自定义 propose 高度，避免 HStack 只取各自理想高度。
struct SBEqualCardLayout: Layout {
    var spacing: CGFloat
    var minColumnWidth: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 0
        let columns = (width >= minColumnWidth * 2 + spacing) ? 2 : 1
        guard columns == 2, subviews.count >= 2 else {
            let heights = subviews.map { $0.sizeThatFits(ProposedViewSize(width: width, height: nil)).height }
            return CGSize(width: width, height: heights.reduce(0, +) + spacing * CGFloat(max(0, subviews.count - 1)))
        }
        let itemWidth = max(0, (width - spacing) / 2)
        let h = max(subviews[0].sizeThatFits(ProposedViewSize(width: itemWidth, height: nil)).height,
                    subviews[1].sizeThatFits(ProposedViewSize(width: itemWidth, height: nil)).height)
        return CGSize(width: width, height: h)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let width = bounds.width
        let columns = (width >= minColumnWidth * 2 + spacing) ? 2 : 1
        if columns == 1 {
            var y = bounds.minY
            for subview in subviews {
                let h = subview.sizeThatFits(ProposedViewSize(width: width, height: nil)).height
                subview.place(at: CGPoint(x: bounds.minX, y: y), anchor: .topLeading,
                              proposal: ProposedViewSize(width: width, height: h))
                y += h + spacing
            }
            return
        }
        let itemWidth = max(0, (width - spacing) / 2)
        let heights = subviews.map { $0.sizeThatFits(ProposedViewSize(width: itemWidth, height: nil)).height }
        let rowHeight = heights.max() ?? 0
        for (index, subview) in subviews.prefix(2).enumerated() {
            let x = bounds.minX + CGFloat(index) * (itemWidth + spacing)
            subview.place(at: CGPoint(x: x, y: bounds.minY), anchor: .topLeading,
                          proposal: ProposedViewSize(width: itemWidth, height: rowHeight))
        }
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

// MARK: - 可用宽度测量（macOS 14 没有容器查询，卡片列数按实测宽度切换）

private struct SBWidthPreferenceKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

extension View {
    /// 把自身可用宽度写回 binding；宽度不变时不会触发额外布局。
    func sbMeasureWidth(into width: Binding<CGFloat>) -> some View {
        background {
            GeometryReader { proxy in
                Color.clear.preference(key: SBWidthPreferenceKey.self, value: proxy.size.width)
            }
        }
        .onPreferenceChange(SBWidthPreferenceKey.self) { width.wrappedValue = $0 }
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
/// P2-2：无 `.app` 图标的行不再留白——shell `terminal`、`<defunct>` 告警三角、daemon/agent
/// `gearshape.2`、XPC/Helper `shippingbox`；`hasBundle == false`（非 `.app` 可执行）直接判 daemon，
/// 避免只看名字漏掉 `syslogd` / `cfprefsd` 这类守护进程。
func sbProcessSymbol(for name: String, hasBundle: Bool? = nil) -> String {
    let n = name.lowercased()
    if n.contains("defunct") || n.hasPrefix("<") { return "exclamationmark.triangle" }
    if n.contains("xpc") || n.contains("helper") || n.contains("agent") { return "shippingbox" }
    let bare = n.hasPrefix("-") ? String(n.dropFirst()) : n
    let shells: Set<String> = ["sh", "bash", "zsh", "fish", "tcsh", "ksh", "dash", "ssh", "sshd", "scp", "login", "sudo"]
    if shells.contains(bare) || n.contains("terminal") || n.contains("iterm") { return "terminal" }
    if n.hasPrefix("kernel") || n.hasPrefix("launchd") || n.hasPrefix("mds") || n == "windowserver" || n.contains("daemon") {
        return "gearshape.2"
    }
    if n.contains("finder") { return "face.smiling" }
    if hasBundle == false { return "gearshape.2" }
    return "app.fill"
}

/// 审计模块名去掉内部编号前缀（如「D1 启动项」→「启动项」），仅用于展示。
func sbDisplayModule(_ module: String) -> String {
    let trimmed = module.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let space = trimmed.firstIndex(of: " ") else { return trimmed }
    let head = trimmed[..<space]
    guard head.count >= 2, head.first == "D", head.dropFirst().allSatisfy(\.isNumber) else { return trimmed }
    return String(trimmed[trimmed.index(after: space)...])
}

/// 快捷动作展示名：界面统一使用 Finder（核心层标题使用「访达」，仅展示层改写）。
func sbQuickActionTitle(_ action: QuickActionKind) -> String {
    action == .toggleHiddenFiles ? "切换 Finder 隐藏文件显示" : action.title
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

// MARK: - 受控只读文件访问（Ponytail 审计 P1-2）
// 仅接受普通文件：O_NOFOLLOW 拒绝符号链接，fstat 校验 S_ISREG 拒绝 FIFO / 设备 / 目录；
// 真实大小以 fstat 为准（不再对软链自身大小放行），提供同步实现与后台 async 包装。

/// 以只读方式打开并校验普通文件；失败返回 nil（含软链、FIFO、设备、目录与无权限）。
private func sbOpenRegularFile(path: String) -> (fd: Int32, size: Int)? {
    let fd = path.withCString { open($0, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC) }
    guard fd >= 0 else { return nil }
    var info = stat()
    guard fstat(fd, &info) == 0,
          (info.st_mode & S_IFMT) == S_IFREG,
          info.st_size >= 0,
          info.st_size <= off_t(Int.max) else {
        close(fd)
        return nil
    }
    return (fd, Int(info.st_size))
}

private func sbReadAll(fd: Int32, expectedSize: Int) -> Data? {
    var data = Data()
    data.reserveCapacity(min(expectedSize, 256 * 1024))
    var buffer = [UInt8](repeating: 0, count: 64 * 1024)
    while data.count < expectedSize {
        let want = min(buffer.count, expectedSize - data.count)
        let readCount = buffer.withUnsafeMutableBytes { read(fd, $0.baseAddress, want) }
        if readCount > 0 {
            data.append(contentsOf: buffer[0..<readCount])
        } else if readCount == 0 {
            break
        } else if errno == EINTR {
            continue
        } else {
            return nil
        }
    }
    return data
}

/// 读取普通文本文件（默认上限 512 KB）；软链 / FIFO / 设备 / 目录与超限文件返回 nil。
func sbReadTextFile(path: String, maxBytes: Int = 512 * 1024) -> String? {
    guard let opened = sbOpenRegularFile(path: path), opened.size <= maxBytes else { return nil }
    defer { close(opened.fd) }
    guard let data = sbReadAll(fd: opened.fd, expectedSize: opened.size) else { return nil }
    return String(decoding: data, as: UTF8.self)
}

/// 读取文本文件末尾约 maxBytes 字节（最多 maxLines 行）；仅接受普通文件。
func sbReadLogTail(path: String, maxBytes: Int = 64 * 1024, maxLines: Int = 200) -> String? {
    guard let opened = sbOpenRegularFile(path: path), opened.size > 0 else { return nil }
    defer { close(opened.fd) }
    let length = min(opened.size, maxBytes)
    guard lseek(opened.fd, off_t(opened.size - length), SEEK_SET) >= 0 else { return nil }
    guard var text = sbReadAll(fd: opened.fd, expectedSize: length).map({ String(decoding: $0, as: UTF8.self) }) else { return nil }
    if length < opened.size, let firstBreak = text.firstIndex(of: "\n") {
        text = String(text[text.index(after: firstBreak)...])
    }
    let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
    return lines.suffix(maxLines).joined(separator: "\n")
}

/// 后台读取（避免在慢盘 / 异常路径上阻塞主线程）。
func sbReadTextFileAsync(path: String, maxBytes: Int = 512 * 1024) async -> String? {
    await Task.detached(priority: .userInitiated) {
        sbReadTextFile(path: path, maxBytes: maxBytes)
    }.value
}

/// 后台读取日志末尾（避免在慢盘 / 异常路径上阻塞主线程）。
func sbReadLogTailAsync(path: String, maxBytes: Int = 64 * 1024, maxLines: Int = 200) async -> String? {
    await Task.detached(priority: .userInitiated) {
        sbReadLogTail(path: path, maxBytes: maxBytes, maxLines: maxLines)
    }.value
}
