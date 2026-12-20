#!/usr/bin/env bash
# v0.8 8 页冒烟 + 崩溃检查（**后台**）：逐页 AXPress → 页面标题命中 + 进程存活；最后扫崩溃报告/日志。
# 用法： bash docs/qa/v08/harness/smoke.sh [宽] [高]
# 前置： build/MacToolbox.app 已 open -g；/tmp/sbaxv8 已编译。
# 产物： data/smoke-<时间戳>.md、data/smoke/page-<n>-<名>.txt
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
DATA="$ROOT/docs/qa/v08/data"
mkdir -p "$DATA/smoke"
BIN="${SB_AXV8:-/tmp/sbaxv8}"
PID="${SB_PID:-$(pgrep -x MacToolboxApp | head -1)}"
W="${1:-1440}"
H="${2:-900}"
START="$(date '+%F %T')"
OUT="$DATA/smoke-$(date +%H%M%S).md"

[ -n "${PID:-}" ] || { echo "MacToolboxApp 未运行"; exit 1; }
[ -x "$BIN" ] || { echo "缺少 $BIN"; exit 1; }

"$BIN" "$PID" frame "$W" "$H" >/dev/null 2>&1
sleep 1

{
  echo "# 8 页冒烟 · pid=$PID ${W}x${H} 起于 $START"
  echo
  echo "| # | 页 | 标题命中 | 进程存活 | 判定 |"
  echo "| ---: | --- | ---: | --- | --- |"
} > "$OUT"

FAIL=0
i=0
for name in 总览 进程 启动项 代理 Wi-Fi 网络 系统工具 权限与审计; do
  i=$((i + 1))
  "$BIN" "$PID" press "$name" >/dev/null 2>&1
  sleep 0.9
  "$BIN" "$PID" dump 12 > "$DATA/smoke/page-$i-$name.txt" 2>/dev/null
  HITS="$("$BIN" "$PID" findtext "$name" 2>/dev/null | sed -n 's/^count=\([0-9]*\).*/\1/p')"
  HITS="${HITS:-0}"
  if kill -0 "$PID" 2>/dev/null; then ALIVE="是"; else ALIVE="**否**"; FAIL=1; fi
  if [ "$HITS" -gt 0 ]; then OK="PASS"; else OK="**FAIL（标题未命中）**"; FAIL=1; fi
  echo "| $i | $name | $HITS | $ALIVE | $OK |" >> "$OUT"
done

CRASH_DIR="$HOME/Library/Logs/DiagnosticReports"
RECENT_CRASH="$(find "$CRASH_DIR" -maxdepth 1 -name 'MacToolboxApp*' -newermt "$START" 2>/dev/null | head -5)"
LOG_ERR="$(log show --last 20m --style compact --predicate 'process == "MacToolboxApp"' 2>/dev/null | grep -ciE "fatal error|uncaught exception|EXC_BAD|EXC_CRASH" || true)"

{
  echo
  echo "## 崩溃检查"
  echo "- 新增诊断报告（${CRASH_DIR}）：${RECENT_CRASH:-无}"
  echo "- 应用日志异常关键字命中（20 min）：${LOG_ERR:-0}"
  echo
  if [ "$FAIL" -eq 0 ] && [ -z "$RECENT_CRASH" ] && [ "${LOG_ERR:-0}" -eq 0 ]; then
    echo "结论：**PASS** —— 8 页可切换、进程存活、无崩溃证据"
  elif [ -z "$RECENT_CRASH" ] && [ "${LOG_ERR:-0}" -eq 0 ]; then
    echo "结论：**FAIL** —— 有页面未通过（见上表）"
  else
    echo "结论：**FAIL** —— 存在崩溃证据"
  fi
} >> "$OUT"

cat "$OUT"
[ "$FAIL" -eq 0 ] && [ -z "$RECENT_CRASH" ] && [ "${LOG_ERR:-0}" -eq 0 ] && exit 0 || exit 1
