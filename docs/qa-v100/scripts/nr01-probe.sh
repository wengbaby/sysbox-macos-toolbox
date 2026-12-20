#!/usr/bin/env bash
# NR-01 独立行为探针：不写产品代码，在 /tmp 建一个只依赖本包的 SwiftPM 可执行包，
# 直接调用 validatePrivileged / privilegedScript / runPrivilegedBatch 跑正反矩阵
# （无网络、无授权弹窗、不执行任何系统命令；越界必须在构建阶段就抛错）。
# 判据编号对齐 docs/2026-12-21-sysbox-v100-acceptance.md §4.5。
# 用法：bash docs/qa-v100/scripts/nr01-probe.sh
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
WORK="${NR01_PROBE_DIR:-/tmp/sysbox-qa-nr01-probe}"
rm -rf "$WORK"
mkdir -p "$WORK/Sources/NR01Probe"

cat > "$WORK/Package.swift" <<EOF
// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "NR01Probe",
    platforms: [.macOS(.v14)],
    dependencies: [.package(path: "$ROOT")],
    targets: [
        .executableTarget(
            name: "NR01Probe",
            dependencies: [.product(name: "MacToolboxCore", package: "mac工具箱")],
            path: "Sources/NR01Probe"
        )
    ]
)
EOF

cat > "$WORK/Sources/NR01Probe/main.swift" <<'EOF'
import Foundation
import MacToolboxCore

struct Case {
    let label: String
    let tool: SystemTool
    let arguments: [String]
    let expectAllow: Bool
    let requireInvalidArgument: Bool
}

