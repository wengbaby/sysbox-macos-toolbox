import Foundation
import AppKit

// MARK: - 审计辅助

extension ToolboxStore {
    func recordAudit(
        module: String,
        action: String,
        target: String,
        result: AuditResult,
        rollback: AuditRollbackState = .notApplicable,
        privilege: PrivilegeLevel,
        authorization: AuthorizationMethod,
        detail: String? = nil
    ) {
        guard settingsStore.settings.auditLoggingEnabled else { return }
        auditLogger.log(
            module: module,
            action: action,
            target: target,
            result: result,
            rollbackState: rollback,
            privilegeLevel: privilege,
            authorizationMethod: authorization,
            detail: detail
        )
    }

    private func isCancellation(_ message: String) -> Bool {
        message.contains("已取消") || message.contains("取消管理员授权")
    }

    private func demoBlocked() -> ActionResult {
        showToast(.info, "演示模式仅展示示例数据", detail: "未执行任何真实系统操作。")
        return .failure("演示模式仅展示示例数据，未执行真实操作")
    }
}

// MARK: - 进程操作

extension ToolboxStore {
    /// 终止进程：`force == false` 发送 SIGTERM，`force == true` 发送 SIGKILL。
    /// 关键进程（PID 0/1、kernel_task、WindowServer、loginwindow、SysBox 自身）在核心层被硬拦截。
    @discardableResult
    public func terminateProcess(_ sample: ProcessSample, force: Bool, confirmed: Bool) async -> ActionResult {
        guard !isDemoMode else { return demoBlocked() }
        guard confirmed else { return .failure("请先在预确认面板中确认终止操作") }
        let signal: ProcessSignalKind = force ? .forceKill : .terminate
        let target = "\(sample.name)（PID \(sample.pid)，\(sample.user)）"
        let outcome = await processController.sendSignal(to: sample, signal: signal)
        let result = finishProcessOutcome(outcome, sample: sample, action: force ? "强制退出进程（SIGKILL）" : "终止进程（SIGTERM）", target: target)
        await refreshProcesses()
        return result
    }

    /// 先 TERM → 等待最多 2.5 秒 → 仍存活则 KILL（需 confirmed = true）。
    @discardableResult
    public func terminateProcessWithEscalation(_ sample: ProcessSample, confirmed: Bool) async -> ActionResult {
        guard !isDemoMode else { return demoBlocked() }
        guard confirmed else { return .failure("请先在预确认面板中确认终止操作") }
        let target = "\(sample.name)（PID \(sample.pid)，\(sample.user)）"
        let first = await processController.sendSignal(to: sample, signal: .terminate)
        if !first.isSuccess {
            let result = finishProcessOutcome(first, sample: sample, action: "终止进程（SIGTERM）", target: target)
            await refreshProcesses()
            return result
        }
        let exited = await processController.waitForExit(pid: sample.pid, timeout: 2.5)
        if exited {
            let result = ActionResult.ok("进程 \(sample.name)（PID \(sample.pid)）已响应 SIGTERM 并退出")
            recordAudit(module: "D2 进程", action: "终止进程（SIGTERM）", target: target, result: .success, rollback: .notApplicable, privilege: sample.isOwnedByCurrentUser ? .L1 : .L2, authorization: sample.isOwnedByCurrentUser ? .userPreconfirmation : .systemAuthorizationDialog)
            showToast(.success, result.message)
            await refreshProcesses()
            return result
        }
        let second = await processController.sendSignal(to: sample, signal: .forceKill)
        let result = finishProcessOutcome(second, sample: sample, action: "强制退出进程（SIGKILL）", target: target, prefix: "SIGTERM 超时后已升级为 SIGKILL：")
        await refreshProcesses()
        return result
    }

    private func finishProcessOutcome(_ outcome: ProcessControlOutcome, sample: ProcessSample, action: String, target: String, prefix: String = "") -> ActionResult {
        switch outcome {
        case .success(let message):
            recordAudit(module: "D2 进程", action: action, target: target, result: .success, privilege: sample.isOwnedByCurrentUser ? .L1 : .L2, authorization: sample.isOwnedByCurrentUser ? .userPreconfirmation : .systemAuthorizationDialog)
            showToast(.success, prefix + message)
            return .ok(prefix + message)
        case .blocked(let reason):
            showToast(.error, "操作被拦截", detail: reason)
            return .failure(reason)
        case .notFound:
            showToast(.warning, "进程已退出", detail: "PID \(sample.pid) 已不存在")
            return .failure("进程不存在或已退出")
        case .requiresAdminAuthorization(let message):
            showToast(.warning, "需要管理员授权", detail: message)
            return .failure(message)
        case .failed(let message):
            let cancelled = isCancellation(message)
            recordAudit(module: "D2 进程", action: action, target: target, result: cancelled ? .cancelled : .failure, privilege: sample.isOwnedByCurrentUser ? .L1 : .L2, authorization: cancelled ? .degradedNotExecuted : (sample.isOwnedByCurrentUser ? .userPreconfirmation : .systemAuthorizationDialog), detail: message)
            showToast(cancelled ? .info : .error, cancelled ? "已取消" : "进程操作失败", detail: message)
            return .failure(message)
        }
    }

    @discardableResult
    public func suspendProcess(_ sample: ProcessSample) async -> ActionResult {
        guard !isDemoMode else { return demoBlocked() }
        let target = "\(sample.name)（PID \(sample.pid)）"
        let outcome = await processController.sendSignal(to: sample, signal: .stop)
        switch outcome {
        case .success(let message):
            suspendedPIDs.insert(sample.pid)
            recordAudit(module: "D2 进程", action: "挂起进程（SIGSTOP）", target: target, result: .success, rollback: .rollbackAvailable, privilege: sample.isOwnedByCurrentUser ? .L1 : .L2, authorization: sample.isOwnedByCurrentUser ? .userPreconfirmation : .systemAuthorizationDialog)
            showToast(.success, message, detail: "进程已暂停，可随时恢复（SIGCONT）。")
            return .ok(message)
        default:
            return finishProcessOutcome(outcome, sample: sample, action: "挂起进程（SIGSTOP）", target: target)
        }
    }

    @discardableResult
    public func resumeProcess(_ sample: ProcessSample) async -> ActionResult {
        guard !isDemoMode else { return demoBlocked() }
        let target = "\(sample.name)（PID \(sample.pid)）"
        let outcome = await processController.sendSignal(to: sample, signal: .resume)
        switch outcome {
        case .success(let message):
            suspendedPIDs.remove(sample.pid)
            recordAudit(module: "D2 进程", action: "恢复进程（SIGCONT）", target: target, result: .success, privilege: sample.isOwnedByCurrentUser ? .L1 : .L2, authorization: sample.isOwnedByCurrentUser ? .userPreconfirmation : .systemAuthorizationDialog)
            showToast(.success, message)
            return .ok(message)
        default:
            return finishProcessOutcome(outcome, sample: sample, action: "恢复进程（SIGCONT）", target: target)
        }
    }

