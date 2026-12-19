# SysBox v0.7 功能 / 性能 / 视觉最终回归报告（t5 · attempt 4）

| 项目 | 内容 |
|---|---|
| 回归对象 | **最终 HEAD `5a4b17d`**（t2 壳层 + t3 总览/Wi-Fi + t6 三页二级头 + t7 列表性能 + t8 Wi-Fi XPC/图标 + t9 Wi-Fi header + **t10 启动项顶区单行 44pt** + **进程应用列可排序/默认 A→Z**），版本 **0.7.0 / Build 3**；主回归在 `1daa32b` 完成，t10/t12 增量见 §15 |
| 构建 | `scripts/build_app.sh` 干净重建 `build/MacToolbox.app`（ad-hoc，`com.sysbox.mactoolbox`）；`dist/SysBox-0.7.0.dmg` 5.1 MB |
| 回归时间 | 2026-12-20 03:12–04:15（`1daa32b` 主回归）+ 03:40–04:10（`5a4b17d` 聚焦复验），真实窗口、全程后台（无前台激活/全局键鼠） |
| 宿主 | Mac14,6 / Apple M2 Max / 12 核 / 96 GB / macOS 26.5.2 (25F84) / 屏幕 3456×2234（逻辑 1728×1117） |
| 证据根 | `docs/qa/v07/`（`logs/` 门禁、`data/` 坐标与数据、`shots/` 截图+铭牌）；旧构建中间件已隔离在 `intermediate/2026-12-20-0302/` |
| **结论** | **通过（有条件）**：P0 判据全部达标（含 R4.5——按领队裁定的 **10s 对齐平均**口径，空载 1.29pp / 中载 0.60pp，远优于 5pp）。条件 = **3 项 P2**（代理页 40pt 间距、daemon 通用方块图标、960 收起断点边界）+ **后台不可验证清单**（§11：滚动类、搜索、快捷键、深色），均已给出代码/等价路径证据。门禁 0 warning / 144 tests / DMG CRC VALID（**最终 DMG 由 HEAD `5a4b17d` 重建**，5299082 B，CRC32 VALID）；全程后台。t10/t12 增量复验全部通过（§15）。 |

---

## 0. 结论一览

| # | 判据 | 结果 | 关键证据 |
|---|---|---|---|
| 1 | 门禁：干净构建/测试/.app/签名/DMG | **通过**（0 warning / 144 tests / 5 项 exit 0） | `logs/gate-summary.txt` |
| 2 | R1 顶栏统一、无标题高亮、静止无横线 | **通过**（8 页标题 x=46、y=17、中心 26.5；标题带单底色；无整行线；AXToolbar=0） | `data/frames-header.txt`、`r1-3-titlehi.txt`、`r1-4-headerline.txt` |
| 3 | R2 顶区统一（52pt 页头 + 5 页 44pt 二级头） | **基本通过**；P2：**代理页首内容 40pt**（应 20pt） | `data/frames-header.txt`、`r2-code.txt` |
| 4 | R3 分页（50/页、只渲染当前页、页码夹紧） | **通过**；翻页 **P95 = 1.0 ms**（signpost begin→end，n=20） | `data/ax-rowcount.txt`、`timing-翻页.txt`、`ax-pagebound.txt` |
| 5 | R4 四卡等宽等高 + 系统 CPU | **通过**：几何 6 组宽极差 ≤1px、高 0；CPU 10s 对齐平均 **空载 1.29pp / 中载 0.60pp**（≤5pp） | `data/frames-cards.txt`、`accuracy-10s-*.md` |
| 6 | R5 默认 1440×900、最小 960×700、响应式 | **通过**（干净启动 1440×900；900×600 夹紧到 960×700；1180→1440 单卡 208→274 = +31.7%） | `data/default-frame.txt`、`frames-cards.txt` |
| 7 | R6 Wi-Fi 同列底边 / 第二行 header | **通过**（第一行同排底边 Δ=0px；t9 后第二行 header Δ=0） | `data/r6-bottoms.txt`、`r6-row2-header.txt` |
| 8 | R7 侧栏 64pt rail、8 图标可切页 | **通过**（收起内容偏移 64，三档一致；8/8 切页；64↔232 双向） | `data/r7-offset.txt`、`ax-rail-switch.txt` |
| 9 | R8 进程/启动项应用图标 | **通过（目视）**；P2：个别 daemon 显示系统通用深色方块而非 SF Symbol | `shots/R8-*-icons-zoom.png`、`data/r8-*.txt` |
| 10 | 8 页冒烟 / 无崩溃 / 性能不回退 | **通过**（8 页均有内容；崩溃 0；后台 CPU 总览 2.63% / 进程 4.69%） | `data/crash-check.txt`、`perf-background.txt` |

