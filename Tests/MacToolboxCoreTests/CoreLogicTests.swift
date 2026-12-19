import XCTest
@testable import MacToolboxCore

final class ValidatorAndQuotingTests: XCTestCase {

    func testPortParsingAndValidation() {
        XCTAssertEqual(InputValidator.parsePort("8080"), 8080)
        XCTAssertEqual(InputValidator.parsePort(" 65535 "), 65535)
        XCTAssertNil(InputValidator.parsePort("0"))
        XCTAssertNil(InputValidator.parsePort("65536"))
        XCTAssertNil(InputValidator.parsePort("80; rm -rf /"))
        XCTAssertNil(InputValidator.parsePort("abc"))
        XCTAssertTrue(InputValidator.isValidPort(1))
        XCTAssertFalse(InputValidator.isValidPort(0))
    }

    func testHostValidation() {
        XCTAssertTrue(InputValidator.isValidHost("127.0.0.1"))
        XCTAssertTrue(InputValidator.isValidHost("localhost"))
        XCTAssertTrue(InputValidator.isValidHost("::1"))
        XCTAssertTrue(InputValidator.isValidHost("proxy.example.com"))
        XCTAssertTrue(InputValidator.isValidHost("127.0.0.1"), "纯 IP 合法")
        XCTAssertFalse(InputValidator.isValidHost(""))
        XCTAssertFalse(InputValidator.isValidHost("127.0.0.1; touch /tmp/pwn"))
        XCTAssertFalse(InputValidator.isValidHost("http://evil.com"))
        XCTAssertFalse(InputValidator.isValidHost("bad host"))
        XCTAssertFalse(InputValidator.isValidHost("-leading.example.com"))
        XCTAssertFalse(InputValidator.isValidHost("host$(whoami)"))
    }

    func testDiagnosticTargetRejectsInjection() {
        // AC-07：`127.0.0.1; touch /tmp/pwn` 必须被拒绝
        XCTAssertFalse(InputValidator.isValidDiagnosticTarget("127.0.0.1; touch /tmp/pwn"))
        XCTAssertFalse(InputValidator.isValidDiagnosticTarget("example.com && id"))
        XCTAssertFalse(InputValidator.isValidDiagnosticTarget("`id`"))
        XCTAssertFalse(InputValidator.isValidDiagnosticTarget("127.0.0.1\nrm -rf /"))
        XCTAssertFalse(InputValidator.isValidDiagnosticTarget("example.com -c 1000"))
        XCTAssertTrue(InputValidator.isValidDiagnosticTarget("127.0.0.1"))
        XCTAssertTrue(InputValidator.isValidDiagnosticTarget("apple.com"))
        XCTAssertTrue(InputValidator.isValidDiagnosticTarget("fe80::1"))
        XCTAssertFalse(InputValidator.isValidDiagnosticTarget(""))
    }

    func testPACURLValidation() {
        XCTAssertTrue(InputValidator.isValidPACURL("http://127.0.0.1:8080/proxy.pac"))
        XCTAssertTrue(InputValidator.isValidPACURL("https://example.com/a.pac?x=1"))
        XCTAssertTrue(InputValidator.isValidPACURL("file:///Users/me/proxy.pac"))
        XCTAssertTrue(InputValidator.isValidPACURL("http://[::1]:8080/p.pac"))
        XCTAssertFalse(InputValidator.isValidPACURL("javascript:alert(1)"))
        XCTAssertFalse(InputValidator.isValidPACURL("ftp://example.com/p.pac"))
        XCTAssertFalse(InputValidator.isValidPACURL("http://example.com/p.pac; rm -rf /"))
        XCTAssertFalse(InputValidator.isValidPACURL("http://example.com/a b.pac"))
        XCTAssertFalse(InputValidator.isValidPACURL(""))
    }

    func testBypassEntryValidation() {
        XCTAssertTrue(InputValidator.isValidBypassEntry("localhost"))
        XCTAssertTrue(InputValidator.isValidBypassEntry("*.local"))
        XCTAssertTrue(InputValidator.isValidBypassEntry("127.0.0.0/8"))
        XCTAssertTrue(InputValidator.isValidBypassEntry("192.168.*"))
        XCTAssertTrue(InputValidator.isValidBypassEntry("::1"))
        XCTAssertTrue(InputValidator.isValidBypassEntry("fe80::/10"))
        XCTAssertFalse(InputValidator.isValidBypassEntry("foo; touch /tmp/x"))
        XCTAssertFalse(InputValidator.isValidBypassEntry("foo\nbar"))
        XCTAssertFalse(InputValidator.isValidBypassEntry("*.local' or '1'='1"))
        XCTAssertFalse(InputValidator.isValidBypassEntry(".."))
    }

