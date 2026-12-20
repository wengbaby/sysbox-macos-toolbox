#!/usr/bin/env bash
# v0.8 F 性能取证（**后台**）：xctrace Hitches 单仪器录制 + 滚动/翻页/切页/缩放驱动 + PageChange signpost。
#
# 口径（acceptance §6.4、docs/2026-12-20-sysbox-v08-performance.md §2.3）：
#   - 录制：`xctrace record --instrument 'Hitches'`（**不要用 Animation Hitches 模板**：10 s 会写 ~10 GB）；
#     每场景 9 s，导出 `hitches`（本进程，门禁）与 `hitches-frame-lifetimes`（显示器级，仅参考）。
#   - HTR = Σ hitch duration / 窗口秒数，门禁 ≤5（目标 <2）；单次 ≥100 ms 计数门禁 0。
#   - 滚动驱动：`axv8 scrollsteps`（AXScrollBar AXValue 步进，性能基线同法）。**这不是真实触控板**，
#     报告必须写明注入手段；真实触控板滚动仍记未验证。
#
# 用法：
#   bash perf4.sh <标签> [秒=9] [页面]
# 例：
#   bash perf4.sh 进程-滚动 9 进程
#   bash perf4.sh 启动项-滚动 9 启动项
#   bash perf4.sh 网络-滚动 9 网络
#   bash perf4.sh 审计-滚动 9 权限与审计
#   bash perf4.sh resize 9            # 只切页 + 改窗，不滚
# 前置：build/MacToolbox.app 已 open -g（被测构建）；/tmp/sbaxv8 已编译。
# 产物：data/hitch.md（追加行）、data/hitch-<tag>.xml、data/frames-<tag>.xml、
#       data/hitch-toc-<tag>.txt、data/signpost-<tag>.txt、logs/xctrace-<tag>.log
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
DATA="$ROOT/docs/qa/v08/data"
LOGS="$ROOT/docs/qa/v08/logs"
mkdir -p "$DATA" "$LOGS"
BIN="${SB_AXV8:-/tmp/sbaxv8}"
PID="${SB_PID:-$(pgrep -x MacToolboxApp | head -1)}"
TAG="${1:-page}"
SEC="${2:-9}"
PAGE="${3:-}"
TRACE="/tmp/sbv08-hitch-$TAG.trace"

[ -n "${PID:-}" ] || { echo "MacToolboxApp 未运行"; exit 1; }
[ -x "$BIN" ] || { echo "缺少 $BIN"; exit 1; }

if [ ! -f "$DATA/hitch.md" ]; then
  {
    echo "# Animation Hitches（F 门禁）"
    echo
    echo "方法：xctrace --instrument Hitches（非 Animation Hitches 模板）+ 9 s 窗口；"
    echo "滚动由 axv8 scrollsteps（AXScrollBar AXValue 步进）驱动（注入，非真实触控板）；"
    echo "数据来自本进程 hitches 表，frame-lifetimes 仅参考。"
    echo
    echo "| 场景 | hitch | P50(ms) | P95(ms) | P99(ms) | max(ms) | ≥100ms | HTR(ms/s) | 判定 |"
    echo "| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | --- |"
  } > "$DATA/hitch.md"
fi

# 1) PageChange signpost（翻页/筛选内环时延；与 hitches 互补）
log show --signpost --last 10m --style compact \
  --predicate 'subsystem == "com.sysbox.sysbox"' > "$DATA/signpost-$TAG.txt" 2>/dev/null || true
/usr/bin/python3 "$ROOT/docs/qa/v08/harness/signpost.py" "$DATA/signpost-$TAG.txt" \
  --out "$DATA/pagination-displayall.md" --label "$TAG" | tee -a "$LOGS/xctrace-$TAG.log"

# 2) 录制
rm -rf "$TRACE"
xctrace record --instrument 'Hitches' --attach "$PID" \
  --time-limit "${SEC}s" --output "$TRACE" --no-prompt \
  > "$LOGS/xctrace-$TAG.log" 2>&1 &
XJOB=$!
sleep 1

# 3) 驱动
if [ -n "$PAGE" ]; then
  "$BIN" "$PID" press "$PAGE" >/dev/null 2>&1
  sleep 0.8
  # ≈ 600 步上去 + 600 步下来 × 6 ms ≈ 7.2 s，覆盖 9 s 窗口主体
  "$BIN" "$PID" scrollsteps 600 6000 >/dev/null 2>&1
else
  for page in 进程 启动项 网络 权限与审计; do
    "$BIN" "$PID" press "$page" >/dev/null 2>&1
    sleep 0.5
  done
  "$BIN" "$PID" frame 960 700 >/dev/null 2>&1
  sleep 0.4
  "$BIN" "$PID" frame 1440 900 >/dev/null 2>&1
fi
wait "$XJOB" || true
"$BIN" "$PID" frame 1440 900 >/dev/null 2>&1

if [ ! -d "$TRACE" ]; then
  echo "xctrace 录制失败（见 logs/xctrace-$TAG.log）→ 记「未验证」"
  echo "| $TAG | — | — | — | — | — | — | — | 未验证（录制失败） |" >> "$DATA/hitch.md"
  exit 2
fi

# 4) 导出 + 解析（hitches 门禁；frame-lifetimes 参考）
xctrace export --input "$TRACE" --toc > "$DATA/hitch-toc-$TAG.txt" 2>>"$LOGS/xctrace-$TAG.log" || true
XML="$DATA/hitch-$TAG.xml"
FRAMES="$DATA/frames-$TAG.xml"
xctrace export --input "$TRACE" --xpath '/trace-toc/run[@number="1"]/data/table[@schema="hitches"]' > "$XML" 2>>"$LOGS/xctrace-$TAG.log" || true
xctrace export --input "$TRACE" --xpath '/trace-toc/run[@number="1"]/data/table[@schema="hitches-frame-lifetimes"]' > "$FRAMES" 2>>"$LOGS/xctrace-$TAG.log" || true

if [ ! -s "$XML" ]; then
  echo "hitches 表导出为空 → 记「未验证」（trace 保留 ${TRACE}）"
  echo "| $TAG | — | — | — | — | — | — | — | 未验证（导出为空） |" >> "$DATA/hitch.md"
  exit 2
fi

PROC_NAME="$(ps -p "$PID" -o comm= 2>/dev/null | xargs basename 2>/dev/null)"
[ -n "${PROC_NAME:-}" ] || PROC_NAME="MacToolboxApp"
/usr/bin/python3 "$ROOT/docs/qa/v08/harness/hitch.py" "$XML" --frames "$FRAMES" \
  --window-sec "$SEC" --label "$TAG" --process "$PROC_NAME" --out "$DATA/hitch.md"
