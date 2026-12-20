import XCTest
@testable import MacToolboxCore

final class ProxyParsingTests: XCTestCase {

    func testServicesListParsing() {
        let output = "An asterisk (*) denotes that a network service is disabled.\nThunderbolt Bridge\n*Wi-Fi\nUSB 10/100/1000 LAN\n"
        let services = NetworksetupOutputParser.parseServicesList(output)
        XCTAssertEqual(services.count, 3)
        XCTAssertEqual(services[0].name, "Thunderbolt Bridge")
        XCTAssertTrue(services[0].isEnabled)
        XCTAssertEqual(services[1].name, "Wi-Fi")
        XCTAssertFalse(services[1].isEnabled)
        XCTAssertEqual(services[2].name, "USB 10/100/1000 LAN")
        XCTAssertTrue(services[2].isEnabled)
    }

    func testEndpointAndPACAndBypassParsing() {
        let endpoint = NetworksetupOutputParser.parseProxyEndpoint("Enabled: Yes\nServer: 127.0.0.1\nPort: 10808\nAuthenticated Proxy Enabled: 0\n")
        XCTAssertEqual(endpoint, ProxyEndpoint(enabled: true, host: "127.0.0.1", port: 10808))

        let disabled = NetworksetupOutputParser.parseProxyEndpoint("Enabled: No\nServer: 127.0.0.1\nPort: 10808\n")
        XCTAssertFalse(disabled.enabled)

        let pac = NetworksetupOutputParser.parseAutoProxy("URL: http://127.0.0.1:33331/commands/pac\nEnabled: No\n")
        XCTAssertFalse(pac.enabled)
        XCTAssertEqual(pac.url, "http://127.0.0.1:33331/commands/pac")
        let pacNull = NetworksetupOutputParser.parseAutoProxy("URL: (null)\nEnabled: No\n")
        XCTAssertEqual(pacNull.url, "")

        XCTAssertTrue(NetworksetupOutputParser.parseAutoDiscovery("Auto Proxy Discovery: On\n"))
        XCTAssertFalse(NetworksetupOutputParser.parseAutoDiscovery("Auto Proxy Discovery: Off\n"))

        let bypass = NetworksetupOutputParser.parseBypassDomains("localhost\n127.0.0.0/8\n::1\n10.10.10.0/24\n")
        XCTAssertEqual(bypass, ["localhost", "127.0.0.0/8", "::1", "10.10.10.0/24"])
        XCTAssertEqual(NetworksetupOutputParser.parseBypassDomains("There aren't any bypass domains set on Wi-Fi."), [])
        XCTAssertTrue(NetworksetupOutputParser.isErrorOutput("** Error: Command requires admin privileges."))
    }

    func testProxyConfigurationValidation() throws {
        var config = ProxyConfiguration()
        config.http = ProxyEndpoint(enabled: true, host: "127.0.0.1", port: 8888)
        XCTAssertNoThrow(try config.validate())

        config.http.port = 0
        XCTAssertThrowsError(try config.validate())
        config.http.port = 65536
        XCTAssertThrowsError(try config.validate())
        config.http = ProxyEndpoint(enabled: true, host: "evil; rm -rf /", port: 8888)
        XCTAssertThrowsError(try config.validate())
        config.http = ProxyEndpoint(enabled: true, host: "127.0.0.1", port: 8888)

        config.pacEnabled = true
        config.pacURL = "javascript:alert(1)"
        XCTAssertThrowsError(try config.validate())
        config.pacURL = "http://localhost/proxy.pac"
        XCTAssertNoThrow(try config.validate())
        config.pacEnabled = false

        config.bypassDomains = ["localhost", "bad;entry"]
        XCTAssertThrowsError(try config.validate())
        config.bypassDomains = Array(repeating: "localhost", count: 65)
        XCTAssertThrowsError(try config.validate())
    }

