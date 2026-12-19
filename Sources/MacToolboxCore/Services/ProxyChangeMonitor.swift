import Foundation
import SystemConfiguration

/// 监听 SystemConfiguration 代理状态变化（`State:/Network/Global/Proxies` 及每服务 Proxies）。
/// 仅监听不写入；回调在内部串行队列触发，调用方自行切换到主线程并做防抖。
public final class ProxyChangeMonitor: @unchecked Sendable {
    private let onChange: @Sendable () -> Void
    private let queue = DispatchQueue(label: "com.sysbox.proxy-monitor")
    /// 用于识别「当前是否已在监听队列上」，避免 stop() 里的排空等待自我死锁。
    private static let queueKey = DispatchSpecificKey<Void>()
    private let lock = NSLock()
    private var store: SCDynamicStore?
    private var stopped = false

    public init(onChange: @escaping @Sendable () -> Void) {
        self.onChange = onChange
        queue.setSpecific(key: Self.queueKey, value: ())
    }

    public func start() {
        lock.lock()
        defer { lock.unlock() }
        guard store == nil, !stopped else { return }
        var context = SCDynamicStoreContext(
            version: 0,
            info: Unmanaged.passUnretained(self).toOpaque(),
            retain: nil,
            release: nil,
            copyDescription: nil
        )
        let callback: SCDynamicStoreCallBack = { _, _, context in
            guard let context else { return }
            let monitor = Unmanaged<ProxyChangeMonitor>.fromOpaque(context).takeUnretainedValue()
            monitor.fire()
        }
        guard let created = SCDynamicStoreCreate(kCFAllocatorDefault, "com.sysbox.proxy-monitor" as CFString, callback, &context) else {
            return
        }
        let keys = ["State:/Network/Global/Proxies"] as CFArray
        let patterns = ["State:/Network/Service/.*/Proxies"] as CFArray
        _ = SCDynamicStoreSetNotificationKeys(created, keys, patterns)
        _ = SCDynamicStoreSetDispatchQueue(created, queue)
        store = created
    }

    public func stop() {
        lock.lock()
        let existing = store
        store = nil
        stopped = true
        lock.unlock()
        guard let existing else { return }
        _ = SCDynamicStoreSetDispatchQueue(existing, nil)
        // 排空已入队的回调：不这样做，deinit 之后仍可能有回调在串行队列上
        // 执行 `Unmanaged.takeUnretainedValue()`，形成 use-after-free。
        if DispatchQueue.getSpecific(key: Self.queueKey) == nil {
            queue.sync {}
        }
    }

    private func fire() {
        lock.lock()
        let isStopped = stopped
        lock.unlock()
        guard !isStopped else { return }
        onChange()
    }

    deinit {
        stop()
    }
}
