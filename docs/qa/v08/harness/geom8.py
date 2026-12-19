#!/usr/bin/python3
"""v0.8 几何复核（QA 工具，只读 AX dump，不接触产品代码）。

判据（PRD §8 / §9-7）：
  - 代理方案网格：960→2 列、1180→2（侧栏收起 3）列、1440→3 列；同列卡宽差 ≤1pt。
  - 代理编辑器：内层控件全部落在容器内（无横向溢出/截断），底部按钮可见。
  - 网络接口网格：960→2、1180→3、1440→4 列（默认每页 12 整除 2/3/4）。

子命令：
  columns <dump> --needle <子串> [--tol 2] [--expect N] [--names "A,B"]
      按「匹配元素」的 x 聚列；打印列数、每列卡数/宽度；--expect 给出判定。
  inside  <dump> --outer <子串> --inner <子串> [--tol 1]
      --outer 取面积最大的容器矩形；所有 --inner 命中必须在其内。
  frames  <dump> --needle <子串>
      直接打印匹配元素 role/desc/矩形（人工复核列宽用）。

用法例：
  python3 geom8.py columns data/ax-proxy-1440x900.txt --needle "方案" --expect 3
  python3 geom8.py inside  data/ax-proxy-editor-960x700.txt --outer "编辑方案" --inner "保存"

退出码：0=PASS；1=FAIL；2=用法/解析错误。
"""
import argparse
import re
import sys

LINE = re.compile(r"^\s*(AX[A-Za-z]+)\s*(.*?)\s*\[(-?\d+),(-?\d+) (\d+)x(\d+)\]")


def attrs(body):
    d = {}
    for key in ("title", "desc", "id", "value", "help"):
        m = re.search(key + r"=«(.*?)»", body)
        if m:
            d[key] = m.group(1)
    return d


def parse(path):
    els = []
    for ln in open(path, encoding="utf-8", errors="replace"):
        m = LINE.match(ln)
        if not m:
            continue
        a = attrs(m.group(2))
        els.append(dict(role=m.group(1), x=int(m.group(3)), y=int(m.group(4)),
                        w=int(m.group(5)), h=int(m.group(6)),
                        label=a.get("desc") or a.get("title") or a.get("id") or "",
                        hay=" ".join(a.values())))
    return els


def match(els, needle):
    return [e for e in els if needle in e["hay"]]


def cmd_columns(els, a):
    hits = match(els, a.needle)
    if a.names:
        wanted = [n for n in a.names.split(",") if n]
        hits = [h for h in hits if any(n in h["label"] for n in wanted)] or hits
    if not hits:
        print(f"FAIL: 无元素含 «{a.needle}»")
        return 2
    cols = {}
    for h in sorted(hits, key=lambda e: (e["x"], e["y"])):
        key = None
        for x in cols:
            if abs(x - h["x"]) <= a.tol:
                key = x
                break
        cols.setdefault(key if key is not None else h["x"], []).append(h)
    print(f"# columns needle=«{a.needle}» hits={len(hits)} columns={len(cols)}")
    for i, (x, items) in enumerate(sorted(cols.items()), 1):
        widths = sorted({it["w"] for it in items})
        print(f"  col{i}: x={x} n={len(items)} widths={widths}")
    ok = True
    if a.expect is not None:
        ok = len(cols) == a.expect
        print(f"expect_columns={a.expect} actual={len(cols)} → {'PASS' if ok else 'FAIL'}")
    allw = [it["w"] for it in hits]
    if allw:
        print(f"width_range={min(allw)}..{max(allw)} spread={max(allw) - min(allw)}")
    return 0 if ok else 1


def cmd_inside(els, a):
    outers = match(els, a.outer)
    inners = match(els, a.inner)
    if not outers or not inners:
        print(f"FAIL: outer={len(outers)} inner={len(inners)} 命中不足")
        return 2
    outer = max(outers, key=lambda e: e["w"] * e["h"])
    ox, oy, ow, oh = outer["x"], outer["y"], outer["w"], outer["h"]
    bad = []
    for it in inners:
        if not (it["x"] >= ox - a.tol and it["y"] >= oy - a.tol
                and it["x"] + it["w"] <= ox + ow + a.tol
                and it["y"] + it["h"] <= oy + oh + a.tol):
            bad.append(it)
    print(f"# inside outer=«{a.outer}» {ow}x{oh}@({ox},{oy}) inners={len(inners)} violations={len(bad)}")
    for b in bad:
        print(f"  OUT {b['label'][:60]!r} [{b['x']},{b['y']} {b['w']}x{b['h']}]")
    print("PASS" if not bad else "FAIL")
    return 0 if not bad else 1


def cmd_frames(els, a):
    hits = match(els, a.needle)
    print(f"# frames needle=«{a.needle}» hits={len(hits)}")
    for h in sorted(hits, key=lambda e: (e["y"], e["x"])):
        print(f"{h['role']}\t{h['label'][:50]}\t{h['x']}\t{h['y']}\t{h['w']}\t{h['h']}")
    return 0


def main():
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="cmd", required=True)
    c = sub.add_parser("columns")
    c.add_argument("dump")
    c.add_argument("--needle", required=True)
    c.add_argument("--tol", type=int, default=2)
    c.add_argument("--expect", type=int)
    c.add_argument("--names")
    i = sub.add_parser("inside")
    i.add_argument("dump")
    i.add_argument("--outer", required=True)
    i.add_argument("--inner", required=True)
    i.add_argument("--tol", type=int, default=1)
    f = sub.add_parser("frames")
    f.add_argument("dump")
    f.add_argument("--needle", required=True)
    a = ap.parse_args()

    els = parse(a.dump)
    if not els:
        print(f"FAIL: 无法解析 {a.dump}")
        return 2
    if a.cmd == "columns":
        return cmd_columns(els, a)
    if a.cmd == "inside":
        return cmd_inside(els, a)
    return cmd_frames(els, a)


if __name__ == "__main__":
    sys.exit(main())