    /// 在 Finder 中显示进程可执行文件（仅当路径存在于本地）。
    public func revealProcessInFinder(_ sample: ProcessSample) {
        let path = sample.commandPath.hasPrefix("/") ? sample.commandPath : ""
        guard !path.isEmpty, FileManager.default.fileExists(atPath: path) else {
            showToast(.warning, "无法在 Finder 中显示", detail: "可执行文件路径不可用：\(sample.commandPath)")
            return
        }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }
}

// MARK: - 启动项操作

extension ToolboxStore {
    /// 仅当前用户 `~/Library/LaunchAgents` 项可启停（L1）；系统级与 /System 项只读。
    @discardableResult
    public func setLaunchItemEnabled(_ item: LaunchItem, enabled: Bool, confirmed: Bool) async -> ActionResult {
        guard !isDemoMode else { return demoBlocked() }
        guard confirmed else { return .failure("请先在预确认面板中确认操作") }
        let actionName = enabled ? "启用 LaunchAgent" : "禁用 LaunchAgent"
        guard !item.scope.isSystemProtected else {
            let message = "该系统启动项受 SIP 保护（系统锁定，只读），禁止启停与删除"
            showToast(.error, "系统锁定项", detail: message)
            return .failure(message)
        }
        guard item.scope == .userAgent else {
            let message = "当前为系统授权对话框模式（未部署持久化 Helper）：/Library 下的系统级启动项为只读，请在系统设置或 launchctl 中管理"
            recordAudit(module: "D1 启动项", action: actionName, target: item.label, result: .degraded, rollback: .notApplicable, privilege: .L2, authorization: .degradedNotExecuted, detail: message)
            showToast(.warning, "系统级启动项只读", detail: message)
            return .failure(message)
        }
        do {
            try await launchService.setUserAgentEnabled(label: item.label, path: item.plistPath, enabled: enabled)
            await refreshLaunchItems()
            let updated = launchItems.first(where: { $0.id == item.id || $0.label == item.label })
            let verified: Bool
            if enabled {
                verified = updated.map { $0.state == .running || $0.state == .loaded } ?? false
            } else {
                verified = updated?.state == .disabled
            }
            if verified {
                let message = "\(enabled ? "已启用" : "已禁用") \(item.label)"
                recordAudit(module: "D1 启动项", action: actionName, target: "\(item.label) · \(item.plistPath)", result: .success, rollback: .rollbackAvailable, privilege: .L1, authorization: .userPreconfirmation)
                showToast(.success, message, detail: "已通过 launchctl 回读核对状态。")
                return .ok(message)
            } else {
                let stateText = updated?.stateSummary ?? "未知"
                let message = "launchctl 已执行，但回读状态为「\(stateText)」，与预期不一致"
                recordAudit(module: "D1 启动项", action: actionName, target: item.label, result: .failure, privilege: .L1, authorization: .userPreconfirmation, detail: message)
                showToast(.warning, "回读校验不一致", detail: message)
                return .failure(message)
            }
        } catch {
            let message = error.localizedDescription
            recordAudit(module: "D1 启动项", action: actionName, target: "\(item.label) · \(item.plistPath)", result: .failure, privilege: .L1, authorization: .userPreconfirmation, detail: message)
            showToast(.error, "启动项操作失败", detail: message)
            return .failure(message)
        }
    }

    /// 删除用户级 LaunchAgent：移入废纸篓（可恢复）；系统级项在过渡态不提供删除。
    @discardableResult
    public func deleteLaunchItem(_ item: LaunchItem, confirmed: Bool) async -> ActionResult {
        guard !isDemoMode else { return demoBlocked() }
        guard confirmed else { return .failure("请先在预确认面板中确认删除操作") }
        guard !item.scope.isSystemProtected else {
            let message = "该系统启动项受 SIP 保护（系统锁定，只读），禁止删除"
            showToast(.error, "系统锁定项", detail: message)
            return .failure(message)
        }
        guard item.scope == .userAgent else {
            let message = "当前为系统授权对话框模式（未部署持久化 Helper）：不提供系统级 plist 删除；请经 Finder 认证后手动移入废纸篓：\(item.plistPath)"
            recordAudit(module: "D1 启动项", action: "删除系统级启动项", target: item.plistPath, result: .degraded, privilege: .L2, authorization: .degradedNotExecuted, detail: message)
            showToast(.warning, "系统级启动项只读", detail: message)
            return .failure(message)
        }
        do {
            let trashURL = try await launchService.removeUserAgent(label: item.label, path: item.plistPath)
            await refreshLaunchItems()
            let stillPresent = launchItems.contains(where: { $0.id == item.id || $0.plistPath == item.plistPath })
            guard !stillPresent else {
                let message = "plist 已移入废纸篓，但刷新后仍能读到该条目，请检查目录权限"
                recordAudit(module: "D1 启动项", action: "删除用户 LaunchAgent", target: item.label, result: .failure, privilege: .L1, authorization: .userPreconfirmation, detail: message)
                showToast(.warning, "回读校验不一致", detail: message)
                return .failure(message)
            }
            let message = "已将 \(item.label) 移入废纸篓"
            recordAudit(module: "D1 启动项", action: "删除用户 LaunchAgent", target: "\(item.label) · \(item.plistPath)", result: .success, rollback: .rollbackAvailable, privilege: .L1, authorization: .userPreconfirmation, detail: "废纸篓位置：\(trashURL.path)")
            showToast(.success, message, detail: "可在废纸篓中恢复 plist。")
            return .ok(message, detail: trashURL.path)
        } catch {
            let message = error.localizedDescription
            recordAudit(module: "D1 启动项", action: "删除用户 LaunchAgent", target: "\(item.label) · \(item.plistPath)", result: .failure, privilege: .L1, authorization: .userPreconfirmation, detail: message)
            showToast(.error, "删除启动项失败", detail: message)
            return .failure(message)
        }
    }

