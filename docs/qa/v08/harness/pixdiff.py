#!/usr/bin/python3
"""像素差统计（QA 工具，只读）：两张截图在指定区域内变化像素占比。

用途：后台无键鼠注入时，用「截图前/后区域差异」证明状态确实变化
（如命令面板 ↑↓ 选中行换行、hover 浮层出现）。非视觉判据，仅作行为旁证。

用法： pixdiff.py before.png after.png --region x,y,w,h [--tol 8] [--min-ratio 0.002]
退出：0=有变化；1=无变化；2=用法/文件错误（缺 Pillow 或区域越界）。
"""
import argparse
import sys

try:
    from PIL import Image, ImageChops
except ImportError:
    print("需要 Pillow（本机 python3 自带：/usr/bin/python3 -c 'import PIL'）")
    sys.exit(2)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("before")
    ap.add_argument("after")
    ap.add_argument("--region", required=True, help="x,y,w,h（截图像素坐标）")
    ap.add_argument("--tol", type=int, default=8)
    ap.add_argument("--min-ratio", type=float, default=0.002)
    a = ap.parse_args()

    x, y, w, h = (int(v) for v in a.region.split(","))
    b = Image.open(a.before).convert("RGB")
    f = Image.open(a.after).convert("RGB")
    if b.size != f.size:
        print(f"尺寸不同：{b.size} vs {f.size}（窗口被改尺寸？记未验证）")
        return 2
    box = (x, y, min(x + w, b.width), min(y + h, b.height))
    if box[2] <= box[0] or box[3] <= box[1]:
        print("区域越界")
        return 2
    bc = b.crop(box)
    fc = f.crop(box)
    diff = ImageChops.difference(bc, fc).convert("L")
    px = list(diff.getdata())
    changed = sum(1 for v in px if v > a.tol)
    total = max(1, len(px))
    ratio = changed / total
    print(f"region={box} changed={changed}/{total} ratio={ratio:.4f} tol={a.tol}")
    if ratio >= a.min_ratio:
        print("CHANGED")
        return 0
    print("UNCHANGED")
    return 1


if __name__ == "__main__":
    sys.exit(main())
