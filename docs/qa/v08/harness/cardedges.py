#!/usr/bin/python3
"""卡片边框竖线定位（v0.7 QA 工具；Wi-Fi 卡片底边的可靠像素手段）。

原理：卡片有 1pt hairline 边框。取卡片左/右边缘附近一列（x 扫描窗口），该列的边框像素
      会从卡片 top 连续到卡片 bottom（卡内内容都在这条线内侧），因此这一列的「非画布/非卡片底色」
      连续 run 就是卡片高度 → bottom 即卡片底边。卡内浅色面板是内缩的，不会污染这条边线。

用法：
  cardedges.py <shot.png> --scan 280,300 [--scan 860,880] [--min-h 80]
输出：每个扫描窗口里最像边框的那一列及其 run（top/bottom/h）。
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
    ap.add_argument("--scan", action="append", required=True, help="x0,x1 扫描窗口（可重复）")
    ap.add_argument("--min-h", dest="min_h", type=int, default=80)
    ap.add_argument("--tol", type=int, default=6)
    a = ap.parse_args()

    im = Image.open(a.shot).convert("RGB")
    w, h = im.size
    px = im.load()
    band = [px[x, y] for y in range(6, min(40, h)) for x in range(0, w, 3)]
    canvas = Counter(band).most_common(1)[0][0]
    # 卡片底色：页头带以下、整图第二众数色
    body = Counter(px[x, y] for y in range(min(60, h), h, 4) for x in range(0, w, 4)).most_common(3)
    fill = next((c for c, _ in body if dist(c, canvas) > 6), body[0][0])
    print(f"# 卡片边框: {a.shot} ({w}x{h}) canvas={canvas} fill={fill}")

    for spec in a.scan:
        x0, x1 = (int(v) for v in spec.split(","))
        best = None
        for x in range(max(0, x0), min(w, x1)):
            col = [px[x, y] for y in range(h)]
            runs, start = [], None
            for y, c in enumerate(col):
                edge = dist(c, canvas) > a.tol and dist(c, fill) > a.tol
                if edge and start is None:
                    start = y
                elif not edge and start is not None:
                    runs.append((start, y - 1))
                    start = None
            if start is not None:
                runs.append((start, h - 1))
            for t, b in runs:
                if b - t + 1 >= a.min_h and (best is None or (b - t) > (best[2] - best[1])):
                    best = (x, t, b)
        if best:
            x, t, b = best
            print(f"窗口 x=[{x0},{x1}] → 边线列 x={x} top={t} bottom={b} h={b - t + 1}")
        else:
            print(f"窗口 x=[{x0},{x1}] → 未找到长度 ≥{a.min_h} 的边线")
    return 0


if __name__ == "__main__":
    sys.exit(main())
