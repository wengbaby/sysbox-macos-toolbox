# SysBox 设计验收走查报告（Design Review）

| 项目 | 内容 |
|---|---|
| 文档 | `docs/design-review.md` |
| 版本 | v1.0（设计验收走查） |
| 日期 | 2026-12-19 |
| 作者 | UI Designer（Workbuddy 专家团队 · ui-designer） |
| 被验对象 | `build/MacToolbox.app` v0.5.0（Build 1，ad-hoc）· 当前运行窗口 1180 × 760 · macOS 26.5.2 (25F84) / Apple M2 Max / arm64 |
| 上游依据 | [design-system.md](design-system.md) v1.0、[motion-spec.md](motion-spec.md) v1.0、[PRD](2026-12-19-macos-toolbox-prd.md) §6.5 / AC-12、[Gemini 设计评审](2026-12-19-sysbox-gemini-design-tech-review.md) 领队采用结论、[QA 报告](qa-report.md) |
| 证据范围 | 39 张既有截图（`docs/qa/shots/live-*.png` / `shell-*.png` / `page-*.png` / `overlay-*.png` / `sheet-confirm-admin.png` / `panel-menubar.png`）+ QA 复验当前构建的 11 张 `docs/qa/rerun/shots/r2-*.png`；另在本次会话 04:41–04:43 对**当前构建**重新截取 8 张运行窗口图（7 个页面，总览两次）逐页复核（临时文件，未入库）；`Sources/MacToolboxApp/**/*.swift` 源码走查 |
| 走查方法 | 真实截图目视 + 截图像素取色/对比度复算 + 源码实现核对 + 当前构建窗口复核；静态截图无法验证的动效以源码为准，并在文中标注 |
| **结论** | **有条件通过（Conditional Pass）**：品牌视觉与核心页面已落地，**P0 = 0**、P1 = 5、P2 = 16；完成 §5 的 P1 修复并刷新证据索引后，可转为正式通过 |

---

## 0. 结论摘要

### 0.1 一句话

「精密仪表台」不是 PPT 概念——暖纸白 / 阳极氧化石墨、校准琥珀、磷光青、等宽读数、通道编号、Signal Rail、脉冲标都真实落在界面里，空状态与权限降级文案尤其完整；**当前主要问题不是审美方向，而是几处核心控件的状态表达与一处页面级的信号色过载**。

### 0.2 分项结论

| 验收维度 | 结果 | 说明 |
|---|---|---|
| 品牌 Precision Bench 落地 | **通过** | Pulse Mark、暖纸/石墨、琥珀/青、等宽读数、通道编号、Signal Rail 一致；无紫渐变 / 无玻璃拟态堆叠 |
| 颜色令牌一致性 | **通过** | `DesignTokens.swift` 与 design-system §2 逐项对齐；截图像素取色与实测对比度全部 AA |
| 字体层级 | **通过** | SF Pro + SF Mono；34/26/19/17/15/13/12/11/10 层级清晰；数字等宽 |
| 间距 / 圆角 / 材质 / 阴影 | **通过（有 1 项记录偏差）** | 24 pt 页面边距、16 pt 栅格、12 pt 卡片、8 pt 按钮稳定；E1 阴影改为单层（性能优化）需回写文档 |
| 侧栏 Signal Rail | **通过** | `matchedGeometryEffect` + reduceMotion 降级；选中底 / 轨道 / 琥珀图标三重表达 |
| 模块内状态保活 | **未通过** | `RootView` 用 `.id(app.selection)` 强制重建当前页，模块内 @State / 滚动 / 检查器状态切换后丢失（DR-22） |
| 卡片层级与 hover | **部分通过** | 卡片层级清楚；hover 已按 Gemini 评审改为「光学反馈」——**与 design-system / motion-spec 的 1.012 抬升不一致，需回写或恢复** |
| 深浅色对比度 | **通过（深色证据不全）** | 浅色 16.55:1 / 7.25:1；深色 14.83:1 / 5.43:1；控件描边 3.67:1；仅总览 / 进程 / 侧栏有深色截图 |
| 按钮 press / hover | **通过（代码级）** | `SBButtonStyle` 0.97 / 0.94 + 弹簧释放；静态截图不能验证，需录屏复核 |
| Toast / 命令面板 / 提权面板 | **通过** | 三态堆叠、错误持久、hover 暂停、⌘K 560 pt 面板、提权四要素齐全 |
| Wi-Fi 图表 | **通过（当前构建）** | 旧截图有 dBm/−30 重叠与裁剪（QA D-05），当前构建已修复并复核；当前 AP 三角悬浮待打磨 |
| 设置页 | **通过（小偏差）** | 8 标签 + 分组表单 + 琥珀 Signal Rail；标题 20 pt、窗口 900 × 592 与规范有偏差 |
| 空状态 / 权限降级文案 | **通过（亮点）** | 无假数据、无假成功；Wi-Fi 脱敏、FDA 跳过、代理凭据未实现、每进程网速不可用均如实说明 |
| 动效落地 | **部分通过** | 页面切换 / Signal Rail / Toast / 命令面板 / 图表描绘已落地；**数值滚动未启用**、卡片抬升被移除、呼吸点静态化、开关脉冲方向疑似反向 |
| 可访问性 | **通过（待真机辅助功能复核）** | 焦点环、VoiceOver 标签、状态三件套齐全；reduceMotion 覆盖较高；明暗对比达标 |

### 0.3 问题统计

| 级别 | 数量 | 定义 |
|---|---:|---|
| **P0** | **0** | 阻断设计验收、必须返工 |
| **P1** | **5** | 影响核心页面观感 / 状态可读性 / 品牌关键控件 / 模块状态保持，应在发布前修复或书面接受 |
| **P2** | **16** | 打磨项、文档偏差、证据覆盖与平台差异，可排入迭代 |

---

## 1. 走查范围、证据与方法

### 1.1 证据分层

| 层级 | 内容 | 使用方式 |
|---|---|---|
| A. 真实运行截图（阶段 B） | `live-01-overview`、`live-03-进程`、`live-04-启动项`、`live-05-代理`、`live-06-Wi-Fi`、`live-07-网络`、`live-08-系统工具`、`live-09-权限与审计`、`live-10-总览` | 验证真实窗口、真实数据、真实状态 |
| B. 离屏渲染（阶段 A） | `shell-*`（整窗 composite）、`page-*`（单页，含深色 / Wi-Fi 完整高度 / 设置）、`overlay-*`（Toast / 命令面板）、`sheet-confirm-admin`、`panel-menubar` | 覆盖其余页面、浮层与深色；侧栏为离屏拼接，非真实窗口 |
| C. 本次当前构建复核 | 04:41–04:43 对 PID 80235 窗口（1180 × 760，window id 2160）重新截取：总览、进程、Wi-Fi、网络、系统工具、启动项、设置（settings window 900 × 592，id 2258） | 用于区分「旧截图缺陷」与「当前构建已修复」；截图在 `/tmp`，未纳入仓库 |
| D. 源码 | `Sources/MacToolboxApp/DesignSystem/*`、`Components/*`、`Shell/*`、`Features/*` | 验证令牌、动效、hover/press、reduceMotion、文案与布局约束 |
| E. 对比度复算 | Python WCAG 相对亮度公式，对截图关键像素与令牌值复算 | 见 §3.2 |