    /// 批量删除启动项：用户级移入废纸篓；`/Library` 系统级项合并为**一次**管理员授权后移入废纸篓；
    /// `/System/Library`、`com.apple.*`、SIP 保护项一律跳过（结果里带原因）。每项都写审计。
    @discardableResult
    public func deleteLaunchItems(_ items: [LaunchItem], confirmed: Bool) async -> BatchActionResult {
        guard !isDemoMode else {
            _ = demoBlocked()
            return .blocked("演示模式仅展示示例数据，未执行任何真实操作")
        }
        guard confirmed else {
            let message = "请先在预确认面板中确认删除操作"
            showToast(.warning, "需要确认", detail: message)
            return .blocked(message)
        }
        guard !items.isEmpty else { return .empty }
        let result = await launchService.deleteItems(items)
        await refreshLaunchItems()
        for outcome in result.items {
            let requiresAdmin = outcome.plistPath.hasPrefix("/Library/")
            let auditResult: AuditResult
            switch outcome.status {
            case .deleted: auditResult = .success
            case .failed: auditResult = .failure
            case .skipped: auditResult = .degraded
            }
            recordAudit(
                module: "D1 启动项",
                action: "批量删除启动项",
                target: "\(outcome.label) · \(outcome.plistPath)",
                result: auditResult,
                rollback: outcome.status == .deleted ? .rollbackAvailable : .notApplicable,
                privilege: requiresAdmin ? .L2 : .L1,
                authorization: requiresAdmin ? .systemAuthorizationDialog : .userPreconfirmation,
                detail: outcome.message
            )
        }
        if result.failed.isEmpty {
            showToast(.success, result.summary, detail: "可在废纸篓中恢复 plist。")
        } else {
            showToast(.warning, result.summary, detail: result.failed.first?.message)
        }
        return result
    }

    /// 删除全部失效（孤儿）启动项。系统保护项由批量删除自动跳过。
    @discardableResult
    public func deleteAllOrphaned(confirmed: Bool) async -> BatchActionResult {
        let orphans = launchItems.filter { $0.isOrphaned }
        guard !orphans.isEmpty else {
            return .blocked("没有可删除的失效启动项")
        }
        return await deleteLaunchItems(orphans, confirmed: confirmed)
    }

    /// 添加用户级 LaunchAgent：写入 `~/Library/LaunchAgents/<label>.plist` → plutil 校验 → bootstrap → 回读。
    @discardableResult
    public func addUserLaunchAgent(_ draft: LaunchAgentDraft, confirmed: Bool) async -> ActionResult {
        guard !isDemoMode else { return demoBlocked() }
        guard confirmed else { return .failure("请先在预确认面板中确认添加操作") }
        if let validationError = draft.validationError() {
            showToast(.error, "LaunchAgent 草稿不合法", detail: validationError)
            return .failure(validationError)
        }
        do {
            let item = try await launchService.addUserAgent(draft)
            await refreshLaunchItems()
            let updated = launchItems.first(where: { $0.label == draft.label || $0.plistPath == item.plistPath })
            let message = "已添加并加载 LaunchAgent：\(draft.label)"
            recordAudit(module: "D1 启动项", action: "添加用户 LaunchAgent", target: "\(draft.label) · \(item.plistPath)", result: .success, rollback: .rollbackAvailable, privilege: .L1, authorization: .userPreconfirmation)
            if let updated {
                showToast(.success, message, detail: "当前状态：\(updated.stateSummary)")
            } else {
                showToast(.warning, "已写入 plist 但回读未找到条目", detail: "请手动刷新「启动项」页面确认。")
                return .failure("已写入 plist 但回读未找到条目")
            }
            return .ok(message)
        } catch {
            let message = error.localizedDescription
            recordAudit(module: "D1 启动项", action: "添加用户 LaunchAgent", target: "\(draft.label) · \(userAgentsPath)", result: .failure, privilege: .L1, authorization: .userPreconfirmation, detail: message)
            showToast(.error, "添加 LaunchAgent 失败", detail: message)
            return .failure(message)
        }
    }

    private var userAgentsPath: String { NSHomeDirectory() + "/Library/LaunchAgents" }

    /// SMAppService 注册本 App 为登录项。
    @discardableResult
    public func registerLoginItem() async -> ActionResult {
        guard !isDemoMode else { return demoBlocked() }
        do {
            try launchService.registerLoginItem()
            let status = launchService.loginItemStatus()
            loginItemStatus = status
            let message = "登录项注册请求已提交：\(status.displayName)"
            recordAudit(module: "D1 启动项", action: "注册登录项（SMAppService）", target: Bundle.main.bundleIdentifier ?? "MacToolboxApp", result: .success, rollback: .rollbackAvailable, privilege: .L1, authorization: .userPreconfirmation)
            showToast(status == .requiresApproval ? .warning : .success, message, detail: status == .requiresApproval ? "请在系统设置 → 通用 → 登录项与扩展 中批准。" : nil)
            return .ok(message)
        } catch {
            let message = error.localizedDescription
            loginItemStatus = launchService.loginItemStatus()
            recordAudit(module: "D1 启动项", action: "注册登录项（SMAppService）", target: Bundle.main.bundleIdentifier ?? "MacToolboxApp", result: .failure, privilege: .L1, authorization: .userPreconfirmation, detail: message)
            showToast(.error, "注册登录项失败", detail: message)
            return .failure(message)
        }
    }

    @discardableResult
    public func unregisterLoginItem() async -> ActionResult {
        guard !isDemoMode else { return demoBlocked() }
        do {
            try launchService.unregisterLoginItem()
            let status = launchService.loginItemStatus()
            loginItemStatus = status
            let message = "已取消登录项注册（当前：\(status.displayName)）"
            recordAudit(module: "D1 启动项", action: "注销登录项（SMAppService）", target: Bundle.main.bundleIdentifier ?? "MacToolboxApp", result: .success, rollback: .rollbackAvailable, privilege: .L1, authorization: .userPreconfirmation)
            showToast(.success, message)
            return .ok(message)
        } catch {
            let message = error.localizedDescription
            loginItemStatus = launchService.loginItemStatus()
            recordAudit(module: "D1 启动项", action: "注销登录项（SMAppService）", target: Bundle.main.bundleIdentifier ?? "MacToolboxApp", result: .failure, privilege: .L1, authorization: .userPreconfirmation, detail: message)
            showToast(.error, "注销登录项失败", detail: message)
            return .failure(message)
        }
    }

    public func openLoginItemsSettings() {
        launchService.openLoginItemsSettings()
    }

    public func verifySignature(for item: LaunchItem) async -> String {
        await launchService.signatureStatus(for: item)
    }
}

// MARK: - 系统代理操作