    func testParseBypassDomains() {
        let output = "localhost\n127.0.0.0/8\n::1\n10.10.10.0/24\nbad;rm -rf\n"
        let parsed = InputValidator.parseBypassDomains(output)
        XCTAssertEqual(parsed, ["localhost", "127.0.0.0/8", "::1", "10.10.10.0/24"])
        XCTAssertEqual(InputValidator.parseBypassDomains("There aren't any bypass domains set on Wi-Fi."), [])
        XCTAssertEqual(InputValidator.parseBypassDomains(""), [])
    }

    func testServiceLabelAndPathValidation() {
        XCTAssertTrue(InputValidator.isValidServiceName("Wi-Fi"))
        XCTAssertTrue(InputValidator.isValidServiceName("USB 10/100/1000 LAN"))
        XCTAssertFalse(InputValidator.isValidServiceName(""))
        XCTAssertFalse(InputValidator.isValidServiceName("-setwebproxy"))
        XCTAssertFalse(InputValidator.isValidServiceName("Wi-Fi\nrm -rf /"))
        XCTAssertTrue(InputValidator.isValidLaunchLabel("com.example.agent-1"))
        XCTAssertFalse(InputValidator.isValidLaunchLabel("com.example agent"))
        XCTAssertFalse(InputValidator.isValidLaunchLabel(";rm"))
        XCTAssertTrue(InputValidator.isValidAbsolutePath("/usr/bin/true"))
        XCTAssertFalse(InputValidator.isValidAbsolutePath("/usr/../etc/passwd"))
        XCTAssertFalse(InputValidator.isValidAbsolutePath("relative/path"))
        XCTAssertFalse(InputValidator.isExecutableFile("/usr/../etc/passwd"))
        XCTAssertTrue(InputValidator.isExecutableFile("/usr/bin/true"))
    }

    func testDNSServerValidation() {
        XCTAssertTrue(InputValidator.isValidDNSServer("223.5.5.5"))
        XCTAssertTrue(InputValidator.isValidDNSServer("2400:3200::1"))
        XCTAssertFalse(InputValidator.isValidDNSServer("223.5.5.5; id"))
        XCTAssertFalse(InputValidator.isValidDNSServer("223.5.5.5:53"))
        XCTAssertFalse(InputValidator.isValidDNSServer("Empty"))
        XCTAssertTrue(InputValidator.isValidDNSType("aaaa"))
        XCTAssertFalse(InputValidator.isValidDNSType("AXFR"))
    }

    func testShellQuotingBlocksInjection() throws {
        let quoted = try ShellQuoting.posixSingleQuote("abc'; touch /tmp/pwn; echo '")
        XCTAssertEqual(quoted, "'abc'\\''; touch /tmp/pwn; echo '\\'''")
        let joined = try ShellQuoting.join("/usr/bin/x", ["a b", "c'd", "$(id)"])
        XCTAssertEqual(joined, "/usr/bin/x 'a b' 'c'\\''d' '$(id)'")
        XCTAssertThrowsError(try ShellQuoting.posixSingleQuote("bad\nline"))
        XCTAssertThrowsError(try ShellQuoting.posixSingleQuote("bad\0byte"))
        XCTAssertEqual(ShellQuoting.appleScriptEscaped("a\"b\\c"), "a\\\"b\\\\c")
    }

    func testPrivilegedCommandValidation() {
        XCTAssertThrowsError(try SafeProcessRunner.validatePrivileged(PrivilegedCommand(tool: .ps, arguments: ["aux"]))) { error in
            guard case CommandError.toolNotAllowed = error else { return XCTFail("应为未授权工具") }
        }
        XCTAssertThrowsError(try SafeProcessRunner.validatePrivileged(PrivilegedCommand(tool: .launchctl, arguments: ["submit", "job"])))
        XCTAssertNoThrow(try SafeProcessRunner.validatePrivileged(PrivilegedCommand(tool: .launchctl, arguments: ["bootstrap", "gui/501", "/tmp/x.plist"])))
        XCTAssertNoThrow(try SafeProcessRunner.validatePrivileged(PrivilegedCommand(tool: .kill, arguments: ["-TERM", "1234"])))
        XCTAssertThrowsError(try SafeProcessRunner.validatePrivileged(PrivilegedCommand(tool: .kill, arguments: ["-9", "1"])))
        XCTAssertThrowsError(try SafeProcessRunner.validatePrivileged(PrivilegedCommand(tool: .kill, arguments: ["-TERM", "1"])))
        XCTAssertThrowsError(try SafeProcessRunner.validatePrivileged(PrivilegedCommand(tool: .kill, arguments: ["-TERM", "123\n"])))
        XCTAssertNoThrow(try SafeProcessRunner.validatePrivileged(PrivilegedCommand(tool: .networksetup, arguments: ["-setwebproxy", "Wi-Fi", "127.0.0.1", "8888"])))
    }

