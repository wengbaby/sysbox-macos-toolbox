#!/usr/bin/env bash
# v0.8 P0-2 进程点击不跳滚（**后台**）：对列表内 20 行依次 AXPress（等价点按行），
# 逐次对比同一行 y 与全表 y：scrollOffset 偏差必须 = 0 pt。
#
# 方法说明：
#   - AXPress 触发的是行按钮自身的 action（= 鼠标点按的处理路径 select()），后台可用；
#     真实鼠标点击在后台不可触达（v0.7 已证 postToPid 点击无效），故以 AXPress 为等价证据。
#   - 先切「按 PID 排序」冻结行序，避免 2 s 采样按 CPU 重排把「行重排」误判成「滚动」。
#   - 检查器出现用 `findtext 关闭检查器`（检查器关闭按钮的 accessibilityLabel）作证据。
#
# 用法： bash docs/qa/v08/harness/scrollcheck.sh [runs=20]
# 前置： build/MacToolbox.app 已 open -g；/tmp/sbaxv8 已编译；窗口 ≥1180×760。
# 产物： data/scrollcheck-<时间戳>.md（逐次 Δy 表 + 汇总）
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
DATA="$ROOT/docs/qa/v08/data"
mkdir -p "$DATA"
BIN="${SB_AXV8:-/tmp/sbaxv8}"
PID="${SB_PID:-$(pgrep -x MacToolboxApp | head -1)}"
RUNS="${1:-20}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

[ -n "${PID:-}" ] || { echo "MacToolboxApp 未运行"; exit 1; }
[ -x "$BIN" ] || { echo "缺少 ${BIN}（编译方式见 README）"; exit 1; }

OUT="$DATA/scrollcheck-$(date +%H%M%S).md"
BASE="$TMP/base.tsv"

"$BIN" "$PID" press "进程" >/dev/null 2>&1
sleep 0.8
"$BIN" "$PID" press "按PID排序" >/dev/null 2>&1
sleep 1.0
"$BIN" "$PID" rows > "$BASE"
mapfile -t LABELS < <(awk -F'\t' 'NF>=4 && $2!="" {print $2}' "$BASE" | head -n "$RUNS")
N=${#LABELS[@]}

{
  echo "# 进程点击不跳滚（P0-2）· pid=$PID runs=$N $(date '+%F %T')"
  echo
  echo "| # | 行 | y_before | y_after | Δy | 检查器 |"
  echo "| ---: | --- | ---: | ---: | ---: | --- |"
} > "$OUT"

MAX=0
INSP=0
for i in "${!LABELS[@]}"; do
  lbl="${LABELS[$i]}"
  B="$TMP/b.tsv"; A="$TMP/a.tsv"
  "$BIN" "$PID" rows > "$B"
  "$BIN" "$PID" press "$lbl" >/dev/null 2>&1
  sleep 0.35
  "$BIN" "$PID" rows > "$A"
  line="$("$BIN" "$PID" findtext "关闭检查器" 2>/dev/null)"
  cnt="$(printf '%s' "$line" | sed -n 's/^count=\([0-9]*\).*/\1/p')"
  cnt="${cnt:-0}"
  INSP=$((INSP + cnt))
  d="$(/usr/bin/python3 "$ROOT/docs/qa/v08/harness/rowdiff.py" "$B" "$A" --label "$lbl")"
  if [ "$(printf '%s' "$d" | cut -f1)" = "MISSING" ]; then
    echo "| $((i + 1)) | $lbl | - | - | 行缺失 | $cnt |" >> "$OUT"
    continue
  fi
  dy="$(printf '%s' "$d" | cut -f4)"
  yb="$(printf '%s' "$d" | cut -f2)"
  ya="$(printf '%s' "$d" | cut -f3)"
  if [ -z "$dy" ]; then
    echo "| $((i + 1)) | $lbl | $yb | $ya | 解析失败 | $cnt |" >> "$OUT"
    continue
  fi
  abs=${dy#-}
  [ "$abs" -gt "$MAX" ] && MAX=$abs
  echo "| $((i + 1)) | $lbl | $yb | $ya | $dy | $cnt |" >> "$OUT"
done

{
  echo
  echo "## 汇总"
  echo
  echo "- 点击次数：${N}（不同行，含检查器打开/切换）"
  echo "- max |Δy| = **$MAX pt**（判据 = 0 pt）"
  echo "- 检查器打开证据（「关闭检查器」命中次数累计）：$INSP"
  if [ "$INSP" -eq 0 ]; then
    echo "- 判定：**未验证** —— AXPress 未触发检查器（选择未生效），本次不作 PASS/FAIL"
  elif [ "$MAX" -eq 0 ]; then
    echo "- 判定：**PASS**"
  else
    echo "- 判定：**FAIL** —— 点击导致列表位移，scrollTo 未与 selectedPID 解耦"
  fi
  echo
  echo "> 真实鼠标点按在后台不可触达（v0.7 已证 postToPid 无效）；AXPress 走同一 select() 路径，作为等价证据。"
} >> "$OUT"

cat "$OUT"
if [ "$INSP" -eq 0 ]; then exit 2; fi
[ "$MAX" -eq 0 ] && exit 0 || exit 1
