#!/usr/bin/env python3
"""AX 结构归一化（用于拆分前后对比）：
- 只比较「窗口 + 页面 chrome/头部/工具栏」：遇到首个 AXRow/AXCell（动态列表行）即停止；
- 丢弃多行属性的续行（动态内容）；
- 归一化坐标、版本号、value/help、desc 内数字，并丢弃含「，PID」的动态行。
说明：列表行内容随采样/滚动变化，不属于结构回归判据（像素与交互另证）。
"""
import re
import sys

PATH = sys.argv[1]
lines = open(PATH, encoding="utf-8", errors="replace").read().splitlines()
out = []
for ln in lines:
    m = re.match(r"^\s*(AX\w+)", ln)
    if not m:
        s = re.sub(r"== window \d+ == .*? (\d+x\d+) title=", r"== window == <pos> \1 title=", ln.strip())
        if s.startswith("== window"):
            out.append(re.sub(r"\d+", "<n>", s))
        continue  # 续行/动态内容丢弃
    role = m.group(1)
    if role in ("AXRow", "AXCell"):
        break  # 进入动态列表区，停止
    if role in ("AXBusyIndicator", "AXProgressIndicator"):
        continue  # 采样/加载瞬时指示器
    s = ln
    s = re.sub(r"\[[-0-9., x]+\]", "[frame]", s)
    s = re.sub(r"v\d+\.\d+\.\d+", "<ver>", s)
    s = re.sub(r"value=«[^»]*»", "value=«*»", s)
    s = re.sub(r"help=«[^»]*»", "help=«*»", s)
    s = re.sub(r"desc=«([^»]*)»", lambda mm: "desc=«" + re.sub(r"\d+", "<n>", mm.group(1)) + "»", s)
    if "，PID " in s:
        continue  # 动态进程/条目行
    if role == "AXStaticText" and 'value=«*»' in s and 'help=«*»' in s:
        continue  # 纯动态状态文案（采样中/进度）
    s = re.sub(r"\s+", " ", s).strip()
    if s:
        out.append(s)
print("\n".join(out))