let cases: [Case] = [
    // —— NR-01.2 ipconfig 正例 ——
    Case(label: "NR-01.2 ipconfig set en0 DHCP", tool: .ipconfig, arguments: ["set", "en0", "DHCP"], expectAllow: true, requireInvalidArgument: false),
    Case(label: "NR-01.2 ipconfig set en12 DHCP", tool: .ipconfig, arguments: ["set", "en12", "DHCP"], expectAllow: true, requireInvalidArgument: false),
    // —— NR-01.3 ipconfig 负例 ——
    Case(label: "NR-01.3 ipconfig set utun0 DHCP", tool: .ipconfig, arguments: ["set", "utun0", "DHCP"], expectAllow: false, requireInvalidArgument: true),
    Case(label: "NR-01.3 ipconfig set en100 DHCP", tool: .ipconfig, arguments: ["set", "en100", "DHCP"], expectAllow: false, requireInvalidArgument: true),
    Case(label: "NR-01.3 ipconfig set en0 Manual", tool: .ipconfig, arguments: ["set", "en0", "Manual"], expectAllow: false, requireInvalidArgument: true),
    Case(label: "NR-01.3 ipconfig set en0 DHCP x", tool: .ipconfig, arguments: ["set", "en0", "DHCP", "x"], expectAllow: false, requireInvalidArgument: true),
    Case(label: "NR-01.3 ipconfig set en0;id DHCP", tool: .ipconfig, arguments: ["set", "en0;id", "DHCP"], expectAllow: false, requireInvalidArgument: true),
    Case(label: "NR-01.3 ipconfig getpacket en0", tool: .ipconfig, arguments: ["getpacket", "en0"], expectAllow: false, requireInvalidArgument: true),
    // —— NR-01.4 route 正例 ——
    Case(label: "NR-01.4 route -net 0.0.0.0/1 utun3", tool: .route, arguments: ["-n", "delete", "-net", "0.0.0.0/1", "-interface", "utun3"], expectAllow: true, requireInvalidArgument: false),
    Case(label: "NR-01.4 route -net 128.0.0.0/1 utun0", tool: .route, arguments: ["-n", "delete", "-net", "128.0.0.0/1", "-interface", "utun0"], expectAllow: true, requireInvalidArgument: false),
    Case(label: "NR-01.4 route -net 198.18.0.0/15 utun9", tool: .route, arguments: ["-n", "delete", "-net", "198.18.0.0/15", "-interface", "utun9"], expectAllow: true, requireInvalidArgument: false),
    Case(label: "NR-01.4 route -net 198.18.0.0/16 utun1", tool: .route, arguments: ["-n", "delete", "-net", "198.18.0.0/16", "-interface", "utun1"], expectAllow: true, requireInvalidArgument: false),
    Case(label: "NR-01.4 route default utun0", tool: .route, arguments: ["-n", "delete", "default", "-interface", "utun0"], expectAllow: true, requireInvalidArgument: false),
    // —— NR-01.5 route 负例 ——
    Case(label: "NR-01.5 route default en0", tool: .route, arguments: ["-n", "delete", "default", "-interface", "en0"], expectAllow: false, requireInvalidArgument: true),
    Case(label: "NR-01.5 route -net 10.0.0.0/8 utun0", tool: .route, arguments: ["-n", "delete", "-net", "10.0.0.0/8", "-interface", "utun0"], expectAllow: false, requireInvalidArgument: true),
    Case(label: "NR-01.5 route -net 0.0.0.0/0 utun0", tool: .route, arguments: ["-n", "delete", "-net", "0.0.0.0/0", "-interface", "utun0"], expectAllow: false, requireInvalidArgument: true),
    Case(label: "NR-01.5 route utun100", tool: .route, arguments: ["-n", "delete", "-net", "198.18.0.0/15", "-interface", "utun100"], expectAllow: false, requireInvalidArgument: true),
    Case(label: "NR-01.5 route 缺 -interface", tool: .route, arguments: ["-n", "delete", "-net", "0.0.0.0/1", "utun0"], expectAllow: false, requireInvalidArgument: true),
    Case(label: "NR-01.5 route -net 值含 ;", tool: .route, arguments: ["-n", "delete", "-net", "0.0.0.0/1;id", "-interface", "utun0"], expectAllow: false, requireInvalidArgument: true),
    Case(label: "NR-01.5 route delete 具体主机 IP", tool: .route, arguments: ["-n", "delete", "1.1.1.1", "-interface", "utun0"], expectAllow: false, requireInvalidArgument: true),
    Case(label: "NR-01.5 route -host 1.1.1.1", tool: .route, arguments: ["-n", "delete", "-host", "1.1.1.1", "-interface", "utun0"], expectAllow: false, requireInvalidArgument: true),
    Case(label: "NR-01.5 route 缺 -n", tool: .route, arguments: ["delete", "default", "-interface", "utun0"], expectAllow: false, requireInvalidArgument: true),
    Case(label: "NR-01.5 route add/flush", tool: .route, arguments: ["-n", "flush"], expectAllow: false, requireInvalidArgument: true),
    // —— NR-01.6 killall 正例 ——
    Case(label: "NR-01.6 killall -HUP mDNSResponder", tool: .killall, arguments: ["-HUP", "mDNSResponder"], expectAllow: true, requireInvalidArgument: false),
    Case(label: "NR-01.6 killall -TERM mDNSResponder", tool: .killall, arguments: ["-TERM", "mDNSResponder"], expectAllow: true, requireInvalidArgument: false),
    Case(label: "NR-01.6 killall -TERM configd", tool: .killall, arguments: ["-TERM", "configd"], expectAllow: true, requireInvalidArgument: false),
    // —— NR-01.7 killall 负例 ——
    Case(label: "NR-01.7 killall -9 configd", tool: .killall, arguments: ["-9", "configd"], expectAllow: false, requireInvalidArgument: true),
    Case(label: "NR-01.7 killall -KILL configd", tool: .killall, arguments: ["-KILL", "configd"], expectAllow: false, requireInvalidArgument: true),
    Case(label: "NR-01.7 killall -TERM launchd", tool: .killall, arguments: ["-TERM", "launchd"], expectAllow: false, requireInvalidArgument: true),
    Case(label: "NR-01.7 killall -HUP Finder", tool: .killall, arguments: ["-HUP", "Finder"], expectAllow: false, requireInvalidArgument: true),
    Case(label: "NR-01.7 killall -TERM mDNSResponder extra", tool: .killall, arguments: ["-TERM", "mDNSResponder", "extra"], expectAllow: false, requireInvalidArgument: true),
    // —— NR-01.8 networksetup 服务启停 ——
    Case(label: "NR-01.8 setnetworkserviceenabled Wi-Fi off", tool: .networksetup, arguments: ["-setnetworkserviceenabled", "Wi-Fi", "off"], expectAllow: true, requireInvalidArgument: false),
    Case(label: "NR-01.8 setnetworkserviceenabled USB 10/100/1000 LAN on", tool: .networksetup, arguments: ["-setnetworkserviceenabled", "USB 10/100/1000 LAN", "on"], expectAllow: true, requireInvalidArgument: false),
    Case(label: "NR-01.8 setnetworkserviceenabled Wi-Fi yes", tool: .networksetup, arguments: ["-setnetworkserviceenabled", "Wi-Fi", "yes"], expectAllow: false, requireInvalidArgument: true),
    Case(label: "NR-01.8 setnetworkserviceenabled 缺状态", tool: .networksetup, arguments: ["-setnetworkserviceenabled", "Wi-Fi"], expectAllow: false, requireInvalidArgument: true),
    Case(label: "NR-01.8 服务名以 - 开头", tool: .networksetup, arguments: ["-setnetworkserviceenabled", "-Wi-Fi", "on"], expectAllow: false, requireInvalidArgument: true),
    Case(label: "NR-01.8 服务名注入串", tool: .networksetup, arguments: ["-setnetworkserviceenabled", "Wi-Fi;rm", "off"], expectAllow: false, requireInvalidArgument: true),
    // —— NR-01.11 统一前置校验 ——
    Case(label: "NR-01.11 ipconfig 参数含换行", tool: .ipconfig, arguments: ["set", "en0\n", "DHCP"], expectAllow: false, requireInvalidArgument: true),
    Case(label: "NR-01.11 route 参数含 NUL", tool: .route, arguments: ["-n", "delete", "-net", "0.0.0.0/1\0", "-interface", "utun0"], expectAllow: false, requireInvalidArgument: true),
    Case(label: "NR-01.11 killall 参数超长", tool: .killall, arguments: ["-TERM", String(repeating: "a", count: 2000)], expectAllow: false, requireInvalidArgument: true),
    // —— 非提权工具 ——
    Case(label: "AU2-01.6 ping6 进提权路径", tool: .ping6, arguments: ["-c", "1", "::1"], expectAllow: false, requireInvalidArgument: false),
    Case(label: "NR-01.10 netstat 进提权路径", tool: .netstat, arguments: ["-rn"], expectAllow: false, requireInvalidArgument: false),
]

