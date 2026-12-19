# SysBox v0.7 回归检查清单（t5 · QA Edward）

> **状态：待执行**。2026-12-19 23:55 领队指示：t2/t3 实现未落地（HEAD `f84e4c3` 仍为 v0.6 代码），
> 只准备复跑命令与判据，**不跑门禁、不写报告**；收到「实现已就绪」后再按 §0 执行。
>
> 判据来源（冻结）：`docs/2026-12-19-sysbox-v07-acceptance.md` **v1.1**（R1–R8、C1–C13、§4 证据规范；
> 窗口档位按 PRD `b527628` 裁决 = **960/1180/1440 三档、最小窗 960×700、断点按内容宽 880/600**）
> + `docs/2026-12-19-sysbox-v07-prd.md`。本清单是验收矩阵的**可执行形式**，编号与之一一对应。
> 证据目录：`docs/qa/v07/{logs,data,shots}`；最终报告：`docs/qa-v07-report.md`（执行后写）。
> 纪律：只读产品代码 + 等价用户输入；不改 `Sources/`；不 commit（由 captain 统一提交）。
>
> ## 后台模式（用户 2026-12-20 明确约束，最高优先级）
>
> **所有 v0.7 验证与截图必须后台完成，不得影响用户。**
> - ❌ 禁止：`cliclick`、System Events keystroke、`set frontmost`、`osascript` 激活窗口、CGEvent 移动系统鼠标/键盘。
> - ✅ 允许：`open -g`、`CGWindowListCopyWindowInfo`、`screencapture -l`（不激活）、
>   `AXUIElementPerformAction(AXPress)`、`AXUIElementSetAttributeValue`（改尺寸/位置/值/AXFullScreen）、`AXScroll*ByPage`。
> - 后台 AX 无法完成的判据（快捷键本体、真实鼠标拖拽）→ 报告中记 **「未验证（后台不可触发）」** 并给出代码审查 + 等价按钮路径证据，**不得为补证而前台操作**。
> - 每张截图必须通过 `shotcheck.py`（空白/黑图 → 该判据记未验证，禁止前台补拍）。

---

## 0. 执行顺序

