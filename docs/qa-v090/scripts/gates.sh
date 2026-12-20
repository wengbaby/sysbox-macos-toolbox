#!/usr/bin/env bash
# v0.9.0 Batch3 门禁 G1–G5（实现就绪后运行；不改代码、不 commit）。
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
QA="$ROOT/docs/qa-v090"
STAMP="$(date +%Y%m%d-%H%M%S)"
LOG="$QA/logs/$STAMP"
mkdir -p "$LOG"
cd "$ROOT"

BASELINE_TESTS="${BASELINE_TESTS:-258}"   # v0.8.2 最终基线，不得回归
EXPECT_VERSION="${EXPECT_VERSION:-0.9.0}"

say() { printf '\n== %s ==\n' "$1"; }
record() { printf '%s\n' "$1" >> "$LOG/gate-summary.txt"; }
: > "$LOG/gate-summary.txt"
record "SysBox v0.9.0 Batch3 门禁 @ $STAMP"
record "root=$ROOT head=$(git rev-parse --short HEAD 2>/dev/null || echo n/a)"
record "测试门槛: ≥${BASELINE_TESTS}（v0.8.2 基线不回归）"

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
G1=FAIL; [[ "$REL_EXIT" -eq 0 && "$REL_W" -eq 0 && "$REL_E" -eq 0 && "$B_EXIT" -eq 0 && "$B_W" -eq 0 && "$B_E" -eq 0 ]] && G1=PASS
record "G1 release: exit=$REL_EXIT w=$REL_W e=$REL_E | tests: exit=$B_EXIT w=$B_W e=$B_E -> $G1"
echo "release exit=$REL_EXIT w=$REL_W e=${REL_E}；tests exit=$B_EXIT w=$B_W e=$B_E -> $G1"

say "G2 测试"
swift test > "$LOG/test.log" 2>&1
T_EXIT=$?
T_LINE=$(grep -E 'Executed [0-9]+ tests?, with [0-9]+ failures?' "$LOG/test.log" | tail -1)
TOTAL=$(printf '%s' "$T_LINE" | sed -nE 's/.*Executed ([0-9]+) tests?, with.*/\1/p'); [[ -z "$TOTAL" ]] && TOTAL=0
FAILS=$(printf '%s' "$T_LINE" | sed -nE 's/.*with ([0-9]+) failures?.*/\1/p'); [[ -z "$FAILS" ]] && FAILS=1
G2=FAIL; [[ "$T_EXIT" -eq 0 && "$FAILS" -eq 0 && "$TOTAL" -ge "$BASELINE_TESTS" ]] && G2=PASS
record "G2 exit=$T_EXIT total=$TOTAL failures=$FAILS 门槛≥$BASELINE_TESTS -> $G2 ${T_LINE:-<无汇总行>}"
echo "exit=$T_EXIT total=$TOTAL failures=$FAILS -> $G2"

say "G3 app"
APP=FAIL
if bash scripts/build_app.sh > "$LOG/app-build.log" 2>&1 \
   && codesign --verify --deep --strict build/MacToolbox.app > "$LOG/codesign.log" 2>&1; then APP=PASS; fi
record "G3 app -> $APP"
echo "-> $APP"

say "G4 DMG"
DMG=FAIL
V=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist 2>/dev/null || echo unknown)
rm -f "$ROOT"/dist/rw.*.SysBox-*.dmg 2>/dev/null || true
if bash scripts/build_dmg.sh > "$LOG/dmg-build.log" 2>&1; then
  P="$ROOT/dist/SysBox-${V}.dmg"
  if [[ -f "$P" ]] && hdiutil verify "$P" > "$LOG/dmg-verify.log" 2>&1; then
    DMG=PASS; record "G4 DMG=$P size=$(du -h "$P" | cut -f1) version=$V 期望=$EXPECT_VERSION -> PASS"
  fi
fi
[[ "$DMG" == FAIL ]] && record "G4 DMG -> FAIL（log: dmg-build.log / dmg-verify.log, version=${V}）"
echo "-> $DMG (version=$V, expect=$EXPECT_VERSION)"

say "G5 静态契约"
bash "$QA/scripts/static-checks.sh" > "$LOG/static.log" 2>&1
S_EXIT=$?
G5=FAIL; [[ "$S_EXIT" -eq 0 ]] && G5=PASS
record "G5 static -> $G5"
tail -1 "$LOG/static.log" | sed 's/^/  /'

say "汇总"
G3="$APP"; G4="$DMG"
record "----------------------------------------"
record "RESULT: G1=$G1 G2=$G2 G3=$G3 G4=$G4 G5=$G5"
cat "$LOG/gate-summary.txt"
echo
echo "证据目录：$LOG"
[[ "$G1$G2$G3$G4$G5" == "PASSPASSPASSPASSPASS" ]]
