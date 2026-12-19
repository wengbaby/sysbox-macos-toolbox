#!/usr/bin/env bash
# v0.8 P0-1 内存口径对照（**后台**）：同一秒采集 vm_stat + 总览页 AX 文本 → memcheck.py 判 Δ≤0.2GB。
# 用法： bash docs/qa/v08/harness/memcheck.sh [idle|load] [轮次]
# 前置： build/MacToolbox.app 已 `open -g` 启动；/tmp/sbaxv8 已编译（见 README）。
# 产物： data/mem-<tag>-<时间戳>-{vmstat.txt,ax.txt}、data/memcheck-<tag>.md
# 说明： 活动监视器主口径与 vm_stat 同公式（app=anonymous−purgeable），故以 vm_stat 为系统真值；
#        需要活动监视器窗口截图作旁证时另见 checklist V8-02。
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
DATA="$ROOT/docs/qa/v08/data"
mkdir -p "$DATA"
BIN="${SB_AXV8:-/tmp/sbaxv8}"
PID="${SB_PID:-$(pgrep -x MacToolboxApp | head -1)}"
TAG="${1:-idle}"
ROUNDS="${2:-1}"

[ -n "${PID:-}" ] || { echo "MacToolboxApp 未运行（open -g build/MacToolbox.app）"; exit 1; }
[ -x "$BIN" ] || { echo "缺少 $BIN（编译方式见 README）"; exit 1; }

OUT="$DATA/memcheck-$TAG.md"
: > "$OUT"
echo "# 内存口径对照（tag=$TAG，pid=$PID）" | tee -a "$OUT"

"$BIN" "$PID" press "总览" >/dev/null 2>&1
sleep 0.8

RC=0
for r in $(seq 1 "$ROUNDS"); do
  STAMP="$(date +%Y%m%d-%H%M%S)"
  VM="$DATA/mem-$TAG-r$r-$STAMP-vmstat.txt"
  AX="$DATA/mem-$TAG-r$r-$STAMP-ax.txt"
  {
    date '+captured_at: %F %T.%N %Z'
    vm_stat
    echo "hw.pagesize=$(sysctl -n hw.pagesize) hw.memsize=$(sysctl -n hw.memsize)"
  } > "$VM"
  "$BIN" "$PID" dump 16 > "$AX"
  echo "" | tee -a "$OUT"
  echo "## 第 $r 轮（$STAMP）" | tee -a "$OUT"
  /usr/bin/python3 "$ROOT/docs/qa/v08/harness/memcheck.py" --vm "$VM" --ax "$AX" --tag "$TAG-r$r" | tee -a "$OUT"
  RC=${PIPESTATUS[0]}
done
exit "$RC"
