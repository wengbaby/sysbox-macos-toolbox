#!/usr/bin/python3
"""v0.8 I.1 活动监视器同秒对照（QA 工具，只读）。

采集方式（后台）：
  1. SysBox：`axv8 <pid> dump 16` 的总览页文本（用户实际看到的数字）。
  2. 活动监视器：`open -g -a "Activity Monitor"`（后台打开，不抢焦点）→
     `axv8 <am_pid> dump 14` → 本工具解析其「应用程序内存 / 联动内存 / 已压缩」三项。
  3. 可选 vm_stat：作为独立真值（活动监视器同公式）。

判据（acceptance I.1）：主值与三项误差均 ≤ 0.2 GB（GiB）。

用法：
  amcmp.py --app-ax data/ax-overview.txt --am-ax data/ax-am.txt \
           [--vm data/vmstat.txt] [--out data/memory-am-compare.md] [--tol 0.2] [--tag idle]

退出码：0=PASS；1=FAIL；2=缺项（未验证，不得当 PASS）。
"""
import argparse
import re
import sys

GIB = 1024.0 ** 3
UNITS = {"B": 1, "KB": 1024, "MB": 1024 ** 2, "GB": 1024 ** 3, "TB": 1024 ** 4}

APP_PATTERNS = {
    # v0.8 OverviewView 副行无冒号（"App 内存 20.0 GB · …"），紧凑降级为 "App 20.0 · …"。
    "app": (r"App 内存[：:]?\s*([\d.]+)\s*GB", r"App\s*([\d.]+)\s*(?:·|GB)"),
    "wired": (r"联动内存[：:]?\s*([\d.]+)\s*GB", r"联动\s*([\d.]+)"),
    "compressed": (r"被压缩[：:]?\s*([\d.]+)\s*GB", r"压缩\s*([\d.]+)"),
}
AM_LABELS = {
    "app": ("App内存", "App 内存", "应用程序内存", "App Memory"),
    "wired": ("联动内存", "Wired Memory"),
    "compressed": ("被压缩", "压缩内存", "Compressed"),
    "used": ("已使用内存", "Memory Used"),
}


def read(path):
    return open(path, encoding="utf-8", errors="replace").read()


def app_numbers(text):
    out = {}
    for key, pats in APP_PATTERNS.items():
        for pat in pats:
            m = re.search(pat, text)
            if m:
                out[key] = float(m.group(1)) * GIB
                break
    m = re.search(r"已使用\s*([\d.]+)\s*GB[，,]\s*共\s*([\d.]+)\s*GB", text)
    if not m:
        m = re.search(r"(\d+(?:\.\d+)?)\s*/\s*(\d+(?:\.\d+)?)\s*GB", text)
    if m:
        out["used"] = float(m.group(1)) * GIB
        out["total"] = float(m.group(2)) * GIB
    return out


NODE = re.compile(r"value=«([^»]*)».*?\[(-?\d+),(-?\d+) (\d+)x(\d+)\]")


def am_numbers(text):
    """活动监视器 dump：标签与数值是同一行两个 AXStaticText，按 y 对齐 + x 相邻取值。"""
    nodes = [(m.group(1), int(m.group(2)), int(m.group(3))) for m in NODE.finditer(text)]
    out = {}
    for key, labels in AM_LABELS.items():
        for label in labels:
            for i, (val, x, y) in enumerate(nodes):
                if label not in val:
                    continue
                best = None
                for v, vx, vy in nodes:
                    if abs(vy - y) <= 10 and vx > x and re.fullmatch(r"[\d.]+\s*(B|KB|MB|GB|TB|字节)", v.strip()):
                        if best is None or vx < best[1]:
                            best = (v, vx)
                if best:
                    m = re.match(r"([\d.]+)\s*(B|KB|MB|GB|TB|字节)", best[0].strip())
                    if m:
                        unit = m.group(2).upper()
                        factor = 1 if unit == "字节" else UNITS[unit]
                        out[key] = float(m.group(1)) * factor
                    break
            if key in out:
                break
    if all(k in out for k in ("app", "wired", "compressed")):
        out["sum"] = out["app"] + out["wired"] + out["compressed"]
    return out