### 1.2 关键限制（必须在读结论前知道）

1. **截图时效**：`live-*` 生成于 03:15–03:19，早于 t8（核心修复）与 t9（前端修复）的 04:36 构建。`live-03` 缺架构列、`live-06` 轴标签重叠 / 图表裁剪、`live-07` 网络 tab 首项被挤成「…」，均已在当前构建修复（本次复核与 QA `r2-*` 截图确认）。**这些旧截图不能作为当前构建的最终视觉证据**；QA 的 `docs/qa/rerun/shots/r2-*` 是当前构建的有效补充，但尚未进入 `docs/qa/README.md` 索引。
2. **静态截图不能验证动效**：press / hover 回弹、Toast 弹簧、Signal Rail 滑动、图表描线、numericText 滚动、reduceMotion 降级均以源码走查判断，未做录屏逐帧验证。
3. **深色覆盖不全**：仅有 `page-overview-dark`、`page-processes-dark`、`shell-sidebar-dark`、`shell-overview-dark`、`shell-processes-dark`；设置、代理、Wi-Fi、网络、工具、权限页、Toast、命令面板均无深色截图。
4. **宿主系统**：截图在 macOS 26.5.2 上采集，目标最低 macOS 14。当前窗口工具栏使用 macOS 26 的居中 Liquid Glass 标题胶囊，**macOS 14 的工具栏外观未被证据覆盖**。
5. **截图缩放**：`screencapture` 输出包含窗口阴影与 1× 像素；尺寸与设计 pt 需按窗口内容区换算，本文结论基于布局比例与源码常量，不做像素级 1:1 断言。
6. **非活跃窗口的开关会呈中性灰**：macOS 在窗口非 key 时会把开关开态轨道去色，本次 04:43 的设置截图即属此情况；04:44 后的 `docs/qa/rerun/shots/r2-07-launch.png` 在活跃窗口中明确显示琥珀开态，因此**不判定为 tint 缺陷**。后续截图务必保证目标窗口为 key。

### 1.3 逐页证据映射

| 页面 | 既有真实截图 | 当前构建复核 | 结论 |
|---|---|---|---|
| 总览 | `live-01-overview.png`、`live-10-总览.png`、`shell-overview.png`、`page-overview-dark.png` | ✅ | 有条件通过（状态行截断） |
| 进程 | `live-03-进程.png`、`shell-processes.png`、`page-processes-dark.png` | ✅ | 通过（架构列 / CPU 口径已修复；图标与口径位置打磨） |
| 启动项 | `live-04-启动项.png`、`shell-launch.png`、`page-launch.png` | ✅ | 有条件通过（来源分段溢出、开关着色） |
| 代理 | `live-05-代理.png`、`shell-proxy.png`、`page-proxy.png` | — | 通过（空状态重复插画 P2） |
| Wi-Fi | `live-06-Wi-Fi.png`、`shell-wifi.png`、`page-wifi.png`、`page-wifi-tall.png` | ✅ | 通过（旧截图缺陷已修复；AP 标记 P2） |
| 网络 | `live-07-网络.png`、`shell-network.png`、`page-network.png` | ✅ | 通过（tabs 已修复；接口卡细节 P2） |
| 系统工具 | `live-08-系统工具.png`、`shell-tools.png`、`page-tools.png` | ✅ | 有条件通过（橙色主按钮过载 P1） |
| 设置 | `page-settings.png` | ✅ | 通过（尺寸 / 标题 P2） |
| 权限与审计 | `live-09-权限与审计.png`、`shell-access.png`、`page-access.png` | — | 通过（标题截断 P2） |
| 浮层 | `overlay-toast-stack.png`、`shell-overlay-toast.png`、`overlay-command-palette.png`、`sheet-confirm-admin.png`、`panel-menubar.png` | — | 通过 |

---

## 2. 品牌与视觉系统落地核对

### 2.1 「精密仪表台」是否真的落地

**结论：是，且辨识度成立。** 去掉颜色后仍能通过「等宽读数 + 通道编号 + 刻度线 + 状态形状」认出 SysBox；恢复颜色后是「暖纸 / 石墨 + 一点琥珀 + 青轨迹」，不是蓝紫渐变模板。

| 签名元素 | 落地证据 | 评价 |
|---|---|---|
| **Pulse Mark 脉冲标** | 侧栏品牌头、菜单栏面板、空状态插画、关于页 | 实现为 `Canvas` 自绘（`SidebarView.swift:10-35`），小尺寸也清晰；是有效的品牌锚点 |
| **词标 SysBox** | 侧栏「Sys / Box」双色、设置窗口标题 | 「Box」用 `accent.text`；浅色琥珀 5.2:1，深色 9.0:1，成立 |
| **暖纸白 / 阳极氧化石墨** | 全部真实截图 | 浅色 `#F1F0EC` 底 + `#FBFAF7` 卡；深色 `#121416` 底 + `#1A1D20` 卡；无纯黑 / 纯白大面积 |
| **Calibration Amber** | 侧栏选中、主按钮、开关（应然）、图表端点、锁徽章 | 浅色 `#B5470B`、深色 `#FFAA6B` 用于文字；填充 `#F2711C` 配墨色字，像校准标签 |
| **Phosphor Teal** | Sparkline、存储条、信道图、网络吞吐箭头 | 只画数据，不抢选中 / 动作语义；这是执行得最克制的一项 |
| **通道编号** | `01 · CPU` / `02 · MEM` / `03 · DISK` / `04 · NET` | 总览四联卡完整；其他页面尚未使用编号，但未滥用 |
| **Signal Rail** | 侧栏选中行左侧 3 × 18 pt 琥珀胶囊 | 截图清晰；`matchedGeometryEffect` + reduceMotion 降级已在源码确认 |
| **刻度 / 点阵** | 分组表头 3 根小刻度、空状态点阵底、图表虚线网格 | 细节成立；分组表头实际用 3 根 1 × 6 pt 刻度（设计写 1 根 6 × 1 pt），属可接受演化 |
| **状态三件套** | 启动项：实心圆 / 半环 / 斜杠 / 三角 + 文字 + 色；网络：点 + 文字「已连接」 | 不只靠颜色；符合 PRD 6.5 |
| **空状态线稿** | 代理「还没有代理方案」、Wi-Fi「尚未扫描附近网络」 | 虚线圆角框 + 脉冲线 + 琥珀端点，与设计一致；无位图插画，包体友好 |

**扣分点**：系统工具页把琥珀用成了「每个动作都主按钮」，削弱了「唯一信号色」的克制感（见 DR-03）。

### 2.2 颜色令牌一致性

`Sources/MacToolboxApp/DesignSystem/DesignTokens.swift` 与 design-system §2 的语义色逐项一致，包括：

- `bg.canvas/surface/elevated/sunken`、`border.hairline/strong/control`、`text.primary/secondary/tertiary/disabled/onAccent/inverse`；
- `accent.fill/hover/pressed/text/focusRing/border/selection(for:)/glow(for:)`；
- `trace.primary/secondary/tertiary/quaternary/muted/grid(for:)`；
- 四组 `status.success/warning/danger/info` 的 text/bg/border/fill。

**像素取色复核**（真实截图，非令牌值）：

