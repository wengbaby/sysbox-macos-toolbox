# SysBox v0.6 设计复核（t5）：顶栏/分页/启动项/抽屉/应用列/数据口径

| 项目 | 内容 |
|---|---|
| 文档 | `docs/design-review-v06.md` |
| 时间 | 2026-12-19 22:55–23:05（UTC+8） |
| 作者 | UI Designer（Workbuddy 专家团队 · ui-designer） |
| 复核对象 | `HEAD=0c69e00`（v0.6.0），实现提交 `94c60e3`（顶栏+分页）/ `c33c9b6`（启动项表格+批量+抽屉）/ `39e957d`（系统 CPU·内存·传感器·应用名）/ `0c69e00`（解释器友好名）；基线 `0c37991`（21:02 旧构建） |
| 上游 | [2026-12-19-sysbox-ui-redesign-spec.md](2026-12-19-sysbox-ui-redesign-spec.md)（规范 §1–§8）、[design-review-v06-checklist.md](design-review-v06-checklist.md)（本轮清单）、t1/t2/t3/t4/t7 任务产出 |
| 证据 | `docs/screenshots-t2/**`（3 组 6 张）、`docs/screenshots-t3/**`（7 张）、`docs/screenshots-t4/**`（6 张），合计 19 张真实窗口截图；源码（`git show 94c60e3/c33c9b6/39e957d`）；未重复构建/未 git commit |
| **结论** | **有条件通过（Conditional Pass）**：P0 = 0；P1 = 1（进程页抽屉仍挤压主表、打开即隐藏「应用」列，启动项已修但未统一）；P2 = 10（含 5 项证据缺口）。修掉 P1 + 补 3 张证据后即可转为「通过」 |

---

## 0. 逐域判定（清单 A–H）

| 域 | 判据 | 结果 | 关键证据 |
|---|---|---|---|
| A 顶部栏 | 无 `ToolbarItem`/`.principal` 胶囊/随机横线、52 pt、仅滚动时 1 pt 线、28×28 按钮 | **通过（证据边界）** | `RootView.swift:78-83`（隐藏标题、`window.toolbar = nil`；仅保留 `.toolbarBackground(.hidden, for: .windowToolbar)` 让交通灯行透明）、`SBPageHeader.swift:74/80`、`SBButton.swift:172`（28×28 + hover 6% + focus ring）；t2/t4 亮色 1180/960 截图顶部无任何横线或玻璃胶囊；**暗色与滚动后状态无截图** |
| B 分页 | 50/页、粘性底栏 40 pt、不遮数据、搜索/筛选/排序回第 1 页、⌥←/⌥→ | **通过（键盘未实测）** | `SBPagination.swift:97/100`；`ProcessesView.swift:74/304/137-143`；`LaunchItemsView.swift:143-144/149-150`；截图：进程「第 1–50 项 / 共 23 页 / 50 条/页」，启动项「共 929 项 / 共 19 页」；最后一行完整，分页栏在滚动视口之外 |
| C 启动项表格 | 紧凑多列、44–48 行高、友好名主 + Label 副、来源/状态/PID/开关/更多、960 不裁切 | **通过（1 处规范偏差）** | 行高 44（`LaunchItemsView.swift:1014`）、固定列 36/96/90/64/48/36（`:97-102`）；t3 1180/960 截图六来源分段全可见、`系统 Agent` 行带锁置灰、`—` 占位正确；**Label 未独立成列**（见 P2-04） |
| D 批量栏 | 40 pt、默认「删除全部失效(N)」、选中态浅底 + 计数 + 取消/删除选中、合并一次授权 | **通过** | `LaunchItemsView.swift:349-390`；t3 `launch-selected`（已选中 50 项 + 删除选中(50) + 删除全部失效(7)）、`launch-system`（已选中 49 项）、`delete-confirm`（目标 50 = 用户级 37·系统级 13·跳过 0，单次授权说明，移入废纸篓可恢复，需勾选确认） |
| E 抽屉 | overlay 零挤压、960/1180、圆角+阴影+轻遮罩、×/Esc/点遮罩关闭、与进程页复用 | **有条件通过（P1）** | 启动项：`LaunchItemsView.swift:121/540/580`，t3 `drawer-1180`/`drawer-960` 主表列宽不变、仅被覆盖，宽 344 + 8 pt 悬浮 + 阴影；**进程页仍 `reserve: 344` 挤压表格（`ProcessesView.swift:103-106`）且打开即隐藏「应用」列（`:328`），且无 Esc** |
| F 进程应用列 | 140–180、App 名优先/可执行名兜底、tooltip、搜索命中应用名 | **通过（无图标 P2）** | `ProcessesView.swift:336-342/887-897`（156 pt，`appDisplayName`）、`ProcessModels.swift:141/221`（搜索含 appName）；t4 进程截图中 `抖音 Helper (Renderer)` → 应用列「抖音」、`Google Chrome Helper (Apertif)` → 「Google Chrome」；**无 18×18 应用图标**（见 P2-02） |
| G 传感器 | 真实读数+单位、不可用 `—`+原因、绝不填 0、多路分组 | **有条件通过（证据缺口）** | `ToolsView.swift:734-853`；t4 `sensors-1180/960`：`有可用读数 · 22:39:04`、CPU 58.4 °C（平均 11 路）、GPU 58.3 °C（3 路）、电池 35.0 °C、风扇 3257 RPM（2 路，区间 1350–5349）；**不可用态无截图**（代码有 `reason`/`—` 分支） |
| H CPU/内存口径 | 整机 CPU 0–100 + 采样时间、进程单核口径标注、系统 used 内存 + 明细、总览/菜单栏一致 | **通过（透明度 P2）** | t4 `overview-1180`：CPU 67.2 %、`系统采样 · 2s · 22:32:48`；MEM 47.9/96.0 GB、`交换 0 B · 压力 充裕`；`OverviewView.swift:21-31/135/147`、`OverviewModel.swift`（host_statistics / HOST_VM_INFO64）；进程列头「CPU % · 单核」+ tooltip（`ProcessesView.swift:293-295`）；**总览不再显示「N 核 · 单核基准合计」**（P2-06） |