    // MARK: 审计修复回归（Ponytail P1-3 / P1-6 / P2-1 / P2-2 / P2-6）

    func testTrailingNewlineIsRejectedByAnchoredPatterns() {
        // 回归守卫：标签/主机名只允许整串匹配，尾随换行不得通过（改用 \A...\z 后行为保持不变）。
        XCTAssertFalse(InputValidator.isValidLaunchLabel("com.foo\n"))
        XCTAssertFalse(InputValidator.isValidLaunchLabel("com.foo\nbar"))
        XCTAssertTrue(InputValidator.isValidLaunchLabel("com.foo.bar"))
        XCTAssertFalse(InputValidator.isValidHostname("example.com\n"))
        XCTAssertTrue(InputValidator.isValidHostname("example.com"))
        XCTAssertFalse(InputValidator.isValidHost("example.com\n"))
    }

    func testBypassEntryRejectsLeadingDashAndLeadingSpace() {
        XCTAssertTrue(InputValidator.isValidBypassEntry("localhost"))
        XCTAssertTrue(InputValidator.isValidBypassEntry("*.local"))
        XCTAssertTrue(InputValidator.isValidBypassEntry("10.0.0.0/8"))
        // 前导 `-` 会被 networksetup 当成新选项（选项注入）。
        XCTAssertFalse(InputValidator.isValidBypassEntry("-setwebproxy"))
        XCTAssertFalse(InputValidator.isValidBypassEntry("-Empty"))
        // 不做静默 trim：带前后空白的条目与写回系统的字符串不一致。
        XCTAssertFalse(InputValidator.isValidBypassEntry(" localhost"))
        XCTAssertFalse(InputValidator.isValidBypassEntry("localhost "))
        XCTAssertFalse(InputValidator.isValidBypassEntry("foo; touch /tmp/x"))
        XCTAssertEqual(InputValidator.parseBypassDomains("localhost\n-setsocksfirewallproxy\n127.0.0.0/8\n"), ["localhost", "127.0.0.0/8"])
    }

    func testPACURLRejectsUserInfoAndUnsafeFileURLs() {
        XCTAssertTrue(InputValidator.isValidPACURL("http://127.0.0.1:8080/proxy.pac"))
        XCTAssertTrue(InputValidator.isValidPACURL("https://example.com/a.pac?x=1"))
        XCTAssertTrue(InputValidator.isValidPACURL("file:///Users/me/proxy.pac"))
        XCTAssertTrue(InputValidator.isValidPACURL("file://localhost/Users/me/proxy.pac"))
        // 内嵌凭据会随快照 JSON/错误日志落盘。
        XCTAssertFalse(InputValidator.isValidPACURL("https://user:pass@example.com/a.pac"))
        XCTAssertFalse(InputValidator.isValidPACURL("https://user@example.com/a.pac"))
        // 静默 trim 会让界面显示与实际写入不一致。
        XCTAssertFalse(InputValidator.isValidPACURL(" http://example.com/a.pac"))
        XCTAssertFalse(InputValidator.isValidPACURL("http://example.com/a.pac "))
        // file:// 只允许本机路径，且不允许目录穿越。
        XCTAssertFalse(InputValidator.isValidPACURL("file://evil.example.com/etc/passwd"))
        XCTAssertFalse(InputValidator.isValidPACURL("file:///../../etc/passwd"))
        XCTAssertFalse(InputValidator.isValidPACURL("javascript:alert(1)"))
    }

