#!/usr/bin/python3
"""标题区「无第二种底色 / 无高亮」像素检查（v0.7 QA 工具）。

判据（PRD §3.1）：页头标题**无背景、无圆角、无高亮、无选中态**。
做法：在给定标题带内逐行扫「同色连续像素段」，任何长度 ≥ minRun 且与画布底色
      色差 ≥ delta 的连续段都视为第二底色（胶囊/高亮/条纹）；文字笔画段很短，不会命中。
      静止时页头底线由 headerline.py 负责（整行同色行）。

用法：
  titlehi.py <shot.png> [--x0 248] [--x1 620] [--y0 8] [--y1 46]
             [--min-run 48] [--delta 10]
输出：逐行最长异色段（仅超阈值者）+ PASS/FAIL
"""
import sys
import argparse
from collections import Counter

from PIL import Image


def dist(a, b) -> int:
    return sum(abs(a[i] - b[i]) for i in range(3))


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("shot")
    ap.add_argument("--x0", type=int, default=248)
    ap.add_argument("--x1", type=int, default=620)
    ap.add_argument("--y0", type=int, default=8)
    ap.add_argument("--y1", type=int, default=46)
    ap.add_argument("--min-run", dest="min_run", type=int, default=48)
    ap.add_argument("--delta", type=int, default=10)
    a = ap.parse_args()

    im = Image.open(a.shot).convert("RGB")
    w, h = im.size
    x0, x1 = max(0, a.x0), min(w, a.x1)
    y0, y1 = max(0, a.y0), min(h, a.y1)
    px = im.load()

    band = [px[x, y] for y in range(y0, y1) for x in range(x0, x1, 2)]
    canvas = Counter(band).most_common(1)[0][0]

    flags = []
    for y in range(y0, y1):
        run_color, run_len = None, 0
        for x in range(x0, x1):
            c = px[x, y]
            if run_color is not None and dist(c, run_color) <= 6:
                run_len += 1
                continue
            if run_color is not None and run_len >= a.min_run and dist(run_color, canvas) >= a.delta:
                flags.append((y, x - run_len, run_len, run_color, dist(run_color, canvas)))
            run_color, run_len = c, 1
        if run_color is not None and run_len >= a.min_run and dist(run_color, canvas) >= a.delta:
            flags.append((y, x1 - run_len, run_len, run_color, dist(run_color, canvas)))

    print(f"# 标题高亮检查: {a.shot} ({w}x{h}) band=[{x0},{x1})x[{y0},{y1}) canvas={canvas} minRun={a.min_run} delta={a.delta}")
    for y, xs, ln, c, d in flags:
        print(f"second-bg y={y} x={xs} run={ln} color={c} Δ={d}")
    if flags:
        print("FAIL: 标题带存在第二底色（疑似高亮/胶囊/条纹）")
        return 1
    print("PASS: 标题带只有一种底色")
    return 0


if __name__ == "__main__":
    sys.exit(main())
