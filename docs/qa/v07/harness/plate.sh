#!/usr/bin/env bash
# 为截图写同名 .txt 铭牌（acceptance §4.3 冻结项）：版本 / 构建时间 / 窗口尺寸 / 侧栏状态 / 演示模式。
# 用法： bash docs/qa/v07/harness/plate.sh <tag> <W> <H> [pageState] [expanded|collapsed] [demo|live]
# 前置： docs/qa/v07/shots/<tag>-<W>x<H>.png 已存在（shots.sh 产物）
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
TAG="${1:?usage: plate.sh <tag> <W> <H> [pageState] [sidebar] [mode]}"
W="${2:?W}"; H="${3:?H}"
PSTATE="${4:-}"
SIDEBAR="${5:-expanded}"
MODE="${6:-live}"
SHOT="$ROOT/docs/qa/v07/shots/${TAG}-${W}x${H}${PSTATE:+-$PSTATE}.png"
PLATE="${SHOT%.png}.txt"
PLIST="$ROOT/Resources/Info.plist"
BIN="$ROOT/build/MacToolbox.app/Contents/MacOS/MacToolboxApp"

VER="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$PLIST" 2>/dev/null || echo '-')"
BUILD="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$PLIST" 2>/dev/null || echo '-')"
BTIME="$(stat -f '%Sm' -t '%F %T' "$BIN" 2>/dev/null || echo '-')"
PIX="$(sips -g pixelWidth -g pixelHeight "$SHOT" 2>/dev/null | awk '/pixelWidth/{w=$2}/pixelHeight/{print w"x"$2}')"
SHA="$(shasum -a 256 "$SHOT" 2>/dev/null | cut -d' ' -f1)"
SCREEN="$(system_profiler SPDisplaysDataType 2>/dev/null | awk -F': ' '/Resolution/{print $2; exit}')"

{
  echo "tag: $TAG"
  echo "file: ${SHOT#$ROOT/}"
  echo "version: $VER (build $BUILD)"
  echo "build_time: $BTIME"
  echo "window_requested: ${W}x${H}"
  echo "capture_pixels: ${PIX:-unknown}"
  echo "scale: $([ "${PIX%%x*}" = "$W" ] && echo 1x || echo "2x（像素判据需×2）")"
  echo "page_state: ${PSTATE:-none}"
  echo "sidebar: $SIDEBAR"
  echo "mode: $MODE"
  echo "screen: ${SCREEN:-unknown}"
  echo "os: $(sw_vers -productVersion) $(uname -m)"
  echo "sha256: ${SHA:-unknown}"
  echo "captured_at: $(date '+%F %T %Z')"
} >"$PLATE"
echo "plate → ${PLATE#$ROOT/}"
