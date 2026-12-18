import Foundation
import AppKit
import IOKit.pwr_mgt

/// 白名单快捷动作（QT-01 封闭集）。不提供任意命令输入执行器。
@MainActor
public final class QuickActionService: ObservableObject {
    private let executor: any SystemCommandExecuting
    private let network: NetworkInfoService

    @Published public private(set) var sleepInhibitState: SleepInhibitState = .inactive
    @Published public private(set) var hiddenFilesShown: Bool = false

    private var assertionID: IOPMAssertionID = 0
    private var expiryTask: Task<Void, Never>?

    public init(executor: any SystemCommandExecuting = SafeProcessRunner.shared, network: NetworkInfoService? = nil) {
        self.executor = executor
        self.network = network ?? NetworkInfoService(executor: executor)
    }

    public func refreshHiddenFilesState() async {
        guard let result = try? await executor.run(.defaults, ["read", "com.apple.finder", "AppleShowAllFiles"], timeout: 5), result.succeeded else {
            return
        }
        let value = result.stdout.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        hiddenFilesShown = (value == "1" || value == "true" || value == "yes")
    }

    public func perform(_ action: QuickActionKind, sleepInhibitMinutes: Int = 60) async -> ActionResult {
        switch action {
        case .flushDNSCache:
            do {
                try await network.flushDNSCache()
                return .ok("DNS 缓存已刷新", detail: "已执行 dscacheutil -flushcache 与 mDNSResponder HUP（经管理员授权）。")
            } catch {
                return .failure(error.localizedDescription)
            }
        case .restartFinder:
            return await restartProcess(named: "Finder", display: "Finder")
        case .restartDock:
            return await restartProcess(named: "Dock", display: "Dock")
        case .restartSystemUIServer:
            return await restartProcess(named: "SystemUIServer", display: "SystemUIServer")
        case .toggleHiddenFiles:
            return await toggleHiddenFiles()
        case .toggleSleepInhibit:
            return toggleSleepInhibit(minutes: sleepInhibitMinutes)
        case .flushQuickLookCache:
            return await flushQuickLookCache()
        case .openLaunchAgentsFolder:
            return openDirectory(NSHomeDirectory() + "/Library/LaunchAgents", createIfNeeded: true)
        case .openLaunchDaemonsFolder:
            return openDirectory("/Library/LaunchDaemons", createIfNeeded: false)
        case .openHostsFile:
            return openExistingPath("/etc/hosts")
        case .openNetworkSettings:
            guard let url = SystemSettingsPane.network.url else { return .failure("无法构造系统设置链接") }
            NSWorkspace.shared.open(url)
            return .ok("已打开系统设置 → 网络")
        case .showMemoryPressure:
            return .ok("内存压力为只读信息，请在工具页查看最新采样")
        }
    }

    private func restartProcess(named name: String, display: String) async -> ActionResult {
        do {
            let result = try await executor.run(.killall, [name], timeout: 8)
            if result.succeeded {
                return .ok("已请求重启 \(display)", detail: "窗口或菜单栏可能短暂闪烁。")
            }
            if result.combinedOutput.localizedCaseInsensitiveContains("No matching processes") {
                return .ok("\(display) 当前未运行，无需重启")
            }
            return .failure("重启 \(display) 失败：\(InputValidator.sanitizeForLog(result.combinedOutput, maxLength: 120))")
        } catch {
            return .failure("重启 \(display) 失败：\(error.localizedDescription)")
        }
    }