```bash
cd /Users/wpc/code/deepseek-harness/mac工具箱

# ① 门禁 G1/G2：干净构建 → 测试 → .app → 签名 → DMG → logs/*
bash docs/qa/v07/harness/gate.sh

# ② QA 工具（不属于产品代码，不新增 SwiftPM target）
swiftc -O -o /tmp/sbaxv7 docs/qa/v07/harness/axv7/main.swift
swiftc -O -swift-version 5 -I .build/release/Modules -o /tmp/sbv7acc \
  docs/qa/v07/harness/accuracy/main.swift .build/release/MacToolboxCore.build/*.o

# ③ 启动真实构建，记录默认窗口
open -g build/MacToolbox.app && sleep 3     # -g：不激活到前台（后台纪律）
PID=$(pgrep -x MacToolboxApp | head -1)
/tmp/sbaxv7 "$PID" getframe | tee docs/qa/v07/data/default-frame.txt      # R5.1

# ④ R4：CPU/内存 10 点（C8 口径：top -l 2 -n 0 -s 1 第二段）
/tmp/sbv7acc 10 | tee docs/qa/v07/data/accuracy-cpu.md

# ⑤ R1：顶栏（864 三件套 = 截图 + 铭牌 + 像素判定）
bash docs/qa/v07/harness/shots.sh R1-overview 1440 900 rest
bash docs/qa/v07/harness/plate.sh R1-overview 1440 900 rest expanded live
python3 docs/qa/v07/harness/headerline.py docs/qa/v07/shots/R1-overview-1440x900-rest.png \
  | tee docs/qa/v07/data/r1-4-headerline.txt
python3 docs/qa/v07/harness/titlehi.py docs/qa/v07/shots/R1-overview-1440x900-rest.png \
  --x0 248 --x1 620 | tee docs/qa/v07/data/r1-3-titlehi.txt
/tmp/sbaxv7 "$PID" axscroll down 6 && sleep 1
bash docs/qa/v07/harness/shots.sh R1-overview 1440 900 scrolled
bash docs/qa/v07/harness/plate.sh R1-overview 1440 900 scrolled expanded live
python3 docs/qa/v07/harness/headerline.py docs/qa/v07/shots/R1-overview-1440x900-scrolled.png \
  | tee docs/qa/v07/data/r1-5-hairline.txt
/tmp/sbaxv7 "$PID" axscroll up 6
grep -rn "ToolbarItem" Sources/MacToolboxApp | tee docs/qa/v07/data/r1-6-toolbaritem.txt
grep -rn "\.toolbar {" Sources/MacToolboxApp | tee docs/qa/v07/data/r1-6-toolbar-builder.txt

# ⑥ R1/R2：8 页页头 + 二级头坐标
bash docs/qa/v07/harness/dump-pages.sh 1440 900        # → data/ax-page-*.txt + shots/page-*
python3 docs/qa/v07/harness/geoms.py header docs/qa/v07/data/ax-page-*.txt \
  --sidebar-width 232 --expect-title-x 46 | tee docs/qa/v07/data/frames-header.txt
# 二级头 / 分页栏 / 卡片框逐项取值（每行 role\tdesc\tx\ty\tw\th）
/tmp/sbaxv7 "$PID" rects "二级头关键词" >> docs/qa/v07/data/frames.csv

# ⑦ R5：三档窗口（1440 复用 ⑤ 的 R1-overview 图；960 同时是最小窗）
for WH in "960 700" "1180 760"; do set -- $WH
  /tmp/sbaxv7 "$PID" frame $1 $2 && sleep 1
  bash docs/qa/v07/harness/shots.sh R5-overview $1 $2
  bash docs/qa/v07/harness/plate.sh R5-overview $1 $2 "" expanded live
  /tmp/sbaxv7 "$PID" dump 12 > docs/qa/v07/data/ax-overview-$1x$2.txt
  python3 docs/qa/v07/harness/geoms.py cards docs/qa/v07/data/ax-overview-$1x$2.txt \
    | tee -a docs/qa/v07/data/frames-cards.txt
done
/tmp/sbaxv7 "$PID" frame 1440 900
# 收起态（rail）：960/1180/1440 各重复一次 ⑥⑦ → data/ax-*-collapsed.txt、shots/R5-*-*-collapsed.png

# ⑧ R3：分页（默认 50/页）
/tmp/sbaxv7 "$PID" countmatch "，PID " | tee docs/qa/v07/data/ax-rowcount.txt   # R3.3（≤50）
/tmp/sbaxv7 "$PID" dump 12 | grep -E "本页 [0-9]+ 行" | tee -a docs/qa/v07/data/ax-rowcount.txt
/tmp/sbaxv7 "$PID" dump 14 > docs/qa/v07/data/ax-pagination.txt              # R3.1/R3.2
/tmp/sbaxv7 "$PID" axscroll down 1 && /tmp/sbaxv7 "$PID" dump 14 > docs/qa/v07/data/ax-pagination-scrolled.txt
bash docs/qa/v07/harness/timed.sh 翻页 "下一页" "<第2页页码>" 20             # R3.5（降级口径）
bash docs/qa/v07/harness/timed.sh 搜索 "<搜索框>" "<结果计数>" 5             # R3.7

# ⑨ R6：Wi-Fi 三档 × 两态（960 展开应为 1 列；1180/1440 为 2 列；960 收起=2 列）
for WH in "960 700" "1180 760" "1440 900"; do set -- $WH
  /tmp/sbaxv7 "$PID" frame $1 $2 && sleep 1
  bash docs/qa/v07/harness/shots.sh R6-wifi $1 $2
  bash docs/qa/v07/harness/plate.sh R6-wifi $1 $2 "" expanded live
  /tmp/sbaxv7 "$PID" dump 16 > docs/qa/v07/data/ax-wifi-$1x$2.txt
  python3 docs/qa/v07/harness/geoms.py bottoms docs/qa/v07/data/ax-wifi-$1x$2.txt \
    --col "当前连接,信号质量" --col "信道拥塞,附近网络" | tee -a docs/qa/v07/data/r6-bottoms.txt
done
# 像素兜底（仅 2 列档需要；y 窗口只覆盖目标卡片行）
python3 docs/qa/v07/harness/cardpix.py docs/qa/v07/shots/R6-wifi-1440x900.png \
  --y0 <卡片区顶行> --y1 <卡片区底行> --col <左列x0>,<左列x1> --col <右列x0>,<右列x1>

# ⑩ R7：rail
/tmp/sbaxv7 "$PID" press "展开或收起侧栏" && sleep 1
bash docs/qa/v07/harness/shots.sh R7-sidebar 1440 900 collapsed
bash docs/qa/v07/harness/plate.sh R7-sidebar 1440 900 collapsed collapsed live
/tmp/sbaxv7 "$PID" dump 14 > docs/qa/v07/data/ax-rail-1440x900.txt
python3 docs/qa/v07/harness/geoms.py header docs/qa/v07/data/ax-rail-1440x900.txt   # 内容区 x 偏移应 = 72

# ⑪ R8：图标 + 资源
bash docs/qa/v07/harness/shots.sh R8-processes 1440 900
bash docs/qa/v07/harness/plate.sh R8-processes 1440 900 "" expanded live
/tmp/sbaxv7 "$PID" rects "抖音" ; /tmp/sbaxv7 "$PID" rects "Bananafix"
python3 docs/qa/v07/harness/icons.py docs/qa/v07/shots/R8-processes-1440x900.png --row "x,y,w,h"
ps -o rss= -p "$PID" | tee -a docs/qa/v07/data/footprint.txt
footprint -p "$PID" >> docs/qa/v07/data/footprint.txt 2>&1 || true

# ⑫ 冒烟
for name in 总览 进程 启动项 代理 Wi-Fi 网络 系统工具 权限与审计; do
  /tmp/sbaxv7 "$PID" press "$name" >/dev/null; sleep 1
done
ls -t ~/Library/Logs/DiagnosticReports/MacToolboxApp* 2>/dev/null | head -3 \
  | tee docs/qa/v07/data/crash-check.txt
```

