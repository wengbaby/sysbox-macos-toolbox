// security/main.swift — QA 安全回归：注入拒绝、命令构造、提权白名单（只读，不写系统配置）
import Foundation
import MacToolboxCore

var out: [String] = []
func line(_ s: String) { out.append(s) }

@MainActor
func main() async {
    let store = ToolboxStore.shared
    line("# 安全回归（AC-07 / AC-11 取证）")
    line("")
    line("- 时间：`\(ISO8601DateFormatter().string(from: Date()))`")
    line("")

    line("## 1. 输入校验（注入字符）")
    line("")
    let attacks = [
        "127.0.0.1; touch /tmp/sysbox_pwn",
        "127.0.0.1 && touch /tmp/sysbox_pwn",
        "example.com`touch /tmp/sysbox_pwn`",
        "$(touch /tmp/sysbox_pwn)",
        "example.com | tee /tmp/sysbox_pwn",
        "example.com\n touch /tmp/sysbox_pwn",
        "-oProxyCommand=touch /tmp/sysbox_pwn",
        "example.com' ; touch /tmp/sysbox_pwn ; '"
    ]
    line("| 输入 | isDiagnosticTargetSafe | 说明 |")
    line("| --- | :---: | --- |")
    for a in attacks {
        let safe = InputValidator.isValidDiagnosticTarget(a)
        line("| `\(a.replacingOccurrences(of: "\n", with: "\\n"))` | \(safe ? "**接受**" : "拒绝") | \(safe ? "❌ 漏洞" : "✓") |")
    }
    line("")

    line("## 2. 通过诊断服务实际发起（被校验拦截）")
    line("")
    try? FileManager.default.removeItem(atPath: "/tmp/sysbox_pwn")
    for a in attacks.prefix(4) {
        let r = await store.ping(a, count: 1)
        line("- `\(a)` → \(r.succeeded ? "成功(异常)" : "拒绝：rawSummary=\(r.rawSummary)")")
    }
    let pwned = FileManager.default.fileExists(atPath: "/tmp/sysbox_pwn")
    line("")
    line("- `/tmp/sysbox_pwn` 是否被创建：**\(pwned ? "是（漏洞！）" : "否")**")
    line("")

    line("## 3. 代理编辑器注入")
    line("")
    for host in ["127.0.0.1; rm -rf /tmp/x", "evil host", "a'b", "127.0.0.1"] {
        let valid = InputValidator.isValidHost(host)
        line("- host `\(host)` → isValidHost=\(valid)")
    }
    for url in ["http://127.0.0.1:8888/proxy.pac", "file:///tmp/x.pac", "javascript:alert(1)", "http://a\"b"] {
        line("- PAC `\(url)` → isValidPACURL=\(InputValidator.isValidPACURL(url))")
    }
    for port in [0, 1, 65535, 65536, -1] {
        line("- port \(port) → valid=\(InputValidator.isValidPort(port))")
    }
    line("")

    line("## 4. 提权命令白名单与引用")
    line("")
    let cases: [(SystemTool, [String])] = [
        (.networksetup, ["-setwebproxystate", "Wi-Fi", "on"]),
        (.launchctl, ["bootstrap", "gui/501", "/Users/x/Library/LaunchAgents/a.plist"]),
        (.launchctl, ["rm", "-rf", "/"]),
        (.kill, ["-9", "1"]),
        (.kill, ["-TERM", "999999"]),
        (.kill, ["-KILL", "0"]),
        (.pmset, ["sleepnow"]),
        (.defaults, ["write", "com.apple.dock", "x"]),
        (.netstat, ["-rn"]),
        (.killall, ["Finder"])
    ]
    for (tool, args) in cases {
        do {
            try SafeProcessRunner.validatePrivileged(PrivilegedCommand(tool: tool, arguments: args))
            line("- ✓ 允许：\(tool.rawValue) \(args.joined(separator: " "))")
        } catch {
            line("- ✗ 拒绝：\(tool.rawValue) \(args.joined(separator: " ")) → \(error)")
        }
    }
    line("")
    line("### POSIX 单引号引用")
    line("")
    for a in ["127.0.0.1", "a b", "a'b", "a; rm -rf /", "$(id)"] {
        let q = (try? ShellQuoting.posixSingleQuote(a)) ?? "<throw>"
        line("- `\(a)` → `\(q)`")
    }
    let applescript = "do shell script \"\(ShellQuoting.appleScriptEscaped("echo \"hi\"; rm -rf /tmp/x"))\""
    line("- AppleScript 转义样例：`\(applescript)`")
    line("")

    line("## 5. 网络外发面（默认 0 主动外发）")
    line("")
    line("- 代码中 URLSession 仅出现在 `NetworkInfoService`（公网 IP 查询 / HTTPS 延迟探测）。")
    line("- 二者均由用户显式点击触发；`store.publicIP` 初始状态为 `.idle`，不自动查询。")
    line("- 当前 publicIP 状态：\(store.publicIP)")
    line("")

    let text = out.joined(separator: "\n")
    print(text)
    try? text.write(toFile: "docs/qa/data/security-probe.md", atomically: true, encoding: .utf8)
    try? FileManager.default.removeItem(atPath: "/tmp/sysbox_pwn")
}

await main()
