#!/usr/bin/env bash
# v1.0.0 Batch1 门禁（对齐 docs/2026-12-21-sysbox-v100-acceptance.md §7 的 G1/G2/G4 + 证据采集）。
# 只读运行，不改产品代码。证据落 docs/qa-v100/{logs,data}（logs 不入库）。
# 用法：bash docs/qa-v100/scripts/gates-batch1.sh [--skip-dmg]
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
QA="$ROOT/docs/qa-v100"
STAMP="$(date +%Y%m%d-%H%M%S)"
LOG="$QA/logs/$STAMP"
DATA="$QA/data"
mkdir -p "$LOG" "$DATA"
cd "$ROOT"

BASELINE_TESTS="${BASELINE_TESTS:-260}"
NEW_TEST_FILE_MIN="${NEW_TEST_FILE_MIN:-22}"
SKIP_DMG=0
[[ "${1:-}" == "--skip-dmg" ]] && SKIP_DMG=1

say(){ printf '\n== %s ==\n' "$1"; }
record(){ printf '%s\n' "$1" | tee -a "$LOG/gate-summary.txt"; }
: > "$LOG/gate-summary.txt"
HEAD=$(git rev-parse --short HEAD 2>/dev/null || echo n/a)
record "SysBox v1.0.0 Batch1 门禁 @ $STAMP"
record "head=$HEAD 基线commit=054f71a 基线测试=$BASELINE_TESTS 新增测试门槛≥$NEW_TEST_FILE_MIN"
record "版本=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist 2>/dev/null || echo '?') 构建=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' Resources/Info.plist 2>/dev/null || echo '?')"
record "git 脏文件数=$(git status --porcelain 2>/dev/null | wc -l | tr -d ' ')（AU2-04 归 captain，QA 只读核对）"
record "loadavg=$(sysctl -n vm.loadavg 2>/dev/null | tr -d '{}')"

say "G1a release 构建"
swift build -c release > "$LOG/release-build.log" 2>&1
REL_EXIT=$?
REL_W=$(grep -Ec 'warning: ' "$LOG/release-build.log" || true)
REL_E=$(grep -Ec 'error: ' "$LOG/release-build.log" || true)

say "G1b 含测试构建"
swift build --build-tests > "$LOG/build.log" 2>&1
B_EXIT=$?
B_W=$(grep -Ec 'warning: ' "$LOG/build.log" || true)
B_E=$(grep -Ec 'error: ' "$LOG/build.log" || true)

say "G1c app 构建 + codesign"
APP=PASS
if ! bash scripts/build_app.sh > "$LOG/app-build.log" 2>&1; then APP=FAIL; fi
APP_W=$(grep -Ec 'warning: ' "$LOG/app-build.log" || true)
if [[ "$APP" == PASS ]] && ! codesign --verify --deep --strict build/MacToolbox.app > "$LOG/codesign.log" 2>&1; then APP=FAIL; fi

DMG=SKIP
if [[ "$SKIP_DMG" -eq 0 ]]; then
  say "G1d DMG 构建 + 校验"
  DMG=FAIL
  V=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist 2>/dev/null || echo unknown)
  if bash scripts/build_dmg.sh > "$LOG/dmg-build.log" 2>&1; then
    DMG_W=$(grep -Ec 'warning: ' "$LOG/dmg-build.log" || true)
    if [[ -f "$ROOT/dist/SysBox-${V}.dmg" ]] && hdiutil verify "$ROOT/dist/SysBox-${V}.dmg" > "$LOG/dmg-verify.log" 2>&1; then DMG=PASS; fi
    record "G1d DMG dist/SysBox-${V}.dmg size=$(du -h "$ROOT/dist/SysBox-${V}.dmg" 2>/dev/null | cut -f1) w=${DMG_W:-0} -> $DMG"
  fi
  record "AU2-04.8 DMG 后 git 脏文件数=$(git status --porcelain | wc -l | tr -d ' ')"
fi

