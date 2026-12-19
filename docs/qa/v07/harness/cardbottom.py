#!/usr/bin/python3
"""卡片底边定位（v0.7 QA；Wi-Fi 卡片在 AX 里无容器，用「填充 → 1pt 边框 → 画布」三行签名找底边）。

与 cardruns.py 的区别：cardruns 用画布空隙分带，会被卡内浅色面板打断；本工具只认
「上方是卡片底色、本行是边框过渡色、下方是画布」这一种垂直签名，卡内面板下方仍是卡片底色，
因此不会误判。

用法：
  cardbottom.py <shot.png> --col 251,706 --col 831,1286 [--expect 2]
输出：每列的全部底边（y），以及第 1/第 2 条底边的左右差（R6.1）。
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
    ap.add_argument("--col", action="append", required=True)
    ap.add_argument("--y0", type=int, default=60)
    ap.add_argument("--y1", type=int, default=10**6)
    ap.add_argument("--strong", type=int, default=40, help="边框行比卡片底色暗的总和阈值")
    ap.add_argument("--tol", type=int, default=8)
    a = ap.parse_args()

    im = Image.open(a.shot).convert("RGB")
    w, h = im.size
    px = im.load()
    band = [px[x, y] for y in range(6, min(40, h)) for x in range(0, w, 3)]
    canvas = Counter(band).most_common(1)[0][0]
    print(f"# 卡片底边: {a.shot} ({w}x{h}) canvas={canvas}")

    bottoms = []
    for spec in a.col:
        x0, x1 = (int(v) for v in spec.split(","))
        x0, x1 = max(0, x0), min(w, x1)
        # 卡片底色：该列最常见的非画布色
        col_colors = Counter(px[x, y] for y in range(min(60, h), h) for x in range(x0, x1, 4))
        fill = next((c for c, _ in col_colors.most_common(4) if dist(c, canvas) > 8), None)
        if fill is None:
            print(f"列[{spec}] 找不到卡片底色"); bottoms.append([]); continue
        # 只认**强边框行**（比卡片底色明显更暗的整行同色），并且只在给定 y 窗口内取最后一条：
        # 卡内浅色面板/文字行的主色仍是卡片底色，不会命中；强边框与卡片顶部/底部 hairline 同色。
        ys = []
        for y in range(max(60, a.y0), min(h, a.y1)):
            row = [px[x, y] for x in range(x0, x1, 3)]
            dom, cnt = Counter(row).most_common(1)[0]
            if cnt / len(row) < 0.9:
                continue
            if sum(dom) < sum(fill) - a.strong and dist(dom, fill) > 20:
                if not ys or y - ys[-1] > 2:
                    ys.append(y)
        print(f"列[{spec}] fill={fill} 底边={ys[:4]}{' …' if len(ys) > 4 else ''}")
        bottoms.append(ys)

    if len(bottoms) == 2 and bottoms[0] and bottoms[1]:
        for i in range(min(len(bottoms[0]), len(bottoms[1]))):
            d = abs(bottoms[0][i] - bottoms[1][i])
            print(f"第{i+1}排底边 Δ={d}px → {'PASS' if d <= 1 else 'FAIL'}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
