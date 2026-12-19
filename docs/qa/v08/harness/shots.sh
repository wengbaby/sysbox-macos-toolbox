#!/usr/bin/env bash
# v0.8 截图取证（**后台模式**）：用 AX 改窗口尺寸 → CGWindowID → `screencapture -l` → 有效性检查。
#
# 后台纪律（用户 2026-12-20 约束，必须遵守）：
#   ❌ 不 raise / 不 set frontmost / 不 osascript 激活 / 不动系统鼠标键盘 / 不用 cliclick。
#   ✅ `screencapture -l <CGWindowID>`（不激活）、`CGWindowListCopyWindowInfo`、AX 改尺寸。
#   若窗口被最小化或系统拒绝合成 → shotcheck 判 FAIL → 该判据记「未验证」，**禁止前台补拍**。
#
# 用法： bash docs/qa/v08/harness/shots.sh <tag> [宽] [高] [state]
# 例：   bash docs/qa/v08/harness/shots.sh R3-processes 1440 900 p1
#        bash docs/qa/v08/harness/shots.sh R5-overview 960 700
# 前置： build/MacToolbox.app 已用 `open -g` 启动；/tmp/sbaxv8 已编译（见 README）
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
SHOTS="$ROOT/docs/qa/v08/shots"
mkdir -p "$SHOTS"
TAG="${1:?usage: shots.sh <tag> [w] [h] [state]}"
W="${2:-1440}"
H="${3:-900}"
STATE="${4:-}"

PID="${SB_PID:-$(pgrep -x MacToolboxApp | head -1)}"   # 多实例时用 SB_PID 指定
[ -n "${PID:-}" ] || { echo "MacToolboxApp 未运行（用 open -g build/MacToolbox.app 启动）"; exit 1; }

# 1) AX 改尺寸（允许的后台操作；不做任何前台激活）
/tmp/sbaxv8 "$PID" frame "$W" "$H"
sleep 1

# 2) 取窗口号（只读窗口列表）
WID="$(/usr/bin/python3 - "$PID" <<'PY'
import sys, Quartz
pid = int(sys.argv[1])
for w in Quartz.CGWindowListCopyWindowInfo(
        Quartz.kCGWindowListOptionOnScreenOnly | Quartz.kCGWindowListExcludeDesktopElements,
        Quartz.kCGNullWindowID):
    if w.get('kCGWindowOwnerPID') == pid and (w.get('kCGWindowLayer') or 0) == 0:
        print(w['kCGWindowNumber'])
        break
PY
)"
[ -n "$WID" ] || { echo "未取得 CGWindowID（窗口可能被最小化 → 记未验证）"; exit 1; }

# 3) 抓窗口（-x 无声 -o 无阴影；-l 指定窗口，不激活）
OUT="$SHOTS/${TAG}-${W}x${H}${STATE:+-$STATE}.png"
screencapture -x -o -l "$WID" "$OUT" || { echo "screencapture 失败 → 记未验证"; exit 1; }
sips -g pixelWidth -g pixelHeight "$OUT" | tail -2

# 4) 有效性（空白/黑图 → 失败，禁止前台补拍）
/usr/bin/python3 "$ROOT/docs/qa/v08/harness/shotcheck.py" "$OUT" || exit 1
echo "$OUT"
