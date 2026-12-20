#!/usr/bin/env bash
# v0.8 8 页页头取证（**后台模式**）：逐页 AXPress 侧栏 → dump → 截图（全程不激活窗口）。
# 用法： bash docs/qa/v08/harness/dump-pages.sh [宽] [高]
# 产物： docs/qa/v08/data/ax-page-<n>-<名>.txt、docs/qa/v08/shots/page-<n>-<名>-WxH.png
# 前置： build/MacToolbox.app 已用 `open -g` 启动；/tmp/sbaxv8 已编译。
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
DATA="$ROOT/docs/qa/v08/data"
mkdir -p "$DATA"
W="${1:-1440}"
H="${2:-900}"
BIN="${SB_AXV8:-/tmp/sbaxv8}"

PID="${SB_PID:-$(pgrep -x MacToolboxApp | head -1)}"   # 多实例时用 SB_PID 指定
[ -n "${PID:-}" ] || { echo "MacToolboxApp 未运行"; exit 1; }
[ -x "$BIN" ] || { echo "缺少 ${BIN}（编译方式见 README）"; exit 1; }

# AX 改尺寸（允许的后台操作）；不 raise、不 set frontmost
"$BIN" "$PID" frame "$W" "$H" >/dev/null
sleep 1

i=0
for name in 总览 进程 启动项 代理 Wi-Fi 网络 系统工具 权限与审计; do
  i=$((i + 1))
  out="$DATA/ax-page-$i-$name.txt"
  "$BIN" "$PID" press "$name" >/dev/null   # AXPress，后台可用
  sleep 0.9
  "$BIN" "$PID" dump 12 >"$out"
  echo "page $i $name → ${out#$ROOT/} $(wc -l <"$out" | tr -d ' ') lines"
  bash "$ROOT/docs/qa/v08/harness/shots.sh" "R1-page-$i-$name" "$W" "$H" >/dev/null 2>&1 || true
  bash "$ROOT/docs/qa/v08/harness/plate.sh" "R1-page-$i-$name" "$W" "$H" "" expanded live >/dev/null 2>&1 || true
done

"$BIN" "$PID" count AXToolbar | tee "$DATA/ax-toolbar.txt"
echo "完成：$(ls "$DATA"/ax-page-*.txt | wc -l | tr -d ' ') 份 dump"