    func testExecutableFileRejectsSpecialFilesAndFollowsSafeSymlinks() throws {
        XCTAssertTrue(InputValidator.isExecutableFile("/usr/bin/true"))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("sysbox-link-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let link = directory.appendingPathComponent("true-link")
        try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: "/usr/bin/true")
        // Homebrew 的 bin 本身就是软链：解析到常规可执行文件后应通过。
        XCTAssertTrue(InputValidator.isExecutableFile(link.path), "指向常规可执行文件的软链应被允许（Homebrew 场景）")

        // FIFO 必须被拒绝：否则可以把 /dev 里的特殊文件写成 LaunchAgent 目标。
        let fifo = directory.appendingPathComponent("pipe")
        XCTAssertEqual(mkfifo(fifo.path, 0o600), 0)
        XCTAssertFalse(InputValidator.isExecutableFile(fifo.path), "FIFO 不是常规文件")
        let fifoLink = directory.appendingPathComponent("pipe-link")
        try FileManager.default.createSymbolicLink(atPath: fifoLink.path, withDestinationPath: fifo.path)
        XCTAssertFalse(InputValidator.isExecutableFile(fifoLink.path), "指向 FIFO 的软链必须被拒绝")

        // 环状软链：realpath 失败 → 拒绝。
        let loop = directory.appendingPathComponent("loop")
        let loop2 = directory.appendingPathComponent("loop2")
        try FileManager.default.createSymbolicLink(atPath: loop.path, withDestinationPath: loop2.path)
        try FileManager.default.createSymbolicLink(atPath: loop2.path, withDestinationPath: loop.path)
        XCTAssertFalse(InputValidator.isExecutableFile(loop.path))

        let dangling = directory.appendingPathComponent("dangling")
        try FileManager.default.createSymbolicLink(atPath: dangling.path, withDestinationPath: directory.appendingPathComponent("nope").path)
        XCTAssertFalse(InputValidator.isExecutableFile(dangling.path))

        XCTAssertFalse(InputValidator.isExecutableFile(directory.path), "目录不是可执行文件")
    }

    func testParsePortRejectsNonASCIIDigits() {
        XCTAssertEqual(InputValidator.parsePort("8080"), 8080)
        // 全角/阿拉伯-印度数字不是 shell 与 networksetup 认可的端口字面量。
        XCTAssertNil(InputValidator.parsePort("８０８０"))
        XCTAssertNil(InputValidator.parsePort("٨٠٨٠"))
        XCTAssertNil(InputValidator.parsePort("+80"))
        XCTAssertNil(InputValidator.parsePort("-80"))
    }

    func testPrivilegedScriptChainsWithAndAndIgnoresOnlyMarkedCommands() throws {
        let strict = try SafeProcessRunner.privilegedScript([
            PrivilegedCommand(tool: .networksetup, arguments: ["-setwebproxystate", "Wi-Fi", "off"]),
            PrivilegedCommand(tool: .networksetup, arguments: ["-setproxyautodiscovery", "Wi-Fi", "off"])
        ])
        XCTAssertTrue(strict.contains(" && "), "命令之间必须用 && 串联，否则前序失败会被末条成功掩盖")
        XCTAssertFalse(strict.contains("|| true"))
        XCTAssertFalse(strict.contains(";"), "批次里不得再出现 `;` 分隔符")

        let tolerant = try SafeProcessRunner.privilegedScript([
            PrivilegedCommand(tool: .dscacheutil, arguments: ["-flushcache"]),
            PrivilegedCommand(tool: .killall, arguments: ["-HUP", "mDNSResponder"], allowsFailure: true)
        ])
        XCTAssertTrue(tolerant.contains("(/usr/bin/killall '-HUP' 'mDNSResponder' || true)"), "显式允许忽略的命令应包成子 shell：\(tolerant)")
        XCTAssertTrue(tolerant.contains(" && "), "可忽略命令不得让其他命令的失败被吞掉")

        XCTAssertThrowsError(try SafeProcessRunner.privilegedScript([]))
    }

    func testPrivilegedBatchErrorIsLabelledAndRedacted() {
        let url = "http://alice:s3cr3t@example.com/proxy.pac?token=TOP-SECRET-XYZ"
        let error = SafeProcessRunner.privilegedFailure(exitCode: 1, stderr: "** Error: \(url) unreachable")
        guard case .nonZeroExit(let executable, let code, let stderr) = error else {
            return XCTFail("应为 nonZeroExit：\(error)")
        }
        XCTAssertEqual(executable, "privileged-batch", "批次错误不得把完整命令行塞进 executable")
        XCTAssertEqual(code, 1)
        XCTAssertFalse(stderr.contains("TOP-SECRET-XYZ"), "PAC 查询令牌必须脱敏：\(stderr)")
        XCTAssertFalse(stderr.contains("s3cr3t"), "URL 内嵌凭据必须脱敏：\(stderr)")
        XCTAssertFalse(error.errorDescription?.contains("TOP-SECRET-XYZ") ?? true)
        XCTAssertEqual(InputValidator.redactURLsForLog("see \(url) now"), "see http://redacted@example.com/proxy.pac?redacted now")
        XCTAssertEqual(InputValidator.redactURLsForLog("file:///Users/me/a.pac"), "file:///Users/me/a.pac", "无凭据/查询的 URL 不应被改写")
    }

