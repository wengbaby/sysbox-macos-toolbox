#!/usr/bin/env bash
# v0.8 工具自检（不构建、不运行产品）：编译 axv8 → bash -n 全部脚本 → py_compile 全部 python → 依赖检查。
# 用法： bash docs/qa/v08/harness/selfcheck.sh
# 退出： 0=工具链就绪；1=有缺项
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
H="$ROOT/docs/qa/v08/harness"
BIN=/tmp/sbaxv8
FAIL=0

say() { printf '%-34s %s\n' "$1" "$2"; }

echo "== axv8 =="
if swiftc -O -o "$BIN" "$H/axv8/main.swift" 2>/tmp/sbv08-swiftc.log; then
  say "compile axv8" "OK ($BIN)"
else
  say "compile axv8" "FAIL（见 /tmp/sbv08-swiftc.log）"; FAIL=1
fi

echo
echo "== shell 语法 =="
for f in "$H"/*.sh; do
  if bash -n "$f" 2>/tmp/sbv08-bash.log; then
    say "$(basename "$f")" "OK"
  else
    say "$(basename "$f")" "FAIL：$(head -1 /tmp/sbv08-bash.log)"; FAIL=1
  fi
done

echo
echo "== python 语法 =="
for f in "$H"/*.py; do
  if /usr/bin/python3 -m py_compile "$f" 2>/tmp/sbv08-py.log; then
    say "$(basename "$f")" "OK"
  else
    say "$(basename "$f")" "FAIL：$(tail -1 /tmp/sbv08-py.log)"; FAIL=1
  fi
done
rm -rf "$H/__pycache__"

echo
echo "== 解析器夹具（合成数据，非产品值）=="
if /usr/bin/python3 "$H/memcheck.py" --vm "$H/fixtures/vm_stat.txt" --ax "$H/fixtures/app-ax.txt" --tag fixture >/tmp/sbv08-mem.log 2>&1; then
  say "memcheck.py" "OK（Δ=0 PASS）"
else
  say "memcheck.py" "FAIL（见 /tmp/sbv08-mem.log）"; FAIL=1
fi
if /usr/bin/python3 "$H/amcmp.py" --app-ax "$H/fixtures/app-ax.txt" --am-ax "$H/fixtures/am-ax.txt" --tag fixture >/tmp/sbv08-am.log 2>&1; then
  say "amcmp.py" "OK（Δ=0 PASS）"
else
  say "amcmp.py" "FAIL（见 /tmp/sbv08-am.log）"; FAIL=1
fi
if /usr/bin/python3 "$H/rowdiff.py" "$H/fixtures/rows-a.tsv" "$H/fixtures/rows-b.tsv" --max | grep -q "max_abs_delta=40"; then
  say "rowdiff.py" "OK（Δ=40 检出）"
else
  say "rowdiff.py" "FAIL"; FAIL=1
fi

echo
echo "== 依赖 =="
for t in swiftc xctrace hdiutil screencapture codesign xcrun plutil; do
  if command -v "$t" >/dev/null 2>&1; then say "$t" "OK ($(command -v "$t"))"; else say "$t" "MISSING"; FAIL=1; fi
done
if /usr/bin/python3 -c 'import PIL' 2>/dev/null; then say "Pillow (shotcheck/pixdiff)" "OK"; else say "Pillow (shotcheck/pixdiff)" "MISSING"; FAIL=1; fi

echo
echo "== 目录 =="
for d in data shots logs; do
  if [ -d "$ROOT/docs/qa/v08/$d" ]; then say "docs/qa/v08/$d" "OK"; else say "docs/qa/v08/$d" "MISSING"; FAIL=1; fi
done

echo
[ "$FAIL" -eq 0 ] && echo "结论：工具链就绪（未构建/未运行产品）" || echo "结论：有缺项，见上"
exit "$FAIL"
