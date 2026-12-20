#!/usr/bin/env bash
# v0.8.1 Batch1 门禁 G1–G5（判据 docs/2026-12-20-sysbox-v081-acceptance.md §7）。
# G1 构建 0 warning / G2 测试（188 基线 + ≥24 新增）/ G3 app / G4 DMG / G5 静态契约与 grep 证据。
# 只在 captain 宣布「实现就绪」后运行；本脚本不改代码、不 commit。
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
QA="$ROOT/docs/qa-v081"
STAMP="$(date +%Y%m%d-%H%M%S)"
LOG="$QA/logs/$STAMP"
mkdir -p "$LOG"
cd "$ROOT"

BASELINE_TESTS="${BASELINE_TESTS:-188}"
NEW_TESTS_MIN="${NEW_TESTS_MIN:-24}"
MIN_TOTAL=$((BASELINE_TESTS + NEW_TESTS_MIN))
EXPECT_VERSION="${EXPECT_VERSION:-0.8.1}"

say() { printf '\n== %s ==\n' "$1"; }
record() { printf '%s\n' "$1" >> "$LOG/gate-summary.txt"; }

: > "$LOG/gate-summary.txt"
record "SysBox v0.8.1 Batch1 门禁 @ $STAMP"
record "root=$ROOT head=$(git rev-parse --short HEAD 2>/dev/null || echo n/a) baseline=855341c"
record "测试门槛: baseline=$BASELINE_TESTS + 新增≥$NEW_TESTS_MIN => ≥$MIN_TOTAL"

say "G1a release 构建（swift build -c release）"
swift build -c release > "$LOG/release-build.log" 2>&1
REL_EXIT=$?
REL_WARN=$(grep -Ec 'warning: ' "$LOG/release-build.log" || true)
REL_ERR=$(grep -Ec 'error: ' "$LOG/release-build.log" || true)

say "G1b 含测试构建（swift build --build-tests）"
swift build --build-tests > "$LOG/build.log" 2>&1
BUILD_EXIT=$?
WARN=$(grep -Ec 'warning: ' "$LOG/build.log" || true)
ERR=$(grep -Ec 'error: ' "$LOG/build.log" || true)

G1=FAIL
if [[ "$REL_EXIT" -eq 0 && "$REL_WARN" -eq 0 && "$REL_ERR" -eq 0 && "$BUILD_EXIT" -eq 0 && "$WARN" -eq 0 && "$ERR" -eq 0 ]]; then G1=PASS; fi
record "G1 release: exit=$REL_EXIT warnings=$REL_WARN errors=$REL_ERR | tests-build: exit=$BUILD_EXIT warnings=$WARN errors=$ERR -> $G1"
echo "release: exit=$REL_EXIT w=$REL_WARN e=${REL_ERR}；tests: exit=$BUILD_EXIT w=$WARN e=$ERR -> $G1"

say "G2 测试（swift test）"
swift test > "$LOG/test.log" 2>&1
TEST_EXIT=$?
TEST_LINE=$(grep -E 'Executed [0-9]+ tests?, with [0-9]+ failures?' "$LOG/test.log" | tail -1)
TOTAL=$(printf '%s' "$TEST_LINE" | sed -nE 's/.*Executed ([0-9]+) tests?, with.*/\1/p')
FAILURES=$(printf '%s' "$TEST_LINE" | sed -nE 's/.*with ([0-9]+) failures?.*/\1/p')
[[ -z "$TOTAL" ]] && TOTAL=0
[[ -z "$FAILURES" ]] && FAILURES=1
G2=FAIL
if [[ "$TEST_EXIT" -eq 0 && "$FAILURES" -eq 0 && "$TOTAL" -ge "$MIN_TOTAL" ]]; then G2=PASS; fi
record "G2 test exit=$TEST_EXIT total=$TOTAL failures=$FAILURES 门槛≥$MIN_TOTAL ${TEST_LINE:-<无汇总行>} -> $G2"
echo "exit=$TEST_EXIT total=$TOTAL failures=$FAILURES -> $G2 ${TEST_LINE:-}"

say "G3 app 组装"
APP=FAIL
if bash scripts/build_app.sh > "$LOG/app-build.log" 2>&1; then
  if codesign --verify --deep --strict build/MacToolbox.app > "$LOG/codesign.log" 2>&1; then APP=PASS; fi
fi
record "G3 app 组装 -> ${APP}（log: app-build.log / codesign.log）"
echo "-> $APP"

say "G4 DMG"
DMG=FAIL
VERSION=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist 2>/dev/null || echo unknown)
if bash scripts/build_dmg.sh > "$LOG/dmg-build.log" 2>&1; then
  DMG_PATH="$ROOT/dist/SysBox-${VERSION}.dmg"
  if [[ -f "$DMG_PATH" ]] && hdiutil verify "$DMG_PATH" > "$LOG/dmg-verify.log" 2>&1; then
    DMG=PASS
    record "G4 DMG=$DMG_PATH size=$(du -h "$DMG_PATH" | cut -f1) version=$VERSION 期望=$EXPECT_VERSION -> PASS"
  fi
fi
[[ "$DMG" == FAIL ]] && record "G4 DMG -> FAIL（log: dmg-build.log / dmg-verify.log, version=${VERSION}）"
echo "-> $DMG (version=$VERSION, expect=$EXPECT_VERSION)"

say "G5 静态契约 + grep 证据"
bash "$QA/scripts/static-checks.sh" > "$LOG/static.log" 2>&1
STATIC_EXIT=$?
G5=FAIL; [[ "$STATIC_EXIT" -eq 0 ]] && G5=PASS
record "G5 static -> ${G5}（log: static.log；grep 证据: $QA/logs/grep-*.txt）"
tail -1 "$LOG/static.log" | sed 's/^/  /'

say "汇总"
record "----------------------------------------"
G3="$APP"; G4="$DMG"
record "RESULT: G1=$G1 G2=$G2 G3=$G3 G4=$G4 G5=$G5"
cat "$LOG/gate-summary.txt"
echo
echo "证据目录：$LOG"
[[ "$G1$G2$G3$G4$G5" == "PASSPASSPASSPASSPASS" ]]