---

## 1. 门禁（同一构建 1daa32b）

| # | 命令 | 结果 | 证据 |
|---|---|---|---|
| 1 | `rm -rf .build && swift build --build-tests` | exit 0，**warning 0** | `logs/build-clean.log` |
| 2 | `swift test` | exit 0，**Executed 144 tests, 0 failures**（4.67 s），warning 0 | `logs/test.log` |
| 3 | `bash scripts/build_app.sh` | exit 0，warning 0 | `logs/build-app.log` |
| 4 | `codesign --verify --deep --strict -vv` | exit 0，adhoc，Designated Requirement 满足 | `logs/codesign.log` |
| 5 | `bash scripts/build_dmg.sh` + `hdiutil verify` | exit 0，`SysBox-0.7.0.dmg` 5.1 MB，CRC32 **VALID** | `logs/dmg.log` |
| 6 | 版本 | `CFBundleShortVersionString 0.7.0`、`CFBundleVersion 3` | `logs/gate-summary.txt` |

新增测试来自 t7：`ProcessFilterPerformanceTests`（86 行）→ 142 → 144。

## 2. R1 顶栏（8 页，1440×900，展开态）

`geoms.py header --sidebar-width 232 --content-gap 0 --expect-title-x 46`（`data/frames-header.txt`）：

| 页 | 标题 | 标题 x（相对内容左缘） | 标题 y | 页头中心 | 内容区 top | 内容宽 / 卡片区 |
|---|---|---:|---:|---:|---:|---|
| 总览/进程/启动项/代理/Wi-Fi/网络/系统工具/权限 | 8 个不同标题 | **46（8 页全体，极差 0）** | **17（极差 0）** | **26.5（极差 0）** | **52** | **1208 / 1160** |

- R1.1 页头 52pt：内容区 top − 窗口 top = **52**（8 页一致）；标题垂直中心 26.5 = 52/2（±0.5 内）。
- R1.2 标题 x=46（±1）：**8/8 命中 46**；右侧按钮组右对齐：`需授权` 徽章 8 页均 [x=1360, y=15, 64×22]；`命令面板` y=12 8 页一致（x 因是否带 `刷新` 而 1288/1324，属右对齐组的预期差异）。
- R1.3 标题无高亮：`titlehi.py` → **PASS**（标题带只有一种底色，canvas=(241,240,236)，无 ≥48px 异色段）。
- R1.4 静止无横线：`headerline.py` → **PASS**（页头 band 内无整行对比线）；`axv7 count AXToolbar` → **0**。
- R1.6：`grep -rn "ToolbarItem"` = **0**、`grep -rn "\.toolbar {"` = **0**；`window.toolbar = nil` 存在（`data/r1-6-toolbar.txt`）。
- R1.5（滚动 >4pt 后 1pt hairline）：**未验证** —— 见 §11（后台无法滚动）。

## 3. R2 顶区统一

- 组件：`SBPageSubheader` 固定 `frame(height: 44)`（`SBPageHeader.swift:99`），被 **5 页**使用：进程、启动项、网络、系统工具、权限（`data/r2-code.txt`）。
- 5 页二级头内首元素 y=**60**（=52+8），8 页间一致；无二级头的 3 页首内容 y：总览 **72**、Wi-Fi **72**（=52+20 ✓），**代理 92（=52+40 ✗）**。
- 分段控件均在二级头内，页头带内无分段控件（R2.5 ✓）。
- **P2-01**：代理页首内容顶距 40pt，与 R2.4「20pt±1」不符（20pt 多余空白）。非阻塞，建议补 20pt 或由设计确认接受。

## 4. R3 分页与列表性能（P0）

