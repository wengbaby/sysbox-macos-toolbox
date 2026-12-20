import XCTest
@testable import MacToolboxCore

// MARK: - AU2-01：IPv6 Ping 路由到 `/sbin/ping6`

/// 记录 (tool, arguments) 的诊断执行器替身。
final class RecordingPingExecutor: SystemCommandExecuting, @unchecked Sendable {
    struct Call: Equatable {
        let tool: SystemTool
        let arguments: [String]
        let timeout: TimeInterval
    }

    private(set) var calls: [Call] = []
    private let reply: String
    private let lock = NSLock()

    init(reply: String = "") {
        self.reply = reply
    }

    func run(_ tool: SystemTool, arguments: [String], timeout: TimeInterval) async throws -> CommandResult {
        lock.withLock { calls.append(Call(tool: tool, arguments: arguments, timeout: timeout)) }
        return CommandResult(executable: tool.rawValue, arguments: arguments, exitCode: 0, stdout: reply, stderr: "")
    }

    func runPrivileged(_ tool: SystemTool, arguments: [String], timeout: TimeInterval) async throws -> CommandResult {
        CommandResult(executable: tool.rawValue, arguments: arguments, exitCode: 0, stdout: "", stderr: "")
    }

    func runPrivilegedBatch(_ commands: [PrivilegedCommand], timeout: TimeInterval) async throws -> CommandResult {
        CommandResult(executable: "fake(privileged)", arguments: [], exitCode: 0, stdout: "", stderr: "")
    }
}

final class IPv6PingRoutingTests: XCTestCase {

    func testIPv6TargetRoutesToPing6WithoutMillisecondFlag() async {
        let executor = RecordingPingExecutor()
        let service = NetworkInfoService(executor: executor)
        _ = await service.ping("2606:4700:4700::1111", count: 3)

        XCTAssertEqual(executor.calls.count, 1)
        XCTAssertEqual(executor.calls.first?.tool, .ping6, "IPv6 目标必须走 ping6（/sbin/ping 只支持 IPv4）")
        // ping6 没有 `-W` 毫秒参数：多传会被它当成非法选项直接失败。
        XCTAssertEqual(executor.calls.first?.arguments, ["-c", "3", "2606:4700:4700::1111"])
    }

    func testLoopbackIPv6RoutesToPing6() async {
        let executor = RecordingPingExecutor()
        let service = NetworkInfoService(executor: executor)
        _ = await service.ping("::1", count: 1)
        XCTAssertEqual(executor.calls.first?.tool, .ping6)
        XCTAssertEqual(executor.calls.first?.arguments, ["-c", "1", "::1"])
    }

    func testIPv4AndHostnameKeepUsingPing() async {
        let executor = RecordingPingExecutor()
        let service = NetworkInfoService(executor: executor)
        _ = await service.ping("1.1.1.1", count: 2)
        _ = await service.ping("example.com", count: 2)

        XCTAssertEqual(executor.calls.count, 2)
        XCTAssertEqual(executor.calls[0].tool, .ping)
        XCTAssertEqual(executor.calls[0].arguments, ["-c", "2", "-W", "1000", "1.1.1.1"])
        XCTAssertEqual(executor.calls[1].tool, .ping)
        XCTAssertEqual(executor.calls[1].arguments, ["-c", "2", "-W", "1000", "example.com"])
    }

    func testInvalidTargetRunsNothing() async {
        let executor = RecordingPingExecutor()
        let service = NetworkInfoService(executor: executor)
        let result = await service.ping("127.0.0.1; touch /tmp/pwn", count: 1)
        XCTAssertTrue(executor.calls.isEmpty, "非法目标不得触发任何命令")
        XCTAssertEqual(result.packetLossPercent, 100, accuracy: 0.001)
    }

    func testPing6ReadonlyToolIsNotPrivileged() {
        XCTAssertFalse(SystemTool.privilegedAllowed.contains(.ping6), "ping6 是只读工具，不得进入提权白名单")
        XCTAssertEqual(SystemTool.ping6.rawValue, "/sbin/ping6")
    }

