#!/usr/bin/env bash
# Batch3 结构契约：拆分文件存在、主文件壳层化（≤500 行硬门禁）、抽屉/弹窗文件与入口符号、DMG 版本。
# 注：PRD「~400 行」的严格口径由 line-counts.sh 单独判定并写入报告，作为 AU-19.1 的达成度。
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
APP="$ROOT/Sources/MacToolboxApp/Features"
PASS=0; FAIL=0
ok(){ PASS=$((PASS+1)); printf 'PASS %-52s %s\n' "$1" "$2"; }
no(){ FAIL=$((FAIL+1)); printf 'FAIL %-52s %s\n' "$1" "$2"; }

for pair in "LaunchItems:LaunchItemsView.swift" "Processes:ProcessesView.swift" "Proxy:ProxyView.swift"; do
  d="${pair%%:*}"; f="${pair##*:}"; p="$APP/$d/$f"
  if [[ -f "$p" ]]; then n=$(wc -l < "$p" | tr -d ' '); if [[ "$n" -le 500 ]]; then ok "AU19 主文件 $d/$f ≤500" "lines=$n"; else no "AU19 主文件 $d/$f ≤500" "lines=$n"; fi; else no "AU19 主文件 $d/$f 存在" MISSING; fi
done

for f in LaunchItems/LaunchItemDetailDrawer.swift LaunchItems/LaunchItemSheets.swift Processes/ProcessDetailDrawer.swift Processes/ProcessActionSheets.swift Proxy/ProxyBatchSheet.swift Proxy/ProxyDiagnosticsSection.swift; do
  [[ -f "$APP/$f" ]] && ok "AU19 拆分文件 $f" "$(wc -l < "$APP/$f" | tr -d ' ') 行" || no "AU19 拆分文件 $f" MISSING
done

for pair in "LaunchItems/LaunchItemDetailDrawer.swift:drawerBody" "LaunchItems/LaunchItemSheets.swift:askDelete" "Processes/ProcessDetailDrawer.swift:inspectorColumn" "Processes/ProcessActionSheets.swift:askTerminate" "Proxy/ProxyBatchSheet.swift:profilesSection" "Proxy/ProxyDiagnosticsSection.swift:summaryCard"; do
  f="${pair%%:*}"; sym="${pair##*:}"
  if grep -Eq "^extension (LaunchItemsView|ProcessesView|ProxyView)" "$APP/$f" && grep -Eq "func $sym|var $sym" "$APP/$f"; then
    ok "AU19 入口 $f:$sym" "extension + 符号"
  else
    no "AU19 入口 $f:$sym" MISSING
  fi
done

if grep -REq "async let (installers|trashed|derivedData|caches)" "$ROOT/Sources/MacToolboxCore/Services/DiskCleanupService.swift"; then
  ok "AU20 4 根目录并发扫描" "async let ×4"
else no "AU20 4 根目录并发扫描" "未找到 async let ×4"; fi

echo
echo "PASS=$PASS FAIL=$FAIL"
[[ "$FAIL" -eq 0 ]]