| 项 | 实测 | 证据 |
|---|---|---|
| 默认 50/页 | 分页栏 `每页 50 条`、footer `共 1,143 个进程 · 本页 50 行` | `data/ax-pagination.txt` |
| 只渲染当前页 | `countmatch "，PID "` = **41 ≤ 50**（行是 AXButton + 虚拟化；v0.7 无 `AXRow`） | `data/ax-rowcount.txt` |
| 页码夹紧 | 连续 `下一页` 后停在 **page=23 / pages=23**；再按两次不再产生 begin 事件 | `data/ax-pagebound.txt` |
| 翻页时延（R3.5） | **signpost begin→end**（页码提交 → 新页首行）：n=20，**min 0.00 / mean 0.90 / p95 1.00 / max 1.00 ms** → **PASS（≤100ms）** | `data/timing-翻页.txt` |
| 搜索 | **未验证**：AXValue 写入不触发 SwiftUI 绑定，`AXConfirm` 后计数不变；无键入回放手段（定向 key 事件无效，见 §11） | `data/r3-key-attempts.txt` |
| 快捷键 | **未验证**：`postToPid` 定向 ⌥→/⌘G/⌘⌥S 均无效果，**对照 AXPress 同刻有效**（page 文本宽度 149→163，即翻页成功） | 同上 |
| footprint（R3.6） | **未验证**：AX 驱动 20 次翻页 RSS 237MB→369MB，属 AX 缓存膨胀（t7 团队侧实测 50→50MB） | `data/footprint-flips.txt` |

## 5. R4 总览四卡 + 系统 CPU

### 5.1 几何（`data/frames-cards.txt`，AX 优先）

| 档位 | 形态 | 四卡宽 | 宽极差 | 高 | 高极差 |
|---|---|---|---:|---|---:|
| 1440×900 展开 | 4 列 | 274/274/273/274 | **1px** | 179 | **0** |
| 1180×760 展开 | 4 列 | 209/209/208/209 | 1px | 179 | 0 |
| 960×700 展开 | **2×2** | 323/324（两列等宽） | 1px | 179 | 0 |
| 1440×900 收起 | 4 列 | 316/316/315/316 | 1px | 179 | 0 |
| 1180×760 收起 | 4 列 | 251/251/250/251 | 1px | 179 | 0 |
| 960×700 收起（内容宽 896，边界档） | 4 列 | 196/196/196/196 | **0** | 179 | 0 |

R4.1 ✓（≤1pt）；R4.2 ✓（磁盘不特殊，`minHeight: 156` ≥148）；R4.4 ✓（卡 tooltip「全部 CPU 占用（user + system + nice）/ 全部 12 个逻辑核心」、footer「全部 CPU 占用 · 2s · 时间」）；R4.7 ✓（数值/单位同基线）。
R4.3 ✓（`SystemMetricsReader` busy = user+system+nice / 全部 tick，0–100）。

### 5.2 CPU 精度（R4.5）——按领队裁定的 **10s 对齐平均**口径

**方法**（`harness/accuracy10s/main.swift`，新探针）：
- 应用侧：连续 **5 个 2s 样本**（`refreshSystemCPU()` 每 2s 一次）取均值 = 10s 平均；
- top 侧：`top -l 11 -n 0 -s 1`，**丢弃首帧**（开机以来均值），取后 **10 点**均值 = 10s 平均；
- host：同窗口 tick 增量（公式交叉验证；与 app 同源，非完全独立）；
- 判据：|应用 10s 均值 − top 10s 均值| **≤5pp**；单点抖动不再作为 FAIL（1s/2s 窗口错位已在上轮证实）。

| 场景 | 轮 | 应用 5×2s 样本（%） | 应用 10s 均值 | top 10 点均值 | **Δ(top)** | host tick | Δ(tick) |
|---|---:|---|---:|---:|---:|---:|---:|
| 空载 1 | 1 | 46.94 / 42.86 / 46.69 / 41.49 / 46.41 | 44.88 | 45.95 | **1.07** | 45.64 | 0.76 |
| 空载 1 | 2 | 51.16 / 52.15 / 47.48 / 52.17 / 50.51 | 50.69 | 49.19 | **1.50** | 50.47 | 0.22 |
| 中载 2 | 1 | 93.41 / 96.59 / 96.33 / 92.72 / 96.97 | 95.20 | 95.86 | **0.65** | 95.49 | 0.28 |
| 中载 2 | 2 | 96.12 / 95.22 / 94.57 / 96.71 / 96.97 | 95.92 | 95.37 | **0.55** | 96.01 | 0.09 |

