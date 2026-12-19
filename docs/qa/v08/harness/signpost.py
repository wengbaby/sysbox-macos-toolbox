#!/usr/bin/python3
"""v0.8 翻页时延解析（QA 工具，只读）：从 `log show --signpost` 文本提取 PageChange 区间。

口径（acceptance §6.4）：`os_signpost` 打点 事件 → 首帧完成，优先于录屏逐帧；
本工具只解析已有的原始日志，不改口径。子系统 `com.sysbox.sysbox`，事件名 `PageChange`
（`SBPagerSignpost.pageChangeBegin/End`，见 Sources/MacToolboxApp/Components/SBPagination.swift）。

用法：
  /usr/bin/python3 signpost.py <raw-log.txt> [--out data/pagination-displayall.md] [--label 标签]

输出：区间数、P50/P95/P99/max（ms）、≥100 ms 次数；若无法配对则明示 UNVERIFIED。
退出：0=有样本；1=有样本但超门禁；2=无样本/无法配对。
"""
import argparse
import re
import sys

TS = re.compile(r"^(\d{4}-\d\d-\d\d \d\d:\d\d:\d\d\.\d+)(?:[+-]\d{4})?")
TYPE = re.compile(r"type\s*[:=]\s*(Begin|End)", re.IGNORECASE)
SID = re.compile(r"signpost(?:ID|_id)\s*[:=]\s*(\d+)", re.IGNORECASE)


def parse_ts(s):
    # 只比较同一次采集，日期无关；转成「当天秒数」
    hh, mm, ss = s.split(" ")[1].split(":")
    return int(hh) * 3600 + int(mm) * 60 + float(ss)


def percentiles(vals, ps):
    s = sorted(vals)
    out = []
    for p in ps:
        if not s:
            out.append(float("nan"))
            continue
        idx = min(len(s) - 1, max(0, int(round((p / 100.0) * (len(s) - 1)))))
        out.append(s[idx])
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("raw")
    ap.add_argument("--out")
    ap.add_argument("--label", default="PageChange")
    ap.add_argument("--gate-ms", type=float, default=10.0)
    ap.add_argument("--stall-ms", type=float, default=100.0)
    a = ap.parse_args()

    pending = {}
    seq_pending = None
    spans = []
    lines = 0
    for ln in open(a.raw, encoding="utf-8", errors="replace"):
        if "PageChange" not in ln:
            continue
        lines += 1
        tm = TS.match(ln)
        if not tm:
            continue
        t = parse_ts(tm.group(1))
        km = TYPE.search(ln)
        if not km:
            continue
        if km.group(1).lower() == "begin":
            sid = SID.search(ln)
            if sid:
                pending[sid.group(1)] = t
            else:
                seq_pending = t
        else:
            sid = SID.search(ln)
            start = pending.pop(sid.group(1), None) if sid else None
            if start is None:
                start = seq_pending
                seq_pending = None
            if start is not None:
                spans.append((t - start) * 1000.0)

    print(f"# {a.label} 时延（os_signpost 区间）")
    print(f"- 原始行命中：{lines}；成功配对区间：{len(spans)}")
    if not spans:
        print("- 结论：**未验证** —— 无 begin/end 配对（应用未运行、采样窗口无翻页或日志格式变化）")
        return 2

    p50, p95, p99 = percentiles(spans, [50, 95, 99])
    stalls = sum(1 for v in spans if v >= a.stall_ms)
    print(f"- P50={p50:.2f} ms · P95={p95:.2f} ms · P99={p99:.2f} ms · max={max(spans):.2f} ms")
    print(f"- ≥{a.stall_ms:.0f} ms 次数：{stalls}")
    verdict = "PASS" if p95 <= a.gate_ms and stalls == 0 else "FAIL"
    print(f"- 判定（P95 ≤ {a.gate_ms:.0f} ms 且无 ≥{a.stall_ms:.0f} ms）：**{verdict}**")
    print(f"- 样本：{', '.join(f'{v:.2f}' for v in spans[:20])}{' …' if len(spans) > 20 else ''}")

    if a.out:
        with open(a.out, "a", encoding="utf-8") as fh:
            fh.write(f"- PageChange：n={len(spans)} P50={p50:.2f}ms P95={p95:.2f}ms P99={p99:.2f}ms "
                     f"max={max(spans):.2f}ms ≥100ms={stalls} → {verdict}\n")
        print(f"→ 追加 {a.out}")
    return 0 if verdict == "PASS" else 1


if __name__ == "__main__":
    sys.exit(main())
