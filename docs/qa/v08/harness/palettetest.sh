#!/usr/bin/env bash
# v0.8 P1-4 命令面板：滚轮禁滚 + 背景不穿透 + ↑↓ 键盘导航（**后台，能测多少测多少**）。
#
# 后台约束（v0.7 实测结论，必须遵守）：
#   - postToPid 定向滚轮/按键对本应用**无效**（r3-key-attempts.txt：正负对照均 0 变化）。
#     因此滚轮「位移=0」不能由注入证明；脚本先用正负对照标注注入是否生效，再给结论：
#     注入无效 → 行为判据记「未验证」，由代码审查（NSEvent 局部监听 + scrollIndicators hidden）替代。
#   - ↑↓ 用「截图区域像素差」作行为旁证：选中行换行会改变面板行区域像素。
#
# 用法： bash docs/qa/v08/harness/palettetest.sh
# 前置： build/MacToolbox.app 已 open -g；/tmp/sbaxv8 已编译；窗口 1440×900。
# 产物： data/palette-wheel.md、shots/PAL-before.png / PAL-after-down.png
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
DATA="$ROOT/docs/qa/v08/data"
SHOTS="$ROOT/docs/qa/v08/shots"
mkdir -p "$DATA" "$SHOTS"
BIN="${SB_AXV8:-/tmp/sbaxv8}"
PID="${SB_PID:-$(pgrep -x MacToolboxApp | head -1)}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
OUT="$DATA/palette-wheel.md"

[ -n "${PID:-}" ] || { echo "MacToolboxApp 未运行"; exit 1; }
[ -x "$BIN" ] || { echo "缺少 $BIN"; exit 1; }

shot() {  # $1=输出 png（复用 shots.sh 的后台 CGWindowID 逻辑会更重，这里直接 screencapture）
  local out="$1"
  local wid
  wid="$(/usr/bin/python3 - "$PID" <<'PY'
import sys, Quartz
pid = int(sys.argv[1])
for w in Quartz.CGWindowListCopyWindowInfo(
        Quartz.kCGWindowListOptionOnScreenOnly | Quartz.kCGWindowListExcludeDesktopElements,
        Quartz.kCGNullWindowID):
    if w.get('kCGWindowOwnerPID') == pid and (w.get('kCGWindowLayer') or 0) == 0:
        print(w['kCGWindowNumber']); break
PY
)"
  [ -n "$wid" ] && screencapture -x -o -l "$wid" "$out" 2>/dev/null && echo "$out"
}

{
  echo "# 命令面板（P1-4）· pid=$PID $(date '+%F %T')"
  echo
} > "$OUT"

"$BIN" "$PID" press "进程" >/dev/null 2>&1
sleep 0.8

# 1) 正负对照：进程页滚轮注入是否有效
"$BIN" "$PID" rows > "$TMP/c0.tsv"
"$BIN" "$PID" scrollpid 6 >/dev/null 2>&1
sleep 0.6
"$BIN" "$PID" rows > "$TMP/c1.tsv"
CTRL="$(/usr/bin/python3 "$ROOT/docs/qa/v08/harness/rowdiff.py" "$TMP/c0.tsv" "$TMP/c1.tsv" --max | head -1)"
CTRL_MAX="$(printf '%s' "$CTRL" | sed -n 's/.*max_abs_delta=\([0-9-]*\).*/\1/p')"
CTRL_MAX="${CTRL_MAX:-0}"
echo "- 滚轮注入正负对照（进程页）：$CTRL" >> "$OUT"

# 2) 打开面板
CLOSED_COUNT="$("$BIN" "$PID" findtext "命令面板" | sed -n 's/^count=\([0-9]*\).*/\1/p')"
"$BIN" "$PID" press "命令面板" >/dev/null 2>&1
sleep 0.9
OPEN_COUNT="$("$BIN" "$PID" findtext "命令面板" | sed -n 's/^count=\([0-9]*\).*/\1/p')"
ROWS0="$TMP/p0.tsv"
"$BIN" "$PID" rows "：" > "$ROWS0"
NROWS="$(awk 'NF>=4' "$ROWS0" | wc -l | tr -d ' ')"

# 面板中心（首行矩形中心；rows 输出列：idx label y h，x 未知 → 用窗口内容区中心）
ROW_Y="$(awk -F'\t' 'NF>=4 {print $3; exit}' "$ROWS0")"
ROW_H="$(awk -F'\t' 'NF>=4 {print $4; exit}' "$ROWS0")"
# 注入点：窗口中心 x（内容区近似）+ 面板首行中心 y
WINFRAME="$("$BIN" "$PID" getframe 2>/dev/null | head -1)"
WX="$(printf '%s' "$WINFRAME" | awk '{print $1}' | cut -d, -f1)"
WW="$(printf '%s' "$WINFRAME" | awk '{print $2}' | cut -dx -f1)"
CX=$(( ${WX:-0} + ${WW:-0} / 2 ))
CY=$(( ${ROW_Y:-400} + ${ROW_H:-36} / 2 ))

