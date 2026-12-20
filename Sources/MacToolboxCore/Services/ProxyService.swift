import Foundation

public enum ProxyServiceError: Error, LocalizedError, Equatable {
    case commandTimedOut
    case applyTimedOut(rolledBack: Bool)
    case commandOutputError(String)
    case preReadFailed(String)
    case snapshotNotPersisted(String)
    case applyFailed(message: String, rolledBack: Bool)
    case verificationFailed(services: [String], rolledBack: Bool)
    case rollbackFailed(String)
    case invalidSnapshot

    public var errorDescription: String? {
        switch self {
        case .commandTimedOut:
            return "系统代理命令执行超时"
        case .applyTimedOut(let rolledBack):
            return rolledBack
                ? "代理写入超时，已自动恢复修改前快照"
                : "代理写入超时，回滚失败，请在代理页手动回滚检查"
        case .commandOutputError(let output):
            return "networksetup 报告错误：\(output)"
        case .preReadFailed(let reason):
            return "读取修改前配置失败，已中止写入（未改动任何系统设置）：\(reason)"
        case .snapshotNotPersisted(let reason):
            return "代理已应用并通过回读校验，但修改前快照未能写入本地存储（\(reason)）：系统设置已改变，请立即在代理页确认或手动回滚"
        case .applyFailed(let message, let rolledBack):
            return rolledBack ? "代理写入失败，已自动恢复修改前快照：\(message)" : "代理写入失败且自动回滚未完成，请在代理页手动回滚：\(message)"
        case .verificationFailed(let services, let rolledBack):
            let names = services.joined(separator: "、")
            return rolledBack ? "回读校验不一致（\(names)），已自动恢复修改前快照" : "回读校验不一致（\(names)），自动回滚失败，请手动回滚"
        case .rollbackFailed(let message):
            return "回滚失败：\(message)"
        case .invalidSnapshot:
            return "快照数据不完整，无法回滚"
        }
    }
}

/// 多服务批处理的单个计划：该服务要写入的目标配置（不同服务可用不同配置）。
public struct ProxyServicePlan: Sendable, Equatable {
    public let service: String
    public let configuration: ProxyConfiguration

    public init(service: String, configuration: ProxyConfiguration) {
        self.service = service
        self.configuration = configuration
    }
}

/// 系统代理读取/写入/回读校验/快照回滚。
/// 写入通过系统管理员授权对话框（osascript 提权批次）执行；不收集、不缓存密码。
public final class ProxyService: @unchecked Sendable {
    private let executor: any SystemCommandExecuting
    public let repository: ProxyRepository

    public init(executor: any SystemCommandExecuting = SafeProcessRunner.shared, repository: ProxyRepository = ProxyRepository()) {
        self.executor = executor
        self.repository = repository
    }

    // MARK: 读取

    public func listServices() async throws -> [NetworkService] {
        let result = try await executor.run(.networksetup, ["-listallnetworkservices"], timeout: 10)
        if result.timedOut { throw ProxyServiceError.commandTimedOut }
        if result.succeeded {
            return NetworksetupOutputParser.parseServicesList(result.stdout)
        }
        // 某些系统版本非管理员也能读；若真失败则返回错误。
        let text = result.combinedOutput
        if NetworksetupOutputParser.isErrorOutput(text) {
            throw ProxyServiceError.commandOutputError(InputValidator.sanitizeForLog(text, maxLength: 200))
        }
        return NetworksetupOutputParser.parseServicesList(result.stdout)
    }

    /// 单个 networksetup 读取：失败/超时/错误输出一律抛错，绝不用空输出伪造「直连」配置。
    private func readOutput(_ arguments: [String], timeout: TimeInterval = 8) async throws -> String {
        let result = try await executor.run(.networksetup, arguments, timeout: timeout)
        if result.timedOut {
            throw ProxyServiceError.commandTimedOut
        }
        let text = result.combinedOutput
        if result.exitCode != 0 || NetworksetupOutputParser.isErrorOutput(text) {
            throw ProxyServiceError.commandOutputError(InputValidator.sanitizeForLog(text, maxLength: 160))
        }
        return result.stdout
    }

    public func readConfiguration(for service: String) async throws -> ProxyConfiguration {
        guard InputValidator.isValidServiceName(service) else {
            throw ProxyValidationError.invalidServiceName(service)
        }
        async let web = readOutput(["-getwebproxy", service])
        async let secure = readOutput(["-getsecurewebproxy", service])
        async let socks = readOutput(["-getsocksfirewallproxy", service])
        async let pac = readOutput(["-getautoproxyurl", service])
        async let auto = readOutput(["-getproxyautodiscovery", service])
        async let bypass = readOutput(["-getproxybypassdomains", service])

        let (webOut, secureOut, socksOut, pacOut, autoOut, bypassOut) = try await (web, secure, socks, pac, auto, bypass)

        let pacParsed = NetworksetupOutputParser.parseAutoProxy(pacOut)
        return ProxyConfiguration(
            http: NetworksetupOutputParser.parseProxyEndpoint(webOut),
            https: NetworksetupOutputParser.parseProxyEndpoint(secureOut),
            socks: NetworksetupOutputParser.parseProxyEndpoint(socksOut),
            pacEnabled: pacParsed.enabled,
            pacURL: pacParsed.url,
            autoDiscoveryEnabled: NetworksetupOutputParser.parseAutoDiscovery(autoOut),
            bypassDomains: NetworksetupOutputParser.parseBypassDomains(bypassOut)
        )
    }

