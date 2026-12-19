#!/usr/bin/env bash
# v0.7 三档 × 侧栏两态取证（**后台**）：总览四卡 + Wi-Fi 同列底边 + 截图 + 铭牌 + 几何。
# 用法： SB_PID=<pid> bash docs/qa/v07/harness/tiers.sh
# 前置： 窗口由脚本设置；app 已 open -g；/tmp/sbaxv7 已编译。
# 产物： data/ax-overview-*.txt、data/ax-wifi-*.txt、data/frames-cards.txt、data/r6-bottoms.txt
#        shots/R4-overview-<W>x<H>[-collapsed].png、shots/R6-wifi-<W>x<H>[-collapsed].png (+ .txt)
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
D="$ROOT/docs/qa/v07/data"
BIN="${SB_AXV7:-/tmp/sbaxv7}"
PID="${SB_PID:?需要 SB_PID（多实例时不能靠 pgrep 猜）}"
HARNESS="$ROOT/docs/qa/v07/harness"

state_of() {  # 取**最宽**的 AXScrollArea（内容区）左缘判断侧栏态：232→expanded，64→collapsed
  "$BIN" "$PID" dump 6 2>/dev/null | /usr/bin/python3 -c '
import re,sys
win=None; best=None
for ln in sys.stdin:
    if ln.startswith("== window 0 =="):
        win=int(re.search(r"== window 0 == (\d+),",ln).group(1))
    m=re.match(r"^\s*AXScrollArea \[(\d+),(\d+) (\d+)x(\d+)\]",ln)
    if m and win is not None:
        x,w=int(m.group(1)),int(m.group(3))
        if best is None or w>best[1]: best=(x,w)
if best:
    off=best[0]-win
    print("expanded" if off==232 else ("collapsed" if off==64 else f"off{off}"))
'
}

capture() {  # $1=W $2=H $3=state
  local W=$1 H=$2 ST=$3 suffix=""
  [ "$ST" = collapsed ] && suffix="-collapsed"
  "$BIN" "$PID" frame "$W" "$H" >/dev/null; sleep 0.9

  "$BIN" "$PID" press "总览" >/dev/null; sleep 0.7
  "$BIN" "$PID" dump 12 > "$D/ax-overview-${W}x${H}${suffix}.txt" 2>/dev/null
  bash "$HARNESS/shots.sh" "R4-overview$suffix" "$W" "$H" >/dev/null 2>&1 || true
  bash "$HARNESS/plate.sh" "R4-overview$suffix" "$W" "$H" "" "$ST" live >/dev/null 2>&1 || true
  python3 "$HARNESS/geoms.py" cards "$D/ax-overview-${W}x${H}${suffix}.txt" --tol 1 \
    | sed "s#^#[$W x $H $ST] #" >> "$D/frames-cards.txt"

  "$BIN" "$PID" press "Wi-Fi" >/dev/null; sleep 0.7
  "$BIN" "$PID" dump 14 > "$D/ax-wifi-${W}x${H}${suffix}.txt" 2>/dev/null
  bash "$HARNESS/shots.sh" "R6-wifi$suffix" "$W" "$H" >/dev/null 2>&1 || true
  bash "$HARNESS/plate.sh" "R6-wifi$suffix" "$W" "$H" "" "$ST" live >/dev/null 2>&1 || true
  if [ "$W" -ge 1180 ]; then
    python3 "$HARNESS/geoms.py" bottoms "$D/ax-wifi-${W}x${H}${suffix}.txt" \
      --col "当前连接,信号质量" --col "信道拥塞,附近网络" --tol 1 \
      | sed "s#^#[$W x $H $ST] #" >> "$D/r6-bottoms.txt"
  fi
  echo "[$W x $H $ST] done"
}

: > "$D/frames-cards.txt"; : > "$D/r6-bottoms.txt"
echo "# 三档 × 两态（$(date '+%F %T')）pid=$PID" >> "$D/frames-cards.txt"

ST=$(state_of); echo "初始侧栏态：$ST"
if [ "$ST" != expanded ]; then "$BIN" "$PID" press "展开或收起侧栏" >/dev/null; sleep 1; fi
for WH in "1440 900" "1180 760" "960 700"; do set -- $WH; capture "$1" "$2" expanded; done

"$BIN" "$PID" press "展开或收起侧栏" >/dev/null; sleep 1
ST=$(state_of); echo "切换后侧栏态：$ST"
for WH in "1440 900" "1180 760" "960 700"; do set -- $WH; capture "$1" "$2" collapsed; done

"$BIN" "$PID" frame 1440 900 >/dev/null
echo "完成：$(ls "$D"/ax-overview-*.txt | wc -l | tr -d ' ') overview dumps, $(ls "$D"/ax-wifi-*.txt | wc -l | tr -d ' ') wifi dumps"