---

## 1. 规范 §7 十条验收判据逐条

| # | 判据 | 结果 | 说明 |
|---|---|---|---|
| 1 | 亮/暗切换 6 页滚动 3 次无胶囊/高亮/横线 | **部分验证** | 亮色 1180/960 全程无横线与胶囊；暗色与滚动后无截图（P2-08） |
| 2 | Header 52 pt、按钮 28×28 | **通过** | `SBPageHeader.swift:74` 固定 52；`SBIconButton` 28×28（`SBButton.swift` 本轮加 3 行） |
| 3 | 960/1180 抽屉零挤压、Sidebar 200 不变 | **启动项通过 / 进程页不通过** | 启动项两档截图主表列宽与 Sidebar 均未变；进程页见 P1-01 |
| 4 | Esc / 遮罩 / × 关闭 | **启动项通过、进程页缺 Esc** | `LaunchItemsView.swift:580` `.cancelAction`；`ProcessesView.swift` 无 `keyboardShortcut` |
| 5 | 只渲染当前页、翻页 <100 ms | **通过（结构）** | `pager.slice(rows)` 后 `ForEach(pageRows)`（`ProcessesView.swift:74/250`）；翻页耗时未实测（QA t6 覆盖） |
| 6 | 翻到第 5 页后搜索/排序回第 1 页并滚顶 | **通过（代码）** | `ProcessesView.swift:137-143` + `resetPaging()`；`LaunchItemsView.swift:143-150`；**无「第 2 页后搜索」截图**（P2-08） |
| 7 | 20 个第三方启动项友好名覆盖 | **有条件** | 截图显示 CrossDesk/EdgeUpdater/GoogleUpdater/MarvisService 等已友好；但 `python`/`bash`/`osascript` 仍为解释器名——该批截图为 22:13，**早于 22:50 的 `0c69e00` 解释器友好名修复**，最新构建未重截 |
| 8 | 多选带锁项删除仅弹 1 次授权 | **通过（UI）** | `delete-confirm` 明示「其中 13 项需要管理员授权（合并为一次系统授权框）」；实际弹窗次数由 QA t6 验证 |
| 9 | 所有 GUI 进程显示应用名 + 图标 | **部分通过** | 名称全覆盖（含中文「抖音」）；图标未实现（P2-02） |
| 10 | 传感器无假数据 | **通过（代码+可用态）** | 真实读数与「平均 N 路」来源标注；不可用态 `—`+reason 分支齐全，缺截图 |