extension ToolboxStore {
    @discardableResult
    public func applyProxy(_ configuration: ProxyConfiguration, to services: [String], confirmed: Bool, reason: String = "应用代理配置") async -> ActionResult {
        guard !isDemoMode else { return demoBlocked() }
        guard confirmed else { return .failure("请先在预确认面板中确认代理修改") }
        do {
            try configuration.validate()
        } catch {
            showToast(.error, "代理配置不合法", detail: error.localizedDescription)
            return .failure(error.localizedDescription)
        }
        guard !services.isEmpty else {
            showToast(.warning, "未选择网络服务")
            return .failure("未选择任何网络服务")
        }
        beginProxyMutation()
        do {
            let snapshot = try await proxyService.apply(configuration, to: services, reason: reason)
            endProxyMutation()
            await refreshProxy()
            let message = "已应用代理配置到 \(services.joined(separator: "、"))"
            recordAudit(module: "D3 代理", action: "应用代理配置（\(reason)）", target: services.joined(separator: "、") + " · " + configuration.summary, result: .success, rollback: .rollbackAvailable, privilege: .L2, authorization: .systemAuthorizationDialog, detail: "修改前快照：\(snapshot.id.uuidString)")
            showToast(.success, message, detail: "已回读校验；可随时一键回滚到修改前快照。")
            return .ok(message)
        } catch let error as CommandError {
            endProxyMutation()
            await refreshProxy()
            if case .authorizationCancelled = error {
                recordAudit(module: "D3 代理", action: "应用代理配置（\(reason)）", target: services.joined(separator: "、"), result: .cancelled, privilege: .L2, authorization: .degradedNotExecuted, detail: error.localizedDescription)
                showToast(.info, "已取消管理员授权", detail: "未修改任何系统代理设置。")
                return .failure(error.localizedDescription)
            }
            return handleProxyApplyFailure(error.localizedDescription, services: services, reason: reason)
        } catch {
            endProxyMutation()
            await refreshProxy()
            return handleProxyApplyFailure(error.localizedDescription, services: services, reason: reason)
        }
    }

    private func handleProxyApplyFailure(_ message: String, services: [String], reason: String) -> ActionResult {
        lastProxyError = message
        // result 如实记 failure；回滚结论写在 rollback 字段与 detail 文案里（AU03.7）。
        let rolledBack = message.contains("已自动恢复") || message.contains("已自动回滚")
        let needsManual = message.contains("回滚失败") || message.contains("手动回滚") || message.contains("未完成")
        recordAudit(module: "D3 代理", action: "应用代理配置（\(reason)）", target: services.joined(separator: "、"), result: .failure, rollback: rolledBack ? .rolledBack : (needsManual ? .rollbackFailed : .notApplicable), privilege: .L2, authorization: .systemAuthorizationDialog, detail: message)
        showToast(.error, "代理修改失败", detail: message)
        return .failure(message)
    }

    /// 批量开启/关闭代理开关（保留主机、端口与忽略列表；disabling 时关闭所有协议、PAC 与 WPAD）。
    @discardableResult
    public func setProxyEnabled(_ enabled: Bool, for services: [String], confirmed: Bool = true) async -> ActionResult {
        guard !isDemoMode else { return demoBlocked() }
        guard confirmed else { return .failure("请先在预确认面板中确认代理修改") }
        guard !services.isEmpty else { return .failure("未选择任何网络服务") }
        let current: [String: ProxyConfiguration]
        do {
            current = try await proxyService.readConfigurations(for: services)
        } catch {
            showToast(.error, "读取当前代理配置失败", detail: error.localizedDescription)
            return .failure(error.localizedDescription)
        }
        var commandsConfigs: [(String, ProxyConfiguration)] = []
        for service in services {
            var config = current[service] ?? ProxyConfiguration()
            if enabled {
                var anyEnabled = false
                if InputValidator.isValidHost(config.http.host), InputValidator.isValidPort(config.http.port) { config.http.enabled = true; anyEnabled = true } else { config.http.enabled = false }
                if InputValidator.isValidHost(config.https.host), InputValidator.isValidPort(config.https.port) { config.https.enabled = true; anyEnabled = true } else { config.https.enabled = false }
                if InputValidator.isValidHost(config.socks.host), InputValidator.isValidPort(config.socks.port) { config.socks.enabled = true; anyEnabled = true } else { config.socks.enabled = false }
                if config.pacEnabled || InputValidator.isValidPACURL(config.pacURL) {
                    if InputValidator.isValidPACURL(config.pacURL) { config.pacEnabled = true; anyEnabled = true }
                }
                guard anyEnabled else {
                    let message = "该服务没有可启用的有效代理端点，请先填写主机与端口"
                    showToast(.warning, "无可启用端点", detail: message)
                    return .failure(message)
                }
            } else {
                config.http.enabled = false
                config.https.enabled = false
                config.socks.enabled = false
                config.pacEnabled = false
                config.autoDiscoveryEnabled = false
            }
            commandsConfigs.append((service, config))
        }
        // 配置不同也合并成一次提权批处理：只弹 1 次授权框；取消零变更，失败按统一快照回滚全部服务。
        let reason = enabled ? "开启代理开关" : "关闭代理开关"
        beginProxyMutation()
        do {
            _ = try await proxyService.applyBatch(
                commandsConfigs.map { ProxyServicePlan(service: $0.0, configuration: $0.1) },
                reason: reason
            )
            endProxyMutation()
            await refreshProxy()
            let message = "已\(enabled ? "开启" : "关闭") \(services.joined(separator: "、")) 的系统代理"
            recordAudit(module: "D3 代理", action: reason, target: services.joined(separator: "、"), result: .success, rollback: .rollbackAvailable, privilege: .L2, authorization: .systemAuthorizationDialog)
            showToast(.success, message)
            return .ok(message)
        } catch let error as CommandError {
            endProxyMutation()
            await refreshProxy()
            if case .authorizationCancelled = error {
                recordAudit(module: "D3 代理", action: "切换代理开关", target: services.joined(separator: "、"), result: .cancelled, privilege: .L2, authorization: .degradedNotExecuted, detail: error.localizedDescription)
                showToast(.info, "已取消管理员授权", detail: "未修改任何系统代理设置。")
                return .failure(error.localizedDescription)
            }
            return handleProxyApplyFailure(error.localizedDescription, services: services, reason: "切换代理开关")
        } catch {
            endProxyMutation()
            await refreshProxy()
            return handleProxyApplyFailure(error.localizedDescription, services: services, reason: "切换代理开关")
        }
    }

    @discardableResult
    public func clearAllProxies(for services: [String], confirmed: Bool = true) async -> ActionResult {
        guard !isDemoMode else { return demoBlocked() }
        guard confirmed else { return .failure("请先在预确认面板中确认清空代理") }
        return await applyProxy(.direct, to: services, confirmed: true, reason: "清空代理并切回直连")
    }