    private func toggleHiddenFiles() async -> ActionResult {
        await refreshHiddenFilesState()
        let target = !hiddenFilesShown
        do {
            let write = try await executor.run(.defaults, ["write", "com.apple.finder", "AppleShowAllFiles", "-bool", target ? "true" : "false"], timeout: 5)
            if !write.succeeded {
                return .failure("写入 Finder 偏好失败：\(InputValidator.sanitizeForLog(write.combinedOutput, maxLength: 120))")
            }
            let restart = try await executor.run(.killall, ["Finder"], timeout: 8)
            if !restart.succeeded && !restart.combinedOutput.localizedCaseInsensitiveContains("No matching processes") {
                return .failure("Finder 偏好已写入，但重启 Finder 失败：\(InputValidator.sanitizeForLog(restart.combinedOutput, maxLength: 100))")
            }
            hiddenFilesShown = target
            return .ok(target ? "已显示访达隐藏文件" : "已隐藏访达隐藏文件", detail: "Finder 已重启以应用设置。")
        } catch {
            return .failure(error.localizedDescription)
        }
    }

    private func flushQuickLookCache() async -> ActionResult {
        do {
            let result = try await executor.run(.qlmanage, ["-r"], timeout: 15)
            if result.succeeded || result.combinedOutput.localizedCaseInsensitiveContains("cache") {
                return .ok("已请求重置 QuickLook 缩略图缓存")
            }
            return .failure("重置 QuickLook 缓存失败：\(InputValidator.sanitizeForLog(result.combinedOutput, maxLength: 120))")
        } catch {
            return .failure(error.localizedDescription)
        }
    }

    // MARK: 防休眠（IOPMAssertion）

    public func toggleSleepInhibit(minutes: Int = 60) -> ActionResult {
        if assertionID != 0 {
            return releaseSleepInhibit()
        }
        let duration = max(1, min(minutes, 12 * 60))
        var id: IOPMAssertionID = 0
        let reason = "SysBox 防休眠（\(duration) 分钟）" as CFString
        let rc = IOPMAssertionCreateWithName(kIOPMAssertionTypeNoDisplaySleep as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn), reason, &id)
        guard rc == kIOReturnSuccess else {
            return .failure("创建防休眠断言失败（IOReturn \(rc)）")
        }
        assertionID = id
        let started = Date()
        let expires = started.addingTimeInterval(TimeInterval(duration * 60))
        sleepInhibitState = SleepInhibitState(active: true, startedAt: started, expiresAt: expires, note: "IOPMAssertion 防休眠中，\(duration) 分钟后自动释放")
        expiryTask?.cancel()
        expiryTask = Task { [weak self] in
            let seconds = UInt64(duration) * 60
            try? await Task.sleep(nanoseconds: seconds * 1_000_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard let self, self.assertionID != 0 else { return }
                _ = self.releaseSleepInhibit()
            }
        }
        return .ok("已开启防休眠（\(duration) 分钟）", detail: "IOPMAssertionCreateWithName：阻止显示休眠，到期或手动关闭时自动释放。")
    }

    @discardableResult
    public func releaseSleepInhibit() -> ActionResult {
        expiryTask?.cancel()
        expiryTask = nil
        guard assertionID != 0 else {
            sleepInhibitState = .inactive
            return .ok("当前未开启防休眠")
        }
        let rc = IOPMAssertionRelease(assertionID)
        assertionID = 0
        sleepInhibitState = .inactive
        if rc == kIOReturnSuccess {
            return .ok("已关闭防休眠")
        }
        return .failure("释放防休眠断言失败（IOReturn \(rc)）")
    }

    // MARK: 打开目录/文件

    private func openDirectory(_ path: String, createIfNeeded: Bool) -> ActionResult {
        let url = URL(fileURLWithPath: path)
        if createIfNeeded {
            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        }
        guard FileManager.default.fileExists(atPath: path) else {
            return .failure("目录不存在：\(path)")
        }
        NSWorkspace.shared.open(url)
        return .ok("已在 Finder 中打开 \(path)")
    }

    private func openExistingPath(_ path: String) -> ActionResult {
        guard FileManager.default.fileExists(atPath: path) else {
            return .failure("路径不存在：\(path)")
        }
        NSWorkspace.shared.open(URL(fileURLWithPath: path))
        return .ok("已打开 \(path)", detail: "使用系统默认应用打开。")
    }
}