| 采样 | 实际像素 | 结论 |
|---|---|---|
| 浅色卡片底 | `#FBFAF7` | 与 `bg.surface` 一致 |
| 浅色主文字 | `#191B1D` | 与 `text.primary` 一致 |
| 浅色选中底 | `#FAF0DA`（12% 叠加近似） | 与 `accent.selection` 目标 `#FAEADD` 接近，偏差 ≤ 2% |
| 深色卡片底 | `#1B1D20` | 与 `bg.surface #1A1D20` 差 1 级，属渲染/压缩 |
| 深色主文字 | `#F2F0EB` | 与 `text.primary #F2F0EA` 一致 |
| 深色三级文字 | `#8C9399` | 与 `text.tertiary #8A939A` 一致 |
| 深色次级按钮描边 | `#6F767C` | 与 `border.control #6E767D` 一致 → 3.67:1 |
| 深色选中底 | `#372820` | 与 16% 琥珀叠加 `#3D2A1F` 接近 |

**记录偏差**：

- `bg.scrim` 实现为 `#0B0C0D @42%` / `#000000 @42%`，设计为浅 32% / 深 56%；命令面板背景压暗比规范更重，但仍清晰，可接受或回写。
- `text.inverse` 深色仍为 `#FBFAF7`（设计为 `#121416`）。这实际上是**正确选择**：危险实心按钮在深色下需要白字才能保持 4.95:1；应修正文档而非代码，并明确「`text.inverse` 仅用于浅色底上的反色文字，深色危险按钮用白字」。
- `SBStatusKind.accent.bg` 固定用 `selection(for: .light)` 的琥珀底（`SBControls.swift:34`），深色下未按 16% 解析；仅在「防休眠至」徽章等少数场景出现，P2。

### 2.3 字体与排版

| 项 | 规范 | 实现 | 截图观察 | 结论 |
|---|---|---|---|---|
| 界面字体 | SF Pro | `SBFont` 全部 `Font.system` | 中文标题 / 正文均为系统字体 | ✅ |
| 等宽读数 | SF Mono / `.monospacedDigit()` | `readoutXL/L/M` 使用 `.monospacedDigit()`；PID / 路径 / 端口用 `.monospaced` | 读数不跳动；PID、路径、命令为等宽 | ✅ |
| 字号层级 | 34 / 26 / 19 / 17 / 15 / 13 / 12 / 11 / 10 | `DesignTokens.swift:180-210` | 总览读数、卡片标题、正文、caption 层级清晰 | ✅ |
| 通道编号 | 10 pt 等宽大写 + 0.8 字距 | `SBOverlineText` / `SBFont.overline` | `01 · CPU` 呈仪表刻度感 | ✅ |
| 数字格式 | 负号 U+2212、单位 2 级降级、字节进位 | `SBFormat` 统一 | `−73 dBm`、`1.7 TB / 1.8 TB`、`1171.4 KB/s` 均正确 | ✅ |
| 截断 | 路径中间、名称尾部 | `ProcessesView` / `LaunchItemsView` 等 | 长用户名 / IPv6 使用尾部或中间截断，可接受 | ✅ |
| 字体族扩展 | 设计未列 `monoBadge` / `bodyMedium` / `captionMedium` | 实现新增 | 用于 11 pt 半粗等宽数值，可读性更好 | ✅（建议回写文档） |

**观察**：`SBReadout` 使用系统字体 + `.monospacedDigit()`，而非完整 SF Mono；对读数足够（数字等宽、字形亲和），符合 design-system §3.1 允许项。

### 2.4 间距、圆角、材质、阴影

| 项 | 规范 | 实现 | 截图/源码证据 | 结论 |
|---|---|---|---|---|
| 页面边距 | 左右 24、上 20、下 24 | `SBSpace.s6/s5/s4` | 总览、进程、Wi-Fi、工具页 24 pt 稳定 | ✅ |
| 栅格 | 12 列 / 16 gutter | `LazyVGrid` + `SBSpace.s4` | 四联卡 4 列、工具卡 3 列、接口卡 3 列 | ✅ |
| 圆角 | 卡片 12、按钮 8、弹窗 16、胶囊 full | `SBRadius` | 卡片 / 按钮 / 弹窗 / 胶囊一致 | ✅ |
| 描边 | 1 pt hairline / control 3:1 / focus 2.5 pt | `SBColor.border`、`sbFocusRing` | 深色按钮描边实测 3.67:1 | ✅ |
| 材质 | 仅壳层 / 浮层；内容实色 | 侧栏系统材质；Toast / ⌘K 用 material + 88% elevated；内容卡实色 | 截图无「玻璃卡片叠数据」 | ✅ |
| 阴影 E1 | 双层（5%/4%） | 单层 `0.06 / r5 / y2`（性能优化） | 截图卡片层次仍成立 | ⚠️ 记录偏差，建议回写 |
| 阴影 E2–E4 | 按层级递进 | `SBShadow.l2/l3/l4` | Toast / 命令面板 / 弹窗层次正确 | ✅ |
| 窗口 / 侧栏 | 最小 960×640；侧栏 200/232/280 | `.frame(minWidth:960,minHeight:640)`；实际侧栏 240 | 当前窗口 1180×760；侧栏在允许范围 | ✅ |
| 设置窗口 | 约 720×560 | 900×592（min 720×560） | 内容偏空，右侧留白较大 | ⚠️ P2 |

### 2.5 壳层与侧栏

- **侧栏**：Pulse Mark 20 pt + `SysBox` 15 pt 双色词标 + `v0.5.0` 版本胶囊；三组 Overline（监测 / 网络 / 系统）；行高 32；选中行「琥珀底 + Signal Rail + `.fill` 图标 + Semibold」；hover 显示快捷键；底部采样胶囊 + 设置行。与 design-system §5.2 基本一致。
- **Signal Rail**：`SidebarView.swift:288`（选中底）与 `:314`（rail）使用同一 `Namespace`、不同 id；选中变化由 `.animation(reduceMotion ? nil : SBMotion.snappy, value: app.selection)` 驱动；减少动态效果时改用逐行独立 id，退化为淡入 / 瞬时高亮。实现优于文档预期（文档只写了 rail，实现同时形变选中底）。
- **采样胶囊**：绿点 + 「采样中 · 2s」+ 暂停图标；`SBSamplingCapsule` 明确不做连续呼吸动画（性能约束），与 motion-spec §4.13 的「呼吸点」不一致，但与 Gemini 性能评审一致。
- **工具栏**：页面标题居中（`.principal`）+ 左侧窗口标题 `SysBox` + 右侧命令面板图标 / 刷新 / 采样胶囊 / 权限 Chip。与 design-system §5.3「标题左对齐 + 220 pt 搜索框」不完全一致；源码注释解释 macOS 26 会压缩隐藏 220 pt 搜索框，改为图标。**当前实际观感干净、原生，属于可接受适配**，但需回写文档（P2）。
- **设置场景**：独立 `Settings` 窗口，左侧 180 pt 标签栏 + Signal Rail，右侧分组表单；与 design-system §8.8 一致，仅标题字号 / 窗口尺寸偏差。

### 2.6 组件落地核对

