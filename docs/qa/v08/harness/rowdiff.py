#!/usr/bin/python3
"""v0.8 行位移比对（QA 工具）：比对两次 `axv8 rows` 的行 y，判列表是否发生过滚动/重排。

rows TSV 格式：`idx\tlabel\ty\th`（axv8 rows 输出）。

用法：
  rowdiff.py before.tsv after.tsv [--label "名称，PID 123"] [--needle substr] [--max]
  --label   只打印该行的 before/after/delta（单行：label\tbefore\tafter\tdelta）
  --needle  只统计含该子串的行
  --max     打印全部公共行的 max|Δy| 摘要（默认打印每行）

退出码：0=已输出；2=用法/解析错误；3=--label 指定的行在任一快照中缺失。
"""
import argparse
import sys


def load(path):
    rows = {}
    order = []
    with open(path, encoding="utf-8", errors="replace") as fh:
        for ln in fh:
            parts = ln.rstrip("\n").split("\t")
            if len(parts) < 4 or not parts[1]:
                continue
            try:
                y = int(parts[2])
            except ValueError:
                continue
            rows[parts[1]] = y
            order.append(parts[1])
    return rows, order


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("before")
    ap.add_argument("after")
    ap.add_argument("--label")
    ap.add_argument("--needle", default="")
    ap.add_argument("--max", action="store_true")
    a = ap.parse_args()

    b, _ = load(a.before)
    f, _ = load(a.after)
    if a.label:
        if a.label not in b or a.label not in f:
            print(f"MISSING\t{a.label}\t{b.get(a.label, '-')}\t{f.get(a.label, '-')}")
            return 3
        print(f"{a.label}\t{b[a.label]}\t{f[a.label]}\t{f[a.label] - b[a.label]}")
        return 0

    common = [k for k in b if k in f and (not a.needle or a.needle in k)]
    if not common:
        print("no common rows")
        return 2
    deltas = [(k, b[k], f[k], f[k] - b[k]) for k in common]
    if a.max:
        worst = max(deltas, key=lambda d: abs(d[3]))
        print(f"rows={len(deltas)}\tmax_abs_delta={abs(worst[3])}\tworst=«{worst[0]}»\tbefore={worst[1]}\tafter={worst[2]}")
        changed = sum(1 for d in deltas if d[3] != 0)
        print(f"changed_rows={changed}")
        return 0
    for k, yb, yf, d in deltas:
        print(f"{k}\t{yb}\t{yf}\t{d}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