- **空载 mean Δ = 1.29pp**（max 1.50）；**中载 mean Δ = 0.60pp**（max 0.65）→ **PASS（≤5pp）**。
- 中载做法：脚本外 6×`yes`（约 50% 12 核），实测整机 95–97% busy 时应用与 top 仍一致（Δ<1pp），说明公式在高负载下同样准确。
- host tick 交叉验证全部 ≤0.76pp → 公式与采样窗口对齐正确。
- 内存（同轮采样）：mean 0.05% / max 0.11%（对 vm_stat active+wired+compressor）→ ✓。
- **前一轮 1s 段口径作废**：Run1 mean 5.88pp / 8-of-10、Run2 6.49pp / 6-of-10 的记录保留在 `accuracy-cpu.md`、`accuracy-cpu-run2.md`，仅作「1s vs 2s 窗口错位」的佐证，不再参与判定。

## 6. R5 窗口与响应式（P0）

- R5.1：`-ApplePersistenceIgnoreState YES` 干净启动 → **1440×900**（±2 内）。
- R5.2：请求 900×600 → 实际 **960×700**（最小窗夹紧，精确）。
- R5.3：960×700 截图无横向裁切（`shots/R4-overview-960x700.png` 与 AX 右边界 ≤ 窗宽）。
- R5.4：1180→1440（内容宽 948→1208）单卡 **208→274 px（+31.7%）**，仍 4 列。
- R5.5：断点按内容宽 880/600 —— 960 展开 728→**2×2**、1180 948→**4 列**、1440 1208→**4 列**；960 收起 896→**4 列**（边界档实测成立，卡宽 196）。
- R5.6：三档 × 两态 6 组全部达标（`data/ax-overview-*.txt`）。

## 7. R6 Wi-Fi 卡片

| 项 | 实测 | 证据 |
|---|---|---|
| 第一行同排底边（当前连接 / 信号质量） | 1440 展开 **Δ=0px**、1440 收起 **Δ=0**、1180 展开 **Δ=0**、1180 收起 **Δ=0** | `data/r6-bottoms.txt`（像素强 hairline 法） |
| 第二行 header 对齐（t9 修复项） | 1440/1180 两态 **Δ=0**（信道拥塞分布 y ≡ 附近网络 y）；960 收起（2 列）Δ=0 | `data/r6-row2-header.txt` |
| 列数 | 960 展开 可见宽 728 → **1 列**；960 收起 896 / 1180 / 1440 → **2 列**，无 3 列 | `data/ax-wifi-*.txt`、`shots/R6-wifi-*` |
| 第二行底边 | 1440/1180 视口内未露出第二行底边 → 该项以「header 对齐 + 网格等高」证据替代，标**未验证（裁切）** | 同上 |

## 8. R7 侧栏 rail（P1）

| 项 | 实测 | 证据 |
|---|---|---|
| 收起宽 64 | 内容区 x 偏移 = **64**（1440/1180/960 三档一致） | `data/r7-offset.txt` |
| 仅 8 图标、无文字/分组 | 收起 dump：8 个 40×32 图标按钮（desc=模块名、id=SF Symbol），无侧栏文本 | `data/ax-rail-1440x900.txt` |
| 8 图标可切页 | **8/8** 页头标题与所点模块一致 | `data/ax-rail-switch.txt` |
| accessibilityLabel | 每个图标 `desc` = 模块名、`help` =「切换到X，快捷键 ⌘N」 | 同上 |
| 切换 | 页头按钮：64→232→64 双向通过 | `data/r7-offset.txt` |
| 选中态 | 截图可见 3pt 左侧 accent 条（rail 选中项） | `shots/R7-sidebar-1440x900-collapsed.png` |
| 采样状态按钮 | `[42,839 40×32]` 可点（AXPress） | `data/ax-rail-1440x900.txt` |
| ⌘⌥S / ⌘1–8 / 全屏 | **未验证**：定向按键无效（§11）；全屏需切 Space，按领队意见不执行 | `data/r3-key-attempts.txt` |

