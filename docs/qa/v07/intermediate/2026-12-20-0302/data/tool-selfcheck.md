# QA 工具自检记录（v0.7 准备阶段）

日期：2026-12-20 00:40–01:05（UTC+8）
阶段：实现未就绪（工作树已有 t2/t3 改动，未收到「实现就绪」通知）。按领队指示只准备复跑件，
**未跑门禁、未改产品代码、未写最终报告**。以下为工具可信度验证（负样本优先）。

## 1. axv7

```
swiftc -O -o /tmp/sbaxv7 docs/qa/v07/harness/axv7/main.swift   → exit 0，产物 119,064 B
```

新增命令（相对 v0.6 axv6）：`rects <needle>` 单行 TSV 矩形表、`timedpress <needle> <expect> [timeout]`。
其余命令沿用 v0.6（dump/press/frame/getframe/count/windows/settext），并新增 rects/timedpress/axscroll/attrs/move/countmatch；
前台专属的 raise/type/key/click/scroll(CGEvent) 已删除（见 §9）。

## 2. geoms.py cards —— 负样本应捕获 v0.6 缺陷

输入 `docs/qa/v06/data/ax-overview-1180.txt`（v0.6 已知四卡不等）：

| name | x | y | w | h | bottom |
|---|---:|---:|---:|---:|---:|
| CPU 使用率 | 304 | 220 | 207 | 177 | 397 |
| 内存使用 | 527 | 220 | 207 | 177 | 397 |
| 磁盘使用 | 750 | 230 | 206 | 157 | 387 |
| 网络吞吐 | 972 | 216 | 207 | 185 | 401 |

宽极差 **1**（≤1 通过）、高极差 **28** → FAIL、顶边极差 14、底边极差 14。
与 v0.6 PRD 描述的「磁盘卡比别人矮、四卡不等高」一致 → 工具能捕获该缺陷类。

## 3. geoms.py header —— 与 acceptance R1.2 对齐

输入两份 v0.6 overview dump：

| page | title | x(窗) | y(窗) | x(内容区) | 内容区 top | 命令面板 | 权限徽章 |
|---|---|---:|---:|---:|---:|---|---|
| ax-overview-1180 | 总览 | 286 | 16 | **46** | **52** | 1028,12 | 1100,15 |
| ax-overview-pre-t8 | 总览 | 286 | 16 | **46** | **52** | 1028,12 | 1100,15 |

极差全为 0；标题相对内容区 x=46、页头高 52 —— 与 acceptance §3 R1.1/R1.2 的 52pt / 46pt 完全吻合，
说明坐标系换算正确（内容区 x 偏移 240 = 侧栏 232 + 8）。

同一份 dump 还验证了 v1.1 §4.1 的宽度换算：窗口 1180 → **内容宽 948 / 实测内容区 940 / 卡片区 900 / 预期 4 列**，
与冻结表逐格一致（940 与 948 的 8pt 差 = 内容区左侧间隙）；960 收起（内容宽 896）应判 4 列、960 展开（728）应判 2×2，待实现就绪后用三档实拍复核。

壳层变更（v0.7 工作树）：`RootView` 已由 NavigationSplitView 改为 HStack（侧栏 232/64 双态），
侧栏与内容之间可能无 8pt 间隙 → `geoms.py header` 新增 `--sidebar-width {232,64}`，内容宽按 acceptance
公式计算，同时打印「实测内容区宽」作交叉核对；R7.1 的 rail 宽以侧栏容器 AX 宽为准。

## 4. titlehi.py / headerline.py

- `titlehi.py docs/qa/v06/shots/overview-1180-1180x760.png --x0 240 --x1 560 --y0 8 --y1 44`
  → PASS（标题带单底色，canvas=(241,240,236)）。与 v0.6 已关闭的「标题高亮」一致（无假阳性）。
- `headerline.py` 为 v0.6 原样复用（v0.6 报告中该判据 PASS），阈值与 band 未改。

## 5. cardpix.py —— 两次迭代后可用

第一次用「全图 top2 颜色」自动判定画布/卡片，遇到两个坑并已修正：
1. 卡片面积可能大于画布 → 颜色角色互换；改为「窗口顶行众数色 = 卡片色」。
2. y 窗口不设上限会跨到下一张卡片（v0.6 中 y≥378 是下方两列卡）→ 增加 `--y0/--y1`。