    func testPrivilegedSubcommandWhitelistIsNarrowed() {
        // networksetup：只放行本项目真实使用的子命令与参数形状。
        XCTAssertNoThrow(try SafeProcessRunner.validatePrivileged(PrivilegedCommand(tool: .networksetup, arguments: ["-setproxyautodiscovery", "Wi-Fi", "on"])))
        XCTAssertNoThrow(try SafeProcessRunner.validatePrivileged(PrivilegedCommand(tool: .networksetup, arguments: ["-setdnsservers", "Wi-Fi", "223.5.5.5"])))
        XCTAssertNoThrow(try SafeProcessRunner.validatePrivileged(PrivilegedCommand(tool: .networksetup, arguments: ["-setproxybypassdomains", "Wi-Fi", "Empty"])))
        XCTAssertThrowsError(try SafeProcessRunner.validatePrivileged(PrivilegedCommand(tool: .networksetup, arguments: ["-setairportpower", "en0", "off"])))
        XCTAssertThrowsError(try SafeProcessRunner.validatePrivileged(PrivilegedCommand(tool: .networksetup, arguments: ["-setwebproxy", "Wi-Fi", "-x", "8888"])))
        XCTAssertThrowsError(try SafeProcessRunner.validatePrivileged(PrivilegedCommand(tool: .networksetup, arguments: ["-setproxybypassdomains", "Wi-Fi", "-evil"])))
        XCTAssertThrowsError(try SafeProcessRunner.validatePrivileged(PrivilegedCommand(tool: .networksetup, arguments: ["-setdnsservers", "Wi-Fi", "1.1.1.1", "Empty"])))
        XCTAssertThrowsError(try SafeProcessRunner.validatePrivileged(PrivilegedCommand(tool: .networksetup, arguments: ["-setwebproxystate", "Wi-Fi", "yes"])))
        // killall / dscacheutil：只允许刷新 DNS 缓存用到的那一种调用。
        XCTAssertNoThrow(try SafeProcessRunner.validatePrivileged(PrivilegedCommand(tool: .killall, arguments: ["-HUP", "mDNSResponder"])))
        XCTAssertThrowsError(try SafeProcessRunner.validatePrivileged(PrivilegedCommand(tool: .killall, arguments: ["-9", "mDNSResponder"])))
        XCTAssertThrowsError(try SafeProcessRunner.validatePrivileged(PrivilegedCommand(tool: .killall, arguments: ["-HUP", "Finder"])))
        XCTAssertNoThrow(try SafeProcessRunner.validatePrivileged(PrivilegedCommand(tool: .dscacheutil, arguments: ["-flushcache"])))
        XCTAssertThrowsError(try SafeProcessRunner.validatePrivileged(PrivilegedCommand(tool: .dscacheutil, arguments: ["-q", "user"])))
        // pmset 只有只读调用方，不应留在提权白名单里。
        XCTAssertThrowsError(try SafeProcessRunner.validatePrivileged(PrivilegedCommand(tool: .pmset, arguments: ["-g", "batt"])))
    }

    func testSanitizeAndMask() {
        XCTAssertEqual(InputValidator.sanitizeForLog("abc\ndef\u{07}ghi"), "abcdefghi")
        XCTAssertEqual(InputValidator.maskSecret("password"), "••••••••")
        XCTAssertEqual(InputValidator.maskSecret(""), "")
    }
}

final class ParserTests: XCTestCase {

    // MARK: 系统级 plist 路径护栏（Ponytail P1-1）