---

## 2. 问题清单

### P1（阻塞「通过」，一轮可修）

| ID | 问题 | 证据 | 修法 |
|---|---|---|---|
| P1-01 | **进程页抽屉仍参与宽度分配**：`reserve = inspectorShown && width≥860 ? 344 : 0`，表格被 `padding(.trailing,)` 压窄；且 `compactColumns` 在打开抽屉时恒为真（条件含 `inspectorShown`），**一开抽屉就隐藏「应用」列**。与规范 §4「彻底禁止 Inspector 参与宽度分配 / 零侵入」冲突，也与启动项页已采用的 overlay 方案不一致（同一套「复用抽屉」出现两种行为）。1180 下主表由约 880 pt 压到约 536 pt，正是规范要消灭的「表格被挤扁」 | `ProcessesView.swift:103-106`、`:328`、`:336`；规范 §4 / §7-3；v0.6 无「进程抽屉 1180/960」截图，本项为代码级判定 | 删掉 `reserve` 与 `.padding(.trailing,)`，进程页抽屉改用与启动项一致的 overlay + 轻遮罩（`LaunchItemsView.swift:119-126` 同款），并补 `keyboardShortcut(.cancelAction)`；改后补 1180/960 两张进程抽屉截图 |

### P2（不阻塞，v0.6 收尾或 v0.7 处理）

| ID | 问题 | 证据 | 建议 |
|---|---|---|---|
| P2-01 | 进程抽屉无 Esc 关闭（启动项有），关闭通道不统一 | `ProcessesView.swift` 无 `keyboardShortcut`；`LaunchItemsView.swift:580` | 随 P1-01 一并补 `.cancelAction` |
| P2-02 | 进程「应用」列只有文字，**没有 18×18 真实应用图标**（规范 §5 明确要求 `NSRunningApplication.icon`） | t4 `process-1180/960`；`ProcessesView.swift:887-897` 仅 `Text` | 图标异步缓存（`NSWorkspace.icon(forFile:)`），取不到时留 18 pt 占位而不是缩进塌陷；团队任务未含图标，可列 v0.7 |
| P2-03 | 抽屉宽度固定 **344**，1180 下未按规范用 380（960 规范下限 340 满足） | `LaunchItemsView.swift:540`；t3 `drawer-1180` 实测约 344 | 按窗口宽度 344/380 两档；与 P1-01 抽公共壳时一起做 |
| P2-04 | 启动项 **Label 未独立成列**（规范 8 列 → 实际 7 列，Label 作名称列副标题） | `LaunchItemsView.swift:925-955` 行结构；t3 截图 | 团队任务 t3 明确「displayName 主 + label 副」，属**有意取舍**：记录为规范漂移即可；若后续要加强横向对比再拆列 |
| P2-05 | 分页器「上一页/下一页」是图标而非文字按钮；「50 条/页」隐藏了菜单箭头（`menuIndicator(.hidden)`），可发现性弱 | `SBPagination.swift:60-93`；t2/t3 分页栏截图 | 至少恢复菜单箭头；或在帮助文案外给 hover 提示（已有 `.help`） |
| P2-06 | 总览 CPU 卡不再显示「N 核 · 单核基准合计 X%」（规范 §6 要求双口径并存）；内存无「App/连线/压缩/交换」分项 tooltip | t4 `overview-1180`（footer 仅 `系统采样 · 2s · 22:32:48`）；`OverviewView.swift:135/147` | CPU footer 或在 help 里补核心数与旧口径；内存 help 已写公式，补分项数值（数据已在 `MemoryPressureInfo`） |
| P2-07 | 960 布局两处：总览四卡变「3+1」右侧大片留白；系统工具 tabs 被压成「快捷… / 传…」 | t4 `overview-960`、`sensors-960` | 960 下指标卡改 2×2；tabs 在窄宽改图标+短标签或换行 |
| P2-08 | **证据缺口**（5 项）：① 全部 19 张截图的侧栏版本徽章仍是 **v0.5.0**（`Info.plist` 现为 0.6.0，版本号在 `0c69e00` 才随 t7 一起改）；② 无暗色截图；③ 无「页头滚动后 1 pt 分隔线」截图；④ 无「第 2 页 / 翻页后搜索重置」截图；⑤ 无「传感器不可用」截图 | t2/t3/t4 全部截图左下 `v0.5.0`；`Resources/Info.plist` = 0.6.0 | 重截 3 张即可覆盖主风险：暗色顶栏（滚动前后各一）、第 2 页 + 搜索重置、传感器不可用/部分可用；顺带把版本徽章刷新到 0.6.0 |
| P2-09 | 切换「来源」筛选后**跨筛选保留选中**：`launch-system` 显示「已选中 49 项」但当前页无任何勾选，用户看不到被选中的是谁 | t3 `launch-system`；`LaunchItemsView.swift:144` 仅重置分页 | 切来源时清空选择，或批量栏提示「含其他筛选 48 项」；删除确认框已列清单，风险可控 |
| P2-10 | 确认框主按钮文案「移入废纸篓…」带省略号（同历史 RR-01「刷新 DNS…」模式），像被截断 | t3 `delete-confirm` | 改为「移入废纸篓」，省略号交给 `.help` 或后续步骤 |

