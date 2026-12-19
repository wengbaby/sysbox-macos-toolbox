#!/usr/bin/env bash
# v0.8 门禁复跑：干净构建 → 测试 → .app → 签名 → DMG（acceptance §6 G1/G2）。
# 用法： bash docs/qa/v08/harness/gate.sh
# 产物： docs/qa/v08/logs/{build,test,build-app,codesign,dmg}.log + gate-summary.txt + grep-*.txt
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
LOG="$ROOT/docs/qa/v08/logs"
mkdir -p "$LOG"
SUMMARY="$LOG/gate-summary.txt"
: > "$SUMMARY"
cd "$ROOT"

run() {
  local name="$1"; shift
  echo "==> $name" | tee -a "$SUMMARY"
  "$@" >"$LOG/$name.log" 2>&1
  local rc=$?
  echo "    exit=$rc" | tee -a "$SUMMARY"
  return $rc
}

rm -rf .build
run build swift build --build-tests
echo "    build warnings=$(grep -c 'warning:' "$LOG/build.log" || true)" | tee -a "$SUMMARY"

run test swift test
grep -E "Executed [0-9]+ tests" "$LOG/test.log" | tail -1 | sed 's/^/    /' | tee -a "$SUMMARY"
echo "    test warnings=$(grep -c 'warning:' "$LOG/test.log" || true)" | tee -a "$SUMMARY"

run build-app bash scripts/build_app.sh
echo "    build-app warnings=$(grep -c 'warning:' "$LOG/build-app.log" || true)" | tee -a "$SUMMARY"

run codesign codesign --verify --deep --strict --verbose=2 build/MacToolbox.app
/usr/bin/codesign -dv build/MacToolbox.app 2>&1 | grep -E "Identifier|flags" | sed 's/^/    /' | tee -a "$SUMMARY"

run dmg bash scripts/build_dmg.sh
DMG="$(ls -t dist/*.dmg 2>/dev/null | head -1)"
[ -n "${DMG:-}" ] && { ls -lh "$DMG" | sed 's/^/    /' | tee -a "$SUMMARY"; hdiutil verify "$DMG" 2>&1 | tail -2 | sed 's/^/    /' | tee -a "$SUMMARY"; }

echo "---- 结论判定 ----" | tee -a "$SUMMARY"
echo "判据：build/test/build-app/codesign/dmg 五项 exit=0；build 与 test 的 warning 计数=0。" | tee -a "$SUMMARY"

# acceptance §6.2 冻结证据：grep-*.txt（warning/错误计数留档）
for f in build test build-app; do
  { echo "file=$LOG/$f.log"; echo "warnings=$(grep -c 'warning:' "$LOG/$f.log" 2>/dev/null || true)"; echo "errors=$(grep -c 'error:' "$LOG/$f.log" 2>/dev/null || true)"; } > "$LOG/grep-$f.txt"
done
echo "$(swift --version 2>&1 | head -1)" > "$LOG/grep-swift-version.txt"
/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$ROOT/Resources/Info.plist" > "$LOG/grep-app-version.txt" 2>/dev/null || true
echo "    grep 证据：$(ls "$LOG"/grep-*.txt | wc -l | tr -d ' ') 份" | tee -a "$SUMMARY"
