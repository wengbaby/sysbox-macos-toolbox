// SBAppIcon.swift — 18×18 应用图标（PRD v0.7 §3.7）
//
// 约束：
// ① 按 `.app` 包路径缓存，同一个包只读一次盘；翻页 / 滚动命中缓存不再碰磁盘。
// ② 读盘与解码都在后台（包内 `.icns` 优先，取不到再问 LaunchServices），主线程只接收 Data 建 NSImage。
// ③ 没有 `.app` 的守护进程 / 无图标包回退 SF Symbol，绝不出现空白占位。

import SwiftUI
import AppKit

@MainActor
final class SBAppIconStore {
    static let shared = SBAppIconStore()

    /// 缓存上限（R8.3 LRU ≤512）：只保留最近用过的 512 个 bundle，翻页不会把内存顶起来。
    private let capacity = 512
    private var cache: [String: NSImage] = [:]
    /// 最近使用顺序：末尾为最新，超出容量从头部淘汰。
    private var order: [String] = []
    /// 取不到图标的包：只记一次，避免每次翻页重复读盘。
    private var missing: Set<String> = []

    func icon(for bundlePath: String?) async -> NSImage? {
        guard let bundlePath, !bundlePath.isEmpty else { return nil }
        if let hit = cache[bundlePath] {
            touch(bundlePath)
            return hit
        }
        if missing.contains(bundlePath) { return nil }
        guard let data = await Self.iconData(bundlePath), let image = NSImage(data: data) else {
            missing.insert(bundlePath)
            return nil
        }
        cache[bundlePath] = image
        touch(bundlePath)
        while order.count > capacity, let evicted = order.first {
            order.removeFirst()
            cache[evicted] = nil
        }
        return image
    }

    private func touch(_ bundlePath: String) {
        if let index = order.firstIndex(of: bundlePath) { order.remove(at: index) }
        order.append(bundlePath)
    }

    /// 后台取图标字节：先读包内 `.icns`（纯文件 I/O），再回退 LaunchServices（Assets.car 类应用）。
    /// 统一返回 Data，避免把 NSImage 跨线程传。
    nonisolated private static func iconData(_ bundlePath: String) async -> Data? {
        await Task.detached(priority: .utility) { () -> Data? in
            if let data = icnsData(bundlePath) { return data }
            // shortcut: Assets.car 图标只能经 LaunchServices 取；单次后台调用，命中后走缓存
            let image = NSWorkspace.shared.icon(forFile: bundlePath)
            image.size = NSSize(width: 64, height: 64)
            return image.tiffRepresentation
        }.value
    }

    nonisolated private static func icnsData(_ bundlePath: String) -> Data? {
        guard let bundle = Bundle(path: bundlePath) else { return nil }
        var names: [String] = []
        if let icon = bundle.infoDictionary?["CFBundleIconFile"] as? String, !icon.isEmpty {
            names.append(icon.hasSuffix(".icns") ? String(icon.dropLast(5)) : icon)
        }
        if let named = bundle.infoDictionary?["CFBundleIconName"] as? String, !named.isEmpty {
            names.append(named)
        }
        names.append(contentsOf: ["AppIcon", "app", "icon"])
        for name in names {
            if let url = bundle.url(forResource: name, withExtension: "icns"),
               let data = try? Data(contentsOf: url) {
                return data
            }
        }
        return nil
    }
}

/// 从可执行路径取最外层 `.app` 包路径（与核心层 `LaunchItemNaming.appBundleName` 同口径）。
func sbAppBundlePath(in path: String?) -> String? {
    guard let path, !path.isEmpty else { return nil }
    if let range = path.range(of: ".app/") {
        return String(path[path.startIndex..<range.lowerBound]) + ".app"
    }
    return path.hasSuffix(".app") ? path : nil
}

/// 应用图标：命中缓存即时显示，未命中先显示 SF Symbol，后台读完自动替换。
struct SBAppIcon: View {
    var bundlePath: String?
    var symbol: String = "app.fill"
    var size: CGFloat = 18

    @State private var image: NSImage?

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: size, height: size)
            } else {
                Image(systemName: symbol)
                    .font(.system(size: size * 0.62, weight: .medium))
                    .foregroundStyle(SBColor.text.secondary)
                    .frame(width: size, height: size)
            }
        }
        .accessibilityHidden(true)
        .task(id: bundlePath) {
            image = await SBAppIconStore.shared.icon(for: bundlePath)
        }
    }
}
