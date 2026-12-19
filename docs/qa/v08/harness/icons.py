#!/usr/bin/python3
"""应用图标存在性检查（v0.7 QA 工具，启发式，需配合截图目视确认）。

判据（acceptance R8.1/R8.4）：进程「应用」列 / 启动项「名称」列前有 18×18 图标，不得空白/纯色块。
做法：在行矩形左侧内缩出图标框，输出众数色占比、stddev、平均彩度。
**本工具只能判「空白/白块」这类硬缺陷，不能单独证明图标存在**——纯文字行在框内也有字形像素
（v0.6 负样本即因此误判为有图标，见 data/tool-selfcheck.md）。因此结论分三档：
  FAIL（空白/白块）→ 缺陷；REVIEW → 需与截图目视配对确认。
截图必须在同一滚动位置、紧接 AX dump 之后拍摄，否则行 y 不对应。

用法：
  icons.py <shot.png> --row "x,y,w,h" [--row ...] [--inset 6] [--size 20]
  （行矩形取 `axv7 rects` 的 AX 行 frame）
"""
import sys
import argparse

from PIL import Image


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("shot")
    ap.add_argument("--row", action="append", required=True, help="行矩形 x,y,w,h（可重复）")
    ap.add_argument("--inset", type=int, default=6)
    ap.add_argument("--size", type=int, default=20)
    ap.add_argument("--max-mode-share", dest="max_mode_share", type=float, default=0.95)
    ap.add_argument("--min-stddev", dest="min_stddev", type=float, default=6.0)
    a = ap.parse_args()

    im = Image.open(a.shot).convert("RGB")
    w, h = im.size
    px = im.load()
    ok = True
    print(f"# 图标检查: {a.shot} ({w}x{h}) box={a.size}px inset={a.inset} 阈值 modeShare<{a.max_mode_share} 或 stddev>={a.min_stddev}")

    for i, spec in enumerate(a.row, 1):
        x, y, rw, rh = (int(v) for v in spec.split(","))
        bx = x + a.inset
        by = y + max(0, (rh - a.size) // 2)
        box = [px[min(max(bx + dx, 0), w - 1), min(max(by + dy, 0), h - 1)]
               for dy in range(a.size) for dx in range(a.size)]
        n = len(box)
        counts = {}
        for c in box:
            counts[c] = counts.get(c, 0) + 1
        mode, cnt = max(counts.items(), key=lambda kv: kv[1])
        share = cnt / n
        means = [sum(c[k] for c in box) / n for k in range(3)]
        var = sum((c[k] - means[k]) ** 2 for c in box for k in range(3)) / (n * 3)
        std = var ** 0.5
        blank = share >= 0.995 and std < 1.0
        white = std < a.min_stddev and min(means) > 235
        sat = sum(max(c) - min(c) for c in box) / n
        verdict = "FAIL" if (blank or white) else "REVIEW"
        if verdict == "FAIL":
            ok = False
        print(f"row{i} [{x},{y} {rw}x{rh}] box=({bx},{by}) mode={mode} share={share:.3f} stddev={std:.1f} "
              f"sat={sat:.1f} mean={tuple(round(m) for m in means)} → {verdict}"
              + ("  (空白)" if blank else "") + ("  (白块)" if white else ""))

    print("FAIL: 存在空白/白块图标位" if not ok else "REVIEW: 无空白/白块；图标存在性需与截图目视配对确认")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
