#!/usr/bin/env bash
# AU2-02 独立计时探针：用公开 API（SafeProcessRunner.run / .sleep）测超时与并发，
# 输出 TSV（判据 AU2-02.1/.3/.9 的可复现数据）。不发网络请求、不弹授权框。
# 用法：bash docs/qa-v100/scripts/process-probe.sh [输出TSV路径]
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
OUT="${1:-$ROOT/docs/qa-v100/data/au2-02-timeout.tsv}"
WORK="${PROC_PROBE_DIR:-/tmp/sysbox-qa-process-probe}"
rm -rf "$WORK"
mkdir -p "$WORK/Sources/ProcProbe"
mkdir -p "$(dirname "$OUT")"

cat > "$WORK/Package.swift" <<EOF
// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "ProcProbe",
    platforms: [.macOS(.v14)],
    dependencies: [.package(path: "$ROOT")],
    targets: [
        .executableTarget(
            name: "ProcProbe",
            dependencies: [.product(name: "MacToolboxCore", package: "mac工具箱")],
            path: "Sources/ProcProbe"
        )
    ]
)
EOF

cat > "$WORK/Sources/ProcProbe/main.swift" <<'EOF'
import Foundation
import MacToolboxCore

let runner = SafeProcessRunner()
var lines: [String] = ["case\titeration\ttimedOut\texitCode\telapsed_s"]
var failures = 0

func measure(_ label: String, _ iteration: Int, timeout: TimeInterval) async {
    let started = Date()
    let result = try? await runner.run(.sleep, arguments: ["30"], timeout: timeout)
    let elapsed = Date().timeIntervalSince(started)
    let timedOut = result?.timedOut ?? false
    let code = result?.exitCode ?? 99
    lines.append("\(label)\t\(iteration)\t\(timedOut)\t\(code)\t\(String(format: "%.3f", elapsed))")
}

// AU2-02.1：sleep 30 + timeout 0.5 → timedOut，端到端 ≤ 1.0 s
for i in 1...5 { await measure("AU2-02.1", i, timeout: 0.5) }

// AU2-02.3：10 路并发 sleep 30 + timeout 0.5 → 全部 ≤ 2.0 s
let startConcurrent = Date()
await withTaskGroup(of: Void.self) { group in
    for i in 1...10 { group.addTask { await measure("AU2-02.3", i, timeout: 0.5) } }
}
let concurrentElapsed = Date().timeIntervalSince(startConcurrent)
lines.append("AU2-02.3-wall\t-\ttrue\t-\t\(String(format: "%.3f", concurrentElapsed))")

// AU2-02.9 语义：成功命令 exitCode 保持；超时命令 exitCode = -1
let okStart = Date()
let ok = try? await runner.run(.sleep, arguments: ["0.1"], timeout: 5)
let okElapsed = Date().timeIntervalSince(okStart)
lines.append("AU2-02.9-success\t1\t\(ok?.timedOut ?? true)\t\(ok?.exitCode ?? 99)\t\(String(format: "%.3f", okElapsed))")

print(lines.joined(separator: "\n"))
for line in lines.dropFirst() {
    let fields = line.split(separator: "\t", omittingEmptySubsequences: false)
    guard fields.count == 5, let elapsed = Double(fields[4]) else { continue }
    let label = String(fields[0])
    if label == "AU2-02.1" {
        if fields[2] != "true" || elapsed > 1.0 || fields[3] != "-1" { failures += 1 }
    } else if label == "AU2-02.3" {
        if fields[2] != "true" || elapsed > 2.0 { failures += 1 }
    } else if label == "AU2-02.3-wall" {
        if elapsed > 2.0 { failures += 1 }
    } else if label == "AU2-02.9-success" {
        if fields[2] != "false" || fields[3] != "0" { failures += 1 }
    }
}
print("PROC PROBE: failures=\(failures)")
exit(failures == 0 ? 0 : 1)
EOF

cd "$WORK"
swift run -c debug ProcProbe > "$OUT" 2>"$WORK/build.log"
status=$?
cat "$OUT"
echo "--- loadavg: $(sysctl -n vm.loadavg 2>/dev/null) ---"
echo "--- 残留 sleep 30: $(pgrep -f 'sleep 30' | wc -l | tr -d ' ') 个 ---"
exit "$status"
