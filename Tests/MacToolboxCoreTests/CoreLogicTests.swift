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

    func testSanitizeAndMask() {
        XCTAssertEqual(InputValidator.sanitizeForLog("abc\ndef\u{07}ghi"), "abcdefghi")
        XCTAssertEqual(InputValidator.maskSecret("password"), "••••••••")
        XCTAssertEqual(InputValidator.maskSecret(""), "")
    }
}

final class ParserTests: XCTestCase {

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

    func testInterfaceTypeDescriptions() {
        XCTAssertEqual(NetworkInterfaceInfo.typeDescription(for: "en0"), "以太网 / Wi-Fi")
        XCTAssertEqual(NetworkInterfaceInfo.typeDescription(for: "utun3"), "VPN 隧道")
        XCTAssertEqual(NetworkInterfaceInfo.typeDescription(for: "lo0"), "回环")
        XCTAssertTrue(NetworkInterfaceInfo(name: "lo0", isUp: true, isRunning: true, isLoopback: true, isVirtual: true).isInternal)
        XCTAssertFalse(NetworkInterfaceInfo(name: "en0", isUp: true, isRunning: true, isLoopback: false, isVirtual: false).isInternal)
    }
}