| 组件 | 规范要求 | 实现 / 截图 | 结论 |
|---|---|---|---|
| Primary / Secondary / Ghost / Destructive / Link 按钮 | 琥珀底墨字；Secondary 3:1 描边；0.97 press；hover | `SBButtonStyle` 全量实现；截图主 / 次按钮观感正确 | ✅ |
| 图标按钮 | 28×28、hover 底色、help / a11y | `SBIconButton` | ✅ |
| 分段控件 | 高 30、选中 pill、`matchedGeometryEffect` | `SBSegmentedTabs`；网络 / 工具 / 设置 / 启动项使用 | ✅（启动项溢出见 P1） |
| Filter Chip | 26 pt 胶囊、选中对勾 + 琥珀底 | `SBChip` | ✅ |
| 卡片 | 12 pt、hairline、E1、内边距 16–20 | `SBCard` / `SBWell` / `SBMetricCard` | ✅ |
| 可交互卡片 hover | 设计：scale 1.012 / 上移 2 / E2 / 光晕 | 实现：无缩放 / 无位移，仅描边 + 琥珀 tint + E2 + 光晕（`SBCard.swift:93-143`） | ⚠️ 已评审采纳，需回写 |
| 表格 | 32 pt 行、表头 28–30、右对齐等宽、排序箭头旋转 | 进程表实现；当前构建含架构列、CPU 口径切换 | ✅ |
| 开关 | 原生 `.switch` + 琥珀 tint + 一次性脉冲 | `r2-07-launch.png` 活跃窗口中运行项为琥珀开态，tint 生效；04:43 设置截图非 key 窗口呈灰色，属系统去色，非缺陷。脉冲实现方向存疑（DR-09） | ✅ / ⚠️ P2 |
| 滑杆 / 步进器 | 原生 tint、数值显示 | 设置页「历史保留」使用原生 `Stepper`；当前无采样阈值滑杆场景，未实现自定义 `SBSlider` | ✅（未使用，不构成缺陷） |
| 输入框 | 30 pt、sunken、control 描边、错误态 | `SBTextField` / `SBSearchField` | ✅ |
| 状态徽章 | 形状 + 颜色 + 文字 | `SBStatusBadge`；启动项 / 权限 / 网络均使用 | ✅ |
| Toast | 右下、最多 3、4/6 s、错误持久、hover 暂停、带进度 | `SBToastCenter` 全部实现；截图三态堆叠 | ✅ |
| Sheet / 提权确认 | 影响清单四要素、默认焦点取消、勾选启用主按钮 | `sheet-confirm-admin.png` 完全符合 | ✅ |
| 空状态 | 五类变体、线稿 + 点阵、下一步动作 | `SBEmptyState` / `SBEmptyIllustration` | ✅ |
| 骨架屏 | 1.4 s 微光、reduceMotion 静态 | `SBSkeletonBlock`；窗口不活跃时未暂停（见 P2） | ✅ / ⚠️ |
| 图表 | Sparkline / 折线 / 信道 / 仪表 / 存储条 | `SBCharts.swift` 全量实现；当前 Wi-Fi 轴修复 | ✅ |
| 命令面板 | 560 pt、材料、搜索、↑↓↵esc、分组结果 | `CommandPaletteOverlay`；截图一致 | ✅ |
| 菜单栏面板 | 320 pt 四格 + 快捷动作 | 实际 360 × 480；内容一致 | ✅（尺寸 P2） |

### 2.7 页面级布局核对

- **总览**：问候行 → 权限 Banner → 四联指标 → 系统状态 + 快捷动作 → Top 5 + 最近操作；默认 1180 × 760 下首屏可见四联卡与第二行卡片，符合「一屏一焦点」。
- **进程**：筛选条 → CPU 口径 → 表格 → 底部状态条；检查器未打开时显示完整列（名称 / PID / CPU / 内存 / 架构 / 网络 / 用户）。当前构建截图确认架构列与口径切换已落地。
- **启动项**：来源分段 + 筛选 Chip + 自身登录项卡 + 列表行（状态形状 / 徽章 / label / 路径 / 标签 / 开关 / 菜单）。行高约 72–80 pt，信息密度合理；来源分段溢出见 P1。
- **代理**：当前生效摘要 + 外部变更 Banner + 方案列表 + 编辑区 + 快照时间线；两栏比例舒服；空状态完整。
- **Wi-Fi**：页头 + 定位 Banner + 当前连接 / 信号质量双卡 + 信道拥塞 + 附近网络；当前构建 1180 × 760 需要滚动才能看到完整信道图，属于正常页面滚动。
- **网络**：页头 + 六 tab + 接口卡网格；当前 tabs 六项完整可见（t9 修复）；接口卡三列，信息量适中。
- **系统工具**：页头 + 4 段 tab + 12 张动作卡三列；布局整齐，但主按钮过载（P1）。
- **设置**：左标签 + 右分组；通用页两卡（运行模式 / 偏好存储），留白较多但与 macOS 设置习惯一致。
- **权限与审计**：权限卡 4 张（3 + 账户模型）+ 审计表；状态与说明完整，标题截断见 P2。

---

## 3. 深色模式、对比度与可访问性

### 3.1 深色模式总体

- 深色底 `#121416`、卡 `#1A1D20`、文字 `#F2F0EA`；没有纯黑 / 纯白，也没有蓝紫偏色。
- 深色选中行 `#372820` + 琥珀文字 / 图标，层级成立；侧栏 Signal Rail 在深色下仍清楚。
- 深色图表青线 `#2FCBB5` 与网格线对比足够；`page-overview-dark` 的 NET 卡 footer 取色实测 5.49:1，非「看不见」。
- **不足**：深色截图只覆盖总览 / 进程 / 侧栏；设置、代理、Wi-Fi、网络、工具、权限、Toast、命令面板无深色证据（P2 / 证据项）。

### 3.2 实测对比度（截图像素 / 令牌复算）

| 组合 | 实测比值 | 标准 | 结论 |
|---|---:|---|---|
| 浅色卡片底 / 主文字 | **16.55:1** | ≥ 4.5 | ✅ AAA |
| 浅色卡片底 / 次级文字 | **7.25:1** | ≥ 4.5 | ✅ AAA |
| 浅色选中底 / 主文字 | **15.25:1** | ≥ 4.5 | ✅ |
| 浅色选中底 / 琥珀 rail | **5.63:1** | ≥ 4.5 | ✅ |
| 深色卡片底 / 主文字 | **14.83:1** | ≥ 4.5 | ✅ AAA |
| 深色卡片底 / 三级文字 | **5.43:1** | ≥ 4.5 | ✅ |
| 深色卡片底 / 控件描边 | **3.67:1** | ≥ 3（UI 组件） | ✅ |
| 深色选中底 / 主文字 | **12.40:1** | ≥ 4.5 | ✅ |
| 深色选中底 / 琥珀文字 | **7.48:1** | ≥ 4.5 | ✅ |
| 主按钮墨字 / 琥珀填充 | 6.31:1（令牌复算） | ≥ 4.5 | ✅ |
| 危险按钮白字 / 危险填充 | 6.54 / 4.95:1（浅 / 深） | ≥ 4.5 | ✅ |
| 琥珀填充 / 浅色卡片（开关轨道） | 2.81:1 | 非文本 ≥ 3 不适用（状态另有位置 + 标签） | ⚠️ 开态 tint 已在 `r2-07` 活跃窗口确认；非 key 窗口灰色属系统去色，不纳入判定 |

