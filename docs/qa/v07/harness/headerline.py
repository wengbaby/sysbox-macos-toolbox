#!/usr/bin/python3
"""顶部栏「随机横线」像素检查（v0.6 工具，v0.7 原样复用）。

判据：只看页头区域（默认 y∈[4,60]，即 52pt 页头 + 边缘），若存在
      「整行像素高度同色（≥97% 同色）且与上下相邻行色差 ≥12」的行，
      即判定为出现整行分隔线（FAIL）；否则 PASS。
      玻璃胶囊/渐变属另一判据（G3），走截图目视，不做像素判定。

用法：/usr/bin/python3 headerline.py <shot.png> [band=60] [同色占比=0.97]
输出：候选行 + PASS/FAIL
"""
import sys
from collections import Counter
from PIL import Image


def main() -> int:
    path = sys.argv[1]
    band = int(sys.argv[2]) if len(sys.argv) > 2 else 60
    ratio = float(sys.argv[3]) if len(sys.argv) > 3 else 0.97
    y0 = 4  # 跳过窗口圆角/边缘

    im = Image.open(path).convert("RGB")
    w, h = im.size
    x0, x1 = int(w * 0.20), int(w * 0.98)
    band = min(band, h)
    px = im.load()

    rows = []  # rows[i] 对应 y = y0 + i
    for y in range(y0, band):
        colors = [px[x, y] for x in range(x0, x1, 3)]
        dom, cnt = Counter(colors).most_common(1)[0]
        rows.append((dom, cnt / len(colors)))

    candidates = []
    for i in range(1, len(rows) - 1):
        dom, share = rows[i]
        if share < ratio:
            continue
        delta = max(
            sum(abs(dom[c] - rows[i - 1][0][c]) for c in range(3)),
            sum(abs(dom[c] - rows[i + 1][0][c]) for c in range(3)),
        )
        if delta >= 12:
            candidates.append((y0 + i, dom, share, delta))

    print(f"# 顶部横线检查: {path} ({w}x{h}) band=[{y0},{band}) x=[{x0},{x1}] ratio>={ratio}")
    for y, dom, share, delta in candidates:
        print(f"candidate y={y} color={dom} share={share:.3f} delta={delta}")
    if candidates:
        print("FAIL: 页头区存在整行对比线（疑似随机横线/分隔线常显）")
        return 1
    print("PASS: 页头区未检测到整行对比线")
    return 0


if __name__ == "__main__":
    sys.exit(main())