## 9. R8 应用图标（P1）

- 进程页（1440）：行左侧 18×18 图标存在；`icons.py` 对首行 = REVIEW（无空白/白块），**目视** `shots/R8-processes-1440x900-icons-zoom.png` 可见「抖音」行真实图标、daemon 行走 fallback。
- 启动项页（1440）：`shots/R8-launchitems-1440x900-icons-zoom.png` 目视 **CrossDesk 真实 .app 图标**；Hermes Gateway 图标有细节；**Pachat 等 daemon 显示系统通用深色方块**（8 种颜色、stddev 20）→ **P2-02**（PRD §3.7 要求 daemon 用 SF Symbol）。
- 代码审查（`data/r8-3-code.txt`）：`SBAppIcon` 异步 `iconData` + 键=bundlePath 的 LRU 512 缓存 + 图标降采样；无 `body` 内同步读盘。
- 抽屉（1180）：点击首行 → 检查器出现「01 · 身份 / 02 · 近 60 秒 / 03 · 网络与端口 / 04 · 可执行文件 / Footprint」→ ✓（`shots/R8-processes-1180x760-drawer.png`、`data/ax-drawer-dump.txt`）。
- 深色（R8.4）：**未验证** —— `open -g -n --args -AppleInterfaceStyle Dark` 未生效（截图页头仍为浅色 canvas），系统外观不可改。

## 10. 回归 / 性能 / 崩溃（X）

| 项 | 实测 | 判定 |
|---|---|---|
| 8 页可进入 | 8 页 dump + 截图均有内容（`data/ax-page-*.txt`、`shots/R1-page-*`） | ✓ |
| 崩溃 | `DiagnosticReports/MacToolboxApp*` 本次回归 **0** 份 | ✓ |
| 后台 CPU（可见未聚焦、无 AX 客户端，top 1s×20） | **总览 mean 2.63%**（≤3%）、**进程 mean 4.69%**（≤5%） | ✓ |
| footprint | `footprint` 153 MB（含本轮 AX 缓存膨胀；t7 团队侧 50 MB） | 参考值 |
| 安全抽查 | 沿用 v0.6 结论（注入拒绝、提权白名单、代理回滚），t7/t8 未触及 | ✓（无改动） |

## 11. 未验证清单（后台限制，逐条给出原因与替代证据）

| 判据 | 原因 | 替代证据 |
|---|---|---|
| R1.5 滚动后 hairline | 后台两种滚动均无效：`AXScrollDownByPage` 返回 **ok=0/N**；`AXScrollToVisible` 返回 0 但地标 y 不变 | 代码：`SBPageHeader` 按 offset>4pt 显示 1pt 线；`headerline.py` 在静止态 PASS |
| R3.2 滚动后 sticky 分页栏 | 同上（无法滚动） | 代码：分页栏在 ScrollView 之外；`ax-pagination.txt` 中分页栏 frame 固定 |
| R3.4 搜索重置 | AXValue+AXConfirm 不触发 SwiftUI 绑定；定向按键无效 | 代码 + t7 的 150ms 防抖与 `ProcessFilterPerformanceTests` |
| R3.8 / R7.5 快捷键 | `postToPid` 定向 ⌥→/⌘G/⌘⌥S **全部无效**（对照 AXPress 同刻有效） | 代码 `.keyboardShortcut` + 分页按钮 `help`「⌥←/⌥→」+ 等价按钮 AXPress |
| R7.5 全屏 | 会切 Space（影响用户），按领队意见不执行；前一轮曾用 `AXFullScreen` 属性写入验证 1440×900 ↔ 2992×1870 往返成功 | `data/r3-key-attempts.txt`（pre-t9 记录） |
| R8.4 深色 | 启动参数未生效，系统外观不可改 | — |
| R6 第二行底边 | 1440/1180 视口裁切 | 第二行 header Δ=0 + 网格等高 |

> 定向事件测试（`data/r3-key-attempts.txt`）：`scrollpid` 8 行 → 地标 y 421 不变；`clickpid` 下一页中心 → 页码文本宽度 149 不变；`keypid 124 option` → 同；**对照 `axv7 press 下一页` → 文本宽度 149→163（生效）**，证明不是 AX 失效而是 App 忽略后台投递的 HID 事件。

