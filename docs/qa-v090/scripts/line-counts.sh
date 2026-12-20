#!/usr/bin/env bash
# AU-19 行数门禁：三个主视图 ≤400 行；列出拆分后新文件。
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
APP="$ROOT/Sources/MacToolboxApp/Features"
FAIL=0
for pair in "LaunchItems:LaunchItemsView.swift" "Processes:ProcessesView.swift" "Proxy:ProxyView.swift"; do
  dir="${pair%%:*}"; file="${pair##*:}"
  path="$APP/$dir/$file"
  [[ -f "$path" ]] || { echo "MISSING $path"; FAIL=1; continue; }
  n=$(wc -l < "$path" | tr -d ' ')
  if [[ "$n" -le 400 ]]; then echo "PASS $dir/$file lines=$n"; else echo "FAIL $dir/$file lines=$n (>400)"; FAIL=1; fi
done
echo "--- split files ---"
for d in LaunchItems Processes Proxy; do
  find "$APP/$d" -maxdepth 1 -name '*.swift' | sort | while read -r f; do printf '%5d  %s\n' "$(wc -l < "$f" | tr -d ' ')" "${f#$APP/}"; done
done
exit "$FAIL"