> P3（不计入）：`侧栏 v0.5.0` 徽章本身是 P2-08 的一部分；进程页底部「当前为扁平进程列表…」说明文案可保留。

---

## 3. 逐域观察记录（截图细节）

### 3.1 顶部栏（A）

- 1180×760 / 960×700 亮色下，内容区顶部即 52 pt 页头：左「总览 / 进程 / 启动项（+`系统级只读`徽章）」、右「搜索 / 刷新（仅总览、启动项出现）/ 需授权徽章」；**没有系统胶囊、没有玻璃高光、没有与标题脱节的横线**，与旧构建（`docs/qa/v06/shots/baseline-v0.5-header.png`）的工具栏玻璃带已不同。
- 交通灯（红黄绿）落在 Sidebar 顶部 x≈14–72，页头标题从 x≈292 起，水平方向零重叠；960 下 Sidebar 收窄后仍不重叠。
- 页头与内容之间在静止态无分隔线（截图像素上无整行同色横线）；`SBPageHeader.swift:74-82` 以 `opacity(scrolled ? 1 : 0)` 控制，滚动探测用 `NSClipView` 边界（`:170-172`，阈值 4 pt 容差），逻辑与截断风险处理合理。

### 3.2 分页（B）

- 进程 1180：`共 1,148 项 · 当前第 1–50 项  ‹  [1]  / 共 23 页  ›   50 条/页`，40 pt 粘性条位于滚动视口之外，最后一行文字（`Google Chrome Helper (Apertif)`）完整可读、与分页栏无重叠；进程 960：`共 1,134 项 / 共 23 页`，同样不遮数据。
- 启动项 1180：`共 929 项 · 第 1–50 项 / 共 19 页`；960：`共 941 项 / 共 19 页`；分页栏带 1 pt 顶部线、不透明底色，与表格卡片同宽（`LaunchItemsView.swift:331-336`）。
- 页数算式：1148/50→23、1134/50→23、929/50→19、941/50→19、465/50→10，全部 = `ceil(n/50)`，无空页。
- 重置：进程 7 个 `onChange`（搜索/排序/仅我的/架构/CPU 口径/高 CPU）全部 `refreshRows(); resetPaging()`；启动项搜索与来源切换同样重置（`:143-144`）。翻页本身也触发 `scrollTopToken`（`:144`），滚回顶部。
- 缺口：⌥←/⌥→ 由菜单 `NotificationCenter` 广播（`SysBoxApp.swift:74-76`），未实测。

### 3.3 启动项表格与批量（C/D）