G1=FAIL
[[ "$REL_EXIT" -eq 0 && "$REL_W" -eq 0 && "$REL_E" -eq 0 ]] || true
if [[ "$REL_EXIT" -eq 0 && "$REL_W" -eq 0 && "$REL_E" -eq 0 && "$B_EXIT" -eq 0 && "$B_W" -eq 0 && "$B_E" -eq 0 && "$APP" == PASS && ( "$DMG" == PASS || "$DMG" == SKIP ) ]]; then G1=PASS; fi
record "G1 release(exit=$REL_EXIT w=$REL_W e=$REL_E) tests(exit=$B_EXIT w=$B_W e=$B_E) app=$APP dmg=$DMG -> $G1"
grep -E 'warning: ' "$LOG/release-build.log" "$LOG/build.log" "$LOG/app-build.log" 2>/dev/null | head -20 >> "$LOG/gate-summary.txt" || true

say "G2 全量测试"
swift test > "$LOG/test.log" 2>&1
T_EXIT=$?
T_LINE=$(grep -E 'Executed [0-9]+ tests?, with [0-9]+ failures?' "$LOG/test.log" | tail -1)
TOTAL=$(printf '%s' "$T_LINE" | sed -nE 's/.*Executed ([0-9]+) tests?, with.*/\1/p'); [[ -z "$TOTAL" ]] && TOTAL=0
FAILS=$(printf '%s' "$T_LINE" | sed -nE 's/.*with ([0-9]+) failures?.*/\1/p'); [[ -z "$FAILS" ]] && FAILS=1
NEW_TESTS=$(grep -hc '^ *func test' Tests/MacToolboxCoreTests/V100CoreTests.swift Tests/MacToolboxCoreTests/V100NetworkDiagnosticsTests.swift 2>/dev/null | awk '{s+=$1} END{print s+0}')
G2=FAIL; [[ "$T_EXIT" -eq 0 && "$FAILS" -eq 0 && "$TOTAL" -ge "$BASELINE_TESTS" && "$NEW_TESTS" -ge "$NEW_TEST_FILE_MIN" ]] && G2=PASS
record "G2 exit=$T_EXIT total=$TOTAL failures=$FAILS 新增V100用例=$NEW_TESTS 门槛(≥$BASELINE_TESTS 且新增≥$NEW_TEST_FILE_MIN) -> $G2 ${T_LINE:-<无汇总行>}"

say "G4a NR-01 白名单正反矩阵（独立探针）"
NR01_PROBE_LOG="$LOG/nr01-probe.log" bash "$QA/scripts/nr01-probe.sh" > "$LOG/nr01-stdout.log" 2>&1
P_EXIT=$?
G4A=FAIL; [[ "$P_EXIT" -eq 0 ]] && G4A=PASS
record "G4a NR-01 probe -> $G4A $(grep -h 'NR01 PROBE' "$LOG/nr01-probe.log" "$LOG/nr01-stdout.log" 2>/dev/null | tail -1)"
grep -hE '^FAIL' "$LOG/nr01-probe.log" "$LOG/nr01-stdout.log" 2>/dev/null | head -10 >> "$LOG/gate-summary.txt" || true

say "G4b AU2-01 真机 ::1 ping（回环，无外网）"
PING6_PROBE_LOG="$LOG/ping6-probe.log" bash "$QA/scripts/ping6-probe.sh" > "$LOG/ping6-stdout.log" 2>&1
P6_EXIT=$?
G4B=FAIL; [[ "$P6_EXIT" -eq 0 ]] && G4B=PASS
record "G4b AU2-01.7 ping6 ::1 -> $G4B $(grep -h 'PING6 PROBE' "$LOG/ping6-probe.log" "$LOG/ping6-stdout.log" 2>/dev/null | tail -1)"
grep -hE '^(IPv6|IPv4|FAIL)' "$LOG/ping6-stdout.log" 2>/dev/null >> "$LOG/gate-summary.txt" || true