### 0.1 后台补拍清单（captain 2026-12-20 指定，全部 `screencapture -l`，不激活）

```bash
# Wi-Fi 1180 / 960（R6.2 需要 2 列与 1 列两种断点）
for WH in "1180 760" "960 700"; do set -- $WH
  /tmp/sbaxv7 "$PID" frame $1 $2 && sleep 1
  bash docs/qa/v07/harness/shots.sh R6-wifi $1 $2
  bash docs/qa/v07/harness/plate.sh R6-wifi $1 $2 "" expanded live
done

# 进程第 2 页（AXPress 下一页，后台）
/tmp/sbaxv7 "$PID" frame 1440 900 && sleep 1
/tmp/sbaxv7 "$PID" press "进程" && sleep 1
/tmp/sbaxv7 "$PID" timedpress "下一页" "<页码变化>" 5000
bash docs/qa/v07/harness/shots.sh R3-processes 1440 900 p2
bash docs/qa/v07/harness/plate.sh R3-processes 1440 900 p2 expanded live

# 搜索态（AXValue 写入，不敲键；用完清空）
/tmp/sbaxv7 "$PID" settext "" "<关键词>"
bash docs/qa/v07/harness/shots.sh R3-processes 1440 900 search
bash docs/qa/v07/harness/plate.sh R3-processes 1440 900 search expanded live
/tmp/sbaxv7 "$PID" settext "" ""

# 滚动后页头（AXScrollDownByPage）
/tmp/sbaxv7 "$PID" press "总览" && /tmp/sbaxv7 "$PID" axscroll down 6 && sleep 1
bash docs/qa/v07/harness/shots.sh R1-overview 1440 900 scrolled
bash docs/qa/v07/harness/plate.sh R1-overview 1440 900 scrolled expanded live
python3 docs/qa/v07/harness/headerline.py docs/qa/v07/shots/R1-overview-1440x900-scrolled.png

# 进程抽屉 1180（AXPress 首行 → 抽屉出现）
/tmp/sbaxv7 "$PID" frame 1180 760 && sleep 1
/tmp/sbaxv7 "$PID" press "，PID " && sleep 1
bash docs/qa/v07/harness/shots.sh R8-processes 1180 760 drawer
bash docs/qa/v07/harness/plate.sh R8-processes 1180 760 drawer expanded live

# 暗色页：不切系统外观（会影响用户）。用独立后台实例：
#   open -g -n build/MacToolbox.app --args -AppleInterfaceStyle Dark
# 取该实例 pid/window 后同法截图；若该法无效 → 暗色记「未验证（后台不可达）」，不改系统设置。
```