    /// 并发读取多个服务的配置。任一服务读取失败即抛错（不再静默返回 `.direct`）。
    /// 这条读路径同时是写入前的快照来源：伪造直连会让失败回滚把用户真实配置清空。
    public func readConfigurations(for services: [String]) async throws -> [String: ProxyConfiguration] {
        guard !services.isEmpty else { return [:] }
        return try await withThrowingTaskGroup(of: (String, ProxyConfiguration).self) { group in
            for service in services {
                group.addTask { [self] in
                    (service, try await readConfiguration(for: service))
                }
            }
            var result: [String: ProxyConfiguration] = [:]
            for try await (service, config) in group {
                result[service] = config
            }
            return result
        }
    }

    // MARK: 写入

    /// 应用同一份配置到多个服务（`applyBatch` 的等价包装）。
    @discardableResult
    public func apply(_ configuration: ProxyConfiguration, to services: [String], reason: String = "应用代理配置", recordSnapshot: Bool = true) async throws -> ProxySnapshot {
        let uniqueServices = try validatedServices(services)
        try configuration.validate()
        return try await applyBatch(
            uniqueServices.map { ProxyServicePlan(service: $0, configuration: configuration) },
            reason: reason,
            recordSnapshot: recordSnapshot
        )
    }

    /// 多服务一次提权批处理：预读快照 → 单次系统授权 → 写入 → 回读校验 → 任一步失败按快照回滚全部服务。
    /// 用户在唯一一次授权框点取消时批次未执行，系统零变更。
    @discardableResult
    public func applyBatch(_ plans: [ProxyServicePlan], reason: String = "应用代理配置", recordSnapshot: Bool = true) async throws -> ProxySnapshot {
        guard !plans.isEmpty else { throw ProxyValidationError.emptyServices }
        var seen = Set<String>()
        let uniquePlans = plans.filter { seen.insert($0.service).inserted }
        for plan in uniquePlans {
            guard InputValidator.isValidServiceName(plan.service) else {
                throw ProxyValidationError.invalidServiceName(plan.service)
            }
            try plan.configuration.validate()
        }
        let uniqueServices = uniquePlans.map(\.service)

        // 预读失败 → 中止写入。绝不把「未知」当成直连快照，否则失败回滚会清空用户原配置。
        let pre: [String: ProxyConfiguration]
        do {
            pre = try await readConfigurations(for: uniqueServices)
        } catch {
            throw ProxyServiceError.preReadFailed(InputValidator.sanitizeForLog(error.localizedDescription, maxLength: 200))
        }
        let snapshot = ProxySnapshot(reason: reason, services: uniqueServices, configurations: pre)

        var commands: [PrivilegedCommand] = []
        for plan in uniquePlans {
            for arguments in try ProxyCommandBuilder.commands(for: plan.configuration, service: plan.service) {
                commands.append(PrivilegedCommand(tool: .networksetup, arguments: arguments))
            }
        }

        do {
            let result = try await executor.runPrivilegedBatch(commands, timeout: 60)
            if result.timedOut {
                // 超时前可能已写入部分命令：先按快照回滚，再把回滚结果带进错误。
                let rolled = await tryRestore(pre, services: uniqueServices)
                throw ProxyServiceError.applyTimedOut(rolledBack: rolled)
            }
            let output = result.combinedOutput
            if NetworksetupOutputParser.isErrorOutput(output) {
                let rolled = await tryRestore(pre, services: uniqueServices)
                throw ProxyServiceError.applyFailed(message: "networksetup 输出错误：" + InputValidator.sanitizeForLog(output, maxLength: 160), rolledBack: rolled)
            }
        } catch let error as CommandError {
            switch error {
            case .authorizationCancelled:
                throw error
            default:
                // 命令失败时批次可能只执行了一半：只回滚实际偏离快照的服务（AU09.5）。
                let rolled = await rollbackChanged(pre, services: uniqueServices)
                throw ProxyServiceError.applyFailed(message: error.localizedDescription, rolledBack: rolled)
            }
        } catch let error as ProxyServiceError {
            throw error
        } catch {
            let rolled = await tryRestore(pre, services: uniqueServices)
            throw ProxyServiceError.applyFailed(message: error.localizedDescription, rolledBack: rolled)
        }

        let post: [String: ProxyConfiguration]
        do {
            post = try await readConfigurations(for: uniqueServices)
        } catch {
            let rolled = await tryRestore(pre, services: uniqueServices)
            throw ProxyServiceError.verificationFailed(services: uniqueServices, rolledBack: rolled)
        }
        var mismatched: [String] = []
        for plan in uniquePlans {
            guard let actual = post[plan.service] else {
                mismatched.append(plan.service)
                continue
            }
            if !plan.configuration.normalizedEquals(actual) {
                mismatched.append(plan.service)
            }
        }
        if !mismatched.isEmpty {
            let rolled = await tryRestore(pre, services: uniqueServices)
            throw ProxyServiceError.verificationFailed(services: mismatched, rolledBack: rolled)
        }
        if recordSnapshot {
            let persisted = repository.appendSnapshot(snapshot)
            if !persisted {
                throw ProxyServiceError.snapshotNotPersisted(repository.lastPersistenceError ?? "写入本地快照文件失败")
            }
        }
        return snapshot
    }