    @discardableResult
    public func rollbackToSnapshot(_ snapshot: ProxySnapshot, confirmed: Bool = true) async -> ActionResult {
        guard !isDemoMode else { return demoBlocked() }
        guard confirmed else { return .failure("请先确认回滚操作") }
        beginProxyMutation()
        do {
            try await proxyService.rollback(to: snapshot)
            endProxyMutation()
            await refreshProxy()
            let message = "已回滚代理配置到快照（\(snapshot.reason)）"
            recordAudit(module: "D3 代理", action: "回滚代理快照", target: snapshot.services.joined(separator: "、"), result: .rolledBack, rollback: .rolledBack, privilege: .L2, authorization: .systemAuthorizationDialog, detail: "快照：\(snapshot.id.uuidString)")
            showToast(.success, message)
            return .ok(message)
        } catch let error as CommandError {
            endProxyMutation()
            await refreshProxy()
            if case .authorizationCancelled = error {
                recordAudit(module: "D3 代理", action: "回滚代理快照", target: snapshot.services.joined(separator: "、"), result: .cancelled, privilege: .L2, authorization: .degradedNotExecuted)
                showToast(.info, "已取消管理员授权", detail: "未修改任何系统代理设置。")
                return .failure(error.localizedDescription)
            }
            return handleProxyApplyFailure(error.localizedDescription, services: snapshot.services, reason: "回滚代理快照")
        } catch {
            endProxyMutation()
            await refreshProxy()
            return handleProxyApplyFailure(error.localizedDescription, services: snapshot.services, reason: "回滚代理快照")
        }
    }

    /// 回滚最近一次代理修改（取回滚栈最后一条快照，成功后将其出栈）。
    @discardableResult
    public func rollbackLastProxyChange(confirmed: Bool = true) async -> ActionResult {
        guard !isDemoMode else { return demoBlocked() }
        guard let last = proxySnapshots.last else {
            showToast(.info, "没有可回滚的代理快照")
            return .failure("没有可回滚的代理快照")
        }
        let result = await rollbackToSnapshot(last, confirmed: confirmed)
        if result.success {
            // 按 id 从「当前」快照栈移除：回滚期间并发入栈的新快照不能被回滚前的旧数组整表覆盖（AU-15）。
            // 审计已在 rollbackToSnapshot 内写过一条，这里不再重复。
            let remaining = proxySnapshots.filter { $0.id != last.id }
            proxySnapshots = remaining
            // 出栈落盘失败不能静默：界面会继续显示这条已被系统回滚的快照。
            if !proxyService.repository.saveSnapshots(remaining) {
                let reason = proxyService.repository.lastPersistenceError ?? "未知写入错误"
                showToast(.warning, "快照出栈未写入本地", detail: reason)
            }
        }
        return result
    }

    public func saveProxyProfile(name: String, configuration: ProxyConfiguration, services: [String]? = nil) async -> ActionResult {
        guard !isDemoMode else { return demoBlocked() }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 64 else {
            return .failure("方案名称不能为空且不超过 64 个字符")
        }
        do {
            try configuration.validate()
        } catch {
            return .failure(error.localizedDescription)
        }
        let validServices = services?.filter { InputValidator.isValidServiceName($0) }
        var profiles = proxyService.loadProfiles()
        if let index = profiles.firstIndex(where: { $0.name == trimmed }) {
            profiles[index].configuration = configuration
            profiles[index].services = (validServices?.isEmpty ?? true) ? nil : validServices
        } else {
            profiles.append(ProxyProfile(name: trimmed, configuration: configuration, services: (validServices?.isEmpty ?? true) ? nil : validServices))
        }
        guard proxyService.saveProfiles(profiles) else {
            let reason = proxyService.repository.lastPersistenceError ?? "未知写入错误"
            recordAudit(module: "D3 代理", action: "保存代理方案", target: trimmed, result: .failure, rollback: .notApplicable, privilege: .L1, authorization: .userPreconfirmation, detail: reason)
            showToast(.error, "保存代理方案失败", detail: reason)
            return .failure("保存代理方案失败：\(reason)")
        }
        proxyProfiles = profiles
        recordAudit(module: "D3 代理", action: "保存代理方案", target: trimmed, result: .success, rollback: .rollbackAvailable, privilege: .L1, authorization: .userPreconfirmation, detail: configuration.summary)
        showToast(.success, "已保存代理方案「\(trimmed)」")
        return .ok("已保存代理方案「\(trimmed)」")
    }

    public func deleteProxyProfile(id: UUID) async -> ActionResult {
        guard !isDemoMode else { return demoBlocked() }
        var profiles = proxyService.loadProfiles()
        guard let index = profiles.firstIndex(where: { $0.id == id }) else {
            return .failure("代理方案不存在")
        }
        let name = profiles[index].name
        profiles.remove(at: index)
        guard proxyService.saveProfiles(profiles) else {
            let reason = proxyService.repository.lastPersistenceError ?? "未知写入错误"
            recordAudit(module: "D3 代理", action: "删除代理方案", target: name, result: .failure, rollback: .notApplicable, privilege: .L1, authorization: .userPreconfirmation, detail: reason)
            showToast(.error, "删除代理方案失败", detail: reason)
            return .failure("删除代理方案失败：\(reason)")
        }
        proxyProfiles = profiles
        recordAudit(module: "D3 代理", action: "删除代理方案", target: name, result: .success, rollback: .notApplicable, privilege: .L1, authorization: .userPreconfirmation)
        showToast(.success, "已删除代理方案「\(name)」")
        return .ok("已删除代理方案「\(name)」")
    }

    /// 一键切换代理方案：未指定服务时使用方案绑定的服务，否则使用当前已启用的全部网络服务。
    @discardableResult
    public func applyProxyProfile(_ profile: ProxyProfile, to services: [String]? = nil, confirmed: Bool = true) async -> ActionResult {
        let targets: [String]
        if let services, !services.isEmpty {
            targets = services
        } else if let bound = profile.services, !bound.isEmpty {
            targets = bound
        } else {
            targets = proxyServices.filter { $0.isEnabled }.map { $0.name }
        }
        guard !targets.isEmpty else {
            showToast(.warning, "没有可应用方案的网络服务")
            return .failure("没有可应用方案的网络服务")
        }
        return await applyProxy(profile.configuration, to: targets, confirmed: confirmed, reason: "切换代理方案「\(profile.name)」")
    }

    public func dismissExternalProxyChange() {
        externalProxyChange = nil
        lastKnownProxyConfigurations = proxyConfigurations
    }