> 结论：**颜色令牌与实测对比度是本次交付最稳的部分**；正文 / 状态文字均未发现不达标，开关开态 tint 在活跃窗口（`r2-07`）已确认生效。

### 3.3 状态不依赖颜色

- 启动项：状态形状（实心圆 / 半环 / 斜杠圆 / 三角）+ 文字徽章 + 颜色；失效项另有「目标不存在」标签。
- 网络：绿点 + 「已连接」文字；默认路由另有琥珀「默认路由」胶囊 + 缩进。
- Wi-Fi 信号：4 格柱 + 「一般（2/4）」+ 「依据 SNR 评级」，未只用红绿。
- 图表：序列色 + 线型（实 / 虚）+ 端点；信道图有「本机」三角 + 图例文字。
- Toast：图标形状 + 标题 + 说明；错误不自动消失。
- 结论：✅ 基本达到 PRD 6.5 / AC-12 的「不只靠颜色」。

### 3.4 键盘、焦点与 VoiceOver（代码级）

- `sbFocusRing` 2.5 pt + 2 pt 间隙，侧栏行 / 按钮可聚焦；焦点环不依赖动画。
- 表格排序按钮带 `accessibilityLabel` / `accessibilityValue`；进程行合并朗读 CPU / 内存 / 架构；Wi-Fi / 网络图表提供摘要；Toast 通过 `NSAccessibility.post(.announcementRequested)` 播报，错误高优先级。
- 快捷动作、权限卡、状态徽章均提供 label / help；受保护进程终止按钮禁用并附 `help`。
- 未实测 VoiceOver 闭环与键盘全流程（证据限制）；建议按 PRD AC-12 在真机跑一次「切代理 → 查进程 → 刷 DNS」。

### 3.5 reduceMotion / 降低透明度 / 增强对比度

- `SBMotion.resolve` + 多处 `reduceMotion ? nil : ...` 覆盖页面切换、Signal Rail、Toast、图表、骨架屏、hover；`SBActivity` 主题等无动画。
- 17 处 `.animation(...)` 中 2 处为纯颜色 hover（`SidebarView.swift:230`、`SBControls.swift:192`），未显式降级，但只动颜色、不动位移，可接受；建议统一走 `reduceFade`。
- 骨架屏 `shimmer` 已判断 reduceMotion；但未判断 `sbWindowActive`（`SBSkeletonBlock` 读取了却未使用），窗口遮挡时微光仍在跑（P2）。
- 降低透明度：侧栏 / Toast / 命令面板 / 设置侧栏均有实色回退；内容卡不加材质，符合规范。
- 增强对比度：`colorSchemeContrast` 用于描边加粗、hover 光晕关闭；状态徽章 / 卡片描边 1.5 pt。
- 结论：**大部分已落地**；开关 tint 与脉冲环是例外（见 P1 / P2）。

---

## 4. 问题清单

### 4.1 P0（0 项）

无阻断级设计问题。品牌方向、页面骨架、核心组件、对比度均成立；没有发现「必须重做视觉」的缺陷。

### 4.2 P1（5 项，发布前修复或书面接受）

> **已排除项（不计入 P1）**：04:43 的设置截图中「记录本地操作审计日志」开态轨道呈灰色，曾被怀疑为 tint 丢失；但 04:44–04:47 QA 复验在**活跃窗口**截取的 `docs/qa/rerun/shots/r2-07-launch.png` 明确显示运行中项的开关为琥珀色，证明 `.tint(SBColor.accent.fill)` 正常生效。灰色仅出现在非 key 窗口（macOS 会自动去色）。因此该项**不是缺陷**，但后续截图必须在目标窗口为 key 时采集（见 §1.2 第 6 条）。

#### DR-02 · 总览「系统状态」关键值被截断，权限 / 代理状态读不全

| 项 | 内容 |
|---|---|
| **现象** | 1180 × 760 窗口下，代理行值显示为 `HTTP / HTTPS / SOCKS (Thund…`，权限行显示为 `定位 未请求 · 完全磁盘访问 未…`；后者把「未授权」截成「未」，恰是安全关键信息。 |
| **证据** | `docs/qa/rerun/shots/r2-01-overview.png`（当前构建）；`live-01-overview.png` 同问题；`Sources/MacToolboxApp/Features/Overview/OverviewView.swift:219-247` 的 `statusRow` 对 value 使用 `.lineLimit(1)`、名称固定 52 pt、trailing 固定内容，未给 value 弹性优先级。 |
| **影响** | 用户无法在一屏内确认代理是否启用、FDA 是否缺失；需要进入权限页或猜测，违背「一眼看清」的页面目标。 |
| **建议** | ① 名称列 52 → 44 pt；② value 允许 2 行（`lineLimit(2)` + `fixedSize(horizontal:false, vertical:true)`），或在窗口 < 1200 pt 时把 trailing 换到下一行；③ 权限行拆成独立第二行（定位 / FDA 两个徽章）；④ 给 value 加 `.help(完整值)`。验收：1180 pt 下四条状态完整可读，最长权限文案不截断。 |

#### DR-03 · 系统工具页「橙色主按钮过载」，违反唯一信号色与单主操作原则

| 项 | 内容 |
|---|---|
| **现象** | 12 张快捷动作卡中有 11 张使用 `Primary` 实心琥珀按钮（仅「刷新 DNS」因需管理员用 Secondary），同一屏出现 11 个主操作；卡片图标、按钮、状态标签叠加后琥珀面积远超 design-system §2.7 的 ≤ 8%，页面像一排营销 CTA。相同动作在总览「快捷动作」卡中却是 Secondary 描边按钮，跨页不一致。 |
| **证据** | `docs/qa/rerun/shots/r2-08-tools.png`（当前构建）；`live-08-系统工具.png`、`page-tools.png`；`Sources/MacToolboxApp/Features/Tools/ToolsView.swift:154,247-249`（`requiresAdminAuthorization ? .secondary : .primary`）；`OverviewView.swift` 快捷动作全部 `.secondary`。 |
| **影响** | 破坏「校准琥珀只标记当前 / 主操作」的核心辨识度；用户无法判断该先点哪个；与精密仪表台的克制气质冲突。 |
| **建议** | 默认全部改为 **Secondary**（或 Ghost），仅保留一个真正的主操作；hover / 激活态（防休眠生效、当前选中卡）用琥珀描边 / 淡底表达。图标底座可保持 `bg.sunken` + `accent.text`，但不要每张卡都是实心琥珀按钮。修完后与总览快捷动作视觉统一。 |

#### DR-04 · 启动项来源分段溢出，最后一项被裁切且无滚动提示