- 1180：六来源分段（全部/用户 Agent/全局 Agent/全局 Daemon/系统 Agent/系统 Daemon）完整可见；960 也未出现省略或裁切——上一轮 DR-04 的分段溢出问题没有回归。
- 表格：复选框 36 / 名称弹性（副标题 Label，`truncationMode(.middle)`）/ 来源 96 / 状态 90 / PID 64 右对齐等宽 / 启用 48（mini Toggle，`#F2711C` 琥珀开态）/ 更多 36；行高 44、1 pt 细分隔线、hover 高亮、聚焦行琥珀浅底。
- 系统项（`系统 Agent`）：名称后 `lock.fill`、开关 `opacity 0.35` 禁用、tooltip 说明 SIP 只读；PID 未运行显示 `—`。
- 批量栏：未选中态右侧常驻「删除全部失效 (6)」（红字 ghost，0 时禁用）；选中态整条 `accent 8%` 浅底：`已选中 N 项` + `取消选择` + `删除选中 (N)` + `删除全部失效 (N)`，高 40。
- 确认框：标题 `确定要删除所选的 50 个启动项吗？` + `需要管理员权限` 徽章；影响清单含目标数量（用户级 37 / 系统级 13 / 跳过 0）、示例 plist 三条、可逆性（移入废纸篓）、权限级别（13 项合并为一次授权）；勾选「我已了解」后主按钮才可用（截图里主按钮为浅红禁用态）。

### 3.4 抽屉（E）

- 启动项 1180/960：抽屉以 8 pt 内缩悬浮在右侧，宽 344、圆角、`shadow(0.18, r24, -6)`；主表列宽、Sidebar 宽度零变化，仅被覆盖；遮罩 `black 5%` 仅拦截点击（未视觉压暗，属任务允许的「轻遮罩/无遮罩」）。
- 内容：`01 · 状态`（来源/状态/PID/上次退出码/已禁用/失效·孤儿/归属/签名/plist 修改）、`02 · 关键字段`（Label/Program/参数/RunAtLoad…）、底部 `禁用并停止`、`导出 plist`、危险区 `移入废纸篓…`；960 下内容滚动、底部操作栏固定可见。
- 关闭：`×`（`LaunchItemsView.swift:580` 同时绑定 `.cancelAction` = Esc）、点遮罩（`:121-123`）。
- 进程抽屉：`ProcessesView.swift:103-106` 仍预留 344 pt，见 P1-01。

### 3.5 进程应用列（F）

- 1180 / 960 均显示「应用」列（156 pt）：`WindowServer→WindowServer`、`mDNSResponder→mDNSResponder`、`抖音 Helper (Renderer)→抖音`、`Google Chrome Helper (Apertif)→Google Chrome`、`com.apple.DriverKit-Applb…→com.apple.DriverKit-Ap…`（截断 tail，可读）。
- 搜索占位升级为「搜索应用 / 进程名 / PID / 用户…」，核心过滤同时匹配 `name / appName / pid / user / commandPath / architecture`（`ProcessModels.swift:220-225`）。
- 排序按 `appDisplayName` 本地化比较（`ProcessModels.swift:240`）。
- 缺图标（P2-02）；未开抽屉时列正常，开抽屉即消失（P1-01 根因）。

### 3.6 传感器（G）

- 1180/960：`传感器 · IOHID 温度 + APPLESMC 风扇` 卡头 + `有可用读数` 徽章 + `采样时间 22:39:04`；温度段 `CPU 58.4 °C 平均 11 路`、`GPU 58.3 °C 平均 3 路`、`电池 35.0 °C`；风扇段 `2 个风扇 · 转速区间`、`当前转速 3257 RPM（平均 2 路）`、`1350–5349 RPM`、`数量 2`。
- 与 t1 核心层实测（CPU 60.6℃ / 风扇 3459–3562 RPM）同一量级，不是占位值；页脚注明来源（IOHID / AppleSMC）与「读不到显示—不填 0」的口径。
- 960 下卡片与行完整、无横向裁切；仅顶部 tabs 文字被压（P2-07）。
- 缺口：没有「不可用 / 部分可用」截图；`sensorRow` 的 `—`+reason 分支（`ToolsView.swift:819-853`）未在画面上验证。

### 3.7 CPU / 内存（H）

- 总览 1180：CPU `67.2 %`，footer `系统采样 · 2s · 22:32:48`；MEM `47.9 / 96.0 GB`，footer `交换 0 B · 压力 充裕`；右上 `系统采样 22:32:48`。与旧构建（同一页面 15.3 % + 「12 核 · 单核基准合计 184.0%」）相比，口径已从「进程求和 / 双口径并列」切换为**系统级采样**，数值可信度显著提高（QA 探针：内存偏差 0.06–0.25%，CPU 对 top 0.35–3.76 pp）。
- 进程页 CPU 列头 `CPU % · 单核`，tooltip 说明当前口径；`cpuBasis` 切换会重置分页。
- 一致性：总览与菜单栏均读 `systemCPUPercent / systemMemoryUsedBytes`（`MenuBarPanel.swift:16/18`，见 `39e957d`），不再出现一处 RSS 一处系统值；进程页另有每进程单核口径，语义分离且列头标注。
- P2-06：双口径的「累计/核心数」信息从卡片上消失，只留在帮助文本里；内存缺分项 tooltip。

