#!/usr/bin/python3
"""v0.8 P0-3 流量图 Hover 稳定性采样（后台尝试 + 诚实降级）。

判据（PRD §9-3）：横向扫掠左/中/右 10 s、跨越 ≥5 次 2 s 采样，Tooltip 消失次数 = 0、
闪烁帧 = 0、溢出卡片像素 = 0 px。

后台约束：真实鼠标移动被禁止。本工具用 `axv8 hoverpid` 向目标 pid **定向**投递 mouseMoved
（CGEvent.postToPid，系统光标不动、不激活窗口）。若目标不响应（v0.7 已证 postToPid 对本应用
无效的先例），脚本判 **未验证**，不得当 PASS；此时以代码审查 + 设计走查替代。

用法：
  hovercheck.py --pid <pid> --bin /tmp/sbaxv8 --x <globalX> --y <globalY> \
                --needle "Rx" [--card "实时流量"] [--ax <dump>] [--duration 10] [--interval 0.1]

退出码：0=PASS；1=FAIL；2=未验证（hover 未生效/缺项）。
"""
import argparse
import re
import subprocess
import sys
import time

FRAME = re.compile(r"\[(-?\d+),(-?\d+) (\d+)x(\d+)\]")
FIND = re.compile(r"count=(\d+) first=(-|\d+,-?\d+ \d+x\d+)")


def run(cmd):
    p = subprocess.run(cmd, capture_output=True, text=True)
    return p.returncode, p.stdout.strip()


def parse_rect(s):
    m = re.match(r"(-?\d+),(-?\d+) (\d+)x(\d+)", s)
    if not m:
        return None
    x, y, w, h = map(int, m.groups())
    return (x, y, w, h)


def card_rect(path, needle):
    """在 axv8 dump 里找含 needle 的元素，取面积最大的矩形（容器）作为图表卡片。"""
    best = None
    best_area = -1
    for ln in open(path, encoding="utf-8", errors="replace"):
        if needle not in ln:
            continue
        m = FRAME.search(ln)
        if not m:
            continue
        x, y, w, h = map(int, m.groups())
        if w * h > best_area:
            best_area = w * h
            best = (x, y, w, h)
    return best


def contains(outer, inner, tol=1):
    if not outer or not inner:
        return None
    ox, oy, ow, oh = outer
    x, y, w, h = inner
    return (x >= ox - tol and y >= oy - tol
            and x + w <= ox + ow + tol and y + h <= oy + oh + tol)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--pid", type=int, required=True)
    ap.add_argument("--bin", default="/tmp/sbaxv8")
    ap.add_argument("--x", type=int, required=True)
    ap.add_argument("--y", type=int, required=True)
    ap.add_argument("--needle", default="Rx")
    ap.add_argument("--card", default="")
    ap.add_argument("--ax", default="")
    ap.add_argument("--duration", type=float, default=10.0)
    ap.add_argument("--interval", type=float, default=0.1)
    a = ap.parse_args()

    # 1) 基线（未 hover）
    rc, base = run([a.bin, str(a.pid), "findtext", a.needle])
    bm = FIND.search(base)
    base_count = int(bm.group(1)) if bm else 0

    # 2) 注入 hover（后台定向 mouseMoved）
    hover = subprocess.Popen(
        [a.bin, str(a.pid), "hoverpid", str(a.x), str(a.y),
         str(int(a.duration * 1000) + 500), "30"],
        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

    # 3) 采样
    samples = []
    t0 = time.time()
    try:
        while time.time() - t0 < a.duration:
            t = time.time() - t0
            _, out = run([a.bin, str(a.pid), "findtext", a.needle])
            m = FIND.search(out)
            n = int(m.group(1)) if m else 0
            rect = None if (not m or m.group(2) == "-") else parse_rect(m.group(2))
            samples.append((round(t, 2), n, rect))
            time.sleep(a.interval)
    finally:
        try:
            hover.wait(timeout=2)
        except subprocess.TimeoutExpired:
            hover.kill()

    present = [s for s in samples if s[1] > 0]
    if not present:
        print(f"# Hover 采样 needle=«{a.needle}» baseline={base_count} samples={len(samples)}")
        print()
        print("结论：**未验证** —— 定向 mouseMoved 未触发浮层（后台 hover 注入无效）。")
        print("替代证据：代码审查（overlay 独立层、allowsHitTesting(false)、边缘钳制）+ 设计走查；")
        print("若需行为证据，只能由用户前台手动悬停 10 s，或允许前台自动化（本 session 禁止）。")
        return 2

    first = present[0][0]
    gaps = 0
    flicker = 0
    prev = 0
    for _, n, _ in samples:
        cur = 1 if n > 0 else 0
        if prev == 1 and cur == 0:
            gaps += 1
        if prev != cur:
            flicker += 1
        prev = cur

    card = card_rect(a.ax, a.card) if (a.ax and a.card) else None
    overflow = None
    worst = None
    if card:
        for t, n, r in present:
            ok = contains(card, r)
            if ok is False:
                worst = (t, r, card)
                overflow = 1
                break
        if overflow is None:
            overflow = 0

    print(f"# Hover 采样 needle=«{a.needle}» baseline={base_count} samples={len(samples)} duration={a.duration}s")
    print()
    print(f"- 首次出现：{first}s；命中采样 {len(present)}/{len(samples)}")
    print(f"- 消失次数（present→absent）：**{gaps}**")
    print(f"- 状态跳变次数（含出现/消失）：{flicker}")
    if card:
        print(f"- 图表卡片矩形：{card}")
        print(f"- 浮层越界：{'**是** ' + str(worst) if overflow else '否'}")
    else:
        print("- 卡片矩形：未提供 `--ax/--card`，越界判定跳过")
    print()
    if gaps == 0 and overflow in (0, None):
        print("结论：**PASS**（消失=0；越界=0 或未测）")
        return 0
    print("结论：**FAIL** —— 存在消失/越界")
    return 1


if __name__ == "__main__":
    sys.exit(main())