    func testPrivilegedPlistPathGuardRejectsUnsafeTargets() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("sysbox-plist-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let regular = directory.appendingPathComponent("regular.plist")
        try Data("<?xml version=\"1.0\"?><plist/>".utf8).write(to: regular)
        // 测试进程不是 root：属主校验必须拒绝（真实系统级 plist 属主是 root）。
        XCTAssertThrowsError(try LaunchItemService.validatedPrivilegedPlistPath(regular.path, directory: directory.path)) { error in
            guard case LaunchItemError.unsafePrivilegedPath(_, let reason) = error else {
                return XCTFail("应为 unsafePrivilegedPath：\(error)")
            }
            XCTAssertTrue(reason.contains("root"), "应指出属主不是 root：\(reason)")
        }

        let symlink = directory.appendingPathComponent("link.plist")
        try FileManager.default.createSymbolicLink(atPath: symlink.path, withDestinationPath: regular.path)
        XCTAssertThrowsError(try LaunchItemService.validatedPrivilegedPlistPath(symlink.path, directory: directory.path)) { error in
            guard case LaunchItemError.unsafePrivilegedPath(_, let reason) = error else {
                return XCTFail("软链必须被拒绝：\(error)")
            }
            XCTAssertTrue(reason.contains("不是常规文件"), "错误原因应说明类型问题：\(reason)")
        }

        let notPlist = directory.appendingPathComponent("agent.txt")
        try Data("x".utf8).write(to: notPlist)
        XCTAssertThrowsError(try LaunchItemService.validatedPrivilegedPlistPath(notPlist.path, directory: directory.path)) { error in
            guard case LaunchItemError.unsafePrivilegedPath(_, let reason) = error else {
                return XCTFail("非 .plist 必须被拒绝：\(error)")
            }
            XCTAssertTrue(reason.contains(".plist"))
        }

        let nestedDir = directory.appendingPathComponent("nested", isDirectory: true)
        try FileManager.default.createDirectory(at: nestedDir, withIntermediateDirectories: true)
        let nested = nestedDir.appendingPathComponent("agent.plist")
        try Data("x".utf8).write(to: nested)
        XCTAssertThrowsError(try LaunchItemService.validatedPrivilegedPlistPath(nested.path, directory: directory.path)) { error in
            guard case LaunchItemError.unsafePrivilegedPath(_, let reason) = error else {
                return XCTFail("子目录必须被拒绝：\(error)")
            }
            XCTAssertTrue(reason.contains("不在系统级目录"))
        }

        // 目录前缀相同但不是同一目录（`/Library/LaunchAgents-evil/x.plist`）不得靠 hasPrefix 通过。
        let sibling = directory.deletingLastPathComponent().appendingPathComponent(directory.lastPathComponent + "-evil", isDirectory: true)
        try FileManager.default.createDirectory(at: sibling, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: sibling) }
        let siblingPlist = sibling.appendingPathComponent("agent.plist")
        try Data("x".utf8).write(to: siblingPlist)
        XCTAssertThrowsError(try LaunchItemService.validatedPrivilegedPlistPath(siblingPlist.path, directory: directory.path))

