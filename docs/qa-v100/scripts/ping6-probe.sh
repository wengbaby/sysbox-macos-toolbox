#!/usr/bin/env bash
# AU2-01 真实链路探针：用产品同一条 `NetworkInfoService.ping` 打 ::1（回环，无外网依赖），
# 断言走的是 ping6 且能解析出丢包率/延迟；再打 127.0.0.1 做 IPv4 对照。
# 不写产品代码；/tmp 独立包依赖本包。
# 用法：bash docs/qa-v100/scripts/ping6-probe.sh
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
WORK="${PING6_PROBE_DIR:-/tmp/sysbox-qa-ping6-probe}"
rm -rf "$WORK"
mkdir -p "$WORK/Sources/Ping6Probe"

cat > "$WORK/Package.swift" <<EOF
// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Ping6Probe",
    platforms: [.macOS(.v14)],
    dependencies: [.package(path: "$ROOT")],
    targets: [
        .executableTarget(
            name: "Ping6Probe",
            dependencies: [.product(name: "MacToolboxCore", package: "mac工具箱")],
            path: "Sources/Ping6Probe"
        )
    ]
)
EOF

cat > "$WORK/Sources/Ping6Probe/main.swift" <<'EOF'
import Foundation
import MacToolboxCore

var pass = 0, fail = 0
func check(_ ok: Bool, _ label: String) {
    if ok { pass += 1; print("PASS \(label)") } else { fail += 1; print("FAIL \(label)") }
}

let service = NetworkInfoService()

// IPv6 回环：必须走 ping6 并解析出统计。
let v6 = await service.ping("::1", count: 2, timeout: 10)
print("IPv6 ::1 -> transmitted=\(v6.transmitted) received=\(v6.received) loss=\(v6.packetLossPercent) avg=\(String(describing: v6.avgMs)) min=\(String(describing: v6.minMs)) max=\(String(describing: v6.maxMs)) stddev=\(String(describing: v6.stddevMs))")
check(v6.received > 0, "IPv6 ::1 有回包（ping6 路由生效）")
check(v6.transmitted == 2, "IPv6 transmitted==2")
check(v6.packetLossPercent == 0, "IPv6 丢包率 0%")
check(v6.avgMs != nil && v6.minMs != nil && v6.maxMs != nil, "IPv6 延迟统计可解析")

// IPv4 回环对照：仍走 ping。
let v4 = await service.ping("127.0.0.1", count: 2, timeout: 10)
print("IPv4 127.0.0.1 -> transmitted=\(v4.transmitted) received=\(v4.received) loss=\(v4.packetLossPercent) avg=\(String(describing: v4.avgMs))")
check(v4.received > 0, "IPv4 127.0.0.1 有回包（ping 未回归）")

// 非法目标：零命令、零回包。
let bad = await service.ping("127.0.0.1; touch /tmp/pwn", count: 1)
check(bad.received == 0 && bad.packetLossPercent == 100, "非法目标不执行且丢包 100%")

// AU2-01.4/.5：解析器兼容 ping6 的 std-dev 行，同时不回归 IPv4 的 4 值/3 值与回包兜底。
let p6 = PingOutputParser.parse(output: """
PING6(56=40+8+8 bytes) ::1 --> ::1
16 bytes from ::1, icmp_seq=0 hlim=64 time=0.098 ms
2 packets transmitted, 2 packets received, 0.0% packet loss
round-trip min/avg/max/std-dev = 0.048/0.073/0.098/0.025 ms
""", target: "::1")
check(p6.avgMs != nil && abs((p6.avgMs ?? 0) - 0.073) < 1e-9, "AU2-01.4 ping6 std-dev 行解析出 avg=0.073")

let p4 = PingOutputParser.parse(output: """
PING 1.1.1.1 (1.1.1.1): 56 data bytes
1 packets transmitted, 1 packets received, 0.0% packet loss
round-trip min/avg/max/stddev = 12.1/12.2/12.3/0.1 ms
""", target: "1.1.1.1")
check(p4.stddevMs != nil && abs((p4.stddevMs ?? 0) - 0.1) < 1e-9, "AU2-01.5 IPv4 stddev 行未回归")

let p3 = PingOutputParser.parse(output: """
1 packets transmitted, 1 packets received, 0.0% packet loss
round-trip min/avg/max = 1.0/2.0/3.0 ms
""", target: "1.1.1.1")
check(p3.minMs != nil && p3.avgMs != nil && p3.maxMs != nil && p3.stddevMs == nil, "AU2-01.5 3 值行（无 std-dev）未回归")

let pFallback = PingOutputParser.parse(output: """
64 bytes from 1.2.3.4: icmp_seq=0 ttl=64 time=1.0 ms
64 bytes from 1.2.3.4: icmp_seq=1 ttl=64 time=1.1 ms
""", target: "1.2.3.4")
check(pFallback.transmitted == 2 && pFallback.received == 2 && pFallback.packetLossPercent == 0, "AU2-01.5 无统计行回包兜底未回归")

// AU2-01.8：三段非法 IPv6 文本必须被 Core 拒绝（UI 用同一 isValidDiagnosticTarget 判定）。
for bad in [":::1", "2001:db8::1/64", "fe80::1%en0"] {
    check(!InputValidator.isValidDiagnosticTarget(bad), "AU2-01.8 Core 拒绝非法 IPv6: \(bad)")
    let r = await service.ping(bad, count: 1)
    check(r.received == 0 && r.packetLossPercent == 100, "AU2-01.8 非法目标零回包: \(bad)")
}

print("")
print("PING6 PROBE: PASS=\(pass) FAIL=\(fail)")
exit(fail == 0 ? 0 : 1)
EOF

cd "$WORK"
swift run -c debug Ping6Probe 2>&1 | tee "${PING6_PROBE_LOG:-/dev/null}"
status=${PIPESTATUS[0]}
exit "$status"