    func testPing6SampleOutputParsesLossAndLatency() {
        // macOS `ping6 ::1` 真实输出：统计行是 `std-dev`，回包行是 `hlim=`。
        let output = """
        PING6(56=40+8+8 bytes) ::1 --> ::1
        16 bytes from ::1, icmp_seq=0 hlim=64 time=0.098 ms
        16 bytes from ::1, icmp_seq=1 hlim=64 time=0.048 ms

        --- ::1 ping6 statistics ---
        2 packets transmitted, 2 packets received, 0.0% packet loss
        round-trip min/avg/max/std-dev = 0.048/0.073/0.098/0.025 ms
        """
        let result = PingOutputParser.parse(output: output, target: "::1")
        XCTAssertEqual(result.transmitted, 2)
        XCTAssertEqual(result.received, 2)
        XCTAssertEqual(result.packetLossPercent, 0, accuracy: 0.001)
        XCTAssertEqual(result.minMs ?? 0, 0.048, accuracy: 0.0001)
        XCTAssertEqual(result.avgMs ?? 0, 0.073, accuracy: 0.0001)
        XCTAssertEqual(result.maxMs ?? 0, 0.098, accuracy: 0.0001)
        XCTAssertEqual(result.stddevMs ?? 0, 0.025, accuracy: 0.0001)
        XCTAssertTrue(result.succeeded)
    }

    func testPing6TotalLossSample() {
        let output = """
        PING6(56=40+8+8 bytes) ::1 --> 2606:4700:4700::1111

        --- 2606:4700:4700::1111 ping6 statistics ---
        3 packets transmitted, 0 packets received, 100.0% packet loss
        """
        let result = PingOutputParser.parse(output: output, target: "2606:4700:4700::1111")
        XCTAssertEqual(result.transmitted, 3)
        XCTAssertEqual(result.received, 0)
        XCTAssertEqual(result.packetLossPercent, 100, accuracy: 0.001)
        XCTAssertFalse(result.succeeded)
        XCTAssertNil(result.avgMs)
    }

    func testIPv4ParserRegressionKeepsStddev() {
        // IPv4 的 `stddev` 拼写不得因为兼容 ping6 而回归。
        let output = """
        --- 1.1.1.1 ping statistics ---
        1 packets transmitted, 1 packets received, 0.0% packet loss
        round-trip min/avg/max/stddev = 12.1/12.1/12.1/0.000 ms
        """
        let result = PingOutputParser.parse(output: output, target: "1.1.1.1")
        XCTAssertEqual(result.avgMs ?? 0, 12.1, accuracy: 0.0001)
        XCTAssertEqual(result.stddevMs ?? 0, 0.000, accuracy: 0.0001)
    }

    /// 真实回环（只读）冒烟：确认 `/sbin/ping6 -c 1 ::1` 的参数形状被系统接受、输出可解析。
    func testPing6LoopbackSmoke() async throws {
        let result = try await SafeProcessRunner().run(.ping6, ["-c", "1", "::1"], timeout: 10)
        XCTAssertFalse(result.timedOut)
        XCTAssertEqual(result.exitCode, 0, "ping6 ::1 应成功：\(result.stderr)")
        let parsed = PingOutputParser.parse(output: result.stdout, target: "::1")
        XCTAssertEqual(parsed.received, 1)
        XCTAssertEqual(parsed.packetLossPercent, 0, accuracy: 0.001)
        XCTAssertNotNil(parsed.avgMs, "ping6 统计行必须被解析出延迟")
    }
}

// MARK: - AU2-02：执行器高吞吐排水无乱序、超时不阻塞

final class ProcessRunnerStressTests: XCTestCase {

    private let chunkSize = 64 * 1024
    /// AU-10 回归连续跑 20 次（PRD AU2-02 验收标准）。
    private let repetitions = 20

    private func makeFile(bytes: Int) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("sysbox-v100-\(UUID().uuidString).bin")
        try Data(repeating: 0x61, count: bytes).write(to: url)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    func testLargeStdoutIsByteExactTwentyTimes() async throws {
        let bytes = 2_621_440 // 2.5 MiB，超过 2 MB
        let file = try makeFile(bytes: bytes)
        let runner = SafeProcessRunner()
        for iteration in 1...repetitions {
            let result = try await runner.runForTesting(executable: "/bin/cat", arguments: [file.path], timeout: 60)
            XCTAssertFalse(result.timedOut, "第 \(iteration) 轮超时")
            XCTAssertEqual(result.stdout.utf8.count, bytes, "第 \(iteration) 轮尾部字节丢失")
            XCTAssertFalse(result.outputTruncated, "第 \(iteration) 轮被误判截断")
        }
    }