> 补拍同样要过 `shotcheck.py`；任何一步失败一律记「未验证」，不回前台。

> 命名（acceptance §4.3）：`R<id>-<page>[-<state>]-<WxH>.png` + 同名 `.txt` 铭牌；
> `shots.sh <tag> <W> <H> [state]` 与 `plate.sh <tag> <W> <H> [state] [sidebar] [mode]` 参数对齐。
> **Retina 2×**：`plate.sh` 的 `scale:` 行会标注；像素脚本坐标与阈值一律 ×2。
> R3.5 首选 `os_signpost`；`timed.sh` 为降级口径（AX 上界），报告中必须写明方法与降级。

---

## 1. 门禁（acceptance §6 G1/G2）

| ID | 判据 | 方法 | 证据 |
|---|---|---|---|
| G1.1 | `swift build` 0 warning | `gate.sh`（`rm -rf .build && swift build --build-tests`） | `logs/build-clean.log` |
| G1.2 | `build_app.sh` 0 warning、产物存在 | `gate.sh` | `logs/build-app.log` |
| G2.1 | `swift test` 全绿（142 + 新增：`SBPager.slice` 边界 / 断点函数 / 图标缓存 key·键空间有界） | `gate.sh` | `logs/test.log` |
| G2.2 | 签名 / DMG | `codesign --verify --deep --strict` + `hdiutil verify` | `logs/codesign.log`、`logs/dmg.log` |
| G2.3 | 版本 `0.7.0`、Build 递增 | `PlistBuddy` | `logs/gate-summary.txt` |

## 2. R1 顶栏（P0）

| ID | 判据（容差） | 方法 | 证据 |
|---|---|---|---|
| R1.1 | 页头高 52pt，8 页一致（±0.5） | `geoms.py header` 的「内容区 top 偏移」；8 页值全 = 52 | `data/frames.csv` |
| R1.2 | 标题左缘 x=46pt（相对内容区，±1）；按钮组右缘 = 内容宽−16（±1） | 同上「标题 x（相对内容区）」；`--expect-title-x 46` | `data/frames.csv` |
| R1.3 | 标题 16pt Semibold/primary，文字区无背景/圆角/描边/选中态 | 代码审查（`Text(title)` 无 `.background/.overlay`）+ `titlehi.py` 判定单底色 | `data/r1-3-code.txt`、`data/r1-3-titlehi.txt` |
| R1.4 | 静止时 y=52 行为 canvas 色、无横线 | `headerline.py <rest 截图>` | `data/r1-4-headerline.txt` |
| R1.5 | 滚动 >4pt 后出现且仅 1 条 1pt hairline | `axv7 axscroll down 6`（AXScrollDownByPage，后台）→ 截图 → `headerline.py`（应 FAIL=有线）+ 线高测量（1×=1px / 2×=2px） | `shots/R1-overview-1440x900-scrolled.png`、`data/r1-5-hairline.txt` |
| R1.6 | `ToolbarItem` 与 `.toolbar {` 命中 0 | 两条 `grep -rn` | `data/r1-6-*.txt` |
| R1.7 | 两态交通灯可点、页头不遮挡 | 截图目视（三色可见、页头未覆盖）；**点击未验证（后台禁止把窗口带到前台/关闭）** | `shots/R1-*-traffic-*.png` |

## 3. R2 顶区统一（P0）

