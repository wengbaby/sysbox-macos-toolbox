#!/usr/bin/env bash
# v0.8 滚动 commit 取证（后台）：Hitches 9 s + AXScrollBar 步进滚动 + hitches-updates 解析。
# 用法： bash scrollperf.sh <标签> [秒=9] [页面]
# 产物： data/scroll-commit.md（追加）、data/commit-<tag>-{hitches,updates,frames}.xml
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
DATA="$ROOT/docs/qa/v08/data"; LOGS="$ROOT/docs/qa/v08/logs"; mkdir -p "$DATA" "$LOGS"
BIN="${SB_AXV8:-/tmp/sbaxv8}"
PID="${SB_PID:-$(pgrep -x MacToolboxApp | head -1)}"
TAG="${1:-scroll}"; SEC="${2:-9}"; PAGE="${3:-}"
OUT="$DATA/scroll-commit.md"
[ -n "${PID:-}" ] || { echo "app 未运行"; exit 1; }
[ ! -f "$OUT" ] && { echo "# 滚动 commit（Hitches updates，8.33 ms 预算）" > "$OUT"; echo "" >> "$OUT"; \
  echo "方法：9 s xctrace Hitches + axv8 scrollsteps（AXScrollBar 步进）；bad=Brown+Red 帧；bad ratio 仅记录不设门禁。" >> "$OUT"; echo "" >> "$OUT"; \
  echo "| 场景 | commit 帧 | P50 | P95 | P99 | max | bad(Brown+Red) | commit HTR | 总hitch | ≥100ms |" >> "$OUT"; \
  echo "| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |" >> "$OUT"; }
# 先切页并等页面稳定，再开始录制：窗口内只包含滚动，不含切页首帧提交。
[ -n "${PAGE:-}" ] && { "$BIN" "$PID" press "$PAGE" >/dev/null 2>&1; sleep 1.0; }
TRACE="/tmp/sbv08-commit-$TAG.trace"; rm -rf "$TRACE"
xctrace record --instrument 'Hitches' --attach "$PID" --time-limit "${SEC}s" --output "$TRACE" --no-prompt \
  > "$LOGS/commit-$TAG.log" 2>&1 &
XJOB=$!; sleep 0.8
[ -n "${PAGE:-}" ] && "$BIN" "$PID" scrollsteps 600 6000 >/dev/null 2>&1 || true
wait "$XJOB" || true
H="$DATA/commit-$TAG-hitches.xml"; U="$DATA/commit-$TAG-updates.xml"; F="$DATA/commit-$TAG-frames.xml"
xctrace export --input "$TRACE" --xpath '/trace-toc/run[@number="1"]/data/table[@schema="hitches"]' > "$H" 2>>"$LOGS/commit-$TAG.log" || true
xctrace export --input "$TRACE" --xpath '/trace-toc/run[@number="1"]/data/table[@schema="hitches-updates"]' > "$U" 2>>"$LOGS/commit-$TAG.log" || true
xctrace export --input "$TRACE" --xpath '/trace-toc/run[@number="1"]/data/table[@schema="hitches-frame-lifetimes"]' > "$F" 2>>"$LOGS/commit-$TAG.log" || true
[ -s "$U" ] || { echo "updates 导出为空 → 未验证（trace 保留 $TRACE）"; exit 2; }
PROC="$(ps -p "$PID" -o comm= 2>/dev/null | xargs basename 2>/dev/null)"; PROC="${PROC:-MacToolboxApp}"
/usr/bin/python3 "$ROOT/docs/qa/v08/harness/commit.py" --hitches "$H" --updates "$U" --frames "$F" \
  --window "$SEC" --process "$PROC" --label "$TAG" | tee -a "$OUT"
