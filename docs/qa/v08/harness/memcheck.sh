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
[ -x "$BIN" ] || { echo "缺少 ${BIN}（编译方式见 README）"; exit 1; }

OUT="$DATA/memcheck-$TAG.md"
: > "$OUT"
echo "# 内存口径对照（tag=${TAG}，pid=${PID}）" | tee -a "$OUT"

"$BIN" "$PID" press "总览" >/dev/null 2>&1
sleep 0.8

RC=0
for r in $(seq 1 "$ROUNDS"); do
  STAMP="$(date +%Y%m%d-%H%M%S)"
  VM="$DATA/mem-$TAG-r$r-$STAMP-vmstat.txt"
  AX="$DATA/mem-$TAG-r$r-$STAMP-ax.txt"
  # 先按刷新，再在 2 s 刷新窗口两侧各取一份 vm_stat（括号采样），避免把「采样时刻差」判成口径错。
  # 应用 2 s 采样 + 手动刷新：围捕刷新前后的 9 份 vm_stat（约 3.2 s），
  # 取「四项同时最接近」的快照，避免把采样时刻差判成口径错（wired 在内核活动下会秒级波动）。
  VMS=()
  for k in 1 2 3; do
    F="$VM.pre$k"
    { date '+captured_at: %F %T.%N %Z'; vm_stat; echo "hw.pagesize=$(sysctl -n hw.pagesize) hw.memsize=$(sysctl -n hw.memsize)"; } > "$F"
    VMS+=(--vm "$F")
    sleep 0.4
  done
  "$BIN" "$PID" press "刷新" >/dev/null 2>&1
  sleep 0.3
  "$BIN" "$PID" dump 16 > "$AX"
  for k in 1 2 3 4; do
    F="$VM.s$k"
    { date '+captured_at: %F %T.%N %Z'; vm_stat; } > "$F"
    VMS+=(--vm "$F")
    [ "$k" != "4" ] && sleep 0.4
  done
  echo "" | tee -a "$OUT"
  echo "## 第 $r 轮（$(date +%H:%M:%S)）" | tee -a "$OUT"
  /usr/bin/python3 "$ROOT/docs/qa/v08/harness/memcheck.py" "${VMS[@]}" --ax "$AX" --tag "$TAG-r$r" | tee -a "$OUT"
  RC=${PIPESTATUS[0]}
done
exit "$RC"
