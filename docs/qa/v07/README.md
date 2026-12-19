# QA v0.7 证据包（t5）

> 状态：**准备就绪，待执行**。实现（t2/t3）未落地前不跑门禁、不出报告（2026-12-19 领队指示）。
>
> **后台模式（用户 2026-12-20 约束）**：全部验证/截图只走 AX API + `screencapture -l`，
> 不 raise / 不 set frontmost / 不 osascript 激活 / 不 CGEvent 移动鼠标键盘 / 不用 cliclick。
> 启动一律 `open -g`；窗口尺寸用 `axv7 frame`、滚动用 `axscroll`（AXScrollDownByPage）、
> 输入用 `settext`（AXValue）、点击用 `press`（AXPress）。快捷键本体与真实拖拽记「未验证（后台不可触发）」。
> 每张截图必须过 `shotcheck.py`（空白/黑图 → 该判据记未验证，禁止前台补拍）。
> 本目录只放 v0.7 取证产物；判据见 [checklist.md](checklist.md)，来源 [acceptance](../../2026-12-19-sysbox-v07-acceptance.md)。

## 目录

```
docs/qa/v07/
  checklist.md          判据清单（R1–R8 可执行形式，含执行顺序）
  README.md             本文件：工具与命名规范
  harness/
    gate.sh             门禁：干净构建 → 测试 → .app → 签名 → DMG → logs/*
    shots.sh            真实窗口截图（默认 1440×900；按 <tag>-<W>x<H>.png 命名）
    plate.sh            截图铭牌（版本/构建时间/尺寸/侧栏态/倍率/sha256）
    dump-pages.sh       8 页逐页 press + dump + 截图
    axv7/main.swift     AX 工具（后台）：dump/press/frame/getframe/count/windows/settext/
                        rects（矩形表）/timedpress（点按耗时）/axscroll（AXScrollByPage）/
                        attrs（只读属性名，查 AXFullScreen 能力）/move（AX 位置）/countmatch（子串计数）
                        —— v0.6 的 raise/type/key/click/scroll(CGEvent) 已删除
    accuracy/main.swift CPU/内存/传感器 10 点对照（1s 段口径，作废保留）
    accuracy10s/main.swift    CPU 10s 对齐平均复核（最终判定口径：应用 5×2s vs top 后 10 点）
    geoms.py            几何复核：cards（四卡宽高）| bottoms（同列底边）| header（8 页页头坐标 + 内容宽/卡片区/预期列数）
    headerline.py       页头整行横线像素判定（沿用 v0.6）
    titlehi.py          标题带「第二底色/高亮」像素判定
    cardpix.py          卡片底边像素兜底（AX 拿不到卡片框时）
    icons.py            图标位「空白/白块」硬缺陷 + REVIEW 提示（存在性需目视）
    timed.sh            交互耗时：AXPress → AX 可见状态变化（上界，含轮询开销）
    shotcheck.py        截图有效性（空白/黑图 → 记未验证，禁止前台补拍）
  logs/    build-clean.log test.log build-app.log codesign.log dmg.log gate-summary.txt
  data/    accuracy-cpu.md frames.csv perf-*.md footprint.txt ax-*.txt timing-*.txt r1-*.txt
  shots/   R<id>-<page>-<WxH>-<state>.png (+ 同名 .txt 铭牌)
```

## 编译（不属于产品代码，不新增 SwiftPM target）

```bash
swiftc -O -o /tmp/sbaxv7 docs/qa/v07/harness/axv7/main.swift
swift build -c release --target MacToolboxCore        # 仅在需要 accuracy 探针时
swiftc -O -swift-version 5 -I .build/release/Modules -o /tmp/sbv7acc \
  docs/qa/v07/harness/accuracy/main.swift .build/release/MacToolboxCore.build/*.o
```

## 命名与铭牌（acceptance §4.3 冻结）

