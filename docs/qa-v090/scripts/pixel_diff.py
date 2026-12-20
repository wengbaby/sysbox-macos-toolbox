#!/usr/bin/env python3
"""截图静态区域像素差：侧栏(x<232)+顶栏(y<70) 为静态 chrome，其余区域为动态内容不计。
用法：pixel_diff.py BASELINE.png AFTER.png  ->  输出 JSON {chrome_changed_ratio, content_changed_ratio}"""
import json, sys
from PIL import Image, ImageChops

a = Image.open(sys.argv[1]).convert("RGB")
b = Image.open(sys.argv[2]).convert("RGB")
if a.size != b.size:
    print(json.dumps({"size_mismatch": [a.size, b.size]})); sys.exit(0)
w, h = a.size
diff = ImageChops.difference(a, b).convert("L").point(lambda v: 255 if v > 8 else 0)

def ratio(box):
    crop = diff.crop(box)
    px = crop.load()
    total = crop.width * crop.height
    changed = sum(1 for y in range(crop.height) for x in range(crop.width) if px[x, y])
    return round(changed / total, 6) if total else 0.0

sidebar = (0, 0, min(232, w), h)
header = (min(232, w), 0, w, min(70, h))
content = (min(232, w), min(70, h), w, h)
print(json.dumps({
    "chrome_changed_ratio": ratio(sidebar),
    "header_changed_ratio": ratio(header),
    "content_changed_ratio": ratio(content),
    "size": [w, h],
}, ensure_ascii=False))
