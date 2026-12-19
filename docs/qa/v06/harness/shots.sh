#!/usr/bin/env bash
# v0.6 截图取证：设置窗口宽度 → 抓主窗口（真实窗口，无阴影）。
# 用法： bash docs/qa/v06/harness/shots.sh <tag> [宽] [高]
# 例：   bash docs/qa/v06/harness/shots.sh process 1180 760
#        bash docs/qa/v06/harness/shots.sh process 960 700
# 前置： build/MacToolbox.app 已启动；/tmp/sbaxv6 已编译（见 README）
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
SHOTS="$ROOT/docs/qa/v06/shots"
mkdir -p "$SHOTS"
TAG="${1:?usage: shots.sh <tag> [w] [h]}"
W="${2:-1180}"
H="${3:-760}"

PID="$(pgrep -x MacToolboxApp | head -1)"
[ -n "${PID:-}" ] || { echo "MacToolboxApp 未运行"; exit 1; }

/tmp/sbaxv6 "$PID" raise >/dev/null 2>&1 || true
/tmp/sbaxv6 "$PID" frame "$W" "$H"
sleep 1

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
[ -n "$WID" ] || { echo "未取得 CGWindowID"; exit 1; }

OUT="$SHOTS/${TAG}-${W}x${H}.png"
screencapture -x -o -l "$WID" "$OUT"
sips -g pixelWidth -g pixelHeight "$OUT" | tail -2
echo "$OUT"
