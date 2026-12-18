#!/usr/bin/env python3
"""SysBox AppIcon builder.

Pipeline
--------
1. Read the generated 1024x1024 RGB tile (docs/assets/source/app-icon-raw-1024.png).
2. Scale it to 880 px and center it on a 1024 px canvas; the artwork is intentionally
   slightly larger than the 824 pt icon plate so that the plate mask always cuts
   through solid artwork (never through the generated tile's checkerboard corners).
3. Apply a supersampled (4x) superellipse mask (exponent 5.0) for the 824 pt
   macOS icon plate centered at (512, 512) -> clean antialiased alpha edge.
4. Add a 1.25 px warm-white inner rim highlight fading from bottom to top.
5. Add a two-layer neutral soft shadow (wide + tight) under the plate.
6. Export the 1024 RGBA master plus every AppIcon.appiconset size with LANCZOS,
   and write Xcode Contents.json files.

Usage:
    python3 docs/assets/build-app-icon.py
Requires Pillow + numpy (available in the team environment).
"""
from __future__ import annotations

import json
import os
import shutil
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parents[2]
ASSETS = ROOT / "docs" / "assets"
RAW = ASSETS / "source" / "app-icon-raw-1024.png"
MASTER = ASSETS / "app-icon-1024.png"
PREVIEW = ASSETS / "app-icon-preview.png"
APPICONSET = ROOT / "Resources" / "Assets.xcassets" / "AppIcon.appiconset"
ROOT_CONTENTS = ROOT / "Resources" / "Assets.xcassets" / "Contents.json"

CANVAS = 1024
PLATE = 824                 # Apple macOS icon grid: 824 pt tile centered on 1024 canvas
SRC_SCALE = 880             # artwork is scaled slightly larger than the plate
SRC_INSET = (CANVAS - SRC_SCALE) // 2
SQUIRCLE_N = 5.0            # superellipse exponent (Apple-like continuous squircle)
SS = 4                      # supersampling factor for the mask

# filename -> pixel size. macOS app icon slots (16/32/64/128/256/512/1024).
ICON_EXPORTS = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024),
]

ICON_IMAGES_JSON = [
    ("icon_16x16.png", "16x16", "1x"),
    ("icon_16x16@2x.png", "16x16", "2x"),
    ("icon_32x32.png", "32x32", "1x"),
    ("icon_32x32@2x.png", "32x32", "2x"),
    ("icon_128x128.png", "128x128", "1x"),
    ("icon_128x128@2x.png", "128x128", "2x"),
    ("icon_256x256.png", "256x256", "1x"),
    ("icon_256x256@2x.png", "256x256", "2x"),
    ("icon_512x512.png", "512x512", "1x"),
    ("icon_512x512@2x.png", "512x512", "2x"),
]


def build_master(raw_path: Path, out_path: Path) -> Image.Image:
    src = Image.open(raw_path).convert("RGB")
    if src.size != (1024, 1024):
        raise SystemExit(f"raw tile must be 1024x1024, got {src.size}")

    # 1) Artwork: scale slightly larger than the plate, centered on transparent canvas.
    art = src.resize((SRC_SCALE, SRC_SCALE), Image.LANCZOS)
    base = Image.new("RGB", (CANVAS, CANVAS), (18, 20, 22))
    base.paste(art, (SRC_INSET, SRC_INSET))

    # 2) Supersampled superellipse plate mask, 824 pt centered at (512, 512).
    H = CANVAS * SS
    half = (PLATE * SS) / 2.0
    c = H / 2.0
    yy, xx = np.mgrid[0:H, 0:H].astype(np.float32)
    u = np.abs(xx + 0.5 - c) / half
    v = np.abs(yy + 0.5 - c) / half
    inside = (u ** SQUIRCLE_N + v ** SQUIRCLE_N) <= 1.0
    mask_hi = Image.fromarray((inside * 255).astype(np.uint8), "L")
    mask = mask_hi.resize((CANVAS, CANVAS), Image.LANCZOS)

    # 3) Inner rim highlight: ring = mask - eroded(mask); warm white, top strong / bottom subtle.
    m = np.asarray(mask).astype(np.float32) / 255.0
    mask_img = Image.fromarray((m * 255).astype(np.uint8), "L")
    eroded = mask_img.filter(ImageFilter.MinFilter(5)).filter(ImageFilter.GaussianBlur(0.6))
    e = np.asarray(eroded).astype(np.float32) / 255.0
    ring = np.clip(m - e, 0, 1)
    ys = np.arange(CANVAS, dtype=np.float32)[:, None]
    gy = np.clip(1.0 - ys / (CANVAS - 1), 0, 1)
    rim = np.clip((0.16 + 0.30 * (gy ** 1.6)) * ring, 0, 1)[..., None]

    plate_np = np.asarray(base).astype(np.float32)
    rim_color = np.array([242, 240, 234], dtype=np.float32)  # #F2F0EA
    plate_np = np.clip(plate_np * (1 - rim) + rim_color * rim, 0, 255)
    plate = Image.fromarray(plate_np.astype(np.uint8), "RGB")
    plate.putalpha(mask)

    # 4) Two-layer neutral soft shadow under the plate.
    def shifted_blur(mask_l: Image.Image, dx: int, dy: int, radius: float) -> Image.Image:
        sh = Image.new("L", (CANVAS, CANVAS), 0)
        sh.paste(mask_l, (dx, dy))
        return sh.filter(ImageFilter.GaussianBlur(radius))

    def scaled_alpha(img_l: Image.Image, k: float) -> np.ndarray:
        return np.clip(np.asarray(img_l).astype(np.float32) * k, 0, 255) / 255.0

    a_wide = scaled_alpha(shifted_blur(mask_img, 0, 14, 22), 0.34)
    a_tight = scaled_alpha(shifted_blur(mask_img, 0, 4, 6), 0.28)
    a_total = 1.0 - (1.0 - a_wide) * (1.0 - a_tight)
    shadow = Image.new("RGBA", (CANVAS, CANVAS), (0, 0, 0, 0))
    shadow.putalpha(Image.fromarray((a_total * 255).astype(np.uint8), "L"))

    out = Image.new("RGBA", (CANVAS, CANVAS), (0, 0, 0, 0))
    out = Image.alpha_composite(out, shadow)
    out = Image.alpha_composite(out, plate)
    out.save(out_path, "PNG", optimize=True)
    return out