- 截图：`R<id>-<page>[-<state>]-<WxH>.png`，例如 `R3-processes-p1-1440x900.png`、`R7-sidebar-collapsed-1180x760.png`。
- 每张图配同名 `.txt` 铭牌：`bash harness/plate.sh <tag> <W> <H> [state] [expanded|collapsed] [live|demo]`；
  与 `shots.sh <tag> <W> <H> [state]` 参数一一对应。
- 坐标表：`/tmp/sbaxv7 "$PID" rects "<文案>"` 输出 `role\tdesc\tx\ty\tw\th`，汇总进 `data/frames.csv`。
- 像素判据按实际倍率换算（本机 Retina 2×；`plate.sh` 的 `scale:` 行给出）。

## 判定工具用法

```bash
# 四卡宽高（AX 优先，容差 1pt）
python3 harness/geoms.py cards data/ax-overview-1440x900.txt --tol 1
# Wi-Fi 同列底边
python3 harness/geoms.py bottoms data/ax-wifi-1440x900.txt --col "当前连接,信号质量" --col "信道拥塞,附近网络"
# 8 页页头（标题 x/y、内容区 top/x、共享按钮；R1.2 = 46±1）
python3 harness/geoms.py header data/ax-page-*.txt --sidebar-width 232 --expect-title-x 46
# 打印 内容宽/实测内容区宽/卡片区/预期列数(4|2x2|1)；收起态改用 --sidebar-width 64
# 页头无横线 / 标题无第二底色
python3 harness/headerline.py shots/R1-overview-1440x900-rest.png
python3 harness/titlehi.py    shots/R1-overview-1440x900-rest.png --x0 248 --x1 620
# 卡片底边像素兜底（y 窗口必须只覆盖目标卡片行）
python3 harness/cardpix.py shots/R4-overview-1180x760.png --y0 200 --y1 368 --col 264,470 --col 488,693
# 截图有效性（每张截图必跑）
python3 harness/shotcheck.py shots/R5-overview-1440x900.png
# 图标位硬缺陷
python3 harness/icons.py shots/R8-processes-1440x900.png --row "x,y,w,h"
# 点按耗时（上界）
bash harness/timed.sh 翻页 "下一页" "<第2页页码/区间>" 20
```

## 已知限制

- `timed.sh` 是「点按 → AX 可见变化」的上界，含 AX 轮询与整树遍历开销；R3.5 的正解是 `os_signpost` 或录屏逐帧，见 checklist §12。
- `icons.py` 只判空白/白块；图标存在性必须与同状态截图目视配对（v0.6 负样本已暴露纯文字行误判）。
- `cardpix.py` 需手动给 y 窗口；窗口跨到下一张卡片会误测（v0.6 预跑已验证该坑）。
- 窗口档位按 acceptance v1.1：**960×700（最小窗，总览 2×2、Wi-Fi 1 列）/ 1180×760 / 1440×900**，各含侧栏展开/收起两态；断点按内容宽 880/600（960 收起时内容宽 896 → 4 列，属边界档）。
- `geoms.py` 只解析 `axv7 dump` 单行格式；行内 `help` 含换行的元素（如进程行）请改用 `axv7 rects`。
- **后台不能滚动**：`AXScrollDownByPage` 返回 ok=0、`AXScrollToVisible` 返回 0 但无位移 → 任何 `-scrolled` 截图必须先用 `rects` 对比地标 y 证明位移，否则记未验证。
- **后台不可验证项**（报告中固定标注）：⌥←/⌥→/⌘G/⌘⌥S/⌘1–⌘8 快捷键本体、真实鼠标拖拽、最小化窗口截图。
  替代证据 = 代码审查 `.keyboardShortcut` / 按钮 `AXPress` 等价路径 / `attrs` 读 AXFullScreen 能力 + `move` 布局稳定性。
  进退全屏本身不做（会抢占整屏，违反「不影响用户」）。