    /// 由 ProxyChangeMonitor 回调（SystemConfiguration 代理键变更）。带防抖，避免与自身写入竞争。
    func handleProxyStateNotification() {
        guard !isDemoMode else { return }
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 400_000_000)
            await self?.detectExternalProxyChange()
        }
    }

    func detectExternalProxyChange() async {
        guard !isDemoMode, !isApplyingProxy, proxyLoaded else { return }
        let enabledNames = proxyServices.filter { $0.isEnabled }.map { $0.name }
        guard !enabledNames.isEmpty else { return }
        guard let current = try? await proxyService.readConfigurations(for: enabledNames) else { return }
        var differences: [String] = []
        for name in enabledNames {
            // 读不到某个服务就跳过它：用 `.direct` 兜底会产生假的「外部变更」。
            if let old = lastKnownProxyConfigurations[name], let new = current[name] {
                let diff = new.differences(from: old)
                if !diff.isEmpty {
                    differences.append("\(name)：" + diff.joined(separator: "；"))
                }
            }
        }
        guard !differences.isEmpty, !isApplyingProxy else { return }
        externalProxyChange = ExternalProxyChange(detectedAt: Date(), differences: differences, configurations: current)
        proxyConfigurations = current
        lastKnownProxyConfigurations = current
        showToast(.warning, "检测到外部代理变更", detail: "第三方工具或系统策略修改了代理设置，可查看差异或回滚快照。")
    }
}

// MARK: - Wi-Fi 操作

extension ToolboxStore {
    public func requestLocationAuthorization() {
        wifiService.requestLocationAuthorization()
    }

    public func openLocationSettings() {
        wifiService.openLocationSettings()
    }

    @discardableResult
    public func joinWiFi(_ network: WiFiNetwork, password: String? = nil) async -> ActionResult {
        guard !isDemoMode else { return demoBlocked() }
        let result = await wifiService.join(network: network, password: password)
        await refreshWiFi()
        recordAudit(module: "D4 Wi-Fi", action: "加入 Wi-Fi 网络", target: network.displayName, result: result.success ? .success : (isCancellation(result.message) ? .cancelled : .failure), rollback: .rollbackAvailable, privilege: .L2, authorization: .systemAuthorizationDialog, detail: result.message)
        showToast(result.success ? .success : .error, result.success ? result.message : "加入 Wi-Fi 失败", detail: result.detail)
        return result
    }

    @discardableResult
    public func disconnectWiFi() async -> ActionResult {
        guard !isDemoMode else { return demoBlocked() }
        let target = wifi.current?.ssid ?? wifi.current?.interfaceName ?? "当前 Wi-Fi"
        let result = await wifiService.disconnect()
        await refreshWiFi()
        recordAudit(module: "D4 Wi-Fi", action: "断开 Wi-Fi", target: target, result: result.success ? .success : .failure, rollback: .rollbackAvailable, privilege: .L2, authorization: .systemAuthorizationDialog, detail: result.message)
        showToast(result.success ? .success : .error, result.success ? result.message : "断开 Wi-Fi 失败", detail: result.detail)
        return result
    }

    @discardableResult
    public func setWiFiPower(_ on: Bool) async -> ActionResult {
        guard !isDemoMode else { return demoBlocked() }
        let result = await wifiService.setPower(on)
        await refreshWiFi()
        recordAudit(module: "D4 Wi-Fi", action: on ? "开启 Wi-Fi 电源" : "关闭 Wi-Fi 电源", target: wifi.current?.interfaceName ?? "Wi-Fi", result: result.success ? .success : .failure, rollback: .rollbackAvailable, privilege: .L2, authorization: .systemAuthorizationDialog, detail: result.message)
        showToast(result.success ? .success : .error, result.success ? result.message : "Wi-Fi 电源操作失败", detail: result.detail)
        return result
    }
}

// MARK: - DNS / 诊断操作

extension ToolboxStore {
    @discardableResult
    public func setDNSServers(_ servers: [String], for services: [String], confirmed: Bool = true) async -> ActionResult {
        guard !isDemoMode else { return demoBlocked() }
        guard confirmed else { return .failure("请先在预确认面板中确认 DNS 修改") }
        guard !services.isEmpty else {
            showToast(.warning, "未选择网络服务")
            return .failure("未选择任何网络服务")
        }
        for server in servers where !InputValidator.isValidDNSServer(server) {
            let message = "DNS 服务器不合法：\(InputValidator.sanitizeForLog(server))"
            showToast(.error, "DNS 服务器不合法", detail: message)
            return .failure(message)
        }
        do {
            try await networkService.setDNSServers(servers, for: services)
            await refreshNetwork()
            let target = services.joined(separator: "、")
            let message = servers.isEmpty ? "已恢复 \(target) 为 DHCP 自动 DNS" : "已设置 \(target) 的 DNS 为 \(servers.joined(separator: "、"))"
            recordAudit(module: "D3 网络", action: "修改 DNS", target: target + " · " + (servers.isEmpty ? "Empty(DHCP)" : servers.joined(separator: ",")), result: .success, rollback: .rollbackAvailable, privilege: .L2, authorization: .systemAuthorizationDialog)
            showToast(.success, message, detail: "已回读校验 DNS 配置。")
            return .ok(message)
        } catch let error as CommandError {
            await refreshNetwork()
            if case .authorizationCancelled = error {
                recordAudit(module: "D3 网络", action: "修改 DNS", target: services.joined(separator: "、"), result: .cancelled, privilege: .L2, authorization: .degradedNotExecuted, detail: error.localizedDescription)
                showToast(.info, "已取消管理员授权", detail: "未修改 DNS 配置。")
                return .failure(error.localizedDescription)
            }
            return handleDNSFailure(error.localizedDescription, services: services)
        } catch {
            await refreshNetwork()
            return handleDNSFailure(error.localizedDescription, services: services)
        }
    }

    private func handleDNSFailure(_ message: String, services: [String]) -> ActionResult {
        // result 保持既有判据（回读不一致且已恢复才算已回滚）；回滚字段按文案如实标注。
        let restored = message.contains("已恢复") || message.contains("已自动回滚")
        let needsManual = message.contains("恢复失败") || message.contains("手动")
        let result: AuditResult = (message.contains("已恢复") && message.contains("回读校验不一致")) ? .rolledBack : (isCancellation(message) ? .cancelled : .failure)
        recordAudit(module: "D3 网络", action: "修改 DNS", target: services.joined(separator: "、"), result: result, rollback: restored ? .rolledBack : (needsManual ? .rollbackFailed : .notApplicable), privilege: .L2, authorization: .systemAuthorizationDialog, detail: message)
        showToast(.error, "DNS 修改失败", detail: message)
        return .failure(message)
    }

    @discardableResult
    public func resetDNSToDHCP(for services: [String], confirmed: Bool = true) async -> ActionResult {
        await setDNSServers([], for: services, confirmed: confirmed)
    }

