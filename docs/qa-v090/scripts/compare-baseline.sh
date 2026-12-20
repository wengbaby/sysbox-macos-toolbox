#!/usr/bin/env bash
# 拆分后对比：AX 结构 diff + 截图静态区域像素差 + 行数。
# 用法：compare-baseline.sh <after_dir>   (after_dir 需含 ax/ 与 shots/，结构与 baseline 相同)
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
QA="$ROOT/docs/qa-v090"
BASE="$QA/baseline"
AFTER="${1:?usage: compare-baseline.sh <after_dir>}"
OUT="$QA/data/compare-$(date +%Y%m%d-%H%M%S)"
mkdir -p "$OUT"

for ax in "$BASE"/ax/*.txt; do
  key="$(basename "$ax" .txt)"
  [[ -f "$AFTER/ax/$key.txt" ]] || { echo "$key: MISSING_AFTER_AX"; continue; }
  python3 "$QA/scripts/ax_normalize.py" "$ax" > "$OUT/$key.base.norm"
  python3 "$QA/scripts/ax_normalize.py" "$AFTER/ax/$key.txt" > "$OUT/$key.after.norm"
  if diff -q "$OUT/$key.base.norm" "$OUT/$key.after.norm" >/dev/null; then
    echo "$key: AX_IDENTICAL"
  else
    echo "$key: AX_DIFF $(diff "$OUT/$key.base.norm" "$OUT/$key.after.norm" | grep -c '^[<>]') lines"
  fi
done

for png in "$BASE"/shots/*.png; do
  key="$(basename "$png" .png)"
  [[ -f "$AFTER/shots/$key.png" ]] || { echo "$key: MISSING_AFTER_SHOT"; continue; }
  echo "$key: $(python3 "$QA/scripts/pixel_diff.py" "$png" "$AFTER/shots/$key.png")"
done

echo
bash "$QA/scripts/line-counts.sh"
