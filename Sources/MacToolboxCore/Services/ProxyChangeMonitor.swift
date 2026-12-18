import Foundation
import SystemConfiguration

/// 监听 SystemConfiguration 代理状态变化（`State:/Network/Global/Proxies` 及每服务 Proxies）。
/// 仅监听不写入；回调在内部串行队列触发，调用方自行切换到主线程并做防抖。
public final class ProxyChangeMonitor: @unchecked Sendable {
    private let onChange: @Sendable () -> Void
    private let queue = DispatchQueue(label: "com.sysbox.proxy-monitor")
    private let lock = NSLock()
    private var store: SCDynamicStore?

    public init(onChange: @escaping @Sendable () -> Void) {
        self.onChange = onChange
    }

    public func start() {
        lock.lock()
        defer { lock.unlock() }
        guard store == nil else { return }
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
        defer { lock.unlock() }
        if let store {
            _ = SCDynamicStoreSetDispatchQueue(store, nil)
        }
        store = nil
    }

    private func fire() {
        onChange()
    }

    deinit {
        if let store {
            _ = SCDynamicStoreSetDispatchQueue(store, nil)
        }
    }
}