| ID | 判据（容差） | 方法 | 证据 |
|---|---|---|---|
| R2.1 | 8 页各只有 1 个全局页头，页内无第二处标题 | 8 页 dump 中 `AXStaticText` 标题类元素计数 + 截图 | `data/ax-page-*.txt` |
| R2.2 | 二级头**仅 5 页**（进程/启动项/网络/系统工具/权限），高 44pt（±0.5） | `axv7 rects` 按二级头文案/frame 取值 | `data/frames.csv` |
| R2.3 | 二级头左右 padding 24pt，与内容左缘对齐；与首行间距 16pt（±1） | 同上 | `data/frames.csv` |
| R2.4 | 无二级头 3 页（总览/Wi-Fi/代理）不空占位，首元素顶距页头 20pt（±1） | dump 首元素 y − (窗口 y+52) | `data/frames.csv` |
| R2.5 | 分段控件不在 52pt 页头内 | 页头带内 `AXSegmentedControl/Segmented` 计数 = 0 或目视 | `data/ax-page-*.txt` |
| R2.6 | 5 页二级头 y/高一致（±1） | `data/frames.csv` 分组极差 | `data/frames.csv` |

## 4. R3 分页与列表性能（P0）

| ID | 判据（容差） | 方法 | 证据 |
|---|---|---|---|
| R3.1 | 默认 50/页，25/50/100 可选；改页大小回第 1 页 | 分页栏操作 + `count AXRow` | `data/ax-pagination.txt` |
| R3.2 | 分页栏常驻底部（sticky，40pt），文案含「第 x / y 页 · 共 N 条」+页大小选择 | `axv7 axscroll down 1` 前后分页栏 frame 不变；文案 grep | `data/ax-pagination.txt`、`shots/R3-processes-1440x900-p2.png` |
| R3.3 | 任一时刻只渲染当前页：行数 ≤ pageSize | 三重证据：① footer 文本「本页 50 行」；② `axv7 countmatch "，PID "` ≤ 50（v0.7 行为 AXButton + 虚拟化，实测 41）；③ 代码审查 `pager.slice`。**注意：v0.7 无 `AXRow` 角色** | `data/ax-rowcount.txt` |
| R3.4 | 搜索/筛选/排序/来源切换 → 回第 1 页、清空跨页选择、滚回顶部 | `settext` + dump 分页文本/选中态 | `data/ax-search-reset.txt` |
| R3.5 | 翻页 → 新页首帧 P95 ≤100ms（20 次） | **优选** `os_signpost`（需前端埋点）或录屏逐帧时间戳；**降级**：`timed.sh ... 20`（AX 上界，须在证据里标注降级与方法） | `data/perf-signpost.md` 或 `data/timing-翻页.txt` |
| R3.6 | 连续翻页 10 次 footprint 增量 ≤10MB | `ps -o rss=` 前后各 3 次取中位数 | `data/footprint.txt` |
| R3.7 | 1100 进程/940 启动项：帧率 ≥55fps 或 hitch ratio ≤5ms/s；搜索 1000 条 <200ms | `xcrun xctrace` Core Animation 10s；无 trace 条件降级为慢动作录屏 + 主线程 I/O 审查（标注降级） | `data/perf-frames.md`、`data/timing-搜索.txt` |
| R3.8 | ⌥←/⌥→ 翻页、⌘G 聚焦页码 | **快捷键本体：未验证（后台不可触发）**；替代证据 = ① 代码审查 `.keyboardShortcut`；② 分页按钮/页码输入框的 AX 节点（v0.7 实测：`上一页`/`下一页` help 明写「⌥←/⌥→」，`当前第 x 页，共 y 页` 为可写 AXTextField）+ `AXPress` 覆盖同一处理逻辑 | `data/r3-8-code.txt`、`data/ax-pagination.txt` |

## 5. R4 总览四卡与系统 CPU（P0）

