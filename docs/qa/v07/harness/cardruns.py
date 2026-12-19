#!/usr/bin/python3
"""卡片色带检测（v0.7 QA 工具；AX 拿不到卡片容器时的主手段）。

Wi-Fi 页在 AX 里被拍平成文字（无卡片容器 frame），只能用像素找卡片竖直色带。
做法：**以画布底色找空隙**——每行统计「画布色」占比，≥ gap_ratio 的行视为卡片之间的空隙，
      其余连续行即卡片带（卡内文字/图表不影响判定，因为卡片底色仍占多数）。

用法：
  cardruns.py <shot.png> --x 300,830 --x 900,1430 [--ratio 0.55] [--gap 4] [--min-h 60]
输出：每个 x 区间的卡片带 top/bottom/h；R6 判定看左/右同排底边差。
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
    ap.add_argument("--x", action="append", required=True, help="x0,x1（可重复）")
    ap.add_argument("--gap-ratio", dest="gap_ratio", type=float, default=0.65, help="画布色占比 ≥ 此值 = 卡片空隙行")
    ap.add_argument("--bridge", type=int, default=0, help="≤ 该行数的空隙并入卡片（圆角/描边）")
    ap.add_argument("--min-h", dest="min_h", type=int, default=60)
    ap.add_argument("--tol-color", dest="tol_color", type=int, default=10)
    a = ap.parse_args()

    im = Image.open(a.shot).convert("RGB")
    w, h = im.size
    px = im.load()
    print(f"# 卡片色带: {a.shot} ({w}x{h}) 空隙行(画布占比≥{a.gap_ratio}) minH={a.min_h}")

    # 画布色取**页头带**（y∈[6,40]，R1.4 保证此带是 canvas、没有卡片）的众数色，避免把卡片底色当画布。
    y0h, y1h = 6, min(40, h)
    band = [px[x, y] for y in range(y0h, y1h) for x in range(0, w, 3)]
    canvas = Counter(band).most_common(1)[0][0]
    print(f"画布色（页头带取样）={canvas}")

    for spec in a.x:
        x0, x1 = (int(v) for v in spec.split(","))
        x0, x1 = max(0, x0), min(w, x1)
        gap = []
        for y in range(h):
            row = [px[x, y] for x in range(x0, x1, 3)]
            frac = sum(1 for c in row if dist(c, canvas) <= a.tol_color) / len(row)
            gap.append(frac >= a.gap_ratio)

        # 合并 ≤ bridge 行的空隙（圆角/1pt 描边）
        i = 0
        while i < len(gap):
            if gap[i]:
                j = i
                while j < len(gap) and gap[j]:
                    j += 1
                if (j - i) <= a.bridge:
                    for k in range(i, j):
                        gap[k] = False
                i = j
            else:
                i += 1

        bands, start = [], None
        for y, g in enumerate(gap):
            if not g and start is None:
                start = y
            elif g and start is not None:
                bands.append((start, y - 1))
                start = None
        if start is not None:
            bands.append((start, h - 1))
        bands = [(t, b) for t, b in bands if b - t + 1 >= a.min_h]
        print(f"区间 x=[{x0},{x1}] 卡片带数={len(bands)}")
        for t, b in bands:
            print(f"  top={t} bottom={b} h={b - t + 1}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
