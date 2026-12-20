#!/usr/bin/env bash
# 采集 v0.8.2（拆分前）8 页 AX + 截图基线；用于 AU-19 拆分后像素/AX 对比。
# 前置：build/MacToolbox.app 为待测版本；/tmp/sbaxv8 已编译。
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
OUT="${1:-$ROOT/docs/qa-v090/baseline}"
AXBIN="${SB_AXV8:-/tmp/sbaxv8}"
mkdir -p "$OUT/ax" "$OUT/shots"

open -g "$ROOT/build/MacToolbox.app"
sleep 2.5
PID="$(pgrep -x MacToolboxApp | head -1)"
[[ -n "${PID:-}" ]] || { echo "app not running"; exit 1; }
MAIN="$("$AXBIN" "$PID" windows | awk '/title=«SysBox»/{for(i=1;i<=NF;i++) if($i ~ /^cgid=/){sub("cgid=","",$i); print $i}}' | head -1)"
if [[ -z "${MAIN:-}" ]]; then
  # 状态恢复可能以「无窗口」启动：再发一次 open（-g，不激活）触发 reopen。
  open -g "$ROOT/build/MacToolbox.app"; sleep 2
  MAIN="$("$AXBIN" "$PID" windows | awk '/title=«SysBox»/{for(i=1;i<=NF;i++) if($i ~ /^cgid=/){sub("cgid=","",$i); print $i}}' | head -1)"
fi
[[ -n "${MAIN:-}" ]] || { echo "main window not found"; exit 1; }

for page in 总览 进程 启动项 代理 Wi-Fi 网络 系统工具 权限与审计; do
  "$AXBIN" "$PID" press "$page" >/dev/null 2>&1 || true
  sleep 1.0
  key="$(echo "$page" | tr -d ' /')"
  "$AXBIN" "$PID" dump 24 > "$OUT/ax/$key.txt" 2>&1 || true
  screencapture -l "$MAIN" "$OUT/shots/$key-1440x900-light.png"
  echo "captured $page -> $key"
done

V="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$ROOT/build/MacToolbox.app/Contents/Info.plist")"
B="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$ROOT/build/MacToolbox.app/Contents/Info.plist")"
COMMIT="$(git -C "$ROOT" rev-parse --short HEAD)"
{
  echo "# baseline manifest"
  echo "version=$V build=$B commit=$COMMIT"
  echo "captured_at=$(date '+%Y-%m-%d %H:%M:%S %z')"
  echo "window=1440x900 appearance=light injected=false"
  echo
  echo "## sha256"
  (cd "$OUT" && shasum -a 256 ax/*.txt shots/*.png)
} > "$OUT/MANIFEST.txt"
echo "manifest: $OUT/MANIFEST.txt"