say "G4c 子进程残留（AU2-02.1/.3）"
pgrep -fl 'sleep 30' > "$LOG/pgrep-sleep30.log" 2>&1 || true
pgrep -fl osascript > "$LOG/pgrep-osascript.log" 2>&1 || true
record "G4c sleep30 残留=$(grep -c . "$LOG/pgrep-sleep30.log" || true) osascript 进程=$(grep -c . "$LOG/pgrep-osascript.log" || true)（探针期采样，非断言）"

say "G5 静态契约 + grep 证据（AU2-01.6 / AU2-02.4.10 / AU2-03.2.10 / NR-01.9.10）"
bash "$QA/scripts/static-checks-batch1.sh" > "$LOG/static.log" 2>&1
S_EXIT=$?
G5=FAIL; [[ "$S_EXIT" -eq 0 ]] && G5=PASS
record "G5 static -> $G5"; tail -1 "$LOG/static.log" | sed 's/^/  /'
grep -E '^FAIL' "$LOG/static.log" >> "$LOG/gate-summary.txt" || true
# grep 证据文件（§6.2 要求审查类判据必须有检索命令与输出）
{
  echo '$ grep -Rn "runPrivileged(.*\.ping6" Sources'
  grep -Rn 'runPrivileged(.*\.ping6' Sources || echo '(无命中)'
  echo; echo '$ grep -n "waitUntilExit" Sources/MacToolboxCore/Core/SystemCommand.swift'
  grep -n 'waitUntilExit' Sources/MacToolboxCore/Core/SystemCommand.swift
  echo; echo '$ grep -rn "refreshNetwork" Sources | grep -A2 refreshRoutes'
  grep -rn 'refreshNetwork' Sources | head -20
  echo; echo '$ grep -n "refreshRoutes()" Sources/MacToolboxApp/Features/Network/NetworkView.swift Sources/MacToolboxApp/Shell/RootView.swift'
  grep -n 'refreshRoutes()' Sources/MacToolboxApp/Features/Network/NetworkView.swift Sources/MacToolboxApp/Shell/RootView.swift || echo '(无命中)'
  echo; echo '$ git diff -U0 -- Sources/MacToolboxApp Sources/MacToolboxCore/State | grep "^+" | grep -E "Task\.sleep|usleep"'
  git diff -U0 054f71a -- Sources/MacToolboxApp Sources/MacToolboxCore/State | grep '^+' | grep -E 'Task\.sleep|usleep' || echo '(无命中)'
  echo; echo '$ grep -n "case \(sh\|bash\|zsh\|osascript\)" Sources/MacToolboxCore/Core/SystemCommand.swift'
  sed -n '/public enum SystemTool/,/privilegedAllowed/p' Sources/MacToolboxCore/Core/SystemCommand.swift | grep -E 'case (sh|bash|zsh|osascript)' || echo '(无命中)'
} > "$LOG/grep-batch1.txt" 2>&1

say "G6 AU2-02 稳定性（2.5 MiB 输出 / 交错流 ×20，t2 用例内置 20 轮）"
G6=PASS
for i in $(seq 1 20); do
  swift test --filter 'ProcessRunnerStressTests/(testLargeStdoutIsByteExactTwentyTimes|testInterleavedStreamsAreByteExactTwentyTimes|testTimeoutReturnsPromptlyWithoutBlocking)' \
    > "$LOG/loop-$i.log" 2>&1
  if ! grep -q 'Executed .* with 0 failures' "$LOG/loop-$i.log"; then G6=FAIL; record "G6 第 $i 轮失败：$(grep -E 'error:|failed' "$LOG/loop-$i.log" | head -3 | tr '\n' ' ')"; break; fi
done
record "G6 20 轮（每轮含用例内 20 次重复）-> $G6"

say "汇总"
record "----------------------------------------"
record "RESULT: G1=$G1 G2=$G2 G4a=$G4A G4b=$G4B G5=$G5 G6=$G6"
printf '\n证据目录：%s\n' "$LOG"
[[ "$G1$G2$G4A$G4B$G5$G6" == "PASSPASSPASSPASSPASSPASS" ]]
