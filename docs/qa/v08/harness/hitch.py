#!/usr/bin/python3
"""v0.8 帧/hitch 解析（QA 工具，只读）：解析 `xctrace export` 的 Animation Hitches XML。

口径（acceptance §6.4）：Animation Hitches + SwiftUI 模板；每页 3 次取中位；
本工具只做统计，不改测量方法。P95 ≤ 10 ms、单次 ≥100 ms 次数 = 0、HTR ≤ 5 ms/s（目标 <2）。

xctrace 导出的表结构随 Xcode 版本变化，本工具做**宽容解析**：
  1) 优先取元素/属性名含 `hitch-duration` 或 `duration` 的字段；
  2) 数值单位：>1e6 视为 ns；>1e4 视为 µs；否则视为 ms（在输出里明示该假设）；
  3) 若无 duration 字段，回退统计含 `hitch` 的行的 `start` 间隔并明示「近似」。

用法：
  /usr/bin/python3 hitch.py <exported.xml> [--duration-sec 18] [--out data/hitch.md] [--label 进程]

退出码：0=有可解析样本；2=无法解析（保留 trace，人工查看）。
"""
import argparse
import re
import sys
import xml.etree.ElementTree as ET

NUM_UNIT = re.compile(r"([\d.]+)\s*(ns|µs|us|ms|s)\b", re.IGNORECASE)


def local(tag):
    return tag.split("}")[-1].lower()


def to_ms(raw):
    if raw is None:
        return None, None
    s = str(raw).strip()
    m = NUM_UNIT.fullmatch(s)
    if m:
        v = float(m.group(1))
        u = m.group(2).lower()
        factor = {"ns": 1e-6, "µs": 1e-3, "us": 1e-3, "ms": 1.0, "s": 1000.0}[u]
        return v * factor, f"{u}"
    try:
        v = float(s)
    except ValueError:
        return None, None
    if abs(v) > 1e6:
        return v / 1e6, "ns(assumed)"
    if abs(v) > 1e4:
        return v / 1e3, "us(assumed)"
    return v, "ms(assumed)"


def percentiles(vals, ps):
    s = sorted(vals)
    out = []
    for p in ps:
        idx = min(len(s) - 1, max(0, int(round((p / 100.0) * (len(s) - 1)))))
        out.append(s[idx])
    return out


def walk(el, path=""):
    for ch in el:
        yield path + "/" + local(ch.tag), ch
        yield from walk(ch, path + "/" + local(ch.tag))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("xml")
    ap.add_argument("--duration-sec", type=float)
    ap.add_argument("--out")
    ap.add_argument("--label", default="page")
    ap.add_argument("--gate-ms", type=float, default=10.0)
    ap.add_argument("--stall-ms", type=float, default=100.0)
    a = ap.parse_args()

    try:
        tree = ET.parse(a.xml)
    except ET.ParseError as e:
        print(f"无法解析 XML：{e}")
        return 2
    root = tree.getroot()

    durations = []
    units = set()
    for path, el in walk(root):
        for k, v in el.attrib.items():
            if "duration" in k.lower() or "hitch" in k.lower():
                ms, unit = to_ms(v)
                if ms is not None:
                    durations.append(ms)
                    units.add(unit)
        if "duration" in local(el.tag) and el.text:
            ms, unit = to_ms(el.text)
            if ms is not None:
                durations.append(ms)
                units.add(unit)

    print(f"# {a.label} · Animation Hitches")
    print(f"- 来源：{a.xml}")
    if not durations:
        print("- 未找到 duration 字段：表结构可能不同。请用 `xctrace export --toc` 查看 hitch 表 schema，")
        print("  以 `--xpath` 重导（见 harness/perf4.sh 的候选 xpath 列表）。")
        print("- 结论：**未验证**（保留 trace 供人工查看）")
        if a.out:
            with open(a.out, "a", encoding="utf-8") as fh:
                fh.write(f"- {a.label}：hitch 表无法解析 → 未验证\n")
        return 2

    p50, p95, p99 = percentiles(durations, [50, 95, 99])
    stalls = sum(1 for v in durations if v >= a.stall_ms)
    htr = None
    if a.duration_sec and a.duration_sec > 0:
        htr = sum(durations) / a.duration_sec
    print(f"- 单位假设：{', '.join(sorted(units)) or '-'}")
    print(f"- hitches={len(durations)} P50={p50:.2f}ms P95={p95:.2f}ms P99={p99:.2f}ms max={max(durations):.2f}ms")
    print(f"- ≥{a.stall_ms:.0f}ms 次数：{stalls}")
    if htr is not None:
        print(f"- HTR={htr:.2f} ms/s（预算 ≤5；目标 <2）")
    ok = p95 <= a.gate_ms and stalls == 0 and (htr is None or htr <= 5.0)
    print(f"- 判定：**{'PASS' if ok else 'FAIL'}**")

    if a.out:
        with open(a.out, "a", encoding="utf-8") as fh:
            fh.write(f"| {a.label} | {len(durations)} | {p50:.2f} | {p95:.2f} | {p99:.2f} | "
                     f"{max(durations):.2f} | {stalls} | {('%.2f' % htr) if htr is not None else '—'} | "
                     f"{'PASS' if ok else 'FAIL'} |\n")
        print(f"→ 追加 {a.out}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