---

## 4. 证据索引

| 文件 | 尺寸 | sha256（前 12） | 用途 |
|---|---|---|---|
| `docs/screenshots-t2/overview-1180x760.png` | 1180×760 | `0ae11e383117` | 顶栏静止态、旧 CPU 双口径（对照） |
| `docs/screenshots-t2/process-1180x760.png` | 1180×760 | `e921ad01147a` | 分页栏、应用列 |
| `docs/screenshots-t2/process-960x700.png` | 960×700 | `1015e6f897b9` | 960 分页/列宽 |
| `docs/screenshots-t3/launch-1180x760.png` | 1180×760 | `d36e58270ed8` | 启动项表格、批量栏默认态 |
| `docs/screenshots-t3/launch-960x700.png` | 960×700 | `9aecf71d26be` | 960 六来源分段 |
| `docs/screenshots-t3/launch-selected-1180x760.png` | 1180×760 | `7d1ae3ae1c88` | 批量栏选中态（全选当前页 50） |
| `docs/screenshots-t3/launch-system-1180x760.png` | 1180×760 | `b7cf52d54123` | 系统项锁只读、跨筛选选中 |
| `docs/screenshots-t3/drawer-1180x760.png` | 1180×760 | `01b769455820` | 抽屉 1180 零挤压 |
| `docs/screenshots-t3/drawer-960x700.png` | 960×700 | `8ea3638b65cd` | 抽屉 960 |
| `docs/screenshots-t3/delete-confirm-1180x760.png` | 1180×760 | `3b06101b8b9e` | 危险确认与合并授权 |
| `docs/screenshots-t4/overview-1180x760.png` | 1180×760 | `125738dc16df` | 系统 CPU/内存口径 |
| `docs/screenshots-t4/overview-960x700.png` | 960×700 | `21c7a43fb6e5` | 960 四卡 3+1 |
| `docs/screenshots-t4/process-1180x760.png` | 1180×760 | `f7af19a82a3e` | 应用列、搜索占位 |
| `docs/screenshots-t4/process-960x700.png` | 960×700 | `8d3623768c7c` | 960 应用列 |
| `docs/screenshots-t4/sensors-1180x760.png` | 1180×760 | `9460bd86d1a9` | 传感器真实读数 |
| `docs/screenshots-t4/sensors-960x700.png` | 960×700 | `c9965607237f` | 960 传感器、tabs 压缩 |

对照基线：`docs/qa/v06/shots/baseline-v0.5-header.png`（旧工具栏），`docs/screenshots-t2/overview-1180x760.png`（旧「单核基准合计」口径）。

---

## 5. 结论

- **P0 = 0**：顶部栏无随机横线/玻璃胶囊（亮色两档）、分页不遮数据、启动项抽屉零挤压、无假传感器数据、CPU/内存口径正确。
- **P1 = 1**：进程页抽屉仍挤压主表并在打开时隐藏「应用」列（`ProcessesView.swift:103-106/328`），与规范 §4 和「复用抽屉」要求冲突。
- **P2 = 10**：图标缺失、抽屉宽度 344/380、Label 合并列、分页可发现性、CPU/内存透明度、960 布局、5 项证据缺口、跨筛选选中、按钮省略号。

**判定：有条件通过（Conditional Pass）。** 条件：① 修 P1-01（改 overlay + 补 Esc），② 补 3 张证据（暗色顶栏滚动前后、第 2 页/搜索重置、传感器不可用），③ 重截时让版本徽章显示 v0.6.0（当前 19 张均为 v0.5.0 徽章，且启动项截图早于 `0c69e00` 解释器友好名修复）。三项落地后，本设计复核可直接转「通过」，P2 其余项不阻塞 v0.6.

**UI Designer** · SysBox v0.6 设计复核 · 2026-12-19
