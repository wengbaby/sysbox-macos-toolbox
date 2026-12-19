#!/usr/bin/python3
"""v0.7 几何复核（QA 工具，只读 AX dump，不接触产品代码）。

三个子命令，判据全部来自 docs/2026-12-19-sysbox-v07-prd.md §7：

  cards   <dump> --names "CPU 使用率,内存使用,磁盘使用,网络吞吐" [--tol 1]
          总览四卡：宽极差 ≤ tol、高极差 ≤ tol（PRD「宽高差 ≤1pt」）。
  bottoms <dump> --col "当前连接,信号质量" --col "信道拥塞,附近网络" [--tol 1]
          Wi-Fi 同列卡片底边极差 ≤ tol（PRD「同列卡片底边差 ≤1pt」）。
  header  <dump...> [--tol 0]
          8 页页头：标题 x/y（相对窗口）、共享按钮 x/y、内容区 top 偏移一致性。

用法例：
  /usr/bin/python3 docs/qa/v07/harness/geoms.py cards docs/qa/v07/data/ax-overview-1440x900.txt
  /usr/bin/python3 docs/qa/v07/harness/geoms.py header docs/qa/v07/data/ax-page-*.txt

退出码：0=全部通过；1=有 FAIL；2=用法/解析错误。
"""
import re
import sys
import argparse

LINE = re.compile(r"^\s*(AX[A-Za-z]+)\s*(.*?)\s*\[(\d+),(\d+) (\d+)x(\d+)\]")
WIN = re.compile(r"^== window 0 == (\d+),(\d+) (\d+)x(\d+)")


def attr(body: str, key: str) -> str:
    m = re.search(key + r"=«(.*?)»", body)
    return m.group(1) if m else ""


def parse(path: str):
    win = None
    els = []
    with open(path, encoding="utf-8", errors="replace") as fh:
        for ln in fh:
            if ln.startswith("== window 0 =="):
                m = WIN.match(ln)
                if m:
                    win = tuple(int(v) for v in m.groups())
                continue
            m = LINE.match(ln)
            if not m:
                continue
            body = m.group(2)
            els.append(
                dict(
                    role=m.group(1),
                    title=attr(body, "title"),
                    desc=attr(body, "desc"),
                    value=attr(body, "value"),
                    x=int(m.group(3)),
                    y=int(m.group(4)),
                    w=int(m.group(5)),
                    h=int(m.group(6)),
                )
            )
    return win, els


def hits(els, needle: str):
    out = []
    for e in els:
        for k in ("desc", "title", "value"):
            if needle and needle in e[k]:
                out.append(e)
                break
    return out


def best(els, needle: str):
    """同名多命中时取面积最大者（避免命中嵌套/重复镜像元素）。"""
    h = hits(els, needle)
    return max(h, key=lambda e: e["w"] * e["h"]) if h else None


def spread(vals):
    return max(vals) - min(vals) if vals else None


def cmd_cards(args) -> int:
    win, els = parse(args.dump)
    if not win:
        print(f"FAIL 解析不到窗口框：{args.dump}")
        return 2
    names = [s.strip() for s in args.names.split(",") if s.strip()]
    rows = []
    ok = True
    for n in names:
        e = best(els, n)
        if not e:
            print(f"FAIL 未找到卡片：{n}（尝试 --names 指定当前 desc）")
            ok = False
            continue
        rows.append((n, e))
    if rows:
        print(f"# cards  {args.dump}  window={win}")
        print(f"{'name':<14}{'x':>6}{'y':>6}{'w':>6}{'h':>6}{'right':>8}{'bottom':>8}")
        for n, e in rows:
            print(f"{n:<14}{e['x']:>6}{e['y']:>6}{e['w']:>6}{e['h']:>6}{e['x'] + e['w']:>8}{e['y'] + e['h']:>8}")
        ws = [e["w"] for _, e in rows]
        hs = [e["h"] for _, e in rows]
        top, bot = spread([e["y"] for _, e in rows]), spread([e["y"] + e["h"] for _, e in rows])
        dw, dh = spread(ws), spread(hs)
        print(f"宽={min(ws)}..{max(ws)} 极差={dw}  高={min(hs)}..{max(hs)} 极差={dh}  顶边极差={top} 底边极差={bot}  tol={args.tol}")
        if dw is not None and dw > args.tol:
            print(f"FAIL 卡片宽极差 {dw} > {args.tol}pt")
            ok = False
        if dh is not None and dh > args.tol:
            print(f"FAIL 卡片高极差 {dh} > {args.tol}pt")
            ok = False
        if len(rows) < len(names):
            ok = False
    print("PASS" if ok else "FAIL")
    return 0 if ok else 1