| ID | 判据（容差） | 方法 | 证据 |
|---|---|---|---|
| R4.1 | 四卡宽/高彼此相等，**960/1180/1440** 三档均成立（≤1pt）；960 为 **2×2**（两列等宽、两行等高） | `geoms.py cards --tol 1`（AX 优先；2×2 时全局宽/高极差同样成立） | `data/frames-cards.txt` |
| R4.2 | 磁盘卡不单独变宽/变矮；四卡 minHeight ≥148 | 同上输出 + 代码审查 `minHeight` | 同上 |
| R4.3 | CPU = 全部核心 (user+system+nice)/总 tick，0–100 | 值域检查 + 代码审查 `SystemMetricsReader` | `data/accuracy-cpu.md` |
| R4.4 | tooltip 含「全部 CPU（user+system+nice）/ 全部核心」；footer 含「系统采样 · 2s · HH:mm:ss」 | AX `help`/`value` 文本 | `data/ax-overview-1440x900.txt` |
| R4.5 | **10s 对齐平均**（领队裁定）：应用 5×2s 均值 vs `top -l 11 -s 1` 后 10 点均值，\|Δ\| ≤5pp；空载/中载各 2 轮 | `/tmp/sbv7avg10 idle 2`、`/tmp/sbv7avg10 medium 2` | `data/accuracy-10s-*.md` |
| R4.6 | 进程页仍为单核口径（可 >100），列头 tooltip 注明 | 进程页列头 + 单进程 CPU 值 | `data/ax-processes-1440.txt` |
| R4.7 | 四卡数值/单位同基线，footer 单行不换行 | 截图目视 + AX 文本行数 | `shots/R4-overview-*.png` |

## 6. R5 窗口与响应式（P0）

| ID | 判据（容差） | 方法 | 证据 |
|---|---|---|---|
| R5.1 | 逻辑分辨率 ≥1512×982 的首启内容区 1440×900（±2） | `axv7 getframe`（本机屏幕 3456×2234 Retina，满足前提） | `data/default-frame.txt` |
| R5.2 | 最小尺寸 **960×700** | `frame 960 700` 后 `getframe`；代码 `RootView.minWidth/minHeight` | `data/default-frame.txt` |
| R5.3 | 最小窗（960×700）无横向裁切/重叠；表格横滚时应用/名称/状态列可见 | 截图 + AX 右边界 ≤ 窗宽 | `shots/R5-*-960x700*.png` |
| R5.4 | 1180→1440（内容宽 **948→1208**）单卡宽增长 ≥20%（≈213→≈278）且仍 4 列；下方两列卡同步变宽 | 1180 vs 1440 `geoms.py cards` 卡宽 | `data/frames-cards.txt` |
| R5.5 | 断点按**内容宽**（窗口宽−侧栏 232/64）：四卡 ≥880→4 列、600–879→2×2、<600→1 列；Wi-Fi ≥880→2 列 | 展开：960=728→2×2、1180=948→4 列、1440=1208→4 列；收起：960=896→**4 列（边界档）**、1180=1116→4 列、1440=1376→4 列 | `data/frames-cards.txt` |
| R5.6 | 三档 × 两态（6 组）均满足 R5.1–R5.5（收起后内容宽 +168） | 6 组各跑一遍 §0⑦ | `data/ax-overview-*-collapsed.txt` |

## 7. R6 Wi-Fi 等高（P1）

| ID | 判据（容差） | 方法 | 证据 |
|---|---|---|---|
| R6.1 | 同列底边差：当前连接/信号质量、信道拥塞/附近网络 ≤1pt | `geoms.py bottoms`（AX 优先）+ `cardpix.py` 兜底 | `data/frames.csv` |
| R6.2 | 1180/1440 两档 2 列成立；**960 展开=1 列**、960 收起（内容宽 896）≥880→2 列；不得出现 3 列 | 卡片 x 分组计数（三档 × 两态） | `data/frames.csv` |
| R6.3 | header/footer 对齐，内容不足用 Spacer 撑高 | 截图 + AX 文本 y | `shots/R6-wifi-*.png` |
| R6.4 | 拉宽时卡片宽同步增长，无固定宽度 | 1180 vs 1440 卡宽 | `data/frames.csv` |

## 8. R7 侧栏 64pt rail（P1）

