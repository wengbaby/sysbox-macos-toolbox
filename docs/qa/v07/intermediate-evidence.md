# v0.7 回归中间态证据冻结（t5 · attempt 2）

> **状态：中间态，不是最终结论。** 2026-12-20 02:20 领队通知：新开 t7 深度优化进程/启动项卡顿，
> 将改进程/启动项/分页代码；**暂停最终门禁/性能结论**，等 t7 完成后再跑最终回归。
> 本文件只做「已抓证据 + 已知初步读数 + 待复核清单」的交接，不作为通过/不通过依据。
>
> 本轮构建：HEAD `d92d725` + t6 工作树（`Resources/Info.plist` 0.7.0 / Build 3）。
> t7 合入后，**所有 R3/R8 性能与分页证据必须重测**；R1/R2/R4/R5/R6/R7 的几何证据可复用（若 t7 未动壳层）。

---

## 1. 门禁（历史，需 t7 后重跑）

`docs/qa/v07/logs/`（2026-12-20 01:49，pre-t7）：

| 项 | 结果 |
|---|---|
| `swift build` 干净构建 | exit 0，**warning 0** |
| `swift test` | exit 0，**142 tests / 0 failures** |
| `build_app.sh` | exit 0，warning 0，`build/MacToolbox.app` |
| codesign | exit 0，adhoc，Designated Requirement 满足 |
| DMG | `dist/SysBox-0.7.0.dmg` 5.0 MB，`hdiutil verify` CRC32 VALID |

> t7 改动后这 5 项全部失效，必须重跑；报告里只能引用重跑结果。

## 2. 已抓证据清单（按判据）