    func testInterleavedStreamsAreByteExactTwentyTimes() async throws {
        let file = try makeFile(bytes: chunkSize)
        let script = "i=0; while [ $i -lt 16 ]; do cat '\(file.path)'; cat '\(file.path)' >&2; i=$((i+1)); done"
        let runner = SafeProcessRunner()
        for iteration in 1...repetitions {
            let result = try await runner.runForTesting(executable: "/bin/sh", arguments: ["-c", script], timeout: 60)
            XCTAssertEqual(result.stdout.utf8.count, 16 * chunkSize, "第 \(iteration) 轮 stdout 字节数不符")
            XCTAssertEqual(result.stderr.utf8.count, 16 * chunkSize, "第 \(iteration) 轮 stderr 字节数不符")
        }
    }

    func testTimeoutReturnsPromptlyWithoutBlocking() async throws {
        let runner = SafeProcessRunner()
        for iteration in 1...5 {
            let started = Date()
            let result = try await runner.run(.sleep, arguments: ["30"], timeout: 1)
            let elapsed = Date().timeIntervalSince(started)
            XCTAssertTrue(result.timedOut, "第 \(iteration) 轮必须标记超时")
            // 1s 超时 + terminate 0.25s + SIGKILL 1s 的最坏预算，留 0.5s 余量。
            XCTAssertLessThanOrEqual(elapsed, 2.75, "第 \(iteration) 轮超时返回耗时 \(elapsed)s，违反不阻塞要求")
        }
    }

    func testTimeoutWithGrandchildHoldingPipeDoesNotHang() async throws {
        // 孙进程持有 stdout 写端：旧实现里 readDataToEndOfFile/waitUntilExit 会永久阻塞。
        let script = "(sleep 20) & echo started"
        let started = Date()
        let result = try await SafeProcessRunner().runForTesting(
            executable: "/bin/sh",
            arguments: ["-c", script],
            timeout: 1
        )
        let elapsed = Date().timeIntervalSince(started)
        XCTAssertLessThanOrEqual(elapsed, 2.75, "孙进程持有写端时不得阻塞：\(elapsed)s")
        XCTAssertEqual(result.stdout, "started\n")
    }
}

// MARK: - NR-01：提权白名单精确校验

final class NetworkRepairWhitelistTests: XCTestCase {

    private func validate(_ tool: SystemTool, _ arguments: [String]) throws {
        try SafeProcessRunner.validatePrivileged(PrivilegedCommand(tool: tool, arguments: arguments))
    }