def vm_numbers(path):
    txt = read(path)
    m = re.search(r"page size of (\d+) bytes", txt)
    if not m:
        return {}
    ps = int(m.group(1))

    def pages(label):
        mm = re.search(r"^%s:\s+([\d,]+)" % re.escape(label), txt, re.MULTILINE)
        return int(mm.group(1).replace(",", "")) if mm else None

    a, p, w, c = (pages("Anonymous pages"), pages("Pages purgeable"),
                  pages("Pages wired down"), pages("Pages occupied by compressor"))
    if None in (a, p, w, c):
        return {}
    app = max(0, a - p) * ps
    return {"app": app, "wired": w * ps, "compressed": c * ps,
            "used": app + w * ps + c * ps, "page_size": ps}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--app-ax", required=True)
    ap.add_argument("--am-ax", required=True)
    ap.add_argument("--vm")
    ap.add_argument("--out")
    ap.add_argument("--tol", type=float, default=0.2)
    ap.add_argument("--tag", default="run")
    a = ap.parse_args()

    app = app_numbers(read(a.app_ax))
    am = am_numbers(read(a.am_ax))
    vm = vm_numbers(a.vm) if a.vm else {}

    rows = [
        ("已使用（主值）", app.get("used"), am.get("sum"), vm.get("used")),
        ("App 内存", app.get("app"), am.get("app"), vm.get("app")),
        ("联动内存（Wired）", app.get("wired"), am.get("wired"), vm.get("wired")),
        ("被压缩（Compressed）", app.get("compressed"), am.get("compressed"), vm.get("compressed")),
    ]

    lines = [f"## 同秒对照 · {a.tag}", "",
             "- 方法：SysBox 总览 AX 文本 vs 活动监视器（后台 `open -g`）AX 文本"
             + ("；vm_stat 同公式作第三参照" if vm else ""),
             "- 单位：GiB（界面标 GB）", "",
             "| 项目 | SysBox (GB) | 活动监视器 (GB) | Δ (GB) | vm_stat (GB) | 判定 |",
             "| --- | ---: | ---: | ---: | ---: | --- |"]

    missing, fails = [], []
    for name, s, m, v in rows:
        sv = "—" if s is None else f"{s / GIB:.1f}"
        mv = "—" if m is None else f"{m / GIB:.2f}"
        vv = "—" if v is None else f"{v / GIB:.2f}"
        if s is None or m is None:
            missing.append(name)
            lines.append(f"| {name} | {sv} | {mv} | — | {vv} | 缺项 |")
            continue
        d = abs(s - m) / GIB
        ok = d <= a.tol
        if not ok:
            fails.append(name)
        lines.append(f"| {name} | {sv} | {mv} | {d:.2f} | {vv} | {'PASS' if ok else '**FAIL**'} |")

    lines.append("")
    if "used" in am:
        lines.append(f"- 活动监视器「已使用内存」标签值：{am['used'] / GIB:.2f} GB；"
                     f"其三项之和 {am.get('sum', 0) / GIB:.2f} GB（差值 {abs(am['used'] - am.get('sum', 0)) / GIB:.2f} GB，"
                     "左摘要与右图例刷新时刻不同步；主值按 PRD 公式取三项之和对比）")
        lines.append("")
    if missing:
        lines.append(f"结论：**未验证** —— 缺 {', '.join(missing)}（活动监视器未在「内存」标签或文案不匹配）")
        rc = 2
    elif fails:
        lines.append(f"结论：**FAIL** —— {len(fails)} 项超 ±{a.tol} GB")
        rc = 1
    else:
        lines.append(f"结论：**PASS** —— 四项均 ≤ {a.tol} GB")
        rc = 0

    text = "\n".join(lines)
    print(text)
    if a.out:
        with open(a.out, "a", encoding="utf-8") as fh:
            fh.write(text + "\n\n")
        print(f"\n→ 追加 {a.out}")
    return rc


if __name__ == "__main__":
    sys.exit(main())