    func testProxyCommandBuilder() throws {
        let config = ProxyConfiguration(
            http: ProxyEndpoint(enabled: true, host: "127.0.0.1", port: 8888),
            https: ProxyEndpoint(enabled: true, host: "127.0.0.1", port: 8443),
            socks: ProxyEndpoint(enabled: false, host: "", port: 0),
            pacEnabled: false,
            pacURL: "",
            autoDiscoveryEnabled: false,
            bypassDomains: ["localhost", "*.local"]
        )
        let commands = try ProxyCommandBuilder.commands(for: config, service: "Wi-Fi")
        XCTAssertTrue(commands.contains(["-setwebproxy", "Wi-Fi", "127.0.0.1", "8888"]))
        XCTAssertTrue(commands.contains(["-setwebproxystate", "Wi-Fi", "on"]))
        XCTAssertTrue(commands.contains(["-setsecurewebproxy", "Wi-Fi", "127.0.0.1", "8443"]))
        XCTAssertTrue(commands.contains(["-setsecurewebproxystate", "Wi-Fi", "on"]))
        XCTAssertFalse(commands.contains(["-setsocksfirewallproxy", "Wi-Fi", "", "0"]), "未启用的协议不得写入空端点")
        XCTAssertTrue(commands.contains(["-setsocksfirewallproxystate", "Wi-Fi", "off"]))
        XCTAssertTrue(commands.contains(["-setautoproxystate", "Wi-Fi", "off"]))
        XCTAssertTrue(commands.contains(["-setproxyautodiscovery", "Wi-Fi", "off"]))
        XCTAssertTrue(commands.contains(["-setproxybypassdomains", "Wi-Fi", "localhost", "*.local"]))

        let direct = try ProxyCommandBuilder.clearAll(service: "Wi-Fi")
        XCTAssertEqual(direct, try ProxyCommandBuilder.commands(for: .direct, service: "Wi-Fi"))
        for command in direct {
            XCTAssertFalse(command.contains(where: { $0.contains(";") || $0.contains("$(") }), "命令参数不得包含注入片段")
        }
        XCTAssertTrue(direct.contains(["-setwebproxystate", "Wi-Fi", "off"]))
        XCTAssertTrue(direct.contains(["-setproxybypassdomains", "Wi-Fi", "Empty"]))

        let withPAC = ProxyConfiguration(pacEnabled: true, pacURL: "http://localhost/a.pac", autoDiscoveryEnabled: true, bypassDomains: [])
        let pacCommands = try ProxyCommandBuilder.commands(for: withPAC, service: "Wi-Fi")
        XCTAssertTrue(pacCommands.contains(["-setautoproxyurl", "Wi-Fi", "http://localhost/a.pac"]))
        XCTAssertTrue(pacCommands.contains(["-setautoproxystate", "Wi-Fi", "on"]))
        XCTAssertTrue(pacCommands.contains(["-setproxyautodiscovery", "Wi-Fi", "on"]))
        XCTAssertTrue(pacCommands.contains(["-setproxybypassdomains", "Wi-Fi", "Empty"]))

        XCTAssertThrowsError(try ProxyCommandBuilder.commands(for: config, service: "Wi-Fi; rm -rf /"))
        XCTAssertThrowsError(try ProxyCommandBuilder.commands(for: config, service: "-setwebproxy"))
    }

    func testDNSCommandBuilder() throws {
        let args = try ProxyCommandBuilder.dnsArguments(servers: ["223.5.5.5", "119.29.29.29"], service: "Wi-Fi")
        XCTAssertEqual(args, ["-setdnsservers", "Wi-Fi", "223.5.5.5", "119.29.29.29"])
        let empty = try ProxyCommandBuilder.dnsArguments(servers: [], service: "Wi-Fi")
        XCTAssertEqual(empty, ["-setdnsservers", "Wi-Fi", "Empty"])
        XCTAssertThrowsError(try ProxyCommandBuilder.dnsArguments(servers: ["1.1.1.1; id"], service: "Wi-Fi"))
        XCTAssertThrowsError(try ProxyCommandBuilder.dnsArguments(servers: [], service: "Wi-Fi; rm"))
        XCTAssertThrowsError(try ProxyCommandBuilder.dnsArguments(servers: Array(repeating: "1.1.1.1", count: 9), service: "Wi-Fi"))
    }

