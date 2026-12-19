#!/usr/bin/python3
"""截图有效性检查（后台模式必需，v0.7 QA 工具）。

后台截图的两种失败模式必须被识别，否则会把「黑图/空白图」当证据：
  1. 窗口被最小化 / 被完全遮挡且系统拒绝合成 → 整图接近单色；
  2. 应用因 occlusion 降频（App Nap）→ 画面停留旧帧或纯背景。

判据：全图众数色占比 < max_share（默认 0.60）且 stddev ≥ min_stddev（默认 3.0）才算「有内容」。
只做有效性判定，不做内容判据（内容判据见 geoms/titlehi/headerline/cardpix）。

用法：shotcheck.py <shot.png> [--max-share 0.60] [--min-stddev 3.0]
退出：0=有内容；1=疑似空白/黑图（记「未验证」，不得前台补拍）
"""
import sys
import argparse
from collections import Counter

from PIL import Image


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("shot")
    ap.add_argument("--max-share", dest="max_share", type=float, default=0.60)
    ap.add_argument("--min-stddev", dest="min_stddev", type=float, default=3.0)
    a = ap.parse_args()

    im = Image.open(a.shot).convert("RGB")
    w, h = im.size
    px = im.load()
    box = [px[x, y] for y in range(0, h, 3) for x in range(0, w, 3)]
    n = len(box)
    counts = Counter(box)
    mode, cnt = counts.most_common(1)[0]
    share = cnt / n
    means = [sum(c[k] for c in box) / n for k in range(3)]
    var = sum((c[k] - means[k]) ** 2 for c in box for k in range(3)) / (n * 3)
    std = var ** 0.5
    black = max(means) < 12

    print(f"# 截图有效性: {a.shot} ({w}x{h}) mode={mode} share={share:.3f} stddev={std:.2f} mean={tuple(round(m) for m in means)}")
    if black:
        print("FAIL: 疑似黑图（窗口被最小化或系统拒绝合成）→ 记「未验证」，禁止前台补拍")
        return 1
    if share >= a.max_share or std < a.min_stddev:
        print(f"FAIL: 疑似空白（share≥{a.max_share} 或 stddev<{a.min_stddev}）→ 记「未验证」")
        return 1
    print("PASS: 画面有内容")
    return 0


if __name__ == "__main__":
    sys.exit(main())
