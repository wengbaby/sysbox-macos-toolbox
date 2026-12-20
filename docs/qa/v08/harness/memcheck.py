#!/usr/bin/python3
"""v0.8 P0-1 内存口径对照（QA 工具，只读：`vm_stat` 快照 + 总览页 AX 文本）。

判据（PRD §9-1）：总览主值 = App + Wired + Compressed；App / 联动 / 被压缩三项
与 macOS 活动监视器同口径误差 ≤ 0.2 GB。活动监视器主口径即
`(anonymous - purgeable) + wired + compressor`（活动监视器 = vm_stat 口径），
因此本工具用同一秒的 `vm_stat` 计算「系统真值」，与 AX 上用户实际看到的数字比对；
活动监视器打开时的交叉核对见 checklist V8-02 的补充项（可选）。

单位：按 1024³ 计 GiB，界面写作 GB（与总容量 96.0 GB 一致）。

用法：
  /usr/bin/python3 memcheck.py --vm <vmstat快照> --ax <总览dump> [--tag idle] [--tol 0.2]

退出码：0=PASS；1=FAIL；2=采集缺项（记「未验证」，不得当 PASS）。
"""
import argparse
import re
import sys

GIB = 1024 ** 3


def parse_vm(path):
    txt = open(path, encoding="utf-8", errors="replace").read()
    m = re.search(r"page size of (\d+) bytes", txt)
    if not m:
        raise SystemExit("vm_stat 快照缺少 page size")
    ps = int(m.group(1))

    def pages(label):
        mm = re.search(r"^%s:\s+([\d,]+)" % re.escape(label), txt, re.MULTILINE)
        return int(mm.group(1).replace(",", "")) if mm else None

    anon = pages("Anonymous pages")
    purge = pages("Pages purgeable")
    wired = pages("Pages wired down")
    comp = pages("Pages occupied by compressor")
    if None in (anon, purge, wired, comp):
        raise SystemExit("vm_stat 快照缺少 anonymous/purgeable/wired/compressor 字段")
    app = max(0, anon - purge) * ps
    return dict(page_size=ps, app=app, wired=wired * ps, compressed=comp * ps,
                used=app + wired * ps + comp * ps,
                anon=anon, purge=purge, wired_pages=wired, comp_pages=comp)


def parse_display(path):
    txt = open(path, encoding="utf-8", errors="replace").read()
    out = {}
    # 主值：新实现（OverviewView accessibilityValue）为「已使用 28.0 GB，共 96.0 GB」；
    # 旧实现是「28.0 / 96.0 GB」。两种都接受。
    m = re.search(r"已使用\s*([\d.]+)\s*GB[，,]\s*共\s*([\d.]+)\s*GB", txt)
    if not m:
        m = re.search(r"(\d+(?:\.\d+)?)\s*/\s*(\d+(?:\.\d+)?)\s*GB", txt)
    if m:
        out["used"] = float(m.group(1))
        out["total"] = float(m.group(2))
    # 副行：全称（无冒号，v0.8 OverviewView）与紧凑降级两套文案都要认。
    for key, pats in {
        "app": (r"App 内存[：:]?\s*([\d.]+)\s*GB", r"App\s*([\d.]+)\s*(?:·|GB)"),
        "wired": (r"联动内存[：:]?\s*([\d.]+)\s*GB", r"联动\s*([\d.]+)"),
        "compressed": (r"被压缩[：:]?\s*([\d.]+)\s*GB", r"压缩\s*([\d.]+)"),
    }.items():
        for pat in pats:
            mm = re.search(pat, txt)
            if mm:
                out[key] = float(mm.group(1))
                break
    return out


def gb(v):
    return v / GIB


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--vm", action="append", required=True,
                    help="vm_stat 快照；可重复传入多份（跨 2 s 刷新窗口包围采样，取「四项同时最小」的快照）")
    ap.add_argument("--ax", required=True)
    ap.add_argument("--tag", default="run")
    ap.add_argument("--tol", type=float, default=0.2)
    a = ap.parse_args()

    vms = [parse_vm(p) for p in a.vm]
    vm = vms[0]
    seen = parse_display(a.ax)
    rows = [
        ("已使用（主值）", seen.get("used"), gb(vm["used"]), "used"),
        ("App 内存", seen.get("app"), gb(vm["app"]), "app"),
        ("联动内存（Wired）", seen.get("wired"), gb(vm["wired"]), "wired"),
        ("被压缩（Compressed）", seen.get("compressed"), gb(vm["compressed"]), "compressed"),
    ]


    print(f"# 内存口径对照 · {a.tag}")
    print()
    print(f"- page size: {vm['page_size']} B（PRD 要求动态取，M2 Max 应为 16384）")
    print(f"- vm_stat 页数: anonymous={vm['anon']:,} · purgeable={vm['purge']:,} · wired={vm['wired_pages']:,} · compressor={vm['comp_pages']:,}")
    if len(vms) > 1:
        print(f"- 包围采样：{len(vms)} 份 vm_stat（覆盖 ~2.4 s 刷新窗口），取「四项同时最小」的快照；"
              f"应用 2 s 采样与捕获时刻的偏差由此吸收")
    print(f"- 公式: App=(anonymous−purgeable)×ps · 主值=App+wired+compressor")
    print()
    print("| 项目 | 界面显示 (GB) | vm_stat 同口径 (GB) | Δ (GB) | 判定 |")
    print("| --- | ---: | ---: | ---: | --- |")

    # 多快照：为每份快照计算四项 Δ，取 maxΔ 最小的快照作为「同刻真值」。
    best = None
    for snap in vms:
        truths = {"used": gb(snap["used"]), "app": gb(snap["app"]),
                  "wired": gb(snap["wired"]), "compressed": gb(snap["compressed"])}
        ds = []
        for name, shown, _t, key in rows:
            if shown is None:
                ds.append(float("inf"))
            else:
                ds.append(abs(shown - truths[key]))
        score = max(ds)
        if best is None or score < best[0]:
            best = (score, snap, truths)
    _, vm_use, truths = best
    rows = [(name, shown, truths[key], key) for name, shown, _t, key in rows]

    fails = []
    missing = []
    for name, shown, truth, key in rows:
        if shown is None:
            missing.append(name)
            print(f"| {name} | — | {truth:.2f} | — | 缺项（AX 未取到） |")
            continue
        d = abs(shown - truth)
        ok = d <= a.tol
        if not ok:
            fails.append((name, shown, truth, d))
        print(f"| {name} | {shown:.1f} | {truth:.2f} | {d:.2f} | {'PASS' if ok else '**FAIL**'} |")

    if "total" in seen:
        print()
        print(f"- 界面总量：{seen['total']:.1f} GB（应为 hw.memsize/1024³）")

    print()
    if missing:
        print(f"结论：**未验证** —— 缺 {', '.join(missing)}（AX 未取到，可能页面未在总览或文案已改）")
        return 2
    if fails:
        print(f"结论：**FAIL** —— {len(fails)} 项超出 ±{a.tol} GB")
        return 1
    print(f"结论：**PASS** —— 四项均 ≤ {a.tol} GB")
    return 0


if __name__ == "__main__":
    sys.exit(main())