    func testProxyDifferences() {
        let a = ProxyConfiguration(http: ProxyEndpoint(enabled: true, host: "127.0.0.1", port: 8888), bypassDomains: ["localhost"])
        var b = a
        b.http = ProxyEndpoint(enabled: true, host: "127.0.0.1", port: 9999)
        b.bypassDomains = ["localhost", "*.local"]
        b.pacEnabled = true
        b.pacURL = "http://localhost/a.pac"
        let diff = b.differences(from: a)
        XCTAssertEqual(diff.count, 3)
        XCTAssertTrue(diff.contains(where: { $0.contains("HTTP") && $0.contains("8888") && $0.contains("9999") }))
        XCTAssertTrue(diff.contains(where: { $0.contains("PAC") }))
        XCTAssertTrue(diff.contains(where: { $0.contains("忽略列表") }))

        var httpsChanged = a
        httpsChanged.https = ProxyEndpoint(enabled: true, host: "127.0.0.1", port: 8443)
        let httpsDiff = httpsChanged.differences(from: a)
        XCTAssertEqual(httpsDiff, ["HTTPS：未启用 → 127.0.0.1:8443"])

        var c = a
        c.http = ProxyEndpoint(enabled: false, host: "ignored", port: 1)
        var d = a
        d.http = ProxyEndpoint(enabled: false, host: "", port: 0)
        XCTAssertTrue(c.normalizedEquals(d), "关闭态下 host/port 不参与比较")
        XCTAssertFalse(d.normalizedEquals(a))
    }
}

/// 模拟 networksetup 状态机：解析读写命令并维护每个服务的代理配置。
final class FakeProxyExecutor: SystemCommandExecuting, @unchecked Sendable {
    var state: [String: ProxyConfiguration]
    var denyAuthorization = false
    var mismatchOnce = false
    /// 前 N 次提权批次返回 `timedOut = true`（用于 AU-03 超时回滚）。
    var timedOutBatchesRemaining = 0
    /// 批次内执行到第 N 条命令时失败（用于 AU-09 中途失败统一回滚）。
    var failAfterCommands: Int?
    /// 让指定的读命令失败，用于验证「预读失败必须中止写入」。
    var failReadFlag: String?
    private(set) var privilegedBatches: [[PrivilegedCommand]] = []
    private let lock = NSLock()

    init(state: [String: ProxyConfiguration]) {
        self.state = state
    }

    private func endpointOutput(_ endpoint: ProxyEndpoint) -> String {
        "Enabled: \(endpoint.enabled ? "Yes" : "No")\nServer: \(endpoint.host)\nPort: \(endpoint.port)\nAuthenticated Proxy Enabled: 0\n"
    }

    private func output(for arguments: [String]) -> String {
        guard let flag = arguments.first else { return "" }
        if flag == "-listallnetworkservices" {
            return "An asterisk (*) denotes that a network service is disabled.\nWi-Fi\nThunderbolt Bridge\n"
        }
        guard arguments.count >= 2 else { return "" }
        let service = arguments[1]
        let config = state[service] ?? ProxyConfiguration()
        switch flag {
        case "-getwebproxy": return endpointOutput(config.http)
        case "-getsecurewebproxy": return endpointOutput(config.https)
        case "-getsocksfirewallproxy": return endpointOutput(config.socks)
        case "-getautoproxyurl": return "URL: \(config.pacURL.isEmpty ? "(null)" : config.pacURL)\nEnabled: \(config.pacEnabled ? "Yes" : "No")\n"
        case "-getproxyautodiscovery": return "Auto Proxy Discovery: \(config.autoDiscoveryEnabled ? "On" : "Off")\n"
        case "-getproxybypassdomains":
            if config.bypassDomains.isEmpty { return "There aren't any bypass domains set on \(service).\n" }
            return config.bypassDomains.joined(separator: "\n") + "\n"
        default: return ""
        }
    }

