import Foundation

public enum ProxyServiceError: Error, LocalizedError, Equatable {
    case commandTimedOut
    case commandOutputError(String)
    case applyFailed(message: String, rolledBack: Bool)
    case verificationFailed(services: [String], rolledBack: Bool)
    case rollbackFailed(String)
    case invalidSnapshot

    public var errorDescription: String? {
        switch self {
        case .commandTimedOut:
            return "系统代理命令执行超时"
        case .commandOutputError(let output):
            return "networksetup 报告错误：\(output)"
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

    public func readConfiguration(for service: String) async throws -> ProxyConfiguration {
        guard InputValidator.isValidServiceName(service) else {
            throw ProxyValidationError.invalidServiceName(service)
        }
        async let web = try? executor.run(.networksetup, ["-getwebproxy", service], timeout: 8)
        async let secure = try? executor.run(.networksetup, ["-getsecurewebproxy", service], timeout: 8)
        async let socks = try? executor.run(.networksetup, ["-getsocksfirewallproxy", service], timeout: 8)
        async let pac = try? executor.run(.networksetup, ["-getautoproxyurl", service], timeout: 8)
        async let auto = try? executor.run(.networksetup, ["-getproxyautodiscovery", service], timeout: 8)
        async let bypass = try? executor.run(.networksetup, ["-getproxybypassdomains", service], timeout: 8)

        let webOut = (await web)?.stdout ?? ""
        let secureOut = (await secure)?.stdout ?? ""
        let socksOut = (await socks)?.stdout ?? ""
        let pacOut = (await pac)?.stdout ?? ""
        let autoOut = (await auto)?.stdout ?? ""
        let bypassOut = (await bypass)?.stdout ?? ""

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

    /// 并发读取多个服务的配置；单个服务失败时该服务返回直连配置。
    public func readConfigurations(for services: [String]) async -> [String: ProxyConfiguration] {
        await withTaskGroup(of: (String, ProxyConfiguration).self) { group in
            for service in services {
                group.addTask { [self] in
                    let config = (try? await readConfiguration(for: service)) ?? ProxyConfiguration()
                    return (service, config)
                }
            }
            var result: [String: ProxyConfiguration] = [:]
            for await (service, config) in group {
                result[service] = config
            }
            return result
        }
    }

    // MARK: 写入

    /// 应用代理配置到指定服务：预读快照 → 单次系统授权 → 写入 → 回读校验 → 不一致自动回滚。
    @discardableResult
    public func apply(_ configuration: ProxyConfiguration, to services: [String], reason: String = "应用代理配置", recordSnapshot: Bool = true) async throws -> ProxySnapshot {
        let uniqueServices = try validatedServices(services)
        try configuration.validate()

        let pre = await readConfigurations(for: uniqueServices)
        let snapshot = ProxySnapshot(reason: reason, services: uniqueServices, configurations: pre)

        let commands: [PrivilegedCommand]
        do {
            commands = try batchCommands(configuration: configuration, services: uniqueServices)
        } catch {
            throw error
        }

        do {
            let result = try await executor.runPrivilegedBatch(commands, timeout: 60)
            if result.timedOut { throw ProxyServiceError.commandTimedOut }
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
                let rolled = await tryRestore(pre, services: uniqueServices)
                throw ProxyServiceError.applyFailed(message: error.localizedDescription, rolledBack: rolled)
            }
        } catch let error as ProxyServiceError {
            throw error
        } catch {
            let rolled = await tryRestore(pre, services: uniqueServices)
            throw ProxyServiceError.applyFailed(message: error.localizedDescription, rolledBack: rolled)
        }

        let post = await readConfigurations(for: uniqueServices)
        var mismatched: [String] = []
        for service in uniqueServices {
            let actual = post[service] ?? ProxyConfiguration()
            if !configuration.normalizedEquals(actual) {
                mismatched.append(service)
            }
        }
        if !mismatched.isEmpty {
            let rolled = await tryRestore(pre, services: uniqueServices)
            throw ProxyServiceError.verificationFailed(services: mismatched, rolledBack: rolled)
        }
        if recordSnapshot {
            repository.appendSnapshot(snapshot)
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
            let config = snapshot.configurations[service] ?? ProxyConfiguration.direct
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
        let post = await readConfigurations(for: services)
        for service in services {
            let expected = snapshot.configurations[service] ?? ProxyConfiguration.direct
            let actual = post[service] ?? ProxyConfiguration()
            if !expected.normalizedEquals(actual) {
                throw ProxyServiceError.rollbackFailed("回读 \(service) 与快照不一致")
            }
        }
    }

    // MARK: 方案与快照存取

    public func loadSnapshots() -> [ProxySnapshot] { repository.loadSnapshots() }
    public func loadProfiles() -> [ProxyProfile] { repository.loadProfiles() }
    public func saveProfiles(_ profiles: [ProxyProfile]) { repository.saveProfiles(profiles) }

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

    private func batchCommands(configuration: ProxyConfiguration, services: [String]) throws -> [PrivilegedCommand] {
        var commands: [PrivilegedCommand] = []
        for service in services {
            for args in try ProxyCommandBuilder.commands(for: configuration, service: service) {
                commands.append(PrivilegedCommand(tool: .networksetup, arguments: args))
            }
        }
        return commands
    }

    private func restoreCommands(_ configurations: [String: ProxyConfiguration], services: [String]) throws -> [PrivilegedCommand] {
        var commands: [PrivilegedCommand] = []
        for service in services {
            let config = configurations[service] ?? ProxyConfiguration.direct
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
            let post = await readConfigurations(for: services)
            for service in services {
                let expected = configurations[service] ?? ProxyConfiguration.direct
                guard expected.normalizedEquals(post[service] ?? ProxyConfiguration()) else { return false }
            }
            return true
        } catch {
            return false
        }
    }
}
