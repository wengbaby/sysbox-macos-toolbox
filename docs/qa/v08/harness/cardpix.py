#!/usr/bin/python3
"""卡片底边像素复核（AX 拿不到卡片框时的兜底，v0.7 QA 工具）。

判据：总览四卡「宽高差 ≤1pt」、Wi-Fi「同列卡片底边差 ≤1pt」。
做法：在给定 y 窗口内（窗口顶行必须落在卡片内部），取顶行众数色作为卡片底色，
      逐行统计该色占比，取占比 ≥ ratio 的最后一行作为该列卡片底边。
      窗口用于排除页面下半部分的其他卡片，避免误测。

限制：单色平铺主题下可靠（浅色/深色均可）；渐变或图片背景会失准；顶行若落在卡片间隙会失败。

用法：
  cardpix.py <shot.png> --y0 150 --y1 420 --col 264,470 --col 488,693 [--tol 1] [--ratio 0.5]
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
    ap.add_argument("--col", action="append", required=True, help="x0,x1（像素，可重复）")
    ap.add_argument("--y0", type=int, default=0)
    ap.add_argument("--y1", type=int, default=0, help="0 = 到图底")
    ap.add_argument("--tol", type=int, default=1)
    ap.add_argument("--ratio", type=float, default=0.5)
    ap.add_argument("--tol-color", dest="tol_color", type=int, default=12)
    a = ap.parse_args()

    im = Image.open(a.shot).convert("RGB")
    w, h = im.size
    y0, y1 = max(0, a.y0), min(h, a.y1 or h)
    px = im.load()
    print(f"# 卡片底边: {a.shot} ({w}x{h}) y∈[{y0},{y1}) ratio>={a.ratio} tol={a.tol}pt")

    bottoms = []
    for spec in a.col:
        x0, x1 = (int(v) for v in spec.split(","))
        x0, x1 = max(0, x0), min(w, x1)
        top_row = [px[x, y0] for x in range(x0, x1, 2)]
        card = Counter(top_row).most_common(1)[0][0]
        bottom = None
        for y in range(y0, y1):
            row = [px[x, y] for x in range(x0, x1, 2)]
            frac = sum(1 for c in row if dist(c, card) <= a.tol_color) / len(row)
            if frac >= a.ratio:
                bottom = y
        bottoms.append((spec, card, bottom))
        print(f"列[{spec}] 卡片色={card} 底边={bottom}")

    if any(b is None for _, _, b in bottoms):
        print("FAIL 某列未检测到卡片区域（y 窗口或列区间不对）")
        return 1
    vals = [b for _, _, b in bottoms]
    d = max(vals) - min(vals)
    print(f"底边={vals} 极差={d} tol={a.tol}")
    print("PASS" if d <= a.tol else f"FAIL 底边极差 {d} > {a.tol}pt")
    return 0 if d <= a.tol else 1


if __name__ == "__main__":
    sys.exit(main())
