// SBAppIcon.swift — 18×18 应用图标（PRD v0.7 §3.7；v0.8 验收 P2-5 同步实现说明）
//
// 实现要点（与验收 C11 同口径：缓存键 = `bundlePath`，键空间本就有界）：
// ① 缓存键是 `.app` 包路径，键空间 ≈ 已安装 app 数，天然有界；同一包只读一次盘。
// ② 缓存的是「按像素尺寸降采样后的小图」：18 pt @4x = 72 px，512 个也不会顶起 footprint。
// ③ 读盘与解码都在后台（包内 `.icns` 优先，取不到再问 LaunchServices），主线程只接收 Data 建 NSImage。
// ④ 取不到图标的包写入负缓存，只查一次盘；超过容量上限按最近使用顺序淘汰。
// ⑤ 没有 `.app` 的守护进程 / 无图标包回退 SF Symbol，绝不出现空白占位。

import SwiftUI
import AppKit
import ImageIO

@MainActor
final class SBAppIconStore {
    static let shared = SBAppIconStore()

    /// 容量上限：只保留最近用过的 512 个包（键空间本就有界，这里再兜一道），翻页不会把内存顶起来。
    private let capacity = 512
    private var cache: [String: NSImage] = [:]
    /// 最近使用顺序：末尾为最新，超出容量从头部淘汰。
    private var order: [String] = []
    /// 负缓存：取不到图标的包只记一次，避免每次翻页重复读盘。
    private var missing: Set<String> = []
    /// 同一包的同时请求共用一次读取：列表一屏里同一个 .app 会出现几十次（审计 P1）。
    private var inFlight: [String: Task<NSImage?, Never>] = [:]

    /// 同步窥视缓存（NSTableView 单元格复用路径用）：命中即时返回，未命中返回 nil 并交给 `icon(for:)` 后台加载。
    func cachedIcon(for bundlePath: String?) -> NSImage? {
        guard let key = Self.canonicalBundlePath(bundlePath), let hit = cache[key] else { return nil }
        touch(key)
        return hit
    }

    func icon(for bundlePath: String?) async -> NSImage? {
        guard let bundlePath = Self.canonicalBundlePath(bundlePath) else { return nil }
        if let hit = cache[bundlePath] {
            touch(bundlePath)
            return hit
        }
        if missing.contains(bundlePath) { return nil }
        let task: Task<NSImage?, Never>
        if let existing = inFlight[bundlePath] {
            task = existing
        } else {
            task = Task { await Self.iconImage(bundlePath) }
            inFlight[bundlePath] = task
        }
        let image = await task.value
        inFlight[bundlePath] = nil
        guard let image else {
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

    /// 进程的可执行路径可能位于 .app 内（Contents/MacOS/...）；图标键必须是最近的 bundle 根。
    nonisolated static func canonicalBundlePath(_ raw: String?) -> String? {
        guard let raw, !raw.isEmpty else { return nil }
        let comps = URL(fileURLWithPath: raw).pathComponents
        guard let index = comps.lastIndex(where: {
            $0.hasSuffix(".app") || $0.hasSuffix(".appex") || $0.hasSuffix(".xpc")
        }) else { return nil }
        return NSString.path(withComponents: Array(comps[...index]))
    }

    private func touch(_ bundlePath: String) {
        if let index = order.firstIndex(of: bundlePath) { order.remove(at: index) }
        order.append(bundlePath)
    }

    /// 后台取图标：先读包内 `.icns`（纯文件 I/O），再回退 LaunchServices（Assets.car 类应用）。
    /// **解码与 NSImage 构造都在后台完成**：返回的位图已物化，主线程只做 `Image(nsImage:)` 绘制。
    /// 无论来源多大，都先缩成 72×72（18 pt @4x）：缓存的是小图，
    /// 否则 512 个全尺寸位图会让 footprint 涨到 GB 级（实测 10 页翻页 445 MB → 1.9 GB）。
    nonisolated private static func iconImage(_ bundlePath: String) async -> NSImage? {
        guard let bundlePath = canonicalBundlePath(bundlePath) else { return nil }
        // 纯文件 I/O + 解码留在后台：直接给 ImageIO 文件 URL，只解 72 px 缩略图。
        if let url = icnsURL(bundlePath),
           let cgImage = await Task.detached(priority: .utility, operation: { thumbnailCGImage(url: url) }).value {
            return NSImage(cgImage: cgImage, size: NSSize(width: 72, height: 72))
        }
        // Assets.car 类应用只能经 LaunchServices 取图：NSWorkspace 不是线程安全的，
        // 必须在主线程拿到 NSImage，再回后台做 72 px 降采样。
        // shortcut: Assets.car 图标无法离线解析，单次主线程取图 + 缓存兜底
        let fallback = await MainActor.run { NSWorkspace.shared.icon(forFile: bundlePath) }
        return await Task.detached(priority: .utility) { () -> NSImage? in
            guard let rep = rasterize(fallback, pixels: 72) else { return nil }
            let result = NSImage(size: NSSize(width: 72, height: 72))
            result.addRepresentation(rep)
            return result
        }.value
    }

    /// ImageIO 缩略图：按 URL 惰性解码并立即缓存位图（`ShouldCacheImmediately`），主线程不再解码。
    nonisolated private static func thumbnailCGImage(url: URL, maxPixel: Int = 72) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL,
                                                      [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
            kCGImageSourceShouldCacheImmediately: true
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    /// 无 `.icns` 时（Assets.car 类应用）：把 LaunchServices 图标直接画进 72×72 位图，
    /// 而不是先 `tiffRepresentation`（后者会物化全尺寸位图，翻页时造成 GB 级瞬时内存）。
    nonisolated private static func rasterize(_ image: NSImage, pixels: Int = 72) -> NSBitmapImageRep? {
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels),
                   from: .zero, operation: .copy, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()
        return rep
    }

    nonisolated private static func icnsURL(_ bundlePath: String) -> URL? {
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
            if let url = bundle.url(forResource: name, withExtension: "icns") { return url }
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