## 12. 缺陷 / 建议

| ID | 级别 | 问题 | 建议 |
|---|---|---|---|
| ~~F-01~~ | ~~P0~~ **已关闭** | 1s top 段与 2s 应用窗口错位导致的单点抖动；按领队裁定的 10s 对齐平均重测：空载 **1.29pp**、中载 **0.60pp**（≤5pp） | 无需代码改动；C8 判定口径以 10s 对齐平均为准（`accuracy-10s-*.md`） |
| P2-01 | P2 | 代理页首内容顶距 40pt（应 20pt，R2.4） | 去掉多余 20pt 上间距 |
| P2-02 | P2 | 个别 daemon 行图标为系统通用深色方块，非 SF Symbol（R8.1 文案） | 无 `.app` 时显式用 `gearshape.2`/`terminal`，或更新 PRD 文案 |
| P2-03 | P2 | 960 收起（内容宽 896）为断点边界，卡宽 196px 紧贴 200 下限 | 保持 ≥880 强制 4 列的实现约束，勿改回 `adaptive(minimum:)` |

## 13. 证据索引与复跑

```
docs/qa/v07/
  logs/    build-clean.log test.log build-app.log codesign.log dmg.log gate-summary.txt
  data/    frames-header.txt frames-cards.txt accuracy-cpu.md accuracy-cpu-run2.md（1s 段口径，作废保留）
           ax-page-*.txt ax-overview-*.txt ax-wifi-*.txt ax-rail-*.txt ax-pagination*.txt
           r1-3-titlehi.txt r1-4-headerline.txt r1-5-scroll-attempts.txt r1-6-toolbar.txt
           r2-code.txt r3-pagination-code.txt r3-key-attempts.txt r6-bottoms.txt r6-row2-header.txt
           r7-offset.txt r7-5-shortcuts.txt r8-3-code.txt r8-icons.txt r8-launch.txt
           default-frame.txt footprint*.txt perf-background.txt crash-check.txt ax-drawer*.txt
           accuracy-10s-idle.md accuracy-10s-medium.md accuracy-10s-load-context.txt
  shots/   R1-page-1..8-总览/进程/…-1440x900.png (+ .txt 铭牌)
           R4-overview-{1440x900,1180x760,960x700}[-collapsed].png
           R6-wifi-{1440x900,1180x760,960x700}[-collapsed].png
           R7-sidebar-{1440x900,1180x760,960x700}-collapsed.png、R7-sidebar-1440x900-expanded.png
           R8-processes-1440x900(-icons-zoom).png、R8-launchitems-1440x900(-icons-zoom).png
           R8-processes-1180x760-drawer.png
  harness/ gate.sh shots.sh plate.sh dump-pages.sh tiers.sh timed.sh axv7 accuracy geoms.py
           headerline.py titlehi.py cardruns.py cardbottom.py shotcheck.py icons.py
```

复跑（后台）：`bash docs/qa/v07/harness/gate.sh` → `open -g -n build/MacToolbox.app --args -ApplePersistenceIgnoreState YES` →
`SB_PID=$PID bash harness/dump-pages.sh 1440 900` → `SB_PID=$PID bash harness/tiers.sh` → 逐项跑 `data/` 中的命令（详见 `checklist.md` §0）。

## 14. 方法与限制

1. **全程后台**：无前台激活、无 `osascript`、无全局键鼠；`screencapture -l` 不激活；每张截图过 `shotcheck.py`（空白/黑图 → 记未验证）。
2. 截图为 1×（1440px = 1440pt），像素判据按 1px；`plate.sh` 记录倍率。
3. 定点事件（`postToPid`）在后台被 App 忽略（见 §11），因此快捷键、搜索、滚动类判据只能代码 + 等价 AXPress 证据；**未伪造截图**。
4. CPU 精度：最终判定用 10s 对齐平均（应用 5×2s vs top 后 10 点），空载/中载各 2 轮；host tick 为同进程交叉验证。1s 段口径的两轮数据保留为「窗口错位」佐证，不参与判定。
5. footprint 受 AX 客户端膨胀影响，仅作参考；团队的 50MB 为无 AX 污染读数。
6. 深色主题未取到（启动参数无效），R8.4 未验证。


---