| ID | 判据（容差） | 方法 | 证据 |
|---|---|---|---|
| R7.1 | 收起侧栏宽 64pt（±1），仅 8 图标，无文字/分组标题 | 优先取侧栏容器 AX 宽；次选内容区 x 偏移（本实现无间隙则为 **64**，有 8pt 间隙则为 72 —— 报告须写明实际取值）；`geoms.py header --sidebar-width 64` | `data/ax-rail-1440.txt` |
| R7.2 | 8 图标可见可点，hover tooltip = 模块名 | 逐个 `press` + `rects` 取 help | `data/ax-rail-switch.txt` |
| R7.3 | 选中态 3pt 左 accent 条或浅底（全 rail 一致） | 截图目视 | `shots/R7-sidebar-collapsed-1440x900.png` |
| R7.4 | 顶部 28pt 交通灯安全区 + 展开按钮；底部采样状态可点暂停 | 截图 + `press 采样状态` | `data/ax-rail-1440.txt` |
| R7.5 | ⌘⌥S 与页头按钮均可切换；全屏/退全屏、窗口拖动、⌘1–⌘8 回归 | 可后台测：页头按钮/rail 图标 `AXPress` 切页与切换、`axv7 attrs` 读 AXFullScreen 能力（只读）、`axv7 move`+`frame` 布局稳定性；**未验证**：快捷键本体、真实鼠标拖拽、**进/退全屏（会抢占整屏，违反「不影响用户」，只看属性存在性）** | `data/ax-rail-switch.txt`、`data/ax-fullscreen-attrs.txt` |
| R7.6 | 每个图标 `accessibilityLabel` = 模块名 | AX desc/title 列表 | 同上 |

## 9. R8 应用图标（P1）

| ID | 判据（容差） | 方法 | 证据 |
|---|---|---|---|
| R8.1 | 进程应用列 18×18 图标 + 应用名；有 bundlePath 用 bundle 图标，无则 SF Symbol；不得空白/纯色块 | v0.7 实测 `count AXImage` = 1（仅搜索图标）→ 图标不是独立 AX 节点，**必须**像素 + 目视：`icons.py` + 同状态截图目视（抖音/WorkBuddy）+ 代码审查 `SBAppIcon` | `data/r8-icons.txt`、`shots/R8-processes-1440x900.png` |
| R8.2 | 启动项 `.app`→bundle 图标，daemon→SF Symbol，同名同图标 | 同上（Bananafix/CrossDesk） | `shots/R8-launchitems-1440x900.png` |
| R8.3 | 图标读取不在 `body`/主线程同步读盘；**按 bundlePath 缓存、键空间有界**（v1.1 不强制 LRU），命中不读盘 | 代码审查 + 缓存命中日志 | `data/r8-3-code.txt` |
| R8.4 | 深浅色不描边/不裁切/不反色，18×18 内居中 | 双主题截图 | `shots/R8-processes-*-dark.png` |
| R8.5 | 快速滚动 50 行、翻页 10 次：主线程无 I/O 尖峰，footprint 增量 ≤5MB | `ps -o rss=` 前后 + 采样 | `data/footprint.txt` |

## 10. 回归 / 冒烟 / 安全

| ID | 判据 | 方法 | 证据 |
|---|---|---|---|
| X1 | 8 页均可进入并渲染，无空态错误 | `dump-pages.sh` 8 页 dump + 截图 | `data/ax-page-*.txt`、`shots/page-*` |
| X2 | 回归期间新增 crash = 0 | `DiagnosticReports` + `log show` | `data/crash-check.txt` |
| X3 | 遮挡态 CPU mean ≤0.5%（v0.6 = 0.03%） | 遮挡 60s 采样 | `data/perf-occluded.txt` |
| X4 | 前台 CPU 不回退（总览 ≤3%、进程 ≤5%；v0.6 为 3.08% / 2.96%） | 60s 采样 | `data/perf-overview.txt` |
| X5 | footprint ≤ 122MB（v0.6 = 111MB +10%） | `footprint -p` | `data/footprint.txt` |
| X6 | 安全抽查不回退（注入拒绝、提权白名单、代理回滚） | 复用 `docs/qa/v06/harness/security/main.swift` 思路 | `data/security-spotcheck.txt` |

---

## 11. 工具自检（实现就绪前预跑，2026-12-20）

