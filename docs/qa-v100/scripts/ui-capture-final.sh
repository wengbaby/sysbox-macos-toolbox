#!/usr/bin/env bash
# v1.0 全量 QA · 8 页后台截图/AX 取证（严格后台：只用 AX 读写 + screencapture -l）。
# 用法：bash ui-capture-final.sh <pid> <outdir> <1440x900|960x700> [pages...]
# 前置：应用已由 `open -g <bundle>` 启动且有窗口；本脚本不激活、不点鼠标、不敲键盘。
set -uo pipefail
PID="${1:?pid}"; OUT="${2:?outdir}"; SIZE="${3:?size}"; shift 3
PAGES=("$@"); [[ ${#PAGES[@]} -eq 0 ]] && PAGES=(总览 进程 启动项 代理 Wi-Fi 网络 系统工具 权限与审计)
AX="${AX_HELPER:-/tmp/sbaxv8}"
WIN="${AX_WIN_HELPER:-/tmp/qaax/axwin}"
mkdir -p "$OUT"

W="${SIZE%x*}"; H="${SIZE#*x}"
"$WIN" "$PID" size "$W" "$H" >/dev/null 2>&1 || true
sleep 0.6
CGID=$("$AX" "$PID" windows 2>/dev/null | awk '/title=«SysBox»/{for(i=1;i<=NF;i++) if($i ~ /^cgid=/){sub("cgid=","",$i); print $i}}' | head -1)
[[ -z "$CGID" ]] && { echo "no-window"; exit 2; }

V=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$(dirname "$0")/../../../build/MacToolbox.app/Contents/Info.plist" 2>/dev/null || echo '?')
B=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$(dirname "$0")/../../../build/MacToolbox.app/Contents/Info.plist" 2>/dev/null || echo '?')
HEAD=$(git -C "$(dirname "$0")/../../.." rev-parse --short HEAD 2>/dev/null || echo '?')

for page in "${PAGES[@]}"; do
  "$AX" "$PID" press "$page" >/dev/null 2>&1 || true
  sleep 1.0
  key=$(printf '%s' "$page" | tr -d ' /')
  shot="$OUT/${SIZE}-${key}.png"
  screencapture -l "$CGID" "$shot" 2>/dev/null || true
  "$AX" "$PID" dump 24 > "$OUT/${SIZE}-${key}.ax" 2>/dev/null || true
  cat > "$OUT/${SIZE}-${key}.txt" <<EOF
file=$(basename "$shot")
version=$V build=$B head=$HEAD
window=$SIZE appearance=light injected=false
captured_at=$(date '+%Y-%m-%d %H:%M:%S %z')
method=open -g/open -n -g + AX 读写 + screencapture -l（无激活/鼠标/键盘）
EOF
  echo "captured $page -> $SIZE-$key"
done