    func run(_ tool: SystemTool, arguments: [String], timeout: TimeInterval) async throws -> CommandResult {
        // NSLock.lock() 在 async 上下文里是 noasync 诊断；统一用 withLock 的作用域形式。
        lock.withLock {
            if let failReadFlag, arguments.first == failReadFlag {
                return CommandResult(executable: tool.rawValue, arguments: arguments, exitCode: 1, stdout: "", stderr: "** Error: Command timed out.")
            }
            return CommandResult(executable: tool.rawValue, arguments: arguments, exitCode: 0, stdout: output(for: arguments), stderr: "")
        }
    }

    func runPrivileged(_ tool: SystemTool, arguments: [String], timeout: TimeInterval) async throws -> CommandResult {
        try await runPrivilegedBatch([PrivilegedCommand(tool: tool, arguments: arguments)], timeout: timeout)
    }

    func runPrivilegedBatch(_ commands: [PrivilegedCommand], timeout: TimeInterval) async throws -> CommandResult {
        try lock.withLock {
            if denyAuthorization { throw CommandError.authorizationCancelled }
            privilegedBatches.append(commands)
            if timedOutBatchesRemaining > 0 {
                timedOutBatchesRemaining -= 1
                return CommandResult(executable: "fake(privileged)", arguments: [], exitCode: -1, stdout: "", stderr: "", timedOut: true)
            }
            if let failAfter = failAfterCommands {
                failAfterCommands = nil
                applyLocked(Array(commands.prefix(failAfter)))
                throw CommandError.nonZeroExit(executable: "fake(privileged)", code: 1, stderr: "simulated failure")
            }
            if mismatchOnce {
                mismatchOnce = false
                return CommandResult(executable: "fake(privileged)", arguments: [], exitCode: 0, stdout: "", stderr: "")
            }
            applyLocked(commands)
            return CommandResult(executable: "fake(privileged)", arguments: [], exitCode: 0, stdout: "", stderr: "")
        }
    }

    private func applyLocked(_ commands: [PrivilegedCommand]) {
        for command in commands where command.tool == .networksetup {
            let args = command.arguments
            guard args.count >= 2 else { continue }
            let flag = args[0]
            let service = args[1]
            var config = state[service] ?? ProxyConfiguration()
            func onOff(_ index: Int) -> Bool { index < args.count && args[index] == "on" }
            switch flag {
            case "-setwebproxy":
                if args.count >= 4 { config.http = ProxyEndpoint(enabled: config.http.enabled, host: args[2], port: Int(args[3]) ?? 0) }
            case "-setwebproxystate":
                config.http.enabled = onOff(2)
            case "-setsecurewebproxy":
                if args.count >= 4 { config.https = ProxyEndpoint(enabled: config.https.enabled, host: args[2], port: Int(args[3]) ?? 0) }
            case "-setsecurewebproxystate":
                config.https.enabled = onOff(2)
            case "-setsocksfirewallproxy":
                if args.count >= 4 { config.socks = ProxyEndpoint(enabled: config.socks.enabled, host: args[2], port: Int(args[3]) ?? 0) }
            case "-setsocksfirewallproxystate":
                config.socks.enabled = onOff(2)
            case "-setautoproxyurl":
                if args.count >= 3 { config.pacURL = args[2] }
            case "-setautoproxystate":
                config.pacEnabled = onOff(2)
            case "-setproxyautodiscovery":
                config.autoDiscoveryEnabled = onOff(2)
            case "-setproxybypassdomains":
                let rest = Array(args.dropFirst(2))
                config.bypassDomains = (rest == ["Empty"]) ? [] : rest
            default:
                break
            }
            state[service] = config
        }
    }
}

private extension ProxyCommandBuilder {
    static func clearAll2ForTest(service: String) -> [[String]] {
        (try? clearAll(service: service)) ?? []
    }
}

final class ProxyServiceTests: XCTestCase {