        XCTAssertThrowsError(try LaunchItemService.validatedPrivilegedPlistPath(directory.appendingPathComponent("missing.plist").path, directory: directory.path)) { error in
            guard case LaunchItemError.unsafePrivilegedPath(_, let reason) = error else {
                return XCTFail("缺失文件必须被拒绝：\(error)")
            }
            XCTAssertTrue(reason.contains("lstat"))
        }
        XCTAssertThrowsError(try LaunchItemService.validatedPrivilegedPlistPath("/usr/bin/true", directory: directory.path))
    }

    func testSCUtilDNSParse() {
        let output = """
        DNS configuration

        resolver #1
          nameserver[0] : 223.5.5.5
          nameserver[1] : 119.29.29.29
          flags    : Request A records, Request AAAA records
          reach    : 0x00000002 (Reachable)
          order    : 102200

        resolver #2
          domain   : local
          options  : mdns
          flags    : Request A records, Request AAAA records
          reach    : 0x00000000 (Not Reachable)
          order    : 300000

        resolver #3
          search domain[0] : lan
          nameserver[0] : 192.168.1.1
          flags    : Scoped, Request A records
        """
        let resolvers = SCUtilDNSParser.parse(output)
        XCTAssertEqual(resolvers.count, 3)
        XCTAssertEqual(resolvers[0].servers, ["223.5.5.5", "119.29.29.29"])
        XCTAssertNil(resolvers[0].domain)
        XCTAssertEqual(resolvers[1].domain, "local")
        XCTAssertTrue(resolvers[1].servers.isEmpty)
        XCTAssertEqual(resolvers[2].searchDomains, ["lan"])
        XCTAssertTrue(resolvers[2].isScoped)
        XCTAssertEqual(resolvers[2].servers, ["192.168.1.1"])
    }

    func testServiceDNSServersParse() {
        XCTAssertEqual(SCUtilDNSParser.parseServiceDNSServers("223.5.5.5\n119.29.29.29\n"), ["223.5.5.5", "119.29.29.29"])
        XCTAssertEqual(SCUtilDNSParser.parseServiceDNSServers("There aren't any DNS Servers set on Wi-Fi."), [])
        XCTAssertEqual(SCUtilDNSParser.parseServiceDNSServers("** Error: bad"), [])
    }

    func testRouteOutputParsing() {
        let defaultOutput = """
           route to: default
        destination: default
               mask: default
            gateway: 192.168.50.1
          interface: en0
              flags: <UP,GATEWAY,DONE,STATIC,PRCLONING,GLOBAL>
        """
        let route = RouteOutputParser.parseDefaultRoute(defaultOutput)
        XCTAssertEqual(route?.gateway, "192.168.50.1")
        XCTAssertEqual(route?.interfaceName, "en0")
        XCTAssertFalse(route?.isIPv6 ?? true)
        XCTAssertNil(RouteOutputParser.parseDefaultRoute("no route"))

        let table = """
        Routing tables

        Internet:
        Destination        Gateway            Flags               Netif Expire
        default            192.168.50.1       UGScg                 en0
        127                127.0.0.1          UCS                   lo0
        10.8.0/24          utun4              USc                   utun4
        192.168.50/24      link#4             UCS                   en0      !
        """
        let entries = RouteOutputParser.parseRoutes(table, isIPv6: false)
        XCTAssertEqual(entries.count, 4)
        XCTAssertTrue(entries[0].isDefault)
        XCTAssertEqual(entries[0].interfaceName, "en0")
        XCTAssertTrue(entries.first(where: { $0.destination == "10.8.0/24" })?.isVPNTunnel ?? false)
    }

    func testPingOutputParsing() {
        let output = """
        PING 127.0.0.1 (127.0.0.1): 56 data bytes
        64 bytes from 127.0.0.1: icmp_seq=0 ttl=64 time=0.057 ms
        64 bytes from 127.0.0.1: icmp_seq=1 ttl=64 time=0.081 ms

        --- 127.0.0.1 ping statistics ---
        2 packets transmitted, 2 packets received, 0.0% packet loss
        round-trip min/avg/max/stddev = 0.057/0.069/0.081/0.012 ms
        """
        let result = PingOutputParser.parse(output: output, target: "127.0.0.1")
        XCTAssertEqual(result.transmitted, 2)
        XCTAssertEqual(result.received, 2)
        XCTAssertEqual(result.packetLossPercent, 0, accuracy: 0.001)
        XCTAssertEqual(result.minMs ?? 0, 0.057, accuracy: 0.0001)
        XCTAssertEqual(result.avgMs ?? 0, 0.069, accuracy: 0.0001)
        XCTAssertEqual(result.maxMs ?? 0, 0.081, accuracy: 0.0001)
        XCTAssertEqual(result.stddevMs ?? 0, 0.012, accuracy: 0.0001)
        XCTAssertTrue(result.succeeded)

        let failed = PingOutputParser.parse(output: "Request timeout for icmp_seq 0\n\n--- x ping statistics ---\n1 packets transmitted, 0 packets received, 100.0% packet loss\n", target: "10.255.255.1")
        XCTAssertFalse(failed.succeeded)
        XCTAssertEqual(failed.packetLossPercent, 100, accuracy: 0.001)
    }

    func testLsofParser() {
        let output = """
        COMMAND     PID USER   FD   TYPE             DEVICE SIZE/OFF NODE NAME
        ControlCe   642  wpc   10u  IPv4 0x4b728a80c76bd532      0t0  TCP *:7000 (LISTEN)
        node       1007  wpc   23u  IPv6 0x1111111111111111      0t0  TCP [::1]:3000 (LISTEN)
        python3    1008  wpc    5u  IPv4 0x2222222222222222      0t0  TCP 127.0.0.1:8888 (LISTEN)
        """
        let bindings = LsofParser.parseListenOutput(output)
        XCTAssertEqual(bindings.count, 3)
        XCTAssertEqual(bindings.map { $0.port }, [3000, 7000, 8888])
        XCTAssertEqual(bindings[0].address, "::1")
        XCTAssertEqual(bindings[1].address, "*")
        XCTAssertEqual(bindings[2].address, "127.0.0.1")
        XCTAssertEqual(bindings.first(where: { $0.port == 7000 })?.pid, 642)
        XCTAssertTrue(LsofParser.parseListenOutput("COMMAND PID USER FD TYPE DEVICE SIZE/OFF NODE NAME\n").isEmpty)
    }

    func testVMStatParserAndPMSetParser() {
        let vm = """
        Mach Virtual Memory Statistics: (page size of 16384 bytes)
        Pages free:                                  1494811.
        Pages active:                                2240375.
        Pages inactive:                              1869779.
        Pages speculative:                            406034.
        Pages wired down:                             320000.
        Pages occupied by compressor:                 410000.
        """
        let pressure = VMStatParser.parse(vm, swapUsedBytes: 1024)
        XCTAssertNotNil(pressure)
        XCTAssertEqual(pressure?.pageSize, 16384)
        XCTAssertEqual(pressure?.freePages, 1494811)
        XCTAssertEqual(pressure?.wiredPages, 320000)
        XCTAssertEqual(pressure?.compressedPages, 410000)
        XCTAssertEqual(pressure?.swapUsedBytes, 1024)

        let pmset = "Now drawing from 'AC Power'\n -InternalBattery-0 (id=22478947)\t80%; AC attached; not charging present: true\n"
        let battery = PMSetBatteryParser.parse(pmset)
        XCTAssertEqual(battery?.currentCapacityPercent, 80)
        XCTAssertEqual(battery?.isPluggedIn, true)
        XCTAssertEqual(battery?.isCharging, false)
        XCTAssertEqual(PMSetBatteryParser.parse("Now drawing from 'AC Power'\n"), nil)
    }

    func testPMSetParserDoesNotMisreportDischargingAsCharging() {
        // `"discharging".contains("charging")` 为真：旧实现把放电误报为正在充电。
        let discharging = "Now drawing from 'Battery Power'\n -InternalBattery-0 (id=4653155)\t85%; discharging; 4:12 remaining present: true\n"
        let battery = PMSetBatteryParser.parse(discharging)
        XCTAssertEqual(battery?.currentCapacityPercent, 85)
        XCTAssertEqual(battery?.isCharging, false, "放电状态不得报为充电")
        XCTAssertEqual(battery?.isPluggedIn, false)
        XCTAssertEqual(battery?.isFullyCharged, false)
        XCTAssertEqual(battery?.powerSource, "Battery Power")

        let charging = "Now drawing from 'AC Power'\n -InternalBattery-0 (id=1)\t75%; charging; 1:00 remaining present: true\n"
        XCTAssertEqual(PMSetBatteryParser.parse(charging)?.isCharging, true)
        XCTAssertEqual(PMSetBatteryParser.parse(charging)?.isPluggedIn, true)

        let charged = "Now drawing from 'AC Power'\n -InternalBattery-0 (id=1)\t100%; charged; 0:00 remaining present: true\n"
        XCTAssertEqual(PMSetBatteryParser.parse(charged)?.isCharging, false)
        XCTAssertEqual(PMSetBatteryParser.parse(charged)?.isFullyCharged, true)

        let finishing = "Now drawing from 'AC Power'\n -InternalBattery-0 (id=1)\t99%; finishing charge; 0:10 remaining present: true\n"
        XCTAssertEqual(PMSetBatteryParser.parse(finishing)?.isCharging, true)

        // 拔掉电源但系统暂时仍显示 "not charging"：不得报为充电。
        let notCharging = "Now drawing from 'Battery Power'\n -InternalBattery-0 (id=1)\t60%; not charging present: true\n"
        XCTAssertEqual(PMSetBatteryParser.parse(notCharging)?.isCharging, false)
        XCTAssertEqual(PMSetBatteryParser.parse(notCharging)?.isPluggedIn, false)
    }

    func testInterfaceTypeDescriptions() {
        XCTAssertEqual(NetworkInterfaceInfo.typeDescription(for: "en0"), "以太网 / Wi-Fi")
        XCTAssertEqual(NetworkInterfaceInfo.typeDescription(for: "utun3"), "VPN 隧道")
        XCTAssertEqual(NetworkInterfaceInfo.typeDescription(for: "lo0"), "回环")
        XCTAssertTrue(NetworkInterfaceInfo(name: "lo0", isUp: true, isRunning: true, isLoopback: true, isVirtual: true).isInternal)
        XCTAssertFalse(NetworkInterfaceInfo(name: "en0", isUp: true, isRunning: true, isLoopback: false, isVirtual: false).isInternal)
    }
}
