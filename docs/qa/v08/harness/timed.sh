#!/usr/bin/env bash
# v0.8 交互耗时复跑：同一点按动作重复 N 次，采集「点按 → AX 可见状态变化」耗时（上界）。
# 用法： bash docs/qa/v08/harness/timed.sh <case> <needle> <expect> [runs]
#   case    仅用于打印标签（如 翻页 / 页面切换 / 搜索）
#   needle  可点按元素的标题/描述/标识子串（axv7 timedpress 的第一个参数）
#   expect  点按后应出现的文本子串（页码区间、页面标题、结果计数…）
# 例：
#   bash docs/qa/v08/harness/timed.sh 翻页 "下一页" "51–100" 5
#   bash docs/qa/v08/harness/timed.sh 页面切换 "进程" "共 1" 5
# 前置： build/MacToolbox.app 已启动；/tmp/sbaxv8 已编译（见 README）
# 说明： 耗时含 AX 轮询（每 2ms 一次整树遍历，约数 ms）与 SwiftUI 提交，因此是**上界**；
#        内环预算另由进程内探针给出（checklist §12）。
# 后台纪律：只用 AXPress 触发（`axv7 timedpress`），不发 CGEvent、不激活窗口。
#        ⌥←/⌘G/⌘⌥S 等**快捷键本身**后台不可触发 → 报告中记「未验证」，用等价按钮 AXPress 覆盖其处理逻辑。
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
CASE="${1:?usage: timed.sh <case> <needle> <expect> [runs]}"
NEEDLE="${2:?needle}"
EXPECT="${3:?expect}"
RUNS="${4:-5}"

PID="${SB_PID:-$(pgrep -x MacToolboxApp | head -1)}"   # 多实例时用 SB_PID 指定
[ -n "${PID:-}" ] || { echo "MacToolboxApp 未运行"; exit 1; }
BIN="${SB_AXV8:-/tmp/sbaxv8}"
[ -x "$BIN" ] || { echo "缺少 ${BIN}（编译方式见 docs/qa/v08/README.md）"; exit 1; }

OUT="$ROOT/docs/qa/v08/data/timing-${CASE}.txt"
mkdir -p "$(dirname "$OUT")"
{
  echo "# case=$CASE needle=«${NEEDLE}» expect=«${EXPECT}» runs=$RUNS pid=$PID $(date '+%F %T')"
  "$BIN" "$PID" count AXRow
  for i in $(seq 1 "$RUNS"); do
    printf 'run%d ' "$i"
    "$BIN" "$PID" timedpress "$NEEDLE" "$EXPECT" 8000
  done
} | tee "$OUT"

echo "---- 汇总（ms，上界）----" | tee -a "$OUT"
grep -o 'elapsed_ms=[0-9.]*' "$OUT" | cut -d= -f2 | sort -n | awk '
  {v[NR]=$1; s+=$1}
  END {
    if (NR==0) { print "无样本"; exit 1 }
    printf "n=%d min=%.1f mean=%.1f max=%.1f p95=%.1f\n", NR, v[1], s/NR, v[NR], v[int((NR*95+99)/100)]
  }' | tee -a "$OUT"