    @discardableResult
    public func refreshDNSCache(confirmed: Bool = true) async -> ActionResult {
        guard !isDemoMode else { return demoBlocked() }
        guard confirmed else { return .failure("请先在预确认面板中确认刷新 DNS 缓存") }
        do {
            try await networkService.flushDNSCache()
            recordAudit(module: "D5 诊断", action: "刷新 DNS 缓存", target: "dscacheutil + mDNSResponder", result: .success, rollback: .notApplicable, privilege: .L2, authorization: .systemAuthorizationDialog)
            showToast(.success, "DNS 缓存已刷新")
            return .ok("DNS 缓存已刷新")
        } catch let error as CommandError {
            if case .authorizationCancelled = error {
                recordAudit(module: "D5 诊断", action: "刷新 DNS 缓存", target: "dscacheutil + mDNSResponder", result: .cancelled, privilege: .L2, authorization: .degradedNotExecuted)
                showToast(.info, "已取消管理员授权", detail: "未刷新 DNS 缓存。")
                return .failure(error.localizedDescription)
            }
            return handleFlushFailure(error.localizedDescription)
        } catch {
            return handleFlushFailure(error.localizedDescription)
        }
    }

    private func handleFlushFailure(_ message: String) -> ActionResult {
        recordAudit(module: "D5 诊断", action: "刷新 DNS 缓存", target: "dscacheutil + mDNSResponder", result: .failure, privilege: .L2, authorization: .systemAuthorizationDialog, detail: message)
        showToast(.error, "刷新 DNS 缓存失败", detail: message)
        return .failure(message)
    }

    /// 查询公网出口 IP：仅在用户主动调用时发起 HTTPS 请求，失败降级。
    public func queryPublicIP() async {
        guard !isDemoMode else {
            publicIP = .success(ip: "203.0.113.42", provider: "api.ipify.org（演示）", queriedAt: Date())
            return
        }
        publicIP = .loading
        publicIP = await PublicIPService.query()
    }

    /// 直连出口 vs 当前通道出口双栏查询（ND-03）。只在用户点击时触发：构造/闲置期零请求。
    /// 两栏各自独立降级——一栏失败不影响另一栏展示（失败栏带原因）。
    public func queryPublicIPChannels(timeout: TimeInterval = 6) async {
        if isDemoMode {
            publicIPChannels = PublicIPChannels(
                direct: .success(ip: "203.0.113.42", provider: "api.ipify.org（演示·直连）", queriedAt: Date()),
                proxied: .success(ip: "198.51.100.24", provider: "ip.sb（演示·当前通道）", queriedAt: Date())
            )
            return
        }
        publicIPChannels = PublicIPChannels(direct: .loading, proxied: .loading)
        publicIPChannels = await PublicIPService.queryChannels(
            timeout: timeout,
            directFetcher: publicIPDirectFetcher,
            proxiedFetcher: publicIPProxiedFetcher
        )
    }

    /// 连通性测试：网关 / 公网 DNS / HTTPS 三项并发（墙钟≈最慢单项，最坏不再累加）。仅在用户点击时执行，可取消。
    public func runConnectivityChecks() async {
        if isDemoMode {
            connectivityResults = DemoDataProvider.connectivityResults()
            return
        }
        guard !isTestingConnectivity else { return }
        isTestingConnectivity = true
        connectivityRunToken &+= 1
        let token = connectivityRunToken
        // 取消会推进轮次号：旧任务的收尾与结果都不得覆盖取消后的状态（含「取消后立刻重开」那一轮）。
        defer { if token == connectivityRunToken { isTestingConnectivity = false } }
        if defaultRoute == nil {
            defaultRoute = await networkService.defaultRoute()
        }
        async let gateway = connectivityService.testGateway(defaultRoute?.gateway)
        async let dns = connectivityService.testPublicDNS()
        async let https = connectivityService.testHTTPS()
        let gatewayResult = await gateway
        let dnsResult = await dns
        let httpsResult = await https
        guard token == connectivityRunToken else { return }
        connectivityResults = [gatewayResult, dnsResult, httpsResult]
    }

    /// 取消进行中的连通性测试：立即复位「测试中」，旧任务迟到的结果被轮次号作废。
    public func cancelConnectivityChecks() {
        connectivityRunToken &+= 1
        isTestingConnectivity = false
    }

    // MARK: 六层网络体检（ND-01）

    /// 运行一次 6 层全链路体检。仅在用户点击时触发（无后台常驻、无定时器）。
    /// 重复调用会取消上一轮；取消时保留上一次成功报告，不写入半成品。
    public func runNetworkHealth(domain: String = NetworkDiagnosticsService.defaultDomain) async {
        if isDemoMode {
            networkHealthTask?.cancel()
            networkHealthTask = nil
            networkHealthRunToken &+= 1
            isCheckingNetworkHealth = false
            networkHealthError = nil
            networkHealth = DemoDataProvider.networkHealthReport()
            return
        }
        networkHealthTask?.cancel()
        networkHealthRunToken &+= 1
        let token = networkHealthRunToken
        isCheckingNetworkHealth = true
        networkHealthError = nil
        let service = diagnosticsService
        let task = Task { [weak self] in
            do {
                let report = try await service.run(domain: domain)
                guard let self, !Task.isCancelled, token == self.networkHealthRunToken else { return }
                self.networkHealth = report
            } catch is CancellationError {
                return // 取消：保留旧报告，状态已由 cancelNetworkHealth()/新一轮复位
            } catch {
                guard let self, token == self.networkHealthRunToken else { return }
                self.networkHealthError = InputValidator.sanitizeForLog(error.localizedDescription, maxLength: 200)
            }
            guard let self, token == self.networkHealthRunToken else { return }
            self.isCheckingNetworkHealth = false
            self.networkHealthTask = nil
        }
        networkHealthTask = task
        await task.value
    }

    /// 取消进行中的体检：立即复位「体检中」，旧任务的结果因轮次号推进而作废。
    public func cancelNetworkHealth() {
        networkHealthRunToken &+= 1
        networkHealthTask?.cancel()
        networkHealthTask = nil
        isCheckingNetworkHealth = false
    }

    // MARK: 网络修复（NR-02 / NR-03）

    /// 只读生成修复方案：命令预览、风险等级、冲突进程、写前快照都在这里产出，不写任何系统配置。
    /// - Parameter before: 修复前 6 层体检（诊断页当前报告）；不传时 L2 一键修复会自行补采一次。
    public func inspectNetworkRepair(_ action: NetworkRepairAction,
                                     before: NetworkHealthReport? = nil) async -> NetworkRepairPlan {
        await networkRepairService.inspect(action, before: before)
    }