def cmd_bottoms(args) -> int:
    win, els = parse(args.dump)
    if not win:
        print(f"FAIL 解析不到窗口框：{args.dump}")
        return 2
    ok = True
    print(f"# bottoms  {args.dump}  window={win}")
    for i, group in enumerate(args.col, 1):
        names = [s.strip() for s in group.split(",") if s.strip()]
        got = []
        for n in names:
            e = best(els, n)
            if not e:
                print(f"FAIL 第{i}列 未找到卡片：{n}")
                ok = False
                continue
            got.append((n, e["y"] + e["h"], e["y"], e["h"]))
        if len(got) < 2:
            ok = False
            continue
        bottoms = [b for _, b, _, _ in got]
        d = spread(bottoms)
        for n, b, y, h in got:
            print(f"列{i} {n:<10} y={y:<5} h={h:<5} 底边={b}")
        print(f"列{i} 底边极差={d}  tol={args.tol}")
        if d > args.tol:
            print(f"FAIL 第{i}列底边极差 {d} > {args.tol}pt")
            ok = False
    print("PASS" if ok else "FAIL")
    return 0 if ok else 1


def cmd_header(args) -> int:
    """8 页页头一致性（v0.7 新壳层：HStack 侧栏 + 自绘 52pt 页头）。

    内容左缘 = 窗口 x + 侧栏宽（`--sidebar-width`：展开 232 / 收起 64）。
    注意：内容区第一个 AXScrollArea 的 x 往往已含页内 padding（如 24），**不能**当内容左缘用。
    """
    tol = args.tol
    ok = True
    print(f"{'page':<22}{'title':<10}{'tx':>5}{'ty':>5}{'hc':>6}{'fcy':>5}{'cw':>6}{'cardw':>6}{'cols':>5}{'cmd':>12}{'badge':>12}")
    rows = []
    for path in args.dumps:
        win, els = parse(path)
        if not win:
            print(f"FAIL 解析不到窗口框：{path}")
            return 2
        wx, wy, ww = win[0], win[1], win[2]
        band = [e for e in els if wy + 2 <= e["y"] <= wy + 54 and e["x"] >= wx + 60]
        title = None
        for e in sorted(band, key=lambda e: (e["y"], e["x"])):
            if e["role"] in ("AXStaticText", "AXHeading") and (e["title"] or e["value"]):
                title = e
                break
        content = next((e for e in els if e["role"] == "AXScrollArea" and e["x"] >= wx + 60), None)
        cmd = best(band, args.cmd) if args.cmd else None
        badge = best(band, args.badge) if args.badge else None
        tag = path.rsplit("/", 1)[-1].replace("ax-page-", "").replace(".txt", "")

        ty = (title["y"] - wy) if title else -1
        tx = (title["x"] - wx) if title else -1
        hc = (ty + title["h"] / 2) if title else -1                       # 页头垂直中心，期望 26
        ctx = (title["x"] - (wx + args.sidebar_width + args.content_gap)) if title else -1  # R1.2：期望 46
        cw = ww - args.sidebar_width                                      # §4.1 内容宽
        cardw = cw - 48
        cols = "4" if cw >= 880 else ("2x2" if cw >= 600 else "1")
        skip_roles = {"AXWindow", "AXScrollBar", "AXValueIndicator", "AXScrollArea"}
        below = [e for e in els
                 if e["x"] >= wx + args.sidebar_width + args.content_gap and e["w"] > 8 and e["h"] > 6
                 and title and (e["y"] - wy) > 52 and e["role"] not in skip_roles]
        if not below:  # 二级头/内容都在 52 之上时退化为「标题下方」
            below = [e for e in els
                     if e["x"] >= wx + args.sidebar_width + args.content_gap and e["w"] > 8 and e["h"] > 6
                     and title and (e["y"] - wy) > ty + title["h"] and e["role"] not in skip_roles]
        fcy = (min(e["y"] - wy for e in below)) if below else -1          # 页头下第一个内容元素

        print(f"{tag:<22}{(title['title'] or title['value']) if title else '—':<10}"
              f"{tx:>5}{ty:>5}{hc:>6.1f}{fcy:>5}{cw:>6}{cardw:>6}{cols:>5}"
              f"{(str(cmd['x'] - wx) + ',' + str(cmd['y'] - wy)) if cmd else '—':>12}"
              f"{(str(badge['x'] - wx) + ',' + str(badge['y'] - wy)) if badge else '—':>12}")
        if not title:
            print(f"FAIL {tag}: 页头区找不到标题文本")
            ok = False
        rows.append(dict(tag=tag, wx=wx, wy=wy, title=title, cmd=cmd, badge=badge,
                         tx=tx, ty=ty, hc=hc, ctx=ctx, fcy=fcy, cw=cw))

    def check(label, pick, want=None, wtol=1):
        nonlocal ok
        vals = [pick(r) for r in rows if pick(r) is not None and pick(r) >= 0]
        if len(vals) < len(rows):
            print(f"WARN {label} 只在 {len(vals)}/{len(rows)} 页出现")
        d = spread(vals)
        print(f"{label}: 值={sorted(set(vals))} 极差={d} tol={tol}")
        if d is None or d > tol:
            print(f"FAIL {label} 极差 {d} > {tol}")
            ok = False
        if want is not None:
            bad = [v for v in vals if abs(v - want) > wtol]
            if bad:
                print(f"FAIL {label} 偏离期望 {want}±{wtol}：{bad}")
                ok = False
            else:
                print(f"      {label} 落在 {want}±{wtol}")

    check("标题 x（相对内容左缘，R1.2=46）", lambda r: r["ctx"], args.expect_title_x if args.expect_title_x >= 0 else None)
    check("标题 y（相对窗口）", lambda r: r["ty"])
    check("页头垂直中心（R1.1=26）", lambda r: round(r["hc"], 1), 26.0, 1.0)
    check("首个内容元素 y（R2.4 组内应一致）", lambda r: r["fcy"])
    if any(r["cmd"] for r in rows):
        check("命令面板 x", lambda r: r["cmd"]["x"] - r["wx"])
        check("命令面板 y", lambda r: r["cmd"]["y"] - r["wy"])
    if any(r["badge"] for r in rows):
        check("权限徽章 x", lambda r: r["badge"]["x"] - r["wx"])
        check("权限徽章 y", lambda r: r["badge"]["y"] - r["wy"])
    print(f"内容宽={sorted(set(r['cw'] for r in rows))} 卡片区={sorted(set(r['cw'] - 48 for r in rows))} 预期列数={sorted(set('4' if r['cw'] >= 880 else ('2x2' if r['cw'] >= 600 else '1') for r in rows))}")
    print("PASS" if ok else "FAIL")
    return 0 if ok else 1