| 工具 | 自检 | 结果 |
|---|---|---|
| `axv7` | `swiftc -O` 编译通过；`dump/frame/count/rects/timedpress` 与 v0.6 兼容 | **通过**（119KB 产物，exit 0） |
| `geoms.py cards` | 对 v0.6 `ax-overview-1180.txt`：应**测出**四卡不等（960 档实现就绪后补 960 2×2 负/正样本） | **负样本捕获**：宽极差 1pt 通过、高极差 **28pt** FAIL、顶/底边极差 14pt（与 v0.6 已知缺陷一致） |
| `geoms.py header` | 对 v0.6 两份 overview dump | **通过**：标题 x=286/46（相对内容区）、y=16、内容区 top=52、内容区 x 偏移=240（232+8），全部极差 0；与 acceptance R1.2 的 46pt 完全吻合 |
| `titlehi.py` | 对 v0.6 overview 截图 | **PASS**（单底色），与 v0.6 已修复的标题高亮一致 |
| `cardpix.py` | 对 v0.6 overview 四卡列 | **负样本捕获**：底边 355/355/345/359 → 极差 14px FAIL（AX 为 357/357/347/361，±2px 为边框/抗锯齿） |
| `icons.py` | 对 v0.6 进程行（无图标） | **误判为 REVIEW 而非 FAIL**：v0.6 行内文字从行首起排，图标框落在字形上。已改为三档（FAIL 空白/白块、REVIEW 需目视）并在 §9 强制「截图目视配对」 |
| `plate.sh` | 写铭牌 | **通过**：版本 0.6.0/build 2、屏幕 3456×2234 Retina、1x/2x 自动标注 |
| `timed.sh` | 依赖 `axv7 timedpress`；v0.6 现有 UI 上试跑 | 待实现就绪后随 R3.5 执行（脚本已就绪，arg 校验生效） |

## 12. 方法限制与降级（须写进最终报告）

1. **R3.5 翻页 100ms**：仓库当前无 `os_signpost` 埋点。首选前端加埋点；否则用录屏逐帧时间戳；`timed.sh` 的 AX 上界为第三档，报告中必须写明方法。
2. **R3.7 帧率/hitch**：`xcrun xctrace` 需可用；否则降级为慢动作录屏 + 主线程 I/O 代码审查，标注降级。
3. **图标存在性**：像素启发式只能判「空白/白块」，存在性以截图目视（本模型可读图）+ 代码审查为准。
4. **Retina**：本机屏幕 3456×2234（2×）；像素判据坐标/阈值 ×2，`plate.sh` 记录实际倍率。
5. **1440×900**：本机逻辑分辨率 1728×1117 满足 R5.1「≥1512×982」前提；若换机需重记 `screen`。
6. **960 收起态是断点边界**：内容宽 896 只比 880 阈值高 16pt，4 列卡宽恰为下限 200pt（(896−48−3×16)/4）。实测若出现 3 列或卡宽 <200，判 R5.5 失败（acceptance §4.2 已禁止 `adaptive(minimum:)` 自动折列）。
7. **三个窗口档 × 两态 = 6 组**截图与坐标表；960 档同时承担「最小窗不裁切」（R5.3）证据。
8. **后台模式（最高优先级）**：v0.7 全部验证/截图仅用 AX API + `screencapture -l`，无任何前台步骤；`axv7` 已删除 `raise/type/key/click/scroll(CGEvent)/fullscreen(会抢占屏幕)`，新增 `axscroll/attrs/move`。**未验证清单**：R3.8 快捷键本体、R7.5 快捷键本体/真实拖拽/进退全屏——只给代码 + AX 菜单证据；截图必须过 `shotcheck.py`，空白/黑图即记未验证。
9. **壳层已换**：v0.7 `RootView` 由 NavigationSplitView 改为 HStack（展开 232 / 收起 64），侧栏不再有系统 splitter —— 内容区 x 偏移的语义随之变化（间隙 0 或 8）。`geoms.py header --sidebar-width {232,64}` 显式给出侧栏宽以换算内容宽；R7.5（全屏/拖动/⌘1–⌘8）因结构性改动权重最高，必须逐项实测。
6. 深色主题只抽查 R8.4 / R1，不作为全量门禁。