    /// 执行修复方案：单次管理员授权批处理 → 收敛等待 → 6 层复测 → 审计。
    /// 用户在授权框取消时零变更，只写一条「已取消」审计。
    @discardableResult
    public func repairNetwork(_ plan: NetworkRepairPlan, confirmed: Bool = true) async -> ActionResult {
        guard !isDemoMode else { return demoBlocked() }
        guard confirmed else { return .failure("请先在预确认面板中确认网络修复") }
        if plan.isBlocked {
            showToast(.warning, "修复条件不满足，已中止", detail: plan.blockedReason)
            return .failure(plan.blockedReason ?? "修复条件不满足，已中止")
        }
        if plan.isEmpty {
            showToast(.info, "没有需要修复的项", detail: plan.notes.joined(separator: " · "))
            return .ok("没有需要执行的修复步骤", detail: plan.notes.first)
        }
        let target = plan.affectedServices.isEmpty
            ? plan.action.title
            : "\(plan.action.title) · \(plan.affectedServices.joined(separator: "、"))"
        let result = await networkRepairService.execute(plan)
        if result.busy {
            showToast(.info, result.message)
            return .failure(result.message)
        }
        if result.cancelled {
            recordAudit(module: "D3 网络", action: plan.action.auditName, target: target,
                        result: .cancelled, privilege: .L2, authorization: .degradedNotExecuted,
                        detail: "用户取消管理员授权，未执行任何命令，未保留可回滚快照")
            showToast(.info, "已取消管理员授权，未修改任何系统设置", detail: "零变更。")
            return .failure(result.message, detail: result.detail)
        }
        recordAudit(module: "D3 网络", action: plan.action.auditName, target: target,
                    result: result.success ? .success : .failure,
                    rollback: result.snapshotID == nil ? .notApplicable : .rollbackAvailable,
                    privilege: .L2, authorization: .systemAuthorizationDialog,
                    detail: "等级 \(plan.level.displayName) · \(result.auditDetail)")
        await refreshNetwork()
        if result.success, result.recovered == true {
            showToast(.success, result.message, detail: result.comparison?.afterSummary)
        } else {
            showToast(.warning, result.message, detail: result.comparison?.afterSummary ?? result.detail)
        }
        return ActionResult(success: result.success, message: result.message,
                            detail: result.comparison?.afterSummary ?? result.detail)
    }

    public func ping(_ target: String, count: Int = 3) async -> PingResult {
        if isDemoMode {
            let ok = InputValidator.isValidDiagnosticTarget(target)
            return PingResult(target: target, transmitted: ok ? count : 0, received: ok ? count : 0, packetLossPercent: ok ? 0 : 100, minMs: ok ? 8.2 : nil, avgMs: ok ? 9.6 : nil, maxMs: ok ? 12.1 : nil, stddevMs: ok ? 1.3 : nil, rawSummary: "演示数据")
        }
        return await networkService.ping(target, count: count)
    }

    /// DNS 查询：`server` 为 nil 时走系统解析路径，否则以 `@server` 指定上游（ND-02）。
    public func dnsQuery(_ target: String, type: String, server: String? = nil) async -> DNSQueryResult {
        if isDemoMode {
            let ok = InputValidator.isValidDiagnosticTarget(target) && InputValidator.isValidDNSType(type)
            let source = server.map { "指定 @\($0)" } ?? "系统默认（resolver）"
            return DNSQueryResult(target: target, recordType: type.uppercased(), records: ok ? ["203.0.113.10"] : [], durationMs: 12, message: ok ? nil : "目标或记录类型不合法", source: source)
        }
        return await networkService.dnsQuery(target, type: type, server: server)
    }

    /// macOS 系统真实解析（`dscacheutil -q host`，只读）：与指定上游 DNS 结果对照，排查 hosts / scoped DNS / Fake-IP。
    public func systemResolve(_ domain: String) async -> DNSQueryResult {
        if isDemoMode {
            return DNSQueryResult(target: domain, recordType: "SYSTEM", records: ["203.0.113.10"], durationMs: 9, message: nil, source: "系统解析（dscacheutil）")
        }
        return await networkService.systemResolve(domain)
    }

    /// DNS 对照查询：指定上游/默认解析 + 系统真实解析**并发**（ND-02.8：单项超时不拖累另一行，总耗时 ≈ 慢的一项）。
    public func dnsComparison(_ target: String, type: String, server: String?) async -> NetworkInfoService.DNSComparison {
        async let query = dnsQuery(target, type: type, server: server)
        async let system = systemResolve(target)
        return NetworkInfoService.DNSComparison(query: await query, system: await system)
    }
}

// MARK: - 快捷动作

extension ToolboxStore {
    @discardableResult
    public func performQuickAction(_ action: QuickActionKind) async -> ActionResult {
        guard !isDemoMode else { return demoBlocked() }
        if action == .showMemoryPressure {
            let info = await systemToolsService.memoryPressure()
            memoryPressure = info
            if let info {
                let message = "内存压力：\(info.levelDescription)（空闲 \(ByteCountFormatter.string(fromByteCount: info.freeBytes, countStyle: .memory))，交换区已用 \(ByteCountFormatter.string(fromByteCount: info.swapUsedBytes ?? 0, countStyle: .memory))）"
                showToast(.info, "内存压力（只读）", detail: "仅展示采样数据，不执行任何“释放内存”动作。")
                return .ok(message)
            }
            showToast(.error, "无法读取内存压力")
            return .failure("无法读取内存压力")
        }
        let result = await quickActionService.perform(action, sleepInhibitMinutes: settingsStore.settings.sleepInhibitMinutes)
        let cancelled = isCancellation(result.message)
        let rollback: AuditRollbackState = (action == .toggleHiddenFiles || action == .toggleSleepInhibit) ? .rollbackAvailable : .notApplicable
        recordAudit(
            module: "D6 快捷工具",
            action: action.title,
            target: action.underlyingOperation,
            result: result.success ? .success : (cancelled ? .cancelled : .failure),
            rollback: result.success ? rollback : .notApplicable,
            privilege: action.privilegeLevel,
            authorization: action.requiresAdminAuthorization ? (cancelled ? .degradedNotExecuted : .systemAuthorizationDialog) : .userPreconfirmation,
            detail: result.message
        )
        showToast(result.success ? .success : (cancelled ? .info : .error), result.message, detail: result.detail)
        return result
    }

    public func openSystemSettings(_ pane: SystemSettingsPane) {
        if let url = pane.url {
            NSWorkspace.shared.open(url)
        }
    }

    public func refreshQuickActionStates() async {
        guard !isDemoMode else { return }
        await quickActionService.refreshHiddenFilesState()
    }
}