| 判据 | 状态 | 证据 | t7 后是否需重抓 |
|---|---|---|---|
| R1.1 页头 52pt | 初步通过 | `data/ax-page-*.txt`（8 页，内容区 top=52）、`data/frames-header.txt` | 几何可复用；截图建议重抓 |
| R1.2 标题 x=46±1 | 初步通过 | 同上：8 页标题相对内容左缘 **46**，极差 0 | 同上 |
| R1.3 标题无高亮 | 待复核 | `data/r1-3-titlehi.txt`（尚未对 v0.7 截图跑） | 重抓后跑 `titlehi.py` |
| R1.4/R1.5 静止无横线 / 滚动后 1pt 线 | 待复核 | `shots/R1-overview-1440x900-rest/scrolled.png` **未生成**（被暂停） | **需补** |
| R1.6 无 ToolbarItem | 通过 | `data/r1-6-toolbar.txt`：两处 grep 均 **0**；`toolbar = nil` 存在 | 代码若未动可复用 |
| R1.7 交通灯 | 部分 | 依赖截图；点击未验证（后台禁止） | 重抓截图 |
| R2.1 单一页头 | 初步通过 | 8 页 dump：页头区仅 1 个标题文本 | 可复用 |
| R2.2 二级头 44pt（5 页） | 代码通过 / AX 未直接量到 | `data/r2-code.txt`：`SBPageSubheader` 44pt，用于进程/启动项/网络/系统工具/权限 | 若 t7 动这三页则重验 |
| R2.3 二级头 padding 24 | 部分 | t6 交付记录：说明文本 x=内容左缘+24、按钮右缘=窗口右缘−24 | 同上 |
| R2.4 无二级头 3 页 20pt | **疑似不达标（待复核）** | 首内容元素 y：总览 **72**（20pt ✓）、Wi-Fi **72**（✓）、**代理 92（40pt）** | 需 t7 后复核是否仍 40pt |
| R2.5 分段不在页头 | 通过 | 页头带内无分段控件 | 可复用 |
| R2.6 5 页二级头一致 | 待量 | 5 页首内容均 y=60（二级头内 8pt） | 同 R2.2 |
| R3.1 50/页 + 25/50/100 | 初步通过 | `data/ax-pagination.txt`：`每页 50 条`、`本页 50 行` | **重测**（t7 改分页） |
| R3.2 sticky 分页栏 | 初步通过 | 滚动前后「下一页」frame 恒为 [973,826]、页码框 [864,829] | **重测** |
| R3.3 只渲染当前页 | 初步通过 | `countmatch "，PID "`=41 ≤50；footer「本页 50 行」；v0.7 无 `AXRow` | **重测** |
| R3.4 搜索重置 | **未完成** | AXValue 写入后 `AXConfirm` 未能提交搜索（SwiftUI 绑定不响应）；无键盘注入手段 | 需实现提供可测入口或记未验证 |
| R3.5 翻页 P95 ≤100ms | **未验证（口径受限）** | `data/timing-翻页.txt`：signpost 路径可用；n=20 min 67.8ms / mean 241 / p95 950ms，但含 AXPress 分发开销（AXPress 单次 ~0.35–0.45s），不能代表首帧 | **t7 若加 begin/end signpost 再测** |
| R3.6 翻页 footprint +10MB | 未测 | — | **需在新实例上测** |
| R3.7 帧率/搜索 <200ms | 未测 | xctrace 16.0 可用 | **需测** |
| R3.8 快捷键本体 | 未验证（后台禁止） | 代码 `.keyboardShortcut` + 分页按钮 `help` 明写「⌥←/⌥→」 | 保持未验证 |
| R4.1 四卡等宽等高 | **通过（pre-t7）** | 1440 展开 274/274/273/274 ×179；1180 209/209/208/209；960 展开 2×2 323/324 ×179；960 收起 196×4；宽极差 ≤1、高极差 0 | 若 t7 动 Overview 则重测 |
| R4.2 磁盘不特殊 + ≥148 | 通过 | 磁盘 273×179；代码 `minHeight: 156` | 同上 |
| R4.3/R4.4 CPU 口径与文案 | 通过 | `data/r4-code.txt`；AX value「系统级全部 CPU 占用…host_statistics 内核 tick 差分，0–100」 | 可复用 |
| R4.5 CPU 对 top 第二段 | **通过（pre-t7）** | `data/accuracy-cpu.md`：mean **4.73pp**、max 13.03pp、9/10 组 ≤8pp；host tick mean 3.80%；内存 0.04% | 若 t7 动采样则重测 |
| R4.6 进程单核口径 | 通过 | `data/r4-6-code.txt`、列头 tooltip | 可复用 |
| R5.1 默认 1440×900 | 通过 | `data/default-frame.txt`：干净状态启动 → **1440×900** | 可复用（若窗口代码未动） |
| R5.2 最小 960×700 | 通过 | 请求 900×600 → 钳制为 **960×700** | 可复用 |
| R5.3 最小窗不裁切 | 待复核 | `shots/R4-overview-960x700.png` 已抓，未逐项核 | 重抓后核 |
| R5.4 卡宽增长 ≥20% | 通过 | 1180 单卡 209 → 1440 单卡 274（+31%） | 可复用 |
| R5.5 断点 880/600 | 通过（pre-t7） | 960 展开 2×2、1180/1440 4 列；960 收起 4 列（内容宽 896，边界档） | 可复用 |
| R5.6 两态 | 已抓 6 组 | `data/ax-overview-*-collapsed.txt`、`shots/R4-overview-*` | 可复用 |
| R6.1 Wi-Fi 同列底边 | **通过（pre-t7，像素）** | 1440 scrolled：296/295（Δ1）、485/485（Δ0）；1180：296/295、504/504；未滚动 511/511 | 若 t7 动 Wi-Fi 则重测 |
| R6.2 2 列/1 列 | 通过 | 960 展开左右取样带一致 → 1 列；1180/1440 两列 | 可复用 |
| R7.1 rail 64 | 通过 | 收起后内容区 x 偏移 = **64**（1440/1180/960 三档）；8 图标 | 可复用 |
| R7.2 8 图标可切页 | **通过** | `data/ax-rail-switch.txt`：8/8 页头标题匹配 | 可复用 |
| R7.3 选中态 | 待目视 | `shots/R7-sidebar-1440x900-collapsed.png`（rail 截图已抓） | 重抓建议 |
| R7.4 安全区/采样按钮 | 部分 | `data/ax-rail-1440x900.txt`：采样状态按钮 [42,839 40x32]；交通灯区域截图可见 | 可复用 |
| R7.5 切换 + 快捷键 | 部分 | 页头按钮切换 64↔232 实测通过；快捷键/全屏/拖拽 → 未验证（后台禁止） | 保持未验证 |
| R7.6 AX 标签 | 通过 | 8 图标 desc=模块名、help=「切换到…」 | 可复用 |
| R8.1 进程图标 | 目视通过 | `shots/R8-processes-1440x900.png` + `R8-processes-1440x900-icons-zoom.png`：抖音行有真实图标；daemon 走 fallback | **t7 改动程页后重抓** |
| R8.2 启动项图标 | 目视通过 | `shots/R8-launchitems-1440x900.png` + `…-icons-zoom.png`：CrossDesk 等行有图标 | 重抓 |
| R8.3 缓存/后台加载 | 通过（代码） | `data/r8-3-code.txt`：LRU 512、async `iconData`、键=bundlePath | 可复用 |
| R8.4 深浅色 | **未完成** | 暗色实例未抓 | **需补**（后台独立实例） |
| R8.5 滚动/翻页 footprint | 未测 | — | **需测** |
| X1/X2 8 页冒烟/崩溃 | 部分 | 8 页截图 + dump 均有内容；崩溃检查未做 | **需补** |
| X3/X4/X5 性能不回退 | 未测 | — | **t7 后测** |