var pass = 0
var fail = 0
for c in cases {
    var thrown: Error?
    do { try SafeProcessRunner.validatePrivileged(PrivilegedCommand(tool: c.tool, arguments: c.arguments)) } catch { thrown = error }
    var detail = "allowed"
    if let error = thrown as? CommandError {
        switch error {
        case .invalidArgument: detail = "invalidArgument"
        case .toolNotAllowed: detail = "toolNotAllowed"
        default: detail = "other: \(error)"
        }
    } else if thrown != nil {
        detail = "non-CommandError"
    }
    var verdict: Bool
    if c.expectAllow {
        verdict = (thrown == nil)
    } else {
        verdict = (thrown != nil)
        if c.requireInvalidArgument {
            if let e = thrown as? CommandError, case .invalidArgument = e { } else { verdict = false }
        }
    }
    if verdict { pass += 1; print("PASS \(c.label) -> \(detail)") }
    else { fail += 1; print("FAIL \(c.label) -> expected \(c.expectAllow ? "allow" : "reject") got \(detail)") }
}

// —— NR-01.9：越界必须在 privilegedScript 构建阶段抛错，不提交批次、不启动 osascript ——
let badBatch = [PrivilegedCommand(tool: .killall, arguments: ["-TERM", "Finder"])]
var buildStageRejected = false
do {
    _ = try SafeProcessRunner.privilegedScript(badBatch)
} catch let error as CommandError {
    if case .invalidArgument = error { buildStageRejected = true }
} catch { }
if buildStageRejected { pass += 1; print("PASS NR-01.9 越界在 privilegedScript 构建阶段抛 invalidArgument") }
else { fail += 1; print("FAIL NR-01.9 构建阶段未拦截") }

var batchRejected = false
do {
    _ = try await SafeProcessRunner.shared.runPrivilegedBatch(badBatch, timeout: 5)
} catch let error as CommandError {
    if case .invalidArgument = error { batchRejected = true }
} catch { }
if batchRejected { pass += 1; print("PASS NR-01.9 runPrivilegedBatch 越界直接 invalidArgument（未走 osascript）") }
else { fail += 1; print("FAIL NR-01.9 runPrivilegedBatch 未拦截") }

// —— NR-01.6：合法批次脚本形状（三组命令可被拼装）——
let okBatch = [
    PrivilegedCommand(tool: .killall, arguments: ["-TERM", "configd"], allowsFailure: true),
    PrivilegedCommand(tool: .dscacheutil, arguments: ["-flushcache"]),
]
if let script = try? SafeProcessRunner.privilegedScript(okBatch),
   script.contains("(/usr/bin/killall '-TERM' 'configd' || true)"),
   script.contains("/usr/sbin/dscacheutil '-flushcache'"),
   script.contains("with administrator privileges") {
    pass += 1; print("PASS NR-01.9 合法批次脚本形状正确（POSIX 引用 + 提权）")
} else {
    fail += 1; print("FAIL NR-01.9 合法批次脚本形状")
}

print("")
print("NR01 PROBE: PASS=\(pass) FAIL=\(fail)")
exit(fail == 0 ? 0 : 1)
EOF

cd "$WORK"
# NR-01.9/.12：osascript 零新增进程（本机可能有其它无关 osascript，按前后差集判定）
BEFORE="$(pgrep -f osascript 2>/dev/null | sort || true)"
swift run -c debug NR01Probe 2>&1 | tee "${NR01_PROBE_LOG:-/dev/null}"
status=${PIPESTATUS[0]}
AFTER="$(pgrep -f osascript 2>/dev/null | sort || true)"
NEW="$(comm -13 <(printf '%s\n' "$BEFORE") <(printf '%s\n' "$AFTER") | grep -c . || true)"
echo "--- NR-01.9/.12 osascript 进程：探针前 $(printf '%s\n' "$BEFORE" | grep -c . || true) 个，探针后新增 $NEW 个（应为 0）---"
pgrep -fl osascript 2>/dev/null | sed 's/^/    /' || true
exit "$status"