"$BIN" "$PID" scrollpos > "$TMP/sp0.txt"
shot "$SHOTS/PAL-before.png" >/dev/null

# 3) 滚轮注入（面板内）→ 行位移 / 滚动条值
"$BIN" "$PID" scrollpid 4 "$CX" "$CY" >/dev/null 2>&1
sleep 0.7
"$BIN" "$PID" rows "：" > "$TMP/p1.tsv"
"$BIN" "$PID" scrollpos > "$TMP/sp1.txt"
DELTA="$(/usr/bin/python3 "$ROOT/docs/qa/v08/harness/rowdiff.py" "$ROWS0" "$TMP/p1.tsv" --max 2>/dev/null | head -1)"
DELTA_MAX="$(printf '%s' "$DELTA" | sed -n 's/.*max_abs_delta=\([0-9-]*\).*/\1/p')"
DELTA_MAX="${DELTA_MAX:-0}"

{
  echo
  echo "## 滚轮"
  echo "- 面板结果行：${NROWS}（注入点 $CX,${CY}）"
  echo "- 面板行位移：$DELTA"
  echo "- 面板滚动条 before：$(head -2 "$TMP/sp0.txt" | tr '\n' ' ')"
  echo "- 面板滚动条 after ：$(head -2 "$TMP/sp1.txt" | tr '\n' ' ')"
  echo "- 背景页（进程行）位移需另取：见 checklist V8-09 命令"
  if [ "$CTRL_MAX" -eq 0 ] 2>/dev/null; then
    echo "- 判定：**未验证** —— 定向滚轮对本应用无投递（正负对照均 0 位移），无法用注入证明「吞掉滚轮」；以代码审查替代"
  elif [ "$DELTA_MAX" -eq 0 ] 2>/dev/null; then
    echo "- 判定：**PASS**（注入有效且面板位移 = 0）"
  else
    echo "- 判定：**FAIL**（注入有效但面板位移 $DELTA_MAX pt）"
  fi
} >> "$OUT"

# 4) ↑↓ 键盘：截图区域像素差作旁证（选中行换行会改变行区像素）
shot "$SHOTS/PAL-before-down.png" >/dev/null
"$BIN" "$PID" keypid 125 >/dev/null 2>&1
"$BIN" "$PID" keypid 125 >/dev/null 2>&1
sleep 0.5
shot "$SHOTS/PAL-after-down.png" >/dev/null
KDELTA="n/a"
if [ -f "$SHOTS/PAL-before-down.png" ] && [ -f "$SHOTS/PAL-after-down.png" ]; then
  REGION="760,$(( ${ROW_Y:-300} )),440,$(( ${ROW_H:-36} * 8 ))"
  KD="$(/usr/bin/python3 "$ROOT/docs/qa/v08/harness/pixdiff.py" "$SHOTS/PAL-before-down.png" "$SHOTS/PAL-after-down.png" --region "$REGION" 2>&1)"
  KDELTA="$(printf '%s' "$KD" | tr '\n' ' ')"
fi
{
  echo
  echo "## 键盘 ↑↓"
  echo "- 注入：keypid 125（↓）×2"
  echo "- 截图区域差异：$KDELTA"
  if printf '%s' "$KDELTA" | grep -q CHANGED && ! printf '%s' "$KDELTA" | grep -q UNCHANGED; then
    echo "- 判定：**PASS（旁证）** —— 行区像素变化 = 选中行移动；遍历全部结果需前台连按，记「部分验证」"
  else
    echo "- 判定：**未验证** —— 后台按键未投递或选中行不在该区域；以代码审查（onKeyPress + hasMarkedText 防护）替代"
  fi
} >> "$OUT"

# 5) 关闭面板：执行首个结果（等价回车路径）后确认面板消失
FIRST="$(awk -F'\t' 'NF>=4 {print $2; exit}' "$ROWS0")"
[ -n "$FIRST" ] && "$BIN" "$PID" press "$FIRST" >/dev/null 2>&1
sleep 0.8
AFTER_CLOSE="$("$BIN" "$PID" findtext "命令面板" | sed -n 's/^count=\([0-9]*\).*/\1/p')"
{
  echo
  echo "## 面板开关"
  echo "- 打开前命中=${CLOSED_COUNT}，打开后=${OPEN_COUNT}（含触发按钮；+1 = 面板存在）"
  echo "- 执行首个结果后命中=$AFTER_CLOSE"
  echo
  echo "> 真实触控板双指滑 / 中文 IME 候选态需前台人工，本脚本不伪造；结论按「代码审查 + 上述旁证」记录。"
} >> "$OUT"

cat "$OUT"