    private func tempDirectory() -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("sysbox-tests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    func testRepositoryRoundTripAndCap() {
        let dir = tempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let repo = ProxyRepository(directory: dir, maxSnapshots: 2)
        let snapshot = ProxySnapshot(reason: "r", services: ["Wi-Fi"], configurations: ["Wi-Fi": .direct])
        repo.appendSnapshot(snapshot)
        repo.appendSnapshot(snapshot)
        repo.appendSnapshot(snapshot)
        XCTAssertEqual(repo.loadSnapshots().count, 2, "快照上限生效")

        let profile = ProxyProfile(name: "本地抓包", configuration: ProxyConfiguration(http: ProxyEndpoint(enabled: true, host: "127.0.0.1", port: 8888)), services: ["Wi-Fi"])
        repo.saveProfiles([profile])
        let loaded = repo.loadProfiles()
        XCTAssertEqual(loaded.count, 1)
        XCTAssertEqual(loaded.first?.name, "本地抓包")
        XCTAssertEqual(loaded.first?.configuration.http.port, 8888)
        let json = (try? String(contentsOf: dir.appendingPathComponent("proxy-profiles.json"), encoding: .utf8)) ?? ""
        XCTAssertFalse(json.lowercased().contains("password"))
    }

    func testApplySuccessSnapshotAndReadback() async throws {
        let dir = tempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let repo = ProxyRepository(directory: dir)
        let pre = ProxyConfiguration(http: ProxyEndpoint(enabled: true, host: "127.0.0.1", port: 1087), bypassDomains: ["localhost"])
        let fake = FakeProxyExecutor(state: ["Wi-Fi": pre])
        let service = ProxyService(executor: fake, repository: repo)
        let desired = ProxyConfiguration(
            http: ProxyEndpoint(enabled: true, host: "127.0.0.1", port: 8888),
            https: ProxyEndpoint(enabled: true, host: "127.0.0.1", port: 8888),
            socks: ProxyEndpoint(enabled: false, host: "", port: 0),
            bypassDomains: ["localhost", "*.local"]
        )
        let snapshot = try await service.apply(desired, to: ["Wi-Fi"], reason: "测试切换")
        XCTAssertEqual(snapshot.services, ["Wi-Fi"])
        XCTAssertEqual(snapshot.configurations["Wi-Fi"]?.http.port, 1087)
        XCTAssertEqual(repo.loadSnapshots().count, 1)
        let post = try await service.readConfiguration(for: "Wi-Fi")
        XCTAssertTrue(desired.normalizedEquals(post))
        XCTAssertEqual(fake.privilegedBatches.count, 1, "应合并为一次管理员授权")
        do {
            _ = try await service.apply(ProxyConfiguration(http: ProxyEndpoint(enabled: true, host: "bad host", port: 80)), to: ["Wi-Fi"])
            XCTFail("非法主机必须被校验拒绝")
        } catch {
            XCTAssertTrue(error is ProxyValidationError || error is ProxyServiceError)
        }
    }

    func testApplyCancelledLeavesNoSnapshotAndNoStateChange() async throws {
        let dir = tempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let repo = ProxyRepository(directory: dir)
        let pre = ProxyConfiguration(http: ProxyEndpoint(enabled: true, host: "127.0.0.1", port: 1087))
        let fake = FakeProxyExecutor(state: ["Wi-Fi": pre])
        fake.denyAuthorization = true
        let service = ProxyService(executor: fake, repository: repo)
        let desired = ProxyConfiguration(http: ProxyEndpoint(enabled: true, host: "127.0.0.1", port: 8888))
        do {
            _ = try await service.apply(desired, to: ["Wi-Fi"])
            XCTFail("用户取消授权应抛出错误")
        } catch let error as CommandError {
            XCTAssertEqual(error, .authorizationCancelled)
        }
        XCTAssertTrue(repo.loadSnapshots().isEmpty)
        let post = try await service.readConfiguration(for: "Wi-Fi")
        XCTAssertEqual(post.http.port, 1087)
    }