## 3. 本轮修掉的 harness 缺陷（重要，避免下轮踩坑）

| 缺陷 | 现象 | 修复 |
|---|---|---|
| `Int(NaN)` trap | 系统工具页 `dump` 必崩（EXC_BREAKPOINT/SIGTRAP） | 新增 `i()` 安全取整 + `axValue()` 先验 CFTypeID（`axv7/main.swift`） |
| 多实例抓错窗口 | `shots.sh` 默认取 `pgrep` 第一个 pid → 抓到另一个实例的旧画面（R7 折叠/展开截图曾字节相同） | 三个脚本支持 `SB_PID`；本轮全部显式传 pid |
| 计时单位错 | `timedpress` 把 ns 当 µs，ms 放大 1000 倍 | `ms = ns/1e6`、`elapsed_us = ns/1000` |
| 行数口径 | v0.7 无 `AXRow` | 新增 `countmatch`，用「，PID 」计数（41 ≤ 50） |
| 搜索无法提交 | AXValue 写入不触发 SwiftUI 绑定 | 新增 `confirmtext`（AXConfirm），本轮仍未能提交 → 记未验证 |
| 卡片几何（Wi-Fi） | AX 无卡片容器 | `cardruns.py`（画布空隙法）+ 说明「图像坐标=窗口相对」 |
| 页头测量口径 | 新壳层内容左缘 = 窗口x+侧栏，无 8pt 间隙 | `geoms.py --content-gap`（v0.7=0 / v0.6=8）+ 页头垂直中心 26±1 |

## 4. t7 完成后的最终回归待办

1. 重跑门禁（`gate.sh`）→ 更新 `logs/`。
2. 重抓 8 页 1440 截图 + R1 rest/scrolled 像素判定（`headerline.py`、`titlehi.py`）。
3. 重测 R3：行数、sticky、**用 t7 新增/既有 signpost 量 P95**、搜索时延、翻页 footprint（新实例，AX 前基线）。
4. 复测 R2.4 代理页 40pt 间距是否仍存在（疑似 P2，需在设计复核确认是否接受）。
5. 重抓 R8 进程/启动项图标（t7 改列表后必须重抓）+ 暗色页 + 抽屉 1180。
6. 性能：遮挡/前台 CPU（前台需另想办法，后台只能测遮挡态）、footprint、xctrace 帧率、崩溃检查。
7. 写 `docs/qa-v07-report.md`（R1–R8 逐条判定 + 未验证清单 + 限制），然后 complete t5。


---

## 5. 归档与 t9 收口计划（2026-12-20 03:25）

领队指出两个证据问题，已处理：

1. **构建混用**：01:48（pre-t7）与 03:02（post-t7）两个构建的截图/数据混在 `shots/`、`data/`、`logs/`。
   已将全部中间件移入 `docs/qa/v07/intermediate/2026-12-20-0302/`（含归档说明）；`shots/`、`data/`、`logs/` 已清空重建。
   **最终报告只用 t9 之后同一构建重采的证据。**

2. **R1-overview「scrolled」截图其实没滚动**：本轮实测两种后台滚动手段都不可用——
   - `axv7 axscroll down N`（对最宽 AXScrollArea 执行 `AXScrollDownByPage`）：返回 **ok=0/N**（动作不被执行）；
   - `axv7 scrollto <元素>`（`AXScrollToVisible`）：返回 result=0，但元素 y 不变（内容未滚动）。
   因此 R1.5（滚动 >4pt 后出现 1pt hairline）与 R3.2（sticky 分页栏滚动不变）**在后台无法取证**：
   只能给代码证据（`SBPageHeader` 滚动阈值判定、分页栏在 ScrollView 之外），并在报告里标「未验证（后台无法滚动）」。
   若 t9 希望这两条也有截图证据，需要一个可后台触发的滚动入口（例如 AX 可执行的自定义动作或调试开关）。

3. **t9 修复项**：Wi-Fi 第二行卡片 header 差 8pt（实测「信道拥塞分布」y=572 vs「附近网络」y=580）。
   t9 后验收：第二行两卡 header 文本 y 相等（±1），并补测第二行底边（若视口裁切，改用更高窗口仅作辅助证据并标注）。
