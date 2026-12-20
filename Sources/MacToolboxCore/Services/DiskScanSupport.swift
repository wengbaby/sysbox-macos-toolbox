import Foundation

/// 磁盘扫描的取消桥接与跳过计数（Core 单一实现，`SBDiskScanner` 直接复用）。
///
/// 为什么需要它：扫描体跑在 `Task.detached` 里，不继承外层 `scanTask` 的取消信号；
/// 取消与 `errorHandler`/`resourceValues` 两处跳过计数必须由同一个加锁对象在两处共享，
/// 否则取消不可见（AU-05.1/04）、跳过数永远为 0 且两处口径不一致（AU-05.5/06）。
///
/// 用法（UI 侧）：
/// ```swift
/// let control = DiskScanControl()
/// await withTaskCancellationHandler(operation: {
///     await Task.detached { enumerate(control: control) }.value
/// }, onCancel: { control.cancel() })
/// // enumerator 的 errorHandler 与 resourceValues 抛错处都调用 control.noteSkipped()
/// // 遍历每个条目之前检查 control.isCancelled 并立即 break
/// // 结果里带 control.skipped（计的是「跳过的不可读条目」，UI 文案须写「条目」而非「目录」）
/// ```
public final class DiskScanControl: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false
    private var skippedCount = 0

    public init() {}

    public var isCancelled: Bool {
        lock.lock(); defer { lock.unlock() }
        return cancelled
    }

    /// 只置位、永不清零（重复调用幂等）；已在进行的计数不受影响。
    public func cancel() {
        lock.lock(); cancelled = true; lock.unlock()
    }

    /// 计一个被跳过的不可读条目（目录或文件，口径统一为「条目」）。
    public func noteSkipped() {
        lock.lock(); skippedCount += 1; lock.unlock()
    }

    public var skipped: Int {
        lock.lock(); defer { lock.unlock() }
        return skippedCount
    }
}

/// 传感器读数的统一格式化（电池页与传感器页共用，避免两套实现漂移 → AU-08.4/05）。
public enum SensorFormatting {
    /// 摄氏度 → 设置单位文案：1 位小数 + 空格单位；不可用（`nil`）保持「—」，不显示 `0.0`。
    public static func temperatureText(_ celsius: Double?, unit: TemperatureUnit) -> String {
        guard let celsius else { return "—" }
        switch unit {
        case .celsius: return String(format: "%.1f °C", celsius)
        case .fahrenheit: return String(format: "%.1f °F", celsius * 9 / 5 + 32)
        }
    }
}