    func testVerificationMismatchTriggersRollback() async throws {
        let dir = tempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let repo = ProxyRepository(directory: dir)
        let pre = ProxyConfiguration(http: ProxyEndpoint(enabled: true, host: "127.0.0.1", port: 1087))
        let fake = FakeProxyExecutor(state: ["Wi-Fi": pre])
        fake.mismatchOnce = true
        let service = ProxyService(executor: fake, repository: repo)
        let desired = ProxyConfiguration(http: ProxyEndpoint(enabled: true, host: "127.0.0.1", port: 8888))
        do {
            _ = try await service.apply(desired, to: ["Wi-Fi"])
            XCTFail("回读不一致必须抛错")
        } catch let error as ProxyServiceError {
            guard case .verificationFailed(let services, let rolledBack) = error else {
                return XCTFail("错误类型不符：\(error)")
            }
            XCTAssertEqual(services, ["Wi-Fi"])
            XCTAssertTrue(rolledBack, "应自动恢复修改前快照")
        }
        XCTAssertEqual(fake.privilegedBatches.count, 2, "一次写入 + 一次自动回滚")
        XCTAssertTrue(repo.loadSnapshots().isEmpty, "失败操作不写入快照栈")
        let post = try await service.readConfiguration(for: "Wi-Fi")
        XCTAssertEqual(post.http.port, 1087, "回滚后应恢复原端口")
    }

    func testRollbackAndClearAll() async throws {
        let dir = tempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let repo = ProxyRepository(directory: dir)
        let pre = ProxyConfiguration(http: ProxyEndpoint(enabled: true, host: "127.0.0.1", port: 1087), bypassDomains: ["localhost"])
        let fake = FakeProxyExecutor(state: ["Wi-Fi": pre])
        let service = ProxyService(executor: fake, repository: repo)
        let desired = ProxyConfiguration(http: ProxyEndpoint(enabled: true, host: "127.0.0.1", port: 8888), bypassDomains: ["localhost", "*.local"])
        let snapshot = try await service.apply(desired, to: ["Wi-Fi"])
        let applied = try await service.readConfiguration(for: "Wi-Fi")
        XCTAssertEqual(applied.http.port, 8888)

        try await service.rollback(to: snapshot)
        let restored = try await service.readConfiguration(for: "Wi-Fi")
        XCTAssertEqual(restored.http.port, 1087)
        XCTAssertEqual(restored.bypassDomains, ["localhost"])

        _ = try await service.clearAll(to: ["Wi-Fi"])
        let direct = try await service.readConfiguration(for: "Wi-Fi")
        XCTAssertTrue(direct.isDirect)
        XCTAssertEqual(direct.bypassDomains, [], "直连清空 bypass 列表（Empty）")
    }

    func testListServicesAndApplyToMultipleServices() async throws {
        let dir = tempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let fake = FakeProxyExecutor(state: ["Wi-Fi": .direct, "Thunderbolt Bridge": .direct])
        let service = ProxyService(executor: fake, repository: ProxyRepository(directory: dir))
        let services = try await service.listServices()
        XCTAssertEqual(services.map { $0.name }, ["Wi-Fi", "Thunderbolt Bridge"])
        let desired = ProxyConfiguration(socks: ProxyEndpoint(enabled: true, host: "127.0.0.1", port: 1080), bypassDomains: ["localhost"])
        _ = try await service.apply(desired, to: ["Wi-Fi", "Thunderbolt Bridge"])
        XCTAssertEqual(fake.privilegedBatches.first?.count, 14, "2 服务 × 7 条命令应在一次授权内完成")
        let bridgeConfig = try await service.readConfiguration(for: "Thunderbolt Bridge")
        XCTAssertTrue(desired.normalizedEquals(bridgeConfig))
    }

    // MARK: 审计修复回归（Ponytail P1-4 / P2-5）

