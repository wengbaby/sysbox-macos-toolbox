#!/usr/bin/env bash
# ND-01 独立探针（补仓库单测缺口）：不写产品代码，/tmp 独立包依赖本包，
# 用公开的 `NetworkHealthEvaluator.evaluate` + `NetworkDiagnosticsFacts` 复现：
#   A. en0 RUNNING + 169.254.x.x → L1 warning 且文案含「自指派」（ND-01.2 第 2 分支，仓库内缺用例）
#   B. en0 RUNNING 且无 IPv4 → L1 critical（ND-01.2 第 3 分支复核）
#   C. 两个 utun 接口 → L1 全部列出（ND-01.3）
#   D. 系统代理开启但无本机探活（非本机代理）→ L3「未检查（非本机代理）」（N2 复核）
# 用法：bash docs/qa-v100/scripts/nd01-probe.sh
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
WORK="${ND01_PROBE_DIR:-/tmp/sysbox-qa-nd01-probe}"
rm -rf "$WORK"
mkdir -p "$WORK/Sources/ND01Probe"

cat > "$WORK/Package.swift" <<EOF
// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "ND01Probe",
    platforms: [.macOS(.v14)],
    dependencies: [.package(path: "$ROOT")],
    targets: [
        .executableTarget(
            name: "ND01Probe",
            dependencies: [.product(name: "MacToolboxCore", package: "mac工具箱")],
            path: "Sources/ND01Probe"
        )
    ]
)
EOF

cat > "$WORK/Sources/ND01Probe/main.swift" <<'EOF'
import Foundation
import MacToolboxCore

func iface(_ name: String, up: Bool = true, running: Bool = true, ipv4: [String] = [], virtual: Bool = false) -> NetworkInterfaceInfo {
    NetworkInterfaceInfo(
        name: name, isUp: up, isRunning: running,
        isLoopback: name.hasPrefix("lo"), isVirtual: virtual,
        ipv4Addresses: ipv4.map { IPv4AddressInfo(address: $0, netmask: "255.255.255.0") }
    )
}

var pass = 0, fail = 0
func check(_ ok: Bool, _ label: String, _ detail: String = "") {
    if ok { pass += 1; print("PASS \(label)") } else { fail += 1; print("FAIL \(label) \(detail)") }
}

// A. 169.254（RUNNING）→ L1 warning「自指派」
let factsA = NetworkDiagnosticsFacts(interfaces: [iface("en0", ipv4: ["169.254.10.20"])])
let a = NetworkHealthEvaluator.evaluate(factsA)
let l1a = a.layers.first { $0.layer == .interfaceAndAddress }
check(l1a?.status == .warning, "ND-01.2 169.254 → L1 warning", "status=\(String(describing: l1a?.status))")
check(l1a?.summary.contains("自指派") == true, "ND-01.2 169.254 文案含「自指派」", l1a?.summary ?? "")

// B. 无 IPv4（RUNNING）→ L1 critical
let factsB = NetworkDiagnosticsFacts(interfaces: [iface("en0", ipv4: [])])
let b = NetworkHealthEvaluator.evaluate(factsB)
check(b.layers.first { $0.layer == .interfaceAndAddress }?.status == .critical, "ND-01.2 无 IPv4 → L1 critical")

// C. utun 列表：两个 utun 都出现在 L1 details
let factsC = NetworkDiagnosticsFacts(interfaces: [
    iface("en0", ipv4: ["192.168.1.10"]),
    iface("utun3", up: true, running: false, virtual: true),
    iface("utun4", up: true, running: true, virtual: true),
])
let c = NetworkHealthEvaluator.evaluate(factsC)
let l1c = c.layers.first { $0.layer == .interfaceAndAddress }
let hasU3 = l1c?.details.contains { $0.contains("utun3") } == true
let hasU4 = l1c?.details.contains { $0.contains("utun4") } == true
check(hasU3 && hasU4, "ND-01.3 L1 列出全部 utun", "utun3=\(hasU3) utun4=\(hasU4)")

// D. 非本机代理：系统代理开启、无本机探活 → L3「未检查（非本机代理）」
let factsD = NetworkDiagnosticsFacts(
    interfaces: [iface("en0", ipv4: ["192.168.1.10"])],
    systemProxyEnabled: true,
    proxiedHTTPS: HTTPSProbe(label: "当前通道", url: NetworkDiagnosticsService.httpsTarget, success: true, latencyMs: 90)
)
let d = NetworkHealthEvaluator.evaluate(factsD)
let l3d = d.layers.first { $0.layer == .proxyChain }
check(l3d?.summary == "未检查（非本机代理）", "N2 非本机代理不探活", l3d?.summary ?? "")

print("")
print("ND01 PROBE: PASS=\(pass) FAIL=\(fail)")
exit(fail == 0 ? 0 : 1)
EOF

cd "$WORK"
swift run -c debug ND01Probe 2>&1 | tee "${ND01_PROBE_LOG:-/dev/null}"
exit "${PIPESTATUS[0]}"
