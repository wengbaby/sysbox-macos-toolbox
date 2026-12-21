#!/usr/bin/env bash
# v1.0.0 Batch2 门禁（ND-01~04 / NR-02~03）。只读运行，不改产品代码。
# 对齐 docs/2026-12-21-sysbox-v100-batch2-acceptance.md §7/§8：BASELINE_TESTS=289，新增 ≥34 例。
# 证据落 docs/qa-v100/batch2/{logs,data,shots}（logs 不入库）。
# 用法：bash docs/qa-v100/scripts/gates-batch2.sh [--skip-dmg]
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
QA="$ROOT/docs/qa-v100"
B2="$QA/batch2"
STAMP="$(date +%Y%m%d-%H%M%S)"
LOG="$B2/logs/$STAMP"
mkdir -p "$LOG" "$B2/data"
cd "$ROOT"

BASELINE_COMMIT="${BASELINE_COMMIT:-867e66d}"
BASELINE_TESTS="${BASELINE_TESTS:-289}"
NEW_TEST_MIN="${NEW_TEST_MIN:-34}"
SKIP_DMG=0
[[ "${1:-}" == "--skip-dmg" ]] && SKIP_DMG=1

say(){ printf '\n== %s ==\n' "$1"; }
record(){ printf '%s\n' "$1" | tee -a "$LOG/gate-summary.txt"; }
: > "$LOG/gate-summary.txt"
HEAD=$(git rev-parse --short HEAD 2>/dev/null || echo n/a)
record "SysBox v1.0.0 Batch2 门禁 @ $STAMP"
record "head=$HEAD 基线commit=$BASELINE_COMMIT 基线测试=$BASELINE_TESTS 新增门槛≥$NEW_TEST_MIN"
record "版本=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist 2>/dev/null || echo '?') 构建=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' Resources/Info.plist 2>/dev/null || echo '?')"
record "loadavg=$(sysctl -n vm.loadavg 2>/dev/null | tr -d '{}')"
record "git 脏文件数=$(git status --porcelain 2>/dev/null | wc -l | tr -d ' ')"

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
bash scripts/build_app.sh > "$LOG/app-build.log" 2>&1 || APP=FAIL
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
fi

G1=FAIL
if [[ "$REL_EXIT" -eq 0 && "$REL_W" -eq 0 && "$REL_E" -eq 0 && "$B_EXIT" -eq 0 && "$B_W" -eq 0 && "$B_E" -eq 0 && "$APP" == PASS && ( "$DMG" == PASS || "$DMG" == SKIP ) ]]; then G1=PASS; fi
record "G1 release(exit=$REL_EXIT w=$REL_W e=$REL_E) tests(exit=$B_EXIT w=$B_W e=$B_E) app=$APP dmg=$DMG -> $G1"
grep -E 'warning: ' "$LOG/release-build.log" "$LOG/build.log" "$LOG/app-build.log" 2>/dev/null | head -20 >> "$LOG/gate-summary.txt" || true

say "G2 全量测试"
swift test > "$LOG/test.log" 2>&1
T_EXIT=$?
T_LINE=$(grep -E 'Executed [0-9]+ tests?, with [0-9]+ failures?' "$LOG/test.log" | tail -1)
TOTAL=$(printf '%s' "$T_LINE" | sed -nE 's/.*Executed ([0-9]+) tests?, with.*/\1/p'); [[ -z "$TOTAL" ]] && TOTAL=0
FAILS=$(printf '%s' "$T_LINE" | sed -nE 's/.*with ([0-9]+) failures?.*/\1/p'); [[ -z "$FAILS" ]] && FAILS=1
NEW_TESTS=$((TOTAL - BASELINE_TESTS))
G2=FAIL; [[ "$T_EXIT" -eq 0 && "$FAILS" -eq 0 && "$TOTAL" -ge "$BASELINE_TESTS" && "$NEW_TESTS" -ge "$NEW_TEST_MIN" ]] && G2=PASS
record "G2 exit=$T_EXIT total=$TOTAL failures=$FAILS 新增=${NEW_TESTS}（门槛≥${NEW_TEST_MIN}） -> $G2 ${T_LINE:-<无汇总行>}"

say "G4a 6 层矩阵与修复批次定向测试"
swift test --filter 'NetworkHealthMatrixTests|NetworkDiagnosticsServiceTests|DNSQueryServerTests|PublicIPMultiSourceTests|LoopbackPortProbeTests|NetworkHealthStoreWiringTests|NetworkRepairTests' > "$LOG/targeted.log" 2>&1
G4A=FAIL; grep -q 'with 0 failures' "$LOG/targeted.log" && G4A=PASS
record "G4a diagnostics+repair 定向 -> $G4A $(grep -E 'Executed [0-9]+ tests' "$LOG/targeted.log" | tail -1)"

say "G5 静态契约（B1 单批次 / B3 诊断只读 / ND-02~04 / NR-03 文件边界）"
bash "$QA/scripts/static-checks-batch2.sh" > "$LOG/static.log" 2>&1
S_EXIT=$?
G5=FAIL; [[ "$S_EXIT" -eq 0 ]] && G5=PASS
record "G5 static -> $G5"; tail -1 "$LOG/static.log" | sed 's/^/  /'
grep -E '^FAIL' "$LOG/static.log" >> "$LOG/gate-summary.txt" || true

say "证据采集（grep / 行数 / 批次形状）"
{
  echo '$ grep -n "runPrivileged\|runPrivilegedBatch" Sources/MacToolboxCore/Services/NetworkDiagnosticsService.swift'
  grep -n 'runPrivileged' Sources/MacToolboxCore/Services/NetworkDiagnosticsService.swift || echo '(无命中)'
  echo; echo '$ grep -n "runPrivilegedBatch" Sources/MacToolboxCore/Services/NetworkRepairService.swift'
  grep -n 'runPrivilegedBatch' Sources/MacToolboxCore/Services/NetworkRepairService.swift
  echo; echo '$ grep -rn "clearAll\|applyBatch\|resetDNSToDHCP\|flushDNSCache()" Sources/MacToolboxCore/Services/NetworkRepairService.swift'
  grep -nE 'clearAll|applyBatch|resetDNSToDHCP|flushDNSCache\(\)' Sources/MacToolboxCore/Services/NetworkRepairService.swift || echo '(无命中)'
  echo; echo '$ wc -l 关键文件'
  wc -l Sources/MacToolboxCore/Services/NetworkDiagnosticsService.swift Sources/MacToolboxCore/Services/NetworkRepairService.swift Sources/MacToolboxApp/Features/Network/NetworkRepairSection.swift Sources/MacToolboxApp/Features/Network/NetworkDiagnosticsTab.swift 2>/dev/null
  echo; echo '$ grep -rn "NSSavePanel" Sources/'
  grep -rn 'NSSavePanel' Sources/ || echo '(无命中)'
} > "$LOG/grep-batch2.txt" 2>&1

say "G6 UI 冒烟（后台：open -g + screencapture -l + AX）"
record "G6 UI：见 docs/qa-v100-batch2.md 可见面章节（960/1440 截图）"

say "汇总"
record "----------------------------------------"
record "RESULT: G1=$G1 G2=$G2 G4a=$G4A G5=$G5"
printf '\n证据目录：%s\n' "$LOG"
[[ "$G1$G2$G4A$G5" == "PASSPASSPASSPASS" ]]