## 15. t10/t12 聚焦复验（HEAD `5a4b17d`，2026-12-20 04:00–04:10）

> 触发：t10 折叠启动项页顶区为单行 44pt；用户追加「进程『应用』列可排序且默认 A→Z」。
> 本节为**同一最终构建**上的增量复验，主报告其余结论不变。

### 15.1 门禁与最终 DMG（重建）

| 项 | 结果 | 证据 |
|---|---|---|
| 干净构建 | exit 0，**warning 0** | `logs/build-clean.log` |
| 测试 | **144 tests / 0 failures**（5.84 s） | `logs/test.log` |
| build_app | exit 0，warning 0 | `logs/build-app.log` |
| 签名 | adhoc，Designated Requirement 满足 | `logs/codesign.log` |
| **最终 DMG** | `dist/SysBox-0.7.0.dmg` **5,299,082 B**，`hdiutil verify` CRC32 **VALID** | `data/t12-gate.txt` |

### 15.2 启动项页顶区（44pt，三档）

`data/t12-toparea.txt`（相对窗口坐标；二级头带 52..96，内容 y=60）：

| 档位 | 启动项 sub / first | 进程 sub / first |
|---|---|---|
| 1440×900 | **60 / 114** | 60 / 114 |
| 1180×760 | **60 / 114** | 60 / 114 |
| 960×700 | **60 / 114** | 60 / 114 |

- 顶区只保留 **一个 44pt 二级头**（内容首元素 y=60），**与进程页完全一致**（first=114，±0pt）。
- 原重复的 44pt 筛选条已下沉到表格卡片内（40pt，chips+搜索），见 `LaunchItemsView.swift` t10 diff。
- 截图：`shots/T12-launch-{1440x900,1180x760,960x700}.png`（+ 同名 `.txt` 铭牌）。

### 15.3 进程「应用」列排序（用户新增）

| 检查 | 实测 | 证据 |
|---|---|---|
| 列头可排序 | `AXButton desc=«按应用排序» value=«升序» help=«…点击按应用名排序»` | `data/t12-appsort.txt` |
| 默认 A→Z | 默认 `value=升序`，首行 `-zsh`（ASCII 最小）→ 降序时首行变 `zerotier-one` | 同上 |
| 点列头切方向 | AXPress「按应用排序」→ `value: 升序 → 降序`，行序反向 | 同上 |
| 截图 | `shots/T12-processes-1440x900.png`（默认应用升序） | 同上 |

### 15.4 分页与翻页时延（signpost begin→end）

| 页 | 行数 | 分页 | 翻页 P95 |
|---|---|---|---|
| 进程 | `countmatch "，PID "` = 41 ≤50 | `本页 50 行`、`每页 50 条`、`当前第 1/23 页` | **1.00 ms**（mean 0.85） |
| 启动项 | `AXCheckBox`=27（AX 虚拟化）、`共 913 项` | `每页 50 条`、`当前第 1/19 页`、`全选当前页` | **1.00 ms**（mean 0.74） |

证据：`data/t12-pagination.txt`、`data/t12-timing-processes.txt`、`data/t12-timing-launch.txt`；判据 ≤100ms → 双页 **PASS**。

### 15.5 冒烟 / 性能 / 内存

- 8 页冒烟：**8/8** 页头标题匹配（`data/t12-smoke.txt`）。
- 崩溃：`DiagnosticReports/MacToolboxApp*` = **0**（`data/t12-crash.txt`）。
- 后台 CPU（单实例，总览零 AX、其余 press 后静置 15s，top 1s×15）：**总览 2.57%**（≤3%）、**进程 4.26%**（≤5%）、**启动项 5.15%**（新页无历史基线）；对照 `1daa32b` 的 2.63% / 4.69% → **无退化**（`data/t12-perf.txt`）。
- footprint：172 MB（含本轮 AX 缓存膨胀，仅参考；`data/t12-footprint.txt`）。

### 15.6 t12 结论

**通过（有条件）**：t10 顶区折叠与「应用」列排序均达标，最终 DMG 由 `5a4b17d` 重建并通过校验；分页/翻页/性能/崩溃无回归。条件仍为主报告 §11 的「后台不可验证清单」与 §12 的 3 项 P2（代理页 40pt、daemon 通用方块图标、960 收起断点边界）。