    func testApplyAbortsWhenPreReadFails() async throws {
        let dir = tempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let repo = ProxyRepository(directory: dir)
        let pre = ProxyConfiguration(http: ProxyEndpoint(enabled: true, host: "127.0.0.1", port: 1087), bypassDomains: ["localhost"])
        let fake = FakeProxyExecutor(state: ["Wi-Fi": pre])
        fake.failReadFlag = "-getsecurewebproxy"
        let service = ProxyService(executor: fake, repository: repo)
        let desired = ProxyConfiguration(http: ProxyEndpoint(enabled: true, host: "127.0.0.1", port: 8888))
        do {
            _ = try await service.apply(desired, to: ["Wi-Fi"])
            XCTFail("预读失败必须中止写入")
        } catch let error as ProxyServiceError {
            guard case .preReadFailed = error else {
                return XCTFail("错误类型不符：\(error)")
            }
        }
        XCTAssertTrue(fake.privilegedBatches.isEmpty, "预读失败时不得进入提权写入")
        XCTAssertEqual(fake.state["Wi-Fi"]?.http.port, 1087, "用户原配置不得被改动")
        XCTAssertTrue(repo.loadSnapshots().isEmpty)
    }

    func testReadConfigurationsThrowsInsteadOfFakingDirect() async {
        let dir = tempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let fake = FakeProxyExecutor(state: ["Wi-Fi": .direct])
        fake.failReadFlag = "-getproxybypassdomains"
        let service = ProxyService(executor: fake, repository: ProxyRepository(directory: dir))
        do {
            _ = try await service.readConfigurations(for: ["Wi-Fi"])
            XCTFail("读取失败必须抛错，不能返回 .direct")
        } catch {
            XCTAssertTrue(error is ProxyServiceError)
        }
    }

    func testRepositoryFilesAreOwnerOnly() throws {
        let dir = tempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let repo = ProxyRepository(directory: dir)
        XCTAssertTrue(repo.saveProfiles([ProxyProfile(name: "p", configuration: .direct, services: nil)]))
        XCTAssertTrue(repo.appendSnapshot(ProxySnapshot(reason: "r", services: ["Wi-Fi"], configurations: ["Wi-Fi": .direct])))
        XCTAssertNil(repo.lastPersistenceError)
        let attributes = try FileManager.default.attributesOfItem(atPath: dir.path)
        XCTAssertEqual((attributes[.posixPermissions] as? NSNumber)?.intValue, 0o700, "本地数据目录应为 0700")
        for name in ["proxy-profiles.json", "proxy-snapshots.json"] {
            let path = dir.appendingPathComponent(name).path
            let fileAttributes = try FileManager.default.attributesOfItem(atPath: path)
            XCTAssertEqual((fileAttributes[.posixPermissions] as? NSNumber)?.intValue, 0o600, "\(name) 应为 0600")
        }
    }

    func testRepositoryReportsWriteFailureInsteadOfSwallowing() throws {
        // 把目标目录换成一个普通文件，制造不可写场景。
        let root = tempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let blocker = root.appendingPathComponent("blocked")
        try Data("x".utf8).write(to: blocker)
        let repo = ProxyRepository(directory: blocker)
        XCTAssertFalse(repo.saveProfiles([]))
        XCTAssertNotNil(repo.lastPersistenceError, "落盘失败必须可被调用方观察到")
    }
}

// MARK: - DNS 写入（P1-4 DNS 预读失败 / 去重）

/// 模拟 `networksetup -getdnsservers` / `-setdnsservers` 的状态机。
final class FakeDNSServiceExecutor: SystemCommandExecuting, @unchecked Sendable {
    var state: [String: [String]]
    var failRead = false
    /// 前 N 次提权批次返回 `timedOut = true`（用于 AU-03 超时回滚）。
    var timedOutBatchesRemaining = 0
    private(set) var privilegedBatches: [[PrivilegedCommand]] = []
    private let lock = NSLock()

    init(state: [String: [String]]) {
        self.state = state
    }

    func run(_ tool: SystemTool, arguments: [String], timeout: TimeInterval) async throws -> CommandResult {
        lock.withLock {
            guard arguments.first == "-getdnsservers", arguments.count == 2 else {
                return CommandResult(executable: tool.rawValue, arguments: arguments, exitCode: 1, stdout: "", stderr: "unsupported")
            }
            if failRead {
                return CommandResult(executable: tool.rawValue, arguments: arguments, exitCode: 1, stdout: "", stderr: "** Error: Command timed out.")
            }
            let servers = state[arguments[1]] ?? []
            let output = servers.isEmpty ? "There aren't any DNS Servers set on \(arguments[1]).\n" : servers.joined(separator: "\n") + "\n"
            return CommandResult(executable: tool.rawValue, arguments: arguments, exitCode: 0, stdout: output, stderr: "")
        }
    }

