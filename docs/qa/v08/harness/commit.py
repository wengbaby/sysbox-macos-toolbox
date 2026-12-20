#!/usr/bin/python3
"""v0.8 滚动 commit 指标（QA 工具，只读）：解析 xctrace `hitches-updates` 帧表。

口径（沿用 docs/2026-12-20-sysbox-v08-performance-batch2.md §1/§3，QA 复算）：
  commit P50/P95/P99/max = `hitches-updates` 每帧 duration（ns→ms）分位；
  bad = frame-color 为 Brown/Red 的帧数（超 8.33 ms 预算）；bad ratio = bad / commit 帧数；
  commit HTR = Σ max(0, duration − 8.33)（仅 Brown/Red）/ 窗口秒数。
  hitches 表另算总 hitch 与 ≥100 ms 计数（本进程）。

用法：
  commit.py --hitches h.xml --updates u.xml [--frames f.xml] [--window 9] [--process SysBoxQA] [--label 进程]
  单文件模式（兼容批次脚本）：--updates u.xml 即可，hitches 可选。
输出：一行 markdown + JSON（stdout）。
"""
import argparse, collections, json, re
import xml.etree.ElementTree as ET

NS = re.compile(r"\{.*\}")


def parse_table(path):
    """返回 (cols, rows[dict])，处理 xctrace 的 id/ref 复用。"""
    if not path:
        return [], []
    try:
        root = ET.parse(path).getroot()
    except (ET.ParseError, FileNotFoundError):
        return [], []
    sch = root.find(".//schema")
    cols = [c.findtext("mnemonic") for c in sch.findall("col")] if sch is not None else []
    ids, out = {}, []
    for row in root.findall(".//row"):
        vals = []
        for ch in row:
            t = ch.text
            ref = ch.get("ref")
            if t is None and ref:
                t = ids.get(ref)
            elif t is not None and ch.get("id"):
                ids[ch.get("id")] = t
            vals.append(t)
        out.append(dict(zip(cols, vals)))
    return cols, out


def pct(vals, p):
    v = sorted(vals)
    if not v:
        return None
    idx = min(len(v) - 1, max(0, int(round(p / 100 * (len(v) - 1)))))
    return v[idx]


def stats(vals):
    v = sorted(vals)
    if not v:
        return {"n": 0}
    return {"n": len(v), "p50": round(pct(v, 50), 2), "p95": round(pct(v, 95), 2),
            "p99": round(pct(v, 99), 2), "max": round(v[-1], 2)}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--hitches")
    ap.add_argument("--updates", required=True)
    ap.add_argument("--frames")
    ap.add_argument("--window", type=float, default=9.0)
    ap.add_argument("--process", default="")
    ap.add_argument("--label", default="scroll")
    a = ap.parse_args()

    _, hitches = parse_table(a.hitches)
    _, updates = parse_table(a.updates)
    _, frames = parse_table(a.frames)

    def collect(rows, require_process):
        out, over = [], 0
        for r in rows:
            try:
                d = int(r.get("duration") or 0) / 1e6
            except ValueError:
                continue
            proc = (r.get("process") or "")
            if require_process and a.process and a.process not in proc:
                continue
            out.append(d)
            if d >= 100:
                over += 1
        return out, over

    hd, h100 = collect(hitches, True)
    fallback = False
    if not hd and hitches:   # process 列是嵌套元素（text=None）时退化为全表；attach 只采目标进程
        hd, h100 = collect(hitches, False)
        fallback = True

    cu, colors, bad_ms = [], collections.Counter(), 0.0
    for r in updates:
        c = r.get("frame-color") or "?"
        colors[c] += 1
        try:
            ms = int(r.get("duration") or 0) / 1e6
        except ValueError:
            continue
        cu.append(ms)
        if c in ("Brown", "Red"):
            bad_ms += max(0.0, ms - 8.33)

    cd = stats(cu)
    bad = colors.get("Brown", 0) + colors.get("Red", 0)
    ratio = bad / max(1, len(cu))
    out = {
        "label": a.label,
        "hitches_process_filter_fallback": fallback,
        "window_s": a.window,
        "hitch": {**stats(hd), "over_100": h100, "sum_ms": round(sum(hd), 1)},
        "commit": {**cd, "colors": dict(colors), "bad": bad,
                   "bad_ratio": round(ratio, 3), "commit_htr_ms_per_s": round(bad_ms / a.window, 2)},
    }
    if frames:
        fd = []
        for r in frames:
            try:
                fd.append(int(r.get("duration") or 0) / 1e6)
            except ValueError:
                pass
        out["frames"] = stats(fd)
    print(json.dumps(out, ensure_ascii=False))
    print("| %s | %d | %s | %s | %s | %s | %d (%.0f%%) | %.1f | %d | %d |" % (
        a.label, cd.get("n", 0), cd.get("p50", "—"), cd.get("p95", "—"), cd.get("p99", "—"),
        cd.get("max", "—"), bad, 100 * ratio, out["commit"]["commit_htr_ms_per_s"],
        out["hitch"].get("n", 0), h100))


if __name__ == "__main__":
    main()