| 项 | 内容 |
|---|---|
| **现象** | 1180 窗口下来源分段显示「全部 / 用户 Agents / 全局 Agents / 全局 Daemons / 系统 Agents / 系…」，最后一个来源（系统锁定 / 系统 Daemons）被裁切；分段被放在横向 `ScrollView` 中，但无滚动指示器、无渐隐提示，用户难以发现可横滑。 |
| **证据** | `docs/qa/rerun/shots/r2-07-launch.png`（当前构建；末项仍被裁切）；`live-04-启动项.png` 同样裁切；`Sources/MacToolboxApp/Features/LaunchItems/LaunchItemsView.swift:98-106`（`ScrollView(.horizontal, showsIndicators: false)`）。 |
| **影响** | 来源筛选是启动项页的一级导航；最后来源不可见会直接漏掉「系统锁定 / 系统 Daemons」等安全相关项。 |
| **建议** | ① 缩短标签（`用户 / 全局 Agent / 全局 Daemon / 系统 / 系统锁定`）；② 或改为「来源 ▾」下拉 + 当前计数；③ 或让分段在 960–1180 宽度下换行 / 收进「更多」菜单；④ 若保留横向滚动，加右侧渐隐遮罩与左右箭头。验收：最小窗口 960 pt 下 6 个来源全部可达且有明确可发现性。 |

#### DR-05 · 设计验收证据与当前构建不同步，旧截图仍在证明已修复的问题

| 项 | 内容 |
|---|---|
| **现象** | `live-03` 无架构列 / CPU 口径；`live-06` 信道图轴标签 `dBm40` 重叠且图表被裁切；`live-07` 网络 tab 首项被挤成「…」。这些均已在 t8 / t9 修复，并在本次当前构建复核中确认：进程页出现「架构 arm64 / x86_64」列与「CPU 口径：单核基准」；Wi-Fi 的 `dBm` 与 `−30` 分行；网络六 tab 完整。但入库的 `docs/qa/shots/live-*` 未更新，评审者若只看截图会误判。 |
| **证据** | 旧：`docs/qa/shots/live-03-进程.png`、`live-06-Wi-Fi.png`、`live-07-网络.png`；当前：04:41–04:43 复核截图（进程含架构列、Wi-Fi 轴修复、网络 tabs 完整，未入库）；代码：`ProcessesView.swift:251,761`、`SBCharts.swift:464`、`NetworkView.swift:67-68`。 |
| **影响** | 设计验收结论无法只依赖仓库证据成立；对外交付 / 复审会被旧截图误导。 |
| **建议** | QA 已在 `docs/qa/rerun/shots/r2-*` 采集当前构建的 8 页截图（r2-01…r2-10）；建议把它们纳入 `docs/qa/README.md` 索引，并明确 `live-*` 为 03:15 旧构建、仅供历史对照；再补深色 + Toast / ⌘K / 提权面板即可。此项为**证据门禁**，不影响代码本身。 |

#### DR-22 · 页面切换使用 `.id(app.selection)` 强制重建，模块内状态未保活

| 项 | 内容 |
|---|---|
| **现象** | 切换侧栏模块时，当前页被销毁重建；进程页的检查器开合 / 选中行、启动项页的搜索与选中项、网络 / 工具页的局部滚动位置等模块内 `@State` 会重置。Store 级的筛选条件（如 `processSearchText`）虽能保留，但页面级上下文仍会丢失，用户返回后需要重新操作。 |
| **证据** | `Sources/MacToolboxApp/Shell/RootView.swift:131-132`：`pageView(app.selection).id(app.selection)`；`Sources/MacToolboxApp/Shell/RootView.swift` 注释明确「仅渲染当前页」以避免 1000+ 进程发布导致的布局风暴。PRD GL-01 要求「模块内状态保活」，design-system §5.1 要求「每页保留自身状态：滚动位置、筛选、排序、选中项不丢失」。 |
| **影响** | 高频切页的工程用户会反复丢失上下文；例如在进程页选中进程查看检查器，去网络页看端口再回来，检查器已关闭、列表回到顶部。与「仪表台」连续观察的体验冲突。 |
| **建议** | ① 去掉 `.id(app.selection)`，用 `switch` + `.transition` 保留视图身份；页面仍只在 `switch` 中渲染当前页，不会恢复「全部页面常驻」的性能问题。② 若确实需要销毁以控内存，把每页展示状态提升到 `@Observable` 页面模型或 `@SceneStorage`（滚动位置用 `scrollPosition` / `ScrollViewReader`），并在 `.onAppear` 恢复。③ 验收：在进程页选中一行并打开检查器 → 切网络页 → 返回进程页，选中与检查器仍在；启动项搜索词返回后保留。 |

### 4.3 P2（16 项，打磨 / 文档 / 证据）

