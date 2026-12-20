#!/usr/bin/env bash
# v0.8 通用分页断言（**后台**）：统计当前页命中条数并与期望值比对。
# 判据来源：P1-1 接口 12/24/全部、P1-3 审计 20/50/100、进程 50/页、越界钳制。
#
# 用法： bash docs/qa/v08/harness/pagecheck.sh <标签> <行needle> <期望条数> [附注]
#   <行needle> 接口卡/审计行/进程行共有的可数特征（如 "，PID "、"接口"、审计模块名）
#   例： bash pagecheck.sh 接口默认12 "en" 12
# 产物： data/pagecheck-<标签>.txt（rows 与 countmatch 两个口径 + PASS/FAIL）
# 退出： 0=PASS；1=FAIL；2=采集失败（无命中，记未验证）
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
DATA="$ROOT/docs/qa/v08/data"
mkdir -p "$DATA"
BIN="${SB_AXV8:-/tmp/sbaxv8}"
PID="${SB_PID:-$(pgrep -x MacToolboxApp | head -1)}"

LABEL="${1:?usage: pagecheck.sh <标签> <行needle> <期望条数> [附注]}"
NEEDLE="${2:?needle}"
EXPECT="${3:?expect}"
NOTE="${4:-}"

[ -n "${PID:-}" ] || { echo "MacToolboxApp 未运行"; exit 1; }
[ -x "$BIN" ] || { echo "缺少 $BIN"; exit 1; }

OUT="$DATA/pagecheck-$LABEL.txt"
{
  echo "# pagecheck $LABEL —— needle=«${NEEDLE}» expect=$EXPECT ${NOTE:+note=$NOTE}"
  echo "time: $(date '+%F %T') pid=$PID"
  ROWS="$("$BIN" "$PID" rows "$NEEDLE" 2>/dev/null | awk 'NF>=4' | wc -l | tr -d ' ')"
  MATCH="$("$BIN" "$PID" countmatch "$NEEDLE" 2>/dev/null | awk '{print $1}')"
  echo "rows=$ROWS countmatch=$MATCH"
  echo "cursor: $("$BIN" "$PID" scrollpos 2>/dev/null | head -3 | tr '\n' ' ')"
  N="$ROWS"
  [ "$N" -gt 0 ] 2>/dev/null || N="$MATCH"
  echo "measured=$N"
  if [ "${N:-0}" = "$EXPECT" ]; then
    echo "verdict=PASS"
  elif [ "${N:-0}" = "0" ]; then
    echo "verdict=UNVERIFIED (0 命中：needle 不匹配或页面未就绪)"
  else
    echo "verdict=FAIL (measured=$N expect=$EXPECT)"
  fi
} | tee "$OUT"

grep -q "verdict=PASS" "$OUT" && exit 0
grep -q "verdict=FAIL" "$OUT" && exit 1
exit 2