    /// 清空所有代理并切回直连。
    @discardableResult
    public func clearAll(to services: [String], reason: String = "清空代理并切回直连") async throws -> ProxySnapshot {
        try await apply(.direct, to: services, reason: reason)
    }

    /// 恢复指定快照。
    public func rollback(to snapshot: ProxySnapshot) async throws {
        guard !snapshot.services.isEmpty else { throw ProxyServiceError.invalidSnapshot }
        let services = try validatedServices(snapshot.services)
        var commands: [PrivilegedCommand] = []
        for service in services {
            guard let config = snapshot.configurations[service] else {
                throw ProxyServiceError.invalidSnapshot
            }
            try config.validate()
            for args in try ProxyCommandBuilder.commands(for: config, service: service) {
                commands.append(PrivilegedCommand(tool: .networksetup, arguments: args))
            }
        }
        do {
            let result = try await executor.runPrivilegedBatch(commands, timeout: 60)
            if result.timedOut { throw ProxyServiceError.rollbackFailed("命令超时") }
            let output = result.combinedOutput
            if result.exitCode != 0 || NetworksetupOutputParser.isErrorOutput(output) {
                throw ProxyServiceError.rollbackFailed(InputValidator.sanitizeForLog(output, maxLength: 160))
            }
        } catch let error as CommandError {
            throw ProxyServiceError.rollbackFailed(error.localizedDescription)
        }
        // 回读验证快照是否生效
        let post = try await readConfigurations(for: services)
        for service in services {
            guard let expected = snapshot.configurations[service], let actual = post[service] else {
                throw ProxyServiceError.rollbackFailed("回读 \(service) 失败，无法确认快照是否生效")
            }
            if !expected.normalizedEquals(actual) {
                throw ProxyServiceError.rollbackFailed("回读 \(service) 与快照不一致")
            }
        }
    }

    // MARK: 方案与快照存取

    public func loadSnapshots() -> [ProxySnapshot] { repository.loadSnapshots() }
    public func loadProfiles() -> [ProxyProfile] { repository.loadProfiles() }
    @discardableResult
    public func saveProfiles(_ profiles: [ProxyProfile]) -> Bool { repository.saveProfiles(profiles) }

    // MARK: 内部

    private func validatedServices(_ services: [String]) throws -> [String] {
        guard !services.isEmpty else { throw ProxyValidationError.emptyServices }
        var seen = Set<String>()
        let unique = services.filter { seen.insert($0).inserted }
        for service in unique where !InputValidator.isValidServiceName(service) {
            throw ProxyValidationError.invalidServiceName(service)
        }
        return unique
    }

    private func restoreCommands(_ configurations: [String: ProxyConfiguration], services: [String]) throws -> [PrivilegedCommand] {
        var commands: [PrivilegedCommand] = []
        for service in services {
            // 没有修改前配置就不回滚：宁可报告失败，也不把服务写成直连。
            guard let config = configurations[service] else {
                throw ProxyServiceError.invalidSnapshot
            }
            try config.validate()
            for args in try ProxyCommandBuilder.commands(for: config, service: service) {
                commands.append(PrivilegedCommand(tool: .networksetup, arguments: args))
            }
        }
        return commands
    }

    /// 尽力回滚：返回是否成功；失败不抛出（由调用方组装提示）。
    private func tryRestore(_ configurations: [String: ProxyConfiguration], services: [String]) async -> Bool {
        do {
            let commands = try restoreCommands(configurations, services: services)
            let result = try await executor.runPrivilegedBatch(commands, timeout: 60)
            if result.timedOut || result.exitCode != 0 { return false }
            if NetworksetupOutputParser.isErrorOutput(result.combinedOutput) { return false }
            let post = try await readConfigurations(for: services)
            for service in services {
                guard let expected = configurations[service], let actual = post[service] else { return false }
                guard expected.normalizedEquals(actual) else { return false }
            }
            return true
        } catch {
            return false
        }
    }

    /// 失败回滚：只回滚实际偏离快照的服务（未变更的服务不重写）。
    /// 回读失败时无法判断谁被改过，退回全量回滚（宁可多写一条，也不留下半改状态）。
    private func rollbackChanged(_ configurations: [String: ProxyConfiguration], services: [String]) async -> Bool {
        guard let current = try? await readConfigurations(for: services) else {
            return await tryRestore(configurations, services: services)
        }
        let changed = services.filter { service in
            guard let expected = configurations[service], let actual = current[service] else { return true }
            return !expected.normalizedEquals(actual)
        }
        guard !changed.isEmpty else { return true }
        return await tryRestore(configurations, services: changed)
    }
}
