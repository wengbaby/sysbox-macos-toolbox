#!/usr/bin/env bash
# v1.0.0 全量 QA 门禁（Batch1+2+3 回归 + NR-05 + AU2-05 + DMG 1.0.0）。
# 与 gates-batch2.sh 的差异：BASE=350（Batch2 收口）、清洁构建（F3 复核）、证据落 docs/qa-v100/final。
# 只读运行，不改产品代码。用法：bash docs/qa-v100/scripts/gates-final.sh [--clean] [--skip-dmg]
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
QA="$ROOT/docs/qa-v100"
OUT="$QA/final"
STAMP="$(date +%Y%m%d-%H%M%S)"
LOG="$OUT/logs/$STAMP"
mkdir -p "$LOG" "$OUT/data" "$OUT/shots"
cd "$ROOT"

BASELINE_TESTS="${BASELINE_TESTS:-350}"
NEW_TEST_MIN="${NEW_TEST_MIN:-30}"
EXPECT_VERSION="${EXPECT_VERSION:-1.0.0}"
CLEAN=0; SKIP_DMG=0
for a in "$@"; do
  [[ "$a" == "--clean" ]] && CLEAN=1
  [[ "$a" == "--skip-dmg" ]] && SKIP_DMG=1
done

say(){ printf '\n== %s ==\n' "$1"; }
record(){ printf '%s\n' "$1" | tee -a "$LOG/gate-summary.txt"; }
: > "$LOG/gate-summary.txt"
HEAD=$(git rev-parse --short HEAD 2>/dev/null || echo n/a)
VERSION=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist 2>/dev/null || echo '?')
BUILD=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' Resources/Info.plist 2>/dev/null || echo '?')
record "SysBox v1.0.0 全量 QA 门禁 @ $STAMP"
record "head=$HEAD version=$VERSION build=${BUILD}（期望 ${EXPECT_VERSION}）"
record "基线测试=$BASELINE_TESTS 新增门槛≥$NEW_TEST_MIN clean=$CLEAN skip_dmg=$SKIP_DMG"
record "loadavg=$(sysctl -n vm.loadavg 2>/dev/null | tr -d '{}')"
record "git 脏文件数=$(git status --porcelain 2>/dev/null | wc -l | tr -d ' ')"

if [[ "$CLEAN" -eq 1 ]]; then
  say "清洁构建准备（rm -rf .build）"
  rm -rf "$ROOT/.build"
fi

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
APP_V=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' build/MacToolbox.app/Contents/Info.plist 2>/dev/null || echo '?')

DMG=SKIP
if [[ "$SKIP_DMG" -eq 0 ]]; then
  say "G1d DMG 构建 + 校验（期望 ${EXPECT_VERSION}）"
  DMG=FAIL
  bash scripts/build_dmg.sh > "$LOG/dmg-build.log" 2>&1
  DMG_W=$(grep -Ec 'warning: ' "$LOG/dmg-build.log" || true)
  DMG_PATH="$ROOT/dist/SysBox-${VERSION}.dmg"
  if [[ -f "$DMG_PATH" ]] && hdiutil verify "$DMG_PATH" > "$LOG/dmg-verify.log" 2>&1; then
    DMG=PASS
  fi
  record "G1d DMG $DMG_PATH size=$(du -h "$DMG_PATH" 2>/dev/null | cut -f1) w=${DMG_W:-0} -> $DMG"
fi

G1=FAIL
if [[ "$REL_EXIT" -eq 0 && "$REL_W" -eq 0 && "$REL_E" -eq 0 && "$B_EXIT" -eq 0 && "$B_W" -eq 0 && "$B_E" -eq 0 && "$APP" == PASS && ( "$DMG" == PASS || "$DMG" == SKIP ) ]]; then G1=PASS; fi
record "G1 release(exit=$REL_EXIT w=$REL_W e=$REL_E) tests-build(exit=$B_EXIT w=$B_W e=$B_E) app=$APP(v=$APP_V) dmg=$DMG -> $G1"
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

say "G3 定向：NR-05 / AU2-05 / Batch2 修复与矩阵"
swift test --filter 'PrivilegedWhitelistMatrixTests|ND01ScenarioThroughServiceTests|NR02BatchAcceptanceTests|NetworkRepairAuditTests|NetworkDiagnosticsReportBuilderTests|DNSComparisonConcurrencyTests|PublicIPTimeoutBudgetTests|WiFiServiceBehaviorTests|NetworkHealthMatrixTests|NetworkRepairTests|PublicIPChannelsStoreTests' > "$LOG/targeted.log" 2>&1
G3=FAIL; grep -q 'with 0 failures' "$LOG/targeted.log" && G3=PASS
record "G3 targeted -> $G3 $(grep -E 'Executed [0-9]+ tests' "$LOG/targeted.log" | tail -1)"

say "G4 Batch1/Batch2 静态回归 + Batch3 静态契约"
FINAL_MODE=1 bash "$QA/scripts/static-checks-batch1.sh" > "$LOG/static-batch1.log" 2>&1; S1=$?
bash "$QA/scripts/static-checks-batch2.sh" > "$LOG/static-batch2.log" 2>&1; S2=$?
bash "$QA/scripts/static-checks-batch3.sh" > "$LOG/static-batch3.log" 2>&1; S3=$?
G4=FAIL; [[ "$S1" -eq 0 && "$S2" -eq 0 && "$S3" -eq 0 ]] && G4=PASS
record "G4 static batch1=$([[ $S1 -eq 0 ]] && echo PASS || echo FAIL) batch2=$([[ $S2 -eq 0 ]] && echo PASS || echo FAIL) batch3=$([[ $S3 -eq 0 ]] && echo PASS || echo FAIL) -> $G4"
for f in static-batch1 static-batch2 static-batch3; do grep -E '^FAIL' "$LOG/$f.log" >> "$LOG/gate-summary.txt" 2>/dev/null || true; done

say "G5 关键证据采集"
{
  echo '$ wc -l Tools 拆分文件'
  wc -l Sources/MacToolboxApp/Features/Tools/ToolsView.swift Sources/MacToolboxApp/Features/Tools/QuickActionsTab.swift Sources/MacToolboxApp/Features/Tools/DiskToolsTab.swift Sources/MacToolboxApp/Features/Tools/BatterySensorsTabs.swift 2>/dev/null
  echo; echo '$ grep -n "runPrivileged" NetworkDiagnosticsService.swift（应为空）'
  grep -n 'runPrivileged' Sources/MacToolboxCore/Services/NetworkDiagnosticsService.swift || echo '(无命中)'
  echo; echo '$ grep -c "func test" NR-05 / AU2-05 套件'
  grep -c 'func test' Tests/MacToolboxCoreTests/NetworkDiagnosticsAndRepairTests.swift Tests/MacToolboxCoreTests/WiFiServiceBehaviorTests.swift 2>/dev/null
  echo; echo '$ grep -n "WiFiHardwareProviding\\|WiFiHardwareState\\|CoreWLANHardware" WiFiService.swift'
  grep -n 'WiFiHardwareProviding\|WiFiHardwareState\|CoreWLANHardware' Sources/MacToolboxCore/Services/WiFiService.swift | head -6
} > "$LOG/grep-final.txt" 2>&1

say "汇总"
record "----------------------------------------"
record "RESULT: G1=$G1 G2=$G2 G3=$G3 G4=$G4"
printf '\n证据目录：%s\n' "$LOG"
[[ "$G1$G2$G3$G4" == "PASSPASSPASSPASS" ]]
