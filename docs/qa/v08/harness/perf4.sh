#!/usr/bin/env bash
# v0.8 F 性能取证（**后台**）：Animation Hitches 录制 + PageChange signpost + 翻页/切页/缩放驱动。
#
# 口径（acceptance §6.4）：xctrace「Animation Hitches」+ SwiftUI；每页 3 次取中位；
# 翻页/筛选优先用 os_signpost（本仓 SBPagerSignpost）。本脚本只驱动与采集，不做判定改写。
#
# 后台限制（必须写进报告）：滚动在后台不可触发（v0.7 实测 AXScroll 无位移、postToPid 无效），
# 因此「滚动 hitch」记未验证；本脚本驱动的是翻页/切页/改窗，作为同页基线。
#
# 用法： bash docs/qa/v08/harness/perf4.sh <标签> [秒=20]
# 前置： build/MacToolbox.app 已 open -g；已装 Xcode（xctrace）；/tmp/sbaxv8 已编译。
# 产物： data/hitch.md（表）、data/hitch-<tag>.xml、data/hitch-toc-<tag>.txt、
#        data/signpost-<tag>.txt、logs/xctrace-<tag>.log
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
DATA="$ROOT/docs/qa/v08/data"
LOGS="$ROOT/docs/qa/v08/logs"
mkdir -p "$DATA" "$LOGS"
BIN="${SB_AXV8:-/tmp/sbaxv8}"
PID="${SB_PID:-$(pgrep -x MacToolboxApp | head -1)}"
TAG="${1:-page}"
SEC="${2:-20}"
TRACE="/tmp/sbv08-hitch-$TAG.trace"
XML="$DATA/hitch-$TAG.xml"
OUT="$DATA/hitch.md"

[ -n "${PID:-}" ] || { echo "MacToolboxApp 未运行"; exit 1; }
[ -x "$BIN" ] || { echo "缺少 $BIN"; exit 1; }

if [ ! -f "$OUT" ]; then
  {
    echo "# Animation Hitches（F 门禁）"
    echo
    echo "方法：xctrace Animation Hitches attach；驱动 = 4 页切换 + 翻页 + 窗口 960↔1440 缩放。"
    echo "滚动 hitch 后台不可触发（见 README「后台限制」），单列说明。"
    echo
    echo "| 页/场景 | hitches | P50(ms) | P95(ms) | P99(ms) | max(ms) | ≥100ms | HTR(ms/s) | 判定 |"
    echo "| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | --- |"
  } > "$OUT"
fi

# 1) PageChange signpost（翻页/筛选内环时延）
log show --signpost --last 10m --style compact \
  --predicate 'subsystem == "com.sysbox.sysbox"' > "$DATA/signpost-$TAG.txt" 2>/dev/null || true
echo "== PageChange signpost =="
/usr/bin/python3 "$ROOT/docs/qa/v08/harness/signpost.py" "$DATA/signpost-$TAG.txt" \
  --out "$DATA/pagination-displayall.md" --label "$TAG" | tee -a "$LOGS/xctrace-$TAG.log"

# 2) xctrace 录制（后台 attach）
rm -rf "$TRACE"
xctrace record --template "Animation Hitches" --attach "$PID" \
  --time-limit "${SEC}s" --output "$TRACE" --no-prompt \
  > "$LOGS/xctrace-$TAG.log" 2>&1 &
XJOB=$!
sleep 2

# 3) 驱动（不抢焦点）：切页 → 翻页 → 缩放
for round in 1 2 3; do
  for page in 进程 启动项 网络 权限与审计; do
    "$BIN" "$PID" press "$page" >/dev/null 2>&1
    sleep 0.7
    "$BIN" "$PID" press "下一页" >/dev/null 2>&1
    sleep 0.4
  done
done
"$BIN" "$PID" frame 960 700 >/dev/null 2>&1
sleep 1
"$BIN" "$PID" frame 1440 900 >/dev/null 2>&1
sleep 1

wait "$XJOB" || true
if [ ! -d "$TRACE" ]; then
  echo "xctrace 录制失败（见 logs/xctrace-$TAG.log；可能缺少开发者工具授权）→ 记「未验证」"
  echo "- $TAG：xctrace 录制失败 → 未验证（见 logs/xctrace-$TAG.log）" >> "$OUT"
  exit 2
fi

# 4) 导出 hitch 表（候选 schema/xpath，Xcode 版本差异）
xctrace export --input "$TRACE" --toc > "$DATA/hitch-toc-$TAG.txt" 2>>"$LOGS/xctrace-$TAG.log" || true
XPATHS=(
  '/trace-toc/run[@number="1"]/data/table[@schema="hitch-data"]'
  '/trace-toc/run[@number="1"]/data/table[@schema="animation-hitches"]'
  '/trace-toc/run[@number="1"]/data/table[@schema="hitches"]'
)
GOT=0
for xp in "${XPATHS[@]}"; do
  if xctrace export --input "$TRACE" --xpath "$xp" > "$XML" 2>>"$LOGS/xctrace-$TAG.log" && [ -s "$XML" ]; then
    if grep -qi "duration" "$XML"; then GOT=1; break; fi
  fi
done

if [ "$GOT" -eq 0 ]; then
  echo "hitch 表未按候选 schema 导出 → 保留 trace 人工查看：$TRACE"
  echo "- $TAG：hitch 表 schema 未命中候选 → 未验证（trace 保留 $TRACE）" >> "$OUT"
  exit 2
fi

/usr/bin/python3 "$ROOT/docs/qa/v08/harness/hitch.py" "$XML" \
  --duration-sec "$SEC" --label "$TAG" --out "$OUT"