def main() -> int:
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="cmd", required=True)
    c = sub.add_parser("cards")
    c.add_argument("dump")
    c.add_argument("--names", default="全部 CPU 占用,内存使用,磁盘使用,网络吞吐")
    c.add_argument("--tol", type=int, default=1)
    b = sub.add_parser("bottoms")
    b.add_argument("dump")
    b.add_argument("--col", action="append", default=[])
    b.add_argument("--tol", type=int, default=1)
    h = sub.add_parser("header")
    h.add_argument("dumps", nargs="+")
    h.add_argument("--tol", type=int, default=0)
    h.add_argument("--cmd", default="命令面板")
    h.add_argument("--sidebar-width", dest="sidebar_width", type=int, default=232,
                   help="侧栏宽（展开 232 / 收起 64），用于 §4.1 内容宽换算")
    h.add_argument("--content-gap", dest="content_gap", type=int, default=0,
                   help="侧栏与内容之间的间隙（v0.7 新壳层=0；v0.6 基线=8）")
    h.add_argument("--expect-title-x", dest="expect_title_x", type=int, default=-1,
                   help="标题相对内容区左缘的期望 x（acceptance R1.2 = 46），-1 不判定")
    h.add_argument("--badge", default="需授权")
    a = ap.parse_args()
    if a.cmd == "cards":
        return cmd_cards(a)
    if a.cmd == "bottoms":
        return cmd_bottoms(a)
    return cmd_header(a)


if __name__ == "__main__":
    sys.exit(main())