修正后对 v0.6 四卡列（`--y0 200 --y1 368`）：
底边 = 355 / 355 / 345 / 359 → 极差 **14** → FAIL；
AX 真值 357 / 357 / 347 / 361（±2px 为边框/抗锯齿）→ 与 AX 一致，负样本捕获成功。

## 6. icons.py —— 负样本暴露方法缺陷（已改为三档）

对 v0.6 进程行 `[264,495 875x32]`（**无图标**）首版判成 PASS：
v0.6 行内文字从行首起排，20×20 框落在字形上（share=0.600、stddev=40.9）。

结论：像素启发式**不能**证明图标存在，只能判「空白/纯色块」。
已改为：`FAIL`（空白/白块）与 `REVIEW`（需与截图目视配对），并在 checklist §9 强制目视 + 代码审查。
重跑同一样本 → REVIEW（正确表达不确定性）。

## 7. plate.sh

```
tag: sample · version: 0.6.0 (build 2) · window_requested: 1440x900
scale: 2x（像素判据需×2）· screen: 3456 x 2234 Retina · os: 26.5.2 arm64
```

屏幕 3456×2234（逻辑 1728×1117）满足 acceptance R5.1「≥1512×982」前提，可实测 1440×900 首启。

## 8. accuracy 探针

按 C8 改为 `top -l 2 -n 0 -s 1` 第二段（丢弃首行开机均值），摘要新增
「mean ≤5pp 且 ≥9/10 组 ≤8pp」的 PASS/FAIL 行；`swiftc -parse` 语法检查 exit 0。
与 v0.6 的「最近两个 1s 区间均值」口径不同，最终报告需并列说明（可比性）。

## 9. 后台模式改造（2026-12-20，用户新约束）

约束：v0.7 全部验证/截图必须后台完成，不得影响用户；禁止 cliclick、System Events keystroke、
set frontmost、osascript 激活、CGEvent 移动系统鼠标/键盘。

| 工具 | 改动 | 验证 |
|---|---|---|
| `axv7` | 删除 `raise` / `type` / `key` / `click` / `scroll`(CGEvent)；新增 `axscroll`（AXScrollDownByPage，取**最宽**滚动区避免命中侧栏）、`attrs`（只读属性名）、`move`（AX 位置）、`countmatch`（子串计数） | `swiftc -O` 编译 exit 0 |
| `shots.sh` | 去掉 `raise`；`screencapture -x -o -l`；抓完强制 `shotcheck.py` | `bash -n` 通过 |
| `dump-pages.sh` | 去掉 `raise`；`press` 标注为 AXPress；启动改 `open -g` | `bash -n` 通过 |
| `timed.sh` | 只用 `timedpress`（AXPress）；注释声明快捷键本体不可触发 | `bash -n` 通过 |
| `shotcheck.py` | 新增：空白/黑图判定（share<0.60 且 stddev≥3.0 才算有内容） | v0.6 真图：share=0.258、stddev=32.35 → PASS |

**由此固定为「未验证」的判据**（报告中必须标注，不得前台补拍）：
R3.8 快捷键本体（⌥←/⌥→/⌘G）、R7.5 快捷键本体（⌘⌥S/⌘1–⌘8）、真实鼠标拖拽、进退全屏（会抢占整屏）。
替代证据：代码审查 `.keyboardShortcut`、分页/侧栏按钮的 `AXPress` 等价路径、`axv7 attrs`（读 AXFullScreen 能力，不执行）与 `axv7 move`+`frame` 的布局稳定性。

## 10. 环境可用性与尚未验证

环境（2026-12-20 01:05）：
- `xcrun xctrace version` → **16.0 (17F113)** 可用 → R3.7 可走 Core Animation trace，不必默认降级。
- `/usr/bin/footprint` 存在（v0.6 已用它取 111MB footprint）→ R3.6/R8.5 内存口径可复现。
- `MacToolboxApp` 当前有实例在跑（pid 67074，v0.6 构建，队友在用）→ **本轮未对其做窗口 resize/截图**，避免干扰实现会话。

尚未验证（留待实现就绪）：
- `shots.sh` + `plate.sh` 端到端链路（只单独验过 `plate.sh` 写铭牌）；`timed.sh` 端到端耗时（依赖 v0.7 分页/切页文案）。
- `accuracy` 完整编译与运行（依赖 v0.7 的 `MacToolboxCore` release 产物）。
- 8 页 dump 的页头元素在 v0.7 新壳层下的 role 是否变化（若 `AXHeading` 替代 `AXStaticText`，geoms 已兼容两者）。