| ID | 问题 | 证据 | 建议 |
|---|---|---|---|
| DR-06 | 卡片 hover 改为「描边 + 琥珀底色 + 光晕」的光学反馈，无 1.012 缩放 / −2 pt 抬升；与 design-system §6.3、motion-spec §4.3 不一致 | `SBCard.swift:93-143`；Gemini 评审 §2 采用「优先不缩放数据卡」 | 以 Gemini 评审为准，**回写 design-system / motion-spec** 明确「卡片不缩放，仅光学反馈」；若要保留品牌签名，只对非数据卡（动作卡）加 ≤1.006 的极轻缩放 |
| DR-07 | `SBNumericText` 已实现但**无任何调用**；总览读数使用静态 `SBReadout`，数值变化无滚动 | `SBNumericText.swift`；`DesignTokens.swift:291-322`；`OverviewView.swift:121-175` | 若性能允许，仅对四联卡 / Wi-Fi RSSI / 电池电量等 ≤ 4–6 个核心读数启用 numericText；否则删除组件并在 motion-spec 标注「本版不启用」 |
| DR-08 | 采样状态点改为静态实心圆，无 1.6 s 呼吸；与 motion-spec §4.13 不一致 | `SidebarView.swift:38-95`；Gemini 性能评审 | 保持静态（性能优先），回写 motion-spec；若需「活着」感，仅菜单栏面板 / 前台窗口空闲时启用极低幅度呼吸 |
| DR-09 | 开关脉冲环方向疑似反向：先把 `pulse = true`（scale 1.16 / opacity 0），再动画到 `false`（scale 1.0 / opacity 1），表现为「向内淡入后消失」，不是规范的外扩淡出 | `SBControls.swift:245-253`；motion-spec §4.5 | 改为 `pulse = false → true` 动画，或用 `PhaseAnimator([false,true])`；reduceMotion 下不画环 |
| DR-10 | 未知进程 fallback 图标为 `app`（圆角方形），在表格中像复选框；大多数进程行只有一个「方框」，识别度低 | `FeatureComponents.swift:80-90`；`ProcessesView.swift:715-727`；当前进程截图 | 改用 `app.dashed` / `gearshape` / `questionmark.square.dashed` 等更明确的进程占位；或按 bundle icon 取应用图标，取不到则不占位（避免像复选框） |
| DR-11 | 网络接口卡无 IPv4 时显示孤立「—」；部分卡 IP + 前缀 + 「已连接」同一行，部分在右上角；卡片信息行基线不一致 | 当前网络截图（04:42）；`page-network.png` | 统一为「无 IPv4 地址」占位；固定「IP / 前缀」行 + 右上状态徽章；IPv6 截断加 `.help` |
| DR-12 | 权限卡标题「管理员助手（SMAppService）」被截成「管理员助手（S...」；状态徽章「过渡态 · 未…」也截断 | `AccessAuditView.swift:94`；`live-09-权限与审计.png` | 标题允许 2 行或缩短为「管理员助手」+ 副标题「SMAppService」；徽章文案缩短为「未安装」 |
| DR-13 | Wi-Fi 信道图中本机 AP 三角标记悬浮在柱体上方约 8 pt，与柱顶脱开；柱体为整块实心橙，视觉像警告块 | `SBCharts.swift:503-510`；`page-wifi-tall.png` | 三角贴住柱顶或改为「描边 + 顶线 + 标签」；本机柱可用琥珀描边 + 10–15% 淡填充，避免大面积实心 |
| DR-14 | 快捷动作卡底部命令提示 11 pt tertiary + 尾部截断（`dscacheutil -flushcac...`），既难读又占位；虽有 `.help` | 当前工具截图；`ToolsView.swift:160-165` | 默认只显示动作名称 / 权限，命令放入 `⋯` 或 hover tooltip；或允许 2 行等宽 11 pt secondary |
| DR-15 | 代理页左右两栏同时显示同一脉冲插画空状态（「还没有代理方案」/「选择一个方案或新建」），重复且浪费视觉重量 | `live-05-代理.png`、`page-proxy.png` | 左栏保留插画；右栏改为更轻的「选择一个方案」文字 + 箭头 / 简化图标 |
| DR-16 | 设置页内容标题 20 pt（规范 17 pt）；窗口默认 900 × 592（规范约 720 × 560）；「SysBox设置」标题无空格 | 当前设置截图（04:43）；`SettingsView.swift:58,110-118` | 标题回到 17 pt；窗口 ideal 780 × 600；标题改「SysBox 设置」 |
| DR-17 | 工具栏为 macOS 26 居中标题胶囊 + 左侧窗口标题；搜索收纳为图标，无 220 pt 搜索框；与 design-system §5.3 不一致 | 当前所有截图；`RootView.swift` 工具栏；源码注释说明 macOS 26 压缩 | 接受为原生适配，回写文档；在 macOS 14 上补截图，若 14 上可用搜索框则恢复「宽屏搜索框 / 窄屏图标」两态 |
| DR-18 | 总览磁盘卡为单色进度条，无可清除分段 / 快照视觉；与 design-system §6.13 的堆叠条（已用 / 可清除 / 可用）不一致 | `OverviewView.swift:147-153`（`showHatch:false`）；当前总览截图 | 总览空间有限可保持单条，但需在图例 / footer 明确「可清除 3.0 GB」；或使用两段细分（已用实心 + 可清除 40% 斜纹） |
| DR-19 | 深色证据只覆盖总览 / 进程 / 侧栏；设置、代理、Wi-Fi、网络、工具、权限、Toast、⌘K 无深色截图 | `docs/qa/shots/` 清单 | 补 8 页 + 3 浮层的深色截图；重点检查琥珀底 / 青轨迹 / 状态徽章 |
| DR-20 | 令牌与文档偏差：`bg.scrim` 42% vs 32%/56%；`text.inverse` 深色值；`SBStatusKind.accent.bg` 固定 `.light` 选择色；`SBShadow.l1` 单层 | `DesignTokens.swift:51,67,137`；`SBControls.swift:34` | 以实现为准回写 design-system：scrim 统一 42%（或按规范改）；`text.inverse` 注明仅浅色反色；accent badge 按 `colorScheme` 解析；E1 单层写入阴影表 |
| DR-21 | 进程「CPU 口径」Picker 独占筛选条第二行，左侧空白较大；设计原为右上紧凑控件 | 当前进程截图（04:41）；`ProcessesView.swift:145-158` | 在 ≥ 1100 pt 时并入筛选行右侧；窄屏再换行；减少一行空白 |

---

## 5. 修复顺序与验收条件

### 5.1 发布前（P1，建议 1 个工作日内）

1. **DR-02 总览状态行**：1180 pt 下代理 / 权限值不截断，权限四态完整可读。
2. **DR-03 工具页主按钮**：12 张动作卡默认 Secondary，消除 11 个主按钮并置。
3. **DR-04 启动项来源分段**：6 个来源在 960–1180 pt 全部可达且有明确滚动 / 溢出提示。
4. **DR-22 模块状态保活**：去掉 `RootView` 的 `.id(app.selection)` 或提升页面状态；验证进程检查器 / 启动项搜索 / 滚动位置在切页后保留。
5. **DR-05 证据刷新**：重截 `live-*`（8 页 + 深色 + Toast / ⌘K / 提权面板），更新 `docs/qa/README.md` 采集时间与构建 hash。

> 前 4 项属于视觉 / 交互缺陷，第 5 项属于验收证据门禁。完成后可把结论从「有条件通过」改为「通过」。

> **走查后的工作树变化（截至 04:55，未验证）**：本轮走查结束后，工作树出现了针对 DR-02 / DR-03 / DR-04 的未提交修复——`OverviewView.statusRow` 改为名称 44 pt + 值 2 行 + `layoutPriority(1)`；`ToolsView.primaryKind` 改为仅「刷新 DNS 缓存」用 Primary、其余 Secondary；`LaunchItemsView` 来源分段独占一行、六项均分并使用短标签；另把 switch tint 改为固定 sRGB 以规避非 key 窗口去色。上述改动**不在本轮 04:37 构建与 `r2-*` 截图内**，因此 P1 仍按已验构建记录；需重新 build → 重截 → 逐项关闭后再改判。

### 5.2 迭代内（P2，按收益排序）

1. **DR-06 / DR-07 / DR-08 文档对齐**：把 Gemini 评审采纳的「卡片光学反馈 / 数值滚动不铺开 / 呼吸点静态」写回 design-system / motion-spec，避免后续开发按旧规范返工。
2. **DR-09 脉冲环方向**：一行修复，提升开关质感。
3. **DR-10 / DR-11 / DR-12 / DR-13**：进程图标、接口卡、权限卡标题、Wi-Fi 本机柱，提升信息识别与精致度。
4. **DR-14 / DR-15 / DR-16 / DR-17 / DR-18**：命令提示、代理空状态、设置尺寸、工具栏文档、磁盘卡。
5. **DR-19 / DR-20 / DR-21**：深色证据、令牌回写、CPU 口径布局。

### 5.3 设计验收判据（复验时逐项打勾）

- [ ] 在目标窗口为 key 的状态下确认开关开态为琥珀轨道；键盘 / VoiceOver 值仍为「开 / 关」（非 key 窗口灰色属系统行为，不作为缺陷）。
- [ ] 总览系统状态四条在 1180 × 760 下完整可读，权限状态无截断。
- [ ] 系统工具页同屏实心主按钮 ≤ 1；与总览快捷动作风格一致。
- [ ] 启动项 6 个来源在 960 pt 最小窗口下全部可发现、可切换。
- [ ] 切页后模块内状态保留：进程选中行 / 检查器、启动项搜索词与选中项、页面滚动位置不丢失。
- [ ] 新 `live-*` 截图覆盖 8 页 + 深色 + 3 浮层，且与当前构建 hash 对应。
- [ ] 深色下正文 ≥ 4.5:1、控件描边 ≥ 3:1（抽检 10 处）。
- [ ] 进程页架构列 / CPU 口径 / 用户 tooltip 在新截图中可见。
- [ ] Wi-Fi 信道图 `dBm` 与刻度不重叠、80 / 160 MHz 包络不越界、本机标记与柱体关系明确。
- [ ] 网络六个 tab 完整、无「…」截断。
- [ ] reduceMotion 开启：无位移 / 缩放 / 数值滚动 / 图表描线 / 循环动画；Toast 与页面切换仅淡入。
- [ ] 空状态五类与权限降级文案齐全，无假 0、无假成功、无「钥匙串已实现」类误导。
- [ ] 纯键盘 + VoiceOver 走通「切代理 → 查进程 → 刷 DNS」。