    private func assertInvalid(_ tool: SystemTool, _ arguments: [String], _ message: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try validate(tool, arguments), message, file: file, line: line) { error in
            guard case CommandError.invalidArgument = error else {
                return XCTFail("\(message)：应为 invalidArgument，实际 \(error)", file: file, line: line)
            }
        }
    }

    // MARK: ipconfig

    func testIPConfigDHCPRenewAllowed() {
        XCTAssertNoThrow(try validate(.ipconfig, ["set", "en0", "DHCP"]))
        XCTAssertNoThrow(try validate(.ipconfig, ["set", "en1", "DHCP"]))
        XCTAssertNoThrow(try validate(.ipconfig, ["set", "en12", "DHCP"]))
    }

    func testIPConfigOutOfBoundsRejected() {
        assertInvalid(.ipconfig, ["set", "utun0", "DHCP"], "ipconfig 不得作用于隧道接口")
        assertInvalid(.ipconfig, ["set", "en0", "BOOTP"], "只允许 DHCP")
        assertInvalid(.ipconfig, ["set", "en0", "NONE"], "只允许 DHCP")
        assertInvalid(.ipconfig, ["set", "en123", "DHCP"], "网卡号超过 2 位")
        assertInvalid(.ipconfig, ["set", "bridge0", "DHCP"], "非 en 网卡")
        assertInvalid(.ipconfig, ["set", "en0", "DHCP", "extra"], "多余参数")
        assertInvalid(.ipconfig, ["get", "en0"], "只允许 set 子命令")
        assertInvalid(.ipconfig, ["set", "en0; rm -rf /", "DHCP"], "注入串")
    }

    // MARK: route delete

    func testRouteDeleteAllowedShapes() {
        XCTAssertNoThrow(try validate(.route, ["-n", "delete", "-net", "0.0.0.0/1", "-interface", "utun3"]))
        XCTAssertNoThrow(try validate(.route, ["-n", "delete", "-net", "128.0.0.0/1", "-interface", "utun3"]))
        XCTAssertNoThrow(try validate(.route, ["-n", "delete", "-net", "198.18.0.0/15", "-interface", "utun0"]))
        XCTAssertNoThrow(try validate(.route, ["-n", "delete", "-net", "198.18.0.0/16", "-interface", "utun12"]))
        XCTAssertNoThrow(try validate(.route, ["-n", "delete", "default", "-interface", "utun3"]))
    }

    func testRouteDeleteOutOfBoundsRejected() {
        assertInvalid(.route, ["-n", "delete", "default", "-interface", "en0"], "默认路由不得删除物理网卡")
        assertInvalid(.route, ["-n", "delete", "-net", "10.0.0.0/8", "-interface", "utun0"], "任意网段不得删除")
        assertInvalid(.route, ["-n", "delete", "-net", "0.0.0.0/0", "-interface", "utun0"], "未在白名单的 CIDR")
        assertInvalid(.route, ["-n", "delete", "-net", "198.18.0.0/24", "-interface", "utun0"], "未在白名单的 CIDR")
        assertInvalid(.route, ["-n", "delete", "-net", "0.0.0.0/1", "-interface", "en0"], "只允许 utun 接口")
        assertInvalid(.route, ["-n", "delete", "-net", "0.0.0.0/1", "-interface", "utun123"], "接口号超过 2 位")
        assertInvalid(.route, ["-n", "delete", "-net", "0.0.0.0/1", "-interface", "utun"], "缺少接口号")
        assertInvalid(.route, ["delete", "-net", "0.0.0.0/1", "-interface", "utun0"], "缺 -n")
        assertInvalid(.route, ["-n", "add", "-net", "0.0.0.0/1", "-interface", "utun0"], "只允许 delete")
        assertInvalid(.route, ["-n", "delete", "0.0.0.0/1", "-interface", "utun0"], "缺 -net")
        assertInvalid(.route, ["-n", "delete", "-net", "0.0.0.0/1", "utun0"], "缺 -interface")
        assertInvalid(.route, ["-n", "delete", "-net", "0.0.0.0/1", "-interface", "utun0", "-blackhole"], "多余参数")
        assertInvalid(.route, ["-n", "flush"], "不得 flush 整表")
    }

    // MARK: killall

    func testKillallWhitelistExpandedToThreeExactSets() {
        XCTAssertNoThrow(try validate(.killall, ["-HUP", "mDNSResponder"]))
        XCTAssertNoThrow(try validate(.killall, ["-TERM", "mDNSResponder"]))
        XCTAssertNoThrow(try validate(.killall, ["-TERM", "configd"]))
    }

    func testKillallOutOfBoundsRejected() {
        assertInvalid(.killall, ["-TERM", "Finder"], "任意进程不得重启")
        assertInvalid(.killall, ["-9", "configd"], "只允许 -HUP / -TERM")
        assertInvalid(.killall, ["-KILL", "mDNSResponder"], "只允许 -HUP / -TERM")
        assertInvalid(.killall, ["-HUP", "configd"], "configd 只允许 -TERM")
        assertInvalid(.killall, ["-TERM", "mDNSResponder", "-v"], "多余参数")
        assertInvalid(.killall, ["mDNSResponder"], "缺信号")
        assertInvalid(.killall, ["-TERM", "mDNSResponder "], "尾随空格不是同一字面量")
    }

    // MARK: networksetup 服务启停

    func testNetworkServiceEnabledAllowed() {
        XCTAssertNoThrow(try validate(.networksetup, ["-setnetworkserviceenabled", "Wi-Fi", "off"]))
        XCTAssertNoThrow(try validate(.networksetup, ["-setnetworkserviceenabled", "USB 10/100/1000 LAN", "on"]))
    }

    func testNetworkServiceEnabledOutOfBoundsRejected() {
        assertInvalid(.networksetup, ["-setnetworkserviceenabled", "Wi-Fi", "yes"], "状态只允许 on/off")
        assertInvalid(.networksetup, ["-setnetworkserviceenabled", "Wi-Fi"], "缺状态")
        assertInvalid(.networksetup, ["-setnetworkserviceenabled", "Wi-Fi", "on", "x"], "多余参数")
        assertInvalid(.networksetup, ["-setnetworkserviceenabled", "-Wi-Fi", "on"], "服务名不得以 - 开头")
        assertInvalid(.networksetup, ["-setnetworkserviceenabled", "Wi-Fi; reboot", "on"], "注入串")
    }

    // MARK: 白名单覆盖面

    func testRepairToolsArePrivilegedAndPing6IsNot() {
        XCTAssertTrue(SystemTool.privilegedAllowed.contains(.ipconfig))
        XCTAssertTrue(SystemTool.privilegedAllowed.contains(.route))
        XCTAssertTrue(SystemTool.privilegedAllowed.contains(.killall))
        XCTAssertFalse(SystemTool.privilegedAllowed.contains(.ping6))
        XCTAssertEqual(SystemTool.ipconfig.rawValue, "/usr/sbin/ipconfig")
    }

    /// 回归护栏：白名单里的每个绝对路径都必须真实存在且可执行。
    /// （曾经把 `dscacheutil` 写成 `/usr/sbin/dscacheutil`，在 macOS 26 上直接 launchFailed。）
    func testEveryWhitelistedToolPathExistsAndIsExecutable() {
        let fileManager = FileManager.default
        for tool in SystemTool.allCases {
            var isDirectory: ObjCBool = false
            XCTAssertTrue(fileManager.fileExists(atPath: tool.rawValue, isDirectory: &isDirectory), "白名单路径不存在：\(tool) → \(tool.rawValue)")
            XCTAssertFalse(isDirectory.boolValue, "白名单路径是目录：\(tool.rawValue)")
            XCTAssertTrue(fileManager.isExecutableFile(atPath: tool.rawValue), "白名单路径不可执行：\(tool.rawValue)")
        }
        XCTAssertEqual(SystemTool.dscacheutil.rawValue, "/usr/bin/dscacheutil", "dscacheutil 真实路径在 /usr/bin")
    }

    func testValidatorHelpers() {
        XCTAssertTrue(InputValidator.isValidBSDDevice("en0"))
        XCTAssertTrue(InputValidator.isValidBSDDevice("en99"))
        XCTAssertFalse(InputValidator.isValidBSDDevice("en100"))
        XCTAssertFalse(InputValidator.isValidBSDDevice("en"))
        XCTAssertFalse(InputValidator.isValidBSDDevice("EN0"))
        XCTAssertFalse(InputValidator.isValidBSDDevice("en0 "))

        XCTAssertTrue(InputValidator.isValidTunnelInterface("utun0"))
        XCTAssertTrue(InputValidator.isValidTunnelInterface("utun12"))
        XCTAssertFalse(InputValidator.isValidTunnelInterface("utun123"))
        XCTAssertFalse(InputValidator.isValidTunnelInterface("en0"))
        XCTAssertFalse(InputValidator.isValidTunnelInterface("utunX"))

        XCTAssertTrue(InputValidator.isRepairRouteCIDR("0.0.0.0/1"))
        XCTAssertTrue(InputValidator.isRepairRouteCIDR("198.18.0.0/16"))
        XCTAssertFalse(InputValidator.isRepairRouteCIDR("10.0.0.0/8"))
        XCTAssertFalse(InputValidator.isRepairRouteCIDR("default"))
    }
}

// AU2-01.8：scoped IPv6 也必须拒绝（UI 与 Core 一致）。
final class ScopedIPv6RejectTests: XCTestCase {
    func testScopedIPv6Rejected() {
        XCTAssertFalse(InputValidator.isValidIPv6("fe80::1%en0"))
        XCTAssertFalse(InputValidator.isValidDiagnosticTarget("fe80::1%en0"))
        XCTAssertFalse(InputValidator.isValidIPAddress("::1%lo0"))
    }
}