def export_iconset(master: Image.Image) -> None:
    APPICONSET.mkdir(parents=True, exist_ok=True)
    for filename, size in ICON_EXPORTS:
        dst = APPICONSET / filename
        if size == CANVAS:
            master.save(dst, "PNG", optimize=True)
        else:
            master.resize((size, size), Image.LANCZOS).save(dst, "PNG", optimize=True)

    images = [
        {"filename": fn, "idiom": "mac", "scale": scale, "size": size}
        for fn, size, scale in ICON_IMAGES_JSON
    ]
    contents = {"images": images, "info": {"author": "xcode", "version": 1}}
    (APPICONSET / "Contents.json").write_text(
        json.dumps(contents, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )
    ROOT_CONTENTS.parent.mkdir(parents=True, exist_ok=True)
    ROOT_CONTENTS.write_text(
        json.dumps({"info": {"author": "xcode", "version": 1}}, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )


def font(size: int, bold: bool = False) -> ImageFont.ImageFont:
    candidates = [
        "/System/Library/Fonts/Helvetica.ttc",
        "/System/Library/Fonts/Supplemental/Arial.ttf",
        "/System/Library/Fonts/SFNS.ttf",
    ]
    for path in candidates:
        if os.path.exists(path):
            try:
                return ImageFont.truetype(path, size, index=0)
            except Exception:
                pass
    return ImageFont.load_default()


def build_preview(master: Image.Image, out_path: Path) -> None:
    """Contact sheet: light paper panel + dark graphite panel, big + small sizes."""
    W, H = 1200, 900
    canvas = Image.new("RGBA", (W, H), (0, 0, 0, 255))
    draw = ImageDraw.Draw(canvas)
    half = W // 2
    draw.rectangle([0, 0, half - 1, H], fill=(241, 240, 236, 255))   # bg.canvas light
    draw.rectangle([half, 0, W, H], fill=(18, 20, 22, 255))          # bg.canvas dark

    f_title = font(30)
    f_sub = font(15)
    f_small = font(12)
    for x0, title_col, sub_col in [
        (0, (25, 27, 29), (78, 85, 91)),
        (half, (242, 240, 234), (168, 176, 182)),
    ]:
        draw.text((x0 + 56, 44), "SysBox  ·  AppIcon", font=f_title, fill=title_col)
        draw.text((x0 + 56, 88), "Pulse Mark on anodized graphite  ·  Calibration Amber", font=f_sub, fill=sub_col)

    # Big 384 previews
    big = master.resize((384, 384), Image.LANCZOS)
    for x0 in (0, half):
        canvas.alpha_composite(big, (x0 + 108, 136))

    # Small sizes row, bottom-aligned to a baseline
    sizes = [128, 64, 48, 32, 16]
    baseline = 700
    for x0, col in [(0, (96, 104, 110)), (half, (138, 147, 154))]:
        xx = x0 + 56
        for s in sizes:
            im = master.resize((s, s), Image.LANCZOS)
            y = baseline - s
            canvas.alpha_composite(im, (xx, y))
            label = f"{s}"
            try:
                w = int(draw.textlength(label, font=f_small))
            except Exception:
                w = 18
            draw.text((xx + (s - w) / 2, baseline + 14), label, font=f_small, fill=col)
            xx += s + 24

    draw.line([(0, 790), (W, 790)], fill=(128, 128, 128, 50), width=1)
    for x0, col in [(0, (78, 85, 91)), (half, (138, 147, 154))]:
        draw.text(
            (x0 + 56, 812),
            "AppIcon.appiconset  ·  16 32 64 128 256 512 1024 px  ·  RGBA / sRGB",
            font=f_sub,
            fill=col,
        )
        draw.text(
            (x0 + 56, 840),
            "Plate 824 pt squircle on 1024 canvas  ·  warm white #F2F0EA + amber #F2711C family",
            font=f_small,
            fill=col,
        )
        draw.text(
            (x0 + 56, 858),
            "Preview background: " + ("#F1F0EC (light bg.canvas)" if x0 == 0 else "#121416 (dark bg.canvas)"),
            font=f_small,
            fill=col,
        )

    canvas.convert("RGB").save(out_path, "PNG", optimize=True)


def main() -> None:
    ASSETS.mkdir(parents=True, exist_ok=True)
    if not RAW.exists():
        raise SystemExit(f"missing raw candidate: {RAW}")
    master = build_master(RAW, MASTER)
    export_iconset(master)
    build_preview(master, PREVIEW)
    print(f"master    : {MASTER.relative_to(ROOT)} ({MASTER.stat().st_size} bytes)")
    print(f"preview   : {PREVIEW.relative_to(ROOT)} ({PREVIEW.stat().st_size} bytes)")
    for fn, _ in ICON_EXPORTS:
        p = APPICONSET / fn
        print(f"appiconset: {p.relative_to(ROOT)} ({p.stat().st_size} bytes)")
    print(f"contents  : {(APPICONSET / 'Contents.json').relative_to(ROOT)}, {ROOT_CONTENTS.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