---

## 6. 证据附录

### 6.1 本次当前构建复核截图（未入库，仅用于走查）

| 时间 | 页面 | 关键观察 |
|---|---|---|
| 04:41 | 总览 | 四联卡 / 系统状态截断 / 快捷动作 Secondary / 权限 Banner |
| 04:41 | 进程 | 架构列 + CPU 口径 + 网络列 + 架构统计「arm64 1,074 · x86_64 4」 |
| 04:42 | Wi-Fi | `dBm` 与 `−30` 分行；RSSI sparkline 完整；信道图顶部可见 |
| 04:42 | 网络 | 六 tab 完整「接口 / 流量 / DNS / 路由 / 连接 / 诊断」 |
| 04:42 | 系统工具 | 12 卡 11 个实心琥珀主按钮（问题确认） |
| 04:42 | 启动项 | 来源分段末项裁切；运行中行开关呈中性灰 |
| 04:43 | 设置 | 900 × 592；审计开关 AX=1 但轨道灰色；8 标签 + Signal Rail |

### 6.2 关键源码索引

| 主题 | 文件 / 行 |
|---|---|
| 颜色 / 字体 / 间距 / 圆角 / 阴影 | `Sources/MacToolboxApp/DesignSystem/DesignTokens.swift:1-260` |
| 动效令牌 / reduceMotion | `Sources/MacToolboxApp/DesignSystem/SBMotion.swift:1-90` |
| 侧栏 / Signal Rail / 采样胶囊 | `Sources/MacToolboxApp/Shell/SidebarView.swift:38-320` |
| 页宿 / 工具栏 / 页面切换 | `Sources/MacToolboxApp/Shell/RootView.swift:1-230` |
| 按钮 press / hover | `Sources/MacToolboxApp/Components/SBButton.swift:1-180` |
| 卡片 / 可交互 hover | `Sources/MacToolboxApp/Components/SBCard.swift:1-180` |
| 开关 / 分段 / Chip / 徽章 | `Sources/MacToolboxApp/Components/SBControls.swift:1-320` |
| Toast / 空状态 / 骨架 / Banner | `Sources/MacToolboxApp/Components/SBFeedback.swift:1-280`、`SBToast.swift:1-330` |
| 命令面板 | `Sources/MacToolboxApp/Shell/CommandPalette.swift:1-260` |
| Wi-Fi 图表 | `Sources/MacToolboxApp/Components/Charts/SBCharts.swift:449-590` |
| 进程表 / 架构列 / 口径 | `Sources/MacToolboxApp/Features/Processes/ProcessesView.swift:145-270,700-830` |
| 启动项分段 / 开关 | `Sources/MacToolboxApp/Features/LaunchItems/LaunchItemsView.swift:98-120,636` |
| 工具动作卡 / 主按钮 | `Sources/MacToolboxApp/Features/Tools/ToolsView.swift:124-255` |
| 总览状态行 | `Sources/MacToolboxApp/Features/Overview/OverviewView.swift:200-320` |
| 权限卡截断 | `Sources/MacToolboxApp/Features/Access/AccessAuditView.swift:84-100` |
| 设置窗口 | `Sources/MacToolboxApp/Features/Settings/SettingsView.swift:1-180` |

### 6.3 既有截图清单（39 张）

- **真实运行**：`live-01-overview`、`live-03-进程`、`live-04-启动项`、`live-05-代理`、`live-06-Wi-Fi`、`live-07-网络`、`live-08-系统工具`、`live-09-权限与审计`、`live-10-总览`。
- **整窗离屏**：`shell-access`、`shell-launch`、`shell-network`、`shell-overview`、`shell-overview-dark`、`shell-processes`、`shell-processes-dark`、`shell-proxy`、`shell-sidebar-dark`、`shell-sidebar-light`、`shell-tools`、`shell-wifi`、`shell-overlay-toast`。
- **单页离屏**：`page-access`、`page-launch`、`page-network`、`page-overview`、`page-overview-dark`、`page-processes`、`page-processes-dark`、`page-proxy`、`page-settings`、`page-tools`、`page-wifi`、`page-wifi-tall`。
- **浮层**：`overlay-command-palette`、`overlay-toast-stack`、`sheet-confirm-admin`、`panel-menubar`。
- **限制留痕**：`probe-fullscreen`（锁屏全黑，不作为视觉证据）。

### 6.4 QA 复验当前构建截图（`docs/qa/rerun/shots/`，11 张）

| 文件 | 内容 |
|---|---|
| `r2-01-overview.png` | 总览（当前构建） |
| `r2-02-processes.png` | 进程表（架构列 + 排序） |
| `r2-03-processes-inspector.png` | 进程检查器 + CPU 口径一致性 |
| `r2-04-proxy.png` | 代理页与修正后的凭据文案 |
| `r2-05-wifi.png` / `r2-05b-wifi-tall.png` | Wi-Fi 默认窗口 / 完整高度（`dBm` 与 `−30` 分行） |
| `r2-06-network.png` | 网络六 tab 完整 |
| `r2-07-launch.png` | 启动项（开态琥珀，末项裁切仍在） |
| `r2-08-tools.png` | 系统工具（橙色主按钮过载仍在） |
| `r2-09-settings-live.png` | 设置（900 × 592，非 key 窗口开关去色） |
| `r2-10-access.png` | 权限与审计 |

> 这 11 张是当前构建（t9 / t10 后）最有效的视觉证据；建议由 QA 在 `docs/qa/README.md` 中登记，并标注 `live-*` 的采集时间与构建差异。

---

## 7. 最终结论

**设计验收结论：有条件通过（Conditional Pass）。**

SysBox 的视觉方向与大部分落地质量达到可交付水准：品牌「精密仪表台」成立，颜色 / 字体 / 间距 / 圆角 / 卡片层级稳定，深浅色对比度实测达标，侧栏 Signal Rail、Toast、命令面板、提权面板、空状态与权限降级文案均属高质量实现。**没有 P0**。

必须处理的 P1 集中在三处「一眼就能看见」的体验回退——**总览系统状态关键值截断（DR-02）**、**系统工具页 11 个橙色主按钮过载（DR-03）**、**启动项来源分段溢出（DR-04）**——以及**切页后模块内状态丢失（DR-22）**。此外，**既有 `live-*` 截图早于 t8 / t9 修复，不能继续作为当前构建的验收证据（DR-05）**，需由 QA 重新采集 / 索引（QA 已有 `r2-*` 当前构建截图，但 `docs/qa/README.md` 未索引）。

完成 §5.1 的 4 项界面修复与 1 项证据刷新后，本设计验收可转为**通过**。P2 项中，DR-06 / DR-07 / DR-08 建议优先「以 Gemini 评审为准回写设计文档」，避免文档与实现长期分叉；其余按迭代节奏打磨。

---

**UI Designer** · SysBox 设计验收走查 v1.0 · 2026-12-19