    func runPrivileged(_ tool: SystemTool, arguments: [String], timeout: TimeInterval) async throws -> CommandResult {
        try await runPrivilegedBatch([PrivilegedCommand(tool: tool, arguments: arguments)], timeout: timeout)
    }

    func runPrivilegedBatch(_ commands: [PrivilegedCommand], timeout: TimeInterval) async throws -> CommandResult {
        lock.withLock {
            privilegedBatches.append(commands)
            if timedOutBatchesRemaining > 0 {
                timedOutBatchesRemaining -= 1
                return CommandResult(executable: "fake(privileged)", arguments: [], exitCode: -1, stdout: "", stderr: "", timedOut: true)
            }
            for command in commands where command.tool == .networksetup {
                let args = command.arguments
                guard args.first == "-setdnsservers", args.count >= 3 else { continue }
                let rest = Array(args.dropFirst(2))
                state[args[1]] = (rest == ["Empty"]) ? [] : rest
            }
            return CommandResult(executable: "fake(privileged)", arguments: [], exitCode: 0, stdout: "", stderr: "")
        }
    }
}

final class DNSServiceTests: XCTestCase {

    func testSetDNSDeduplicatesPreservingOrder() async throws {
        let fake = FakeDNSServiceExecutor(state: ["Wi-Fi": ["192.168.1.1"]])
        let service = NetworkInfoService(executor: fake)
        try await service.setDNSServers(["1.1.1.1", "8.8.8.8", "1.1.1.1"], for: ["Wi-Fi"])
        XCTAssertEqual(fake.privilegedBatches.first?.first?.arguments, ["-setdnsservers", "Wi-Fi", "1.1.1.1", "8.8.8.8"])
        XCTAssertEqual(fake.state["Wi-Fi"], ["1.1.1.1", "8.8.8.8"], "重复项不得进入命令，否则读回去重会误判为不一致")
    }

    func testSetDNSAbortsWhenPreReadFails() async {
        let fake = FakeDNSServiceExecutor(state: ["Wi-Fi": ["192.168.1.1"]])
        fake.failRead = true
        let service = NetworkInfoService(executor: fake)
        do {
            try await service.setDNSServers(["1.1.1.1"], for: ["Wi-Fi"])
            XCTFail("预读失败必须中止写入")
        } catch let error as NetworkServiceError {
            guard case .preReadFailed = error else {
                return XCTFail("错误类型不符：\(error)")
            }
        } catch {
            XCTFail("错误类型不符：\(error)")
        }
        XCTAssertTrue(fake.privilegedBatches.isEmpty, "预读失败时不得写入 DNS")
        XCTAssertEqual(fake.state["Wi-Fi"], ["192.168.1.1"], "用户静态 DNS 不得被清空")
    }

    func testReadDNSServersThrowsInsteadOfReturningEmpty() async {
        let fake = FakeDNSServiceExecutor(state: ["Wi-Fi": []])
        fake.failRead = true
        let service = NetworkInfoService(executor: fake)
        do {
            _ = try await service.readDNSServers(for: ["Wi-Fi"])
            XCTFail("读取失败必须抛错（空数组的含义是 DHCP）")
        } catch {
            XCTAssertTrue(error is NetworkServiceError)
        }
    }

    func testResetToDHCPWritesEmpty() async throws {
        let fake = FakeDNSServiceExecutor(state: ["Wi-Fi": ["192.168.1.1"]])
        let service = NetworkInfoService(executor: fake)
        try await service.resetDNSToDHCP(for: ["Wi-Fi"])
        XCTAssertEqual(fake.privilegedBatches.first?.first?.arguments, ["-setdnsservers", "Wi-Fi", "Empty"])
        XCTAssertEqual(fake.state["Wi-Fi"], [])
    }
}
