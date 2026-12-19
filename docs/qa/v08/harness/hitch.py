#!/usr/bin/python3
"""v0.8 帧/hitch 解析（QA 工具，只读）：解析 `xctrace export` 的 Hitches 表。

口径（acceptance §6.4 + docs/2026-12-20-sysbox-v08-performance.md §2.3）：
  Hitch      = hitches 表中 process = MacToolboxApp 的一行
  HTR        = Σ hitch duration / 窗口秒数 [ms/s]，门禁 ≤ 5（目标 < 2）
  卡死       = 单次 hitch ≥ 100 ms 的计数，门禁 = 0
  帧 P95     = hitches-frame-lifetimes 的 duration 分位（显示器级，仅参考，不作门禁）
  门禁判定一律用本进程 hitches。

导出格式（Xcode 26，实测）：
  <node><schema><col><mnemonic>duration</mnemonic>…</col>…</schema>
    <row><start-time>ns</start-time><duration fmt="116.67 ms">116666666</duration>
         <process><pid fmt="4290">4290</pid>…</process>…</row>
    <row><duration>8333333</duration><process ref="3"/>…</row>
  跨行复用用 `ref="id"`，本工具先建 id→元素表再解析。

用法：
  hitch.py <hitches.xml> [--frames <frame-lifetimes.xml>] [--window-sec 9] [--out data/hitch.md]
           [--label 进程] [--process MacToolboxApp]

退出码：0=有样本；2=无法解析（保留 trace 人工查看）。
"""
import argparse
import re
import sys
import xml.etree.ElementTree as ET

NS = re.compile(r"\{.*\}")


def tag(el):
    return NS.sub("", el.tag)


def num(text):
    if text is None:
        return None
    try:
        return float(str(text).strip())
    except ValueError:
        return None


def collect_ids(root):
    ids = {}
    for el in root.iter():
        i = el.get("id")
        if i:
            ids[i] = el
    return ids


def resolve(el):
    """ref 元素解析到目标（可能多级）。"""
    seen = set()
    cur = el
    while cur is not None and cur.get("ref") and cur.get("ref") not in seen:
        seen.add(cur.get("ref"))
        cur = IDS.get(cur.get("ref"))
    return cur


def text_of(el):
    if el is None:
        return None
    return "".join(el.itertext()).strip()


def find_child(row, name):
    for ch in row:
        if tag(ch) == name:
            return ch
    return None


def percentiles(vals, ps):
    s = sorted(vals)
    if not s:
        return [float("nan") for _ in ps]
    out = []
    for p in ps:
        idx = min(len(s) - 1, max(0, int(round((p / 100.0) * (len(s) - 1)))))
        out.append(s[idx])
    return out


def parse_hitches(path, process_name):
    global IDS
    root = ET.parse(path).getroot()
    IDS = collect_ids(root)
    rows = [el for el in root.iter() if tag(el) == "row"]
    hitches = []
    for row in rows:
        d = find_child(row, "duration")
        ns = num(d.text if d is not None else None)
        if ns is None:
            continue
        fmt = (d.get("fmt") or "").lower() if d is not None else ""
        # 文本值实测为 ns（116666666 → 116.67 ms）；若 fmt 已是 ms 且数值很小，按 ms 处理。
        ms = ns if ("ms" in fmt and ns < 10000) else ns / 1e6
        proc = resolve(find_child(row, "process"))
        pname = ""
        pid = ""
        if proc is not None:
            pname = (proc.get("fmt") or "").split(" (")[0]
            pid_el = find_child(proc, "pid")
            if pid_el is not None:
                pid = (pid_el.get("fmt") or text_of(pid_el) or "").strip()
            if not pname:
                pname = text_of(proc) or ""
        start = num((find_child(row, "start-time").text if find_child(row, "start-time") is not None else None))
        hitches.append(dict(ms=ms, process=pname, pid=pid, start_ns=start))
    if process_name:
        mine = [h for h in hitches if process_name in h["process"]]
    else:
        mine = hitches
    return hitches, mine


def parse_frames(path):
    root = ET.parse(path).getroot()
    IDS = collect_ids(root)
    vals = []
    for row in [el for el in root.iter() if tag(el) == "row"]:
        d = find_child(row, "duration")
        ns = num(d.text if d is not None else None)
        if ns is None:
            continue
        fmt = (d.get("fmt") or "").lower()
        ms = ns if ("ms" in fmt and ns < 10000) else ns / 1e6
        vals.append(ms)
    return vals


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("xml")
    ap.add_argument("--frames")
    ap.add_argument("--window-sec", type=float)
    ap.add_argument("--out")
    ap.add_argument("--label", default="page")
    ap.add_argument("--process", default="MacToolboxApp")
    ap.add_argument("--gate-htr", type=float, default=5.0)
    ap.add_argument("--stall-ms", type=float, default=100.0)
    a = ap.parse_args()

    try:
        allh, mine = parse_hitches(a.xml, a.process)
    except ET.ParseError as e:
        print(f"无法解析 XML：{e}")
        return 2

    if not mine:
        print(f"# {a.label} · Hitches")
        print(f"- 表内 hitch={len(allh)}，进程「{a.process}」=0（应用空闲或表为空）")
        print("- 判定：**未验证/需复测**（0 样本不能证明达标）")
        if a.out:
            with open(a.out, "a", encoding="utf-8") as fh:
                fh.write(f"| {a.label} | 0 | — | — | — | — | — | — | 未验证（0 样本） |\n")
        return 0

    window = a.window_sec
    if not window:
        starts = [h["start_ns"] for h in mine if h["start_ns"] is not None]
        window = max((max(starts) + max(h["ms"] for h in mine) * 1e6) / 1e9, 1.0) if starts else 1.0

    durations = [h["ms"] for h in mine]
    p50, p95, p99 = percentiles(durations, [50, 95, 99])
    stalls = sum(1 for v in durations if v >= a.stall_ms)
    htr = sum(durations) / window
    frames = parse_frames(a.frames) if a.frames else []
    fp50, fp95, fp99 = percentiles(frames, [50, 95, 99]) if frames else (float("nan"),) * 3

    ok = htr <= a.gate_htr and stalls == 0
    print(f"# {a.label} · Hitches（{a.process}）")
    print(f"- 窗口 {window:.1f}s；本进程 hitch={len(mine)}（表内共 {len(allh)}）")
    print(f"- HTR={htr:.1f} ms/s（门禁 ≤{a.gate_htr:.0f}）")
    print(f"- hitch P50={p50:.2f} · P95={p95:.2f} · P99={p99:.2f} · max={max(durations):.2f} ms")
    print(f"- 单次 ≥{a.stall_ms:.0f} ms：{stalls}（门禁 0）")
    if frames:
        print(f"- 帧寿命（显示器级，参考）：P50={fp50:.1f} · P95={fp95:.1f} · P99={fp99:.1f} ms")
    print(f"- 判定：**{'PASS' if ok else 'FAIL'}**")

    if a.out:
        with open(a.out, "a", encoding="utf-8") as fh:
            fh.write(f"| {a.label} | {len(mine)} | {p50:.2f} | {p95:.2f} | {p99:.2f} | {max(durations):.2f} | "
                     f"{stalls} | {htr:.1f} | {'PASS' if ok else 'FAIL'} |\n")
        print(f"→ 追加 {a.out}")
    return 0


IDS = {}
if __name__ == "__main__":
    sys.exit(main())
