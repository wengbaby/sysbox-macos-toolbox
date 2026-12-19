# SysBox v0.7 设计复核清单（t4 · 截图未就绪阶段）

| 项目 | 内容 |
|---|---|
| 文档 | `docs/design-review-v07-checklist.md` |
| 状态 | **准备清单，不是结论、不是验收报告**。t2（shell-ux）/ t3（overview-wifi）未落地，现有截图均为 v0.6；本文件只固化待检项、测量方法、判定口径与取证约束。收到「新截图就绪」后再出 `docs/design-review-v07.md` |
| 作者 | UI Designer（Workbuddy 专家团队 · ui-designer） |
| 依据 | [2026-12-19-sysbox-v07-acceptance.md](2026-12-19-sysbox-v07-acceptance.md) v1.1（判据编号 R1–R8 与证据规范，本文件与之同编号）、[2026-12-19-sysbox-v07-prd.md](2026-12-19-sysbox-v07-prd.md)（`b527628`）、`docs/qa/v07/README.md`（取证实测工具）、[design-review-v06.md](design-review-v06.md)（上轮遗留） |
| 更新 | 00:45 初稿 → 00:52 按 `b527628` 断点裁决改写 → **01:00 按「后台取证」硬约束 + 验收矩阵 v1.1 改写（删除叠图判据、改用 AX 坐标表与现成 harness、补 §8 后台能力矩阵）** |

> **两条不可协商的前提**
> 1. **判据只认 `acceptance` v1.1 的 R 编号**：本文按 R1–R8 组织，结论也按 R 逐条给，避免与 QA 清单出现两套语言。
> 2. **新证据一律后台取证**（用户硬约束）：禁止 cliclick / System Events keystroke / 前台激活（`raise`/`activate`）/ 移动鼠标；截图只用 `screencapture -l <CGWindowID>`；窗口尺寸只用 AXUIElement。既有前台截图可保留，但不得作为 v0.7 判据。

## 0. 当前基线（用于事后判断「是否真的改了」）

| 位置 | 现状（v0.6 / 基线快照 `f84e4c3`） | v0.7 要求 | 来源 |
|---|---|---|---|
| `Sources/MacToolboxApp/Shell/SysBoxApp.swift:21` | `.defaultSize(width: 1180, height: 760)` | 默认 **1440×900** | R5.1 |
| `Sources/MacToolboxApp/Shell/RootView.swift:54` | `.frame(minWidth: 960, minHeight: 640)` | 最小 **960×700**（宽合规、高差 60 pt） | R5.2 |
| `Sources/MacToolboxApp/Shell/RootView.swift:44` | `navigationSplitViewColumnWidth(200/232/280)`，折叠即整列隐藏 | 收起 64 pt rail，8 图标 | R7.1 |
| `Sources/MacToolboxApp/Components/SBMetricCard`（`OverviewView.swift:566/600`） | `minHeight: 148` | 等高且 **≥148**（156 仅建议） | R4.2 / C12 |
| `Resources/Info.plist:22` | `0.6.0` | 证据铭牌应为 **v0.7.0 + 构建时间** | acceptance §1-3 |
| `docs/qa/v07/harness/shots.sh` | 含 `/tmp/sbaxv7 "$PID" raise` | 该子命令**未实现**（`axv7` 无 `raise` case），实际是 no-op；仍须删除以免误以为已激活 | §8 |

> 行号以基线快照为准；实现落地后以新代码复核，不采信本节行号。

## 1. 证据清单（按 acceptance §4.3 命名，缺一即记证据缺口）

| # | 截图 | 尺寸/状态 | 对应判据 |
|---|---|---|---|
| E1 | 8 页 | 1440×900，侧栏展开 | R1.1–R1.4、R2.1–R2.6、R5.1 |
| E2 | 侧栏收起态 | 1440×900（rail） | R7.1–R7.6、R5.6 |
| E3 | 总览 | 960×700 / 1180×760 / 1440×900 | R4.1/R4.2/R4.7、R5.4/R5.5 |
| E4 | 总览 | 滚动后（>4 pt） | R1.5 |
| E5 | Wi-Fi | 1440/1180（2 列）+ 960（1 列） | R6.1–R6.4 |
| E6 | 进程 | 1440/1180/960，第 1 页 | R5.3、R8.1、R3.2 |
| E7 | 进程 | 第 2 页（+ 搜索后） | R3.1/R3.3/R3.4 |
| E8 | 启动项 | 1440/1180/960 | R8.2、R2.2 |
| E9 | 进程/启动项抽屉 | 1180×760 | 上轮 P1-01 回归 |
| E10 | 任一页暗色 | 1440×900 | R1.3、R8.4 |
| E11 | 侧栏铭牌 | v0.7.0 + 构建时间 | acceptance §1-3 |

命名：`docs/qa/v07/shots/R<id>-<page>[-<state>]-<WxH>.png` + 同名 `.txt` 铭牌（`harness/plate.sh`）。像素判据按实际倍率换算（本机 2×，1 pt hairline = 2 px）。

## 2. 判据与测量方法（R1–R8）

> 方法优先级：**AX 坐标表 > 像素测量 > 目视**。`acceptance` C5 已否决「8 页叠图」（标题文字本就不同，叠加必然差异），本文不再使用叠图，改为「AX frames 逐页比对 + `headerline.py` 整行横线 + `titlehi.py` 标题底色方差」。

### A. R1 页头：无高亮、静止无横线

| 判据 | 方法 | 容差 |
|---|---|---|
| R1.1 页头 52 pt、8 页一致 | `axv7 rects` 取页头 frame 高度 ×8 | ±0.5 pt |
| R1.2 标题左缘 46 pt；按钮组右缘 = 内容宽 − 16 | `geoms.py header <dump> --expect-title-x 46`（默认 -1 = 不判，必须显式传）/ 按钮 frame | ±1 pt |
| R1.3 标题无背景/圆角/描边/选中态 | `titlehi.py <png> --x0 --x1` 判标题带第二底色方差；代码审 `Text(title)` 无 `.background/.overlay` | 方差 ≈ 0 |
| R1.4 静止 y=52 整行为 canvas | `headerline.py <png>`（逐行判整行同色） | 整行同色 |
| R1.5 滚动 >4 pt 后 1 条 1 pt hairline | `headerline.py` 于 E4；逻辑见 `SBPageHeader.swift` 阈值 4 pt | 2× 屏 = 2 px |
| R1.6 无 `ToolbarItem` / `.toolbar { }` | `grep -rn "ToolbarItem\|\.toolbar {" Sources/MacToolboxApp`；允许 `.toolbarBackground(.hidden)`、`window.toolbar = nil`（C9） | 命中 0 |
| R1.7 两态交通灯可点、页头不遮挡 | 展开/收起各 1 张；AX 读交通灯按钮 frame 与页头 frame 无交叠 | 0 重叠 |

### B. R2 二级头统一（v0.6 缺口，本轮新建）

| 判据 | 方法 | 容差 |
|---|---|---|
| R2.1 8 页仅 1 个页头、无页内第二标题 | 8 页 AX 文本树里顶层标题计数 | = 1 |
| R2.2 二级头**冻结 5 页**（进程/启动项/网络/系统工具/权限）、高 44 pt | `axv7 rects` 取二级头 frame | ±0.5 pt |
| R2.3 左右 padding 24、与内容左缘对齐、距首行 16 | 二级头内首控件 x vs 内容 x；下沿到首行 y | ±1 pt |
| R2.4 其余 3 页（总览/Wi-Fi/代理）不空占位，首元素顶距页头 20 | 首元素 y − 52 | ±1 pt |
| R2.5 页面级分段控件只在二级头 | 目视 + AX 层级（页头子树内无 segmented） | 0 命中 |
| R2.6 5 页二级头 y/高彼此一致 | 5 份 frames 对比 | ±1 pt |

### C. R3 分页可感（P0 门禁）

| 判据 | 方法 | 容差 |
|---|---|---|
| R3.1 默认 50/页，可选 25/50/100，改页大小回第 1 页 | 截图 + AX（`settext`/`press` 均为后台 AX 动作，见 §8） | 精确 |
| R3.2 分页栏 sticky 视口底部、高 40、含「第 x / y 页 · 共 N 条」与条数选择器 | E6/E7 截图 + AX frame（底栏 y 应贴内容区底部，且滚动后 y 不变） | 40 ±0.5 pt |
| R3.3 只渲染当前页 | AX 行元素计数 ≤ pageSize；代码审 `pager.slice` | ≤ pageSize |
| R3.4 搜索/筛选/排序/来源切换 → 回第 1 页、清空跨页选择、滚顶 | 第 2 页 → `settext` 搜索（AX 设值，非按键）→ 复截 | 精确 |
| R3.5 翻页 P95 ≤100 ms（20 次） | `os_signpost`（按键→首帧）或录屏逐帧；`timed.sh` 只作上界参考 | P95 |
| R3.6 连翻 10 次 footprint 增量 ≤10 MB | `ps -o rss=` 前后 3 次取中位 | ≤10 MB |
| R3.7 滚动 55fps 或 hitch ≤5ms/s；搜索 <200 ms | `xctrace` Core Animation 10 s；无 trace 则降级并标注 | 采样 |
| R3.8 ⌥←/⌥→ 回归、⌘G 聚焦页码 | **见 §8-B：后台无按键能力**，降级为代码证据 + AX 菜单项可达性 | 注明方法 |

### D. R4 总览四卡与系统 CPU

| 判据 | 方法 | 容差 |
|---|---|---|
| R4.1 三档等宽等高（960 为 2×2，两列等宽、两行等高） | `geoms.py cards <dump>`（AX 优先；默认卡名 `CPU 使用率,内存使用,磁盘使用,网络吞吐`，**若卡头改成「01 · CPU」需传 `--names`**）；拿不到卡片框用 `cardpix.py` | ≤1 pt |
| R4.2 磁盘卡不特殊；四卡 `minHeight ≥148` | frames 对比 + 代码常量 | ≥148 pt |
| R4.3 CPU = 全部核心（user+system+nice）/ 总 tick，0–100 | 代码审 `host_statistics` 差分；读数不越界 | 值域 |
| R4.4 tooltip 明写口径 + footer「系统采样 · 2s · HH:mm:ss」 | AX `help` 属性读取（**不需要 hover 截图**） | 文案命中 |
| R4.5 与 `top -l 2 -n 0 -s 1` 第二段 busy 比 10 组 | `accuracy/main.swift`；均值 ≤5 pp 且 ≥9/10 组 ≤8 pp | 统计 |
| R4.6 进程页仍为单核口径（可 >100）+ 列头 tooltip | 代码审 + AX help | 文案 |
| R4.7 数值/单位同基线、footer 单行 | frames y 对比；截图无换行 | ≤2 pt |

**后台取证注意**：窗口被遮挡时应用会按 occlusion 降频（v0.5 性能修复引入），后台截图里的 CPU 读数与 footer 时间戳可能冻结 —— **R4.5 一律用 `accuracy` 探针，不用截图**；截图只判几何与文案。

### E. R5 窗口与响应式

| 判据 | 方法 | 容差 |
|---|---|---|
| R5.1 首启 1440×900（逻辑屏 ≥1512×982） | `axv7 windows` / `getframe` | ±2 pt |
| R5.2 最小 960×700，再拖不缩 | `axv7 frame 960 700` 后复读 | 精确 |
| R5.3 960 下无横向裁切、无重叠；关键列可见 | E6 截图 + frames | 0 处 |
| R5.4 1180→1440 四卡仍 4 列、单卡 ≥+20%（213 → 278） | 卡片区 900→1160，单卡 `(卡片区−48)/4` | ≥20% |
| R5.5 断点按内容宽：四卡 ≥880/600；Wi-Fi 880 | `geoms.py header --sidebar-width 232/64` 打印预期列数与实测对比 | 精确 |
| R5.6 两态均满足 | 每档 × 展开/收起 | 两态 |

**换算表（acceptance §4.1 冻结）**：内容宽 = 窗口 − 侧栏（232/64）；卡片区 = 内容宽 − 48；四卡单卡宽 = (卡片区 − 48)/4。

| 窗口 | 内容宽(展开/收起) | 卡片区(展开/收起) | 四卡单卡(展开) |
|---|---|---|---|
| 960×700 | 728 / 896 | 680 / 848 | 2×2：332（收起 4 列：200） |
| 1180×760 | 948 / 1116 | 900 / 1068 | 213 |
| 1440×900 | 1208 / 1376 | 1160 / 1328 | 278 |

### F. R6 Wi-Fi 等高

| 判据 | 方法 | 容差 |
|---|---|---|
| R6.1 同列底边差（当前连接/信号质量、信道拥塞/附近网络） | `geoms.py bottoms`；兜底 `cardpix.py` | ≤1 pt |
| R6.2 1180/1440 两列、960 一列、不得 3 列 | 截图列数 + `geoms.py` 预期 | 精确 |
| R6.3 header/footer 对齐、内容不足 Spacer 撑高 | frames y 对比 | ≤1 pt |
| R6.4 拉宽同步增长、无固定宽 | 1180 vs 1440 卡宽 | 记录实测 |

960 为 1 列时「同列底边差」不适用 → 改判「两卡间距一致 + 各卡自身 header/footer 对齐」，避免用无法成立的判据卡结论。

### G. R7 64 pt 图标 rail

| 判据 | 方法 | 容差 |
|---|---|---|
| R7.1 收起侧栏宽 64、仅 8 图标、无文字/分组、badge 退化 | `axv7 rects` + 截图（rail 内无文本元素） | 64 ±1 pt |
| R7.2 8 图标可见可点、tooltip 显示模块名 | AX `help` 属性 8/8（**后台可读，不需要 hover**）；`press` 逐个切页验证 | 8/8 |
| R7.3 选中态 3 pt accent 条或浅底，全 rail 一致 | 像素测量 + 代码 | 3 ±1 pt |
| R7.4 顶部 28 pt 交通灯安全区 + 展开按钮；底部采样图标可暂停 | frames：首图标顶 − 窗口顶 ≥28；底部元素存在 | 通过/不通过 |
| R7.5 ⌘⌥S / 页头按钮切换；全屏、拖动、⌘1–⌘8 回归 | **见 §8-B**：按键无法后台注入 → 代码证据 + AX 菜单项 `press` | 注明方法 |
| R7.6 每图标 accessibilityLabel = 模块名 | AX dump 标签表 | 8/8 |

### H. R8 应用图标

| 判据 | 方法 | 容差 |
|---|---|---|
| R8.1 进程应用列 18×18 + 名称；无 bundle 用 SF Symbol；不得空白/纯色块 | E6 截图 + `icons.py`（只判空白/白块，存在性需目视配对） | 18 ±1 px |
| R8.2 启动项 .app → bundle 图标；daemon → SF Symbol；同名同图标 | E8 截图 | 目视 |
| R8.3 非主线程读盘、缓存键 bundlePath、missing 只试一次 | 代码审 + 缓存命中日志 | 审查 |
| R8.4 深浅两主题不描边/裁切/反色，18×18 居中 | E10 暗色 + E6 亮色 | 目视 |
| R8.5 滚 50 行/翻 10 次，footprint 增量 ≤5 MB | `ps -o rss=` | ≤5 MB |

## 3. 判定口径

| 级别 | 定义 | 影响 |
|---|---|---|
| **P0** | R1–R5 任一判据失败 | **不通过**（v0.7 不发版） |
| **P1** | R6–R8 失败或可见体验缺陷 | **有条件通过**（可降级发版并在 release notes 标注） |
| **P2** | 规范漂移、证据缺口、文案/省略号类细节 | 不影响结论，列遗留 |

结论规则：R1–R5 全过且 R6–R8 全过 → **通过**；R1–R5 全过且 R6–R8 有 ≤3 项可一轮修 → **有条件通过**；R1–R5 任一失败 → **不通过**。

## 4. 已关闭的裁决（留档，避免重复讨论）

| 原问题 | 裁决 | 依据 |
|---|---|---|
| Q1 960 档 vs 最小 1100 | 最小 **960×700**，保留 960 证据档 | PRD `b527628` |
| Q2 四卡断点 | 内容宽 **≥880 → 4 列**；600–879 → 2×2；<600 → 1 列 | 同上 |
| Q3 Wi-Fi 断点 | 内容宽 **≥880 → 2 列**；<880 → 1 列 | 同上 |
| Q4 8 页「叠图」 | **删除**：无方法无阈值，8 页标题文字不同必然差异；改为 AX 坐标表 + `headerline.py` + 标题底色方差 | acceptance C5 |
| Q5 卡片 `minHeight` | 门禁 **≥148**，156 仅设计建议 | acceptance C12 |
| Q6 `.toolbar` 禁令 | 禁 `ToolbarItem` 与 `.toolbar { }`；允许 `.toolbarBackground(.hidden)`、`window.toolbar = nil` | acceptance C9 |

## 5. 后台取证规范（用户硬约束，00:58 起生效）

### 5.1 允许 / 禁止

| 允许（后台、不打断用户） | 禁止 |
|---|---|
| `screencapture -x -o -l <CGWindowID> <png>`（窗口级，不抓全屏、不激活） | cliclick 任何用法 |
| AXUIElement：`AXSize`/`AXPosition` 设尺寸；`AXPress`（含侧栏行、分页按钮、菜单项）；`AXValueSetAttribute` 写入文本框（搜索）；读 `AXHelp`/`AXLabel`/`AXFrame` | System Events keystroke / `osascript -e 'keystroke'` |
| `CGWindowListCopyWindowInfo` 取 CGWindowID / 窗口列表 | `raise`、`activate`、`NSApp.activate`、任何把 SysBox 提到前台的动作 |
| `open -g`（后台启动）、`defaults write` + 重启应用 | `cliclick m:`、`CGWarpMouseCursorPosition`、任何移动系统光标 |
| `ps`/`top`/`xctrace`/`footprint` 采样；`grep` 代码审查 | 前台截图冒充后台证据 |

**自检**：每次 AX 操作前后比对前台应用 PID（`lsappinfo front`），必须不变；变了即视为违反约束，该批证据作废。

### 5.2 能力矩阵：哪些判据在后台仍可测

| 原判据 | 后台可测？ | 替代路径 |
|---|---|---|
| R1.1–R1.4、R1.6–R1.7 几何与像素 | ✅ | AX frames + 截图 |
| R1.5 滚动后 hairline | ⚠️ 无 AX 滚动 API（`axv7` 未实现 `scroll`） | 二级头/滚动容器的 AX 值可设时用 `settext` 无关；否则**代码证据**（阈值 4 pt 分支）+ 待 t2 提供可设初始滚动的测试钩子 |
| R2.* 二级头几何 | ✅ | AX frames |
| R3.1/R3.3 页大小与切片 | ✅ | `press` 分页按钮 + AX 行计数 |
| R3.2 sticky 底栏 | ✅ | AX frame（滚动前后 y 不变即可证 sticky，无需滚轮） |
| R3.4 搜索回第 1 页 | ✅ | `settext` 写搜索框（AX 设值，不是按键） |
| R3.5/R3.7 时延与帧率 | ⚠️ | signpost / xctrace / `timed.sh` 上界，方法必须写明 |
| R3.8 ⌥←/⌥→、⌘G | ❌ 无按键注入 | 代码证据 + AX 菜单项 `press`（若快捷键已挂菜单）；不作「实测通过」 |
| R4.5 CPU 对照 | ✅（且**应**用探针） | `accuracy/main.swift`；截图因 occlusion 降频不可用 |
| R5.* 窗口尺寸与断点 | ✅ | `axv7 frame` + `windows` |
| R6.* Wi-Fi 底边 | ✅ | `geoms.py bottoms` / `cardpix.py` |
| R7.2 hover tooltip | ✅（改用 AX） | 读 8 个图标的 `AXHelp`，**不需要 hover 截图** |
| R7.5 切换与全屏/⌘1–⌘8 | ⚠️ 部分 | 页头展开按钮可 `press`；全屏可用 AX 窗口属性；快捷键同上降级 |
| R8.1/R8.2/R8.4 图标外观 | ✅ | 截图 + `icons.py` |
| R8.5 滚动/翻页性能 | ⚠️ 翻页 ✅（`press`），滚动需钩子 | footprint 采样用 `ps` |

### 5.3 需要实现方配合的两个后台钩子（否则相应判据只能标「代码证据」）

1. **初始滚动偏移**：用于 R1.5（滚动后 hairline）与 R3.2（滚动后底栏仍 sticky）。建议 `SYSBOX_TEST_SCROLL` 环境变量或 `UserDefaults` 键，在 `SBPageScroll` 初始化时应用一次。
2. **初始页面 / 初始页码**：用于 8 页取证（R1/R2）与 R3.3/R3.4 的「第 2 页」起点。建议 `SYSBOX_TEST_PAGE` / `SYSBOX_TEST_PAGE_INDEX`。若都不提供，8 页取证可退化为「`press` 侧栏行」（AX 合法动作），但**第 2 页**必须靠 `press` 分页按钮，仍可接受。

> 这两个钩子属于测试辅助，不进产品 UI；若实现方拒绝，则上表 ⚠️ 项在报告中如实降级为「代码证据 + 证据缺口」，不冒充实测。

### 5.4 现有 QA harness 的约束偏差（需 t5 修）

| 文件 | 问题 | 处理 |
|---|---|---|
| `docs/qa/v07/harness/shots.sh` | 调 `/tmp/sbaxv7 "$PID" raise`；`axv7` 无 `raise` case（实测 no-op） | 删掉该行，避免误以为已激活；截图本身已是 `screencapture -l`，合规 |
| `docs/qa/v07/harness/dump-pages.sh` | 同上 `raise` 行 | 同上；`press` 属 AX 动作可保留，但需加「前台 PID 未变」校验 |
| `docs/qa/v07/README.md` | 声称 `axv7` 支持 `key`/`type`/`scroll`，代码无对应 case | README 更正，或明确这些动作不可用（后台也无按键注入途径） |
| `docs/qa/v07/harness/timed.sh` | 若用 `press` 计时，属 AX 可见变化上界 | 保留并标注上界 |

## 6. 复核上轮遗留（v0.6 → v0.7 回归项）

| 上轮 ID | 内容 | 本轮对应 |
|---|---|---|
| P1-01 | 进程抽屉参与宽度分配、打开即隐藏「应用」列 | E9 回归 |
| P2-02 | 进程「应用」列无图标 | R8.1 |
| P2-05 | 分页器菜单箭头隐藏、可发现性弱 | R3.2 观察项 |
| P2-07 | 960 总览 3+1 留白、系统工具 tabs 压字 | R4.1（960 应为 2×2）、R2 观察 |
| P2-08 | 暗色/滚动后/翻页后搜索/不可用态截图缺 | E4/E7/E10 |
| — | 侧栏版本徽章陈旧（连续两轮 P2） | E11 铭牌 v0.7.0 |

## 6.5 代码证据台账（commit `d92d725`，t6 前的快照）

仅记录「截图看不到」的行为判据；实现可能继续变动，**引用时以复核时的代码为准并重取行号**。

| 判据 | 位置 | 事实 |
|---|---|---|
| R1.3 标题无底色 | `SBPageHeader.swift:48/57` | `Text(title)` 无填充/圆角；`.background(WindowDragArea())` 是 `mouseDownCanMoveWindow` 的透明拖拽区（`:117-122`，无绘制）→ 像素方差仍以 `titlehi.py` 为准 |
| R1.5 滚动阈值 | `SBPageHeader.swift:197-206` | `clipView.bounds.origin.y > 4` 触发，`emit` 去抖；探测失败则不显示分隔线（降级无副作用） |
| R1.6 无系统工具栏 | `grep -rn "ToolbarItem\|\.toolbar {" Sources/MacToolboxApp` | **0 命中**；壳层已改为 HStack，不再走 `toolbarBackground` 路径 |
| R2.2 二级头覆盖 | `ProcessesView.swift` / `LaunchItemsView.swift` | 目前 **2/5** 页接入 `SBPageSubheader`；网络/系统工具/权限由 t6 补 → 未完成前 R2 不能判通过 |
| R3.1/R3.3 分页 | `SBPagination.swift:12/16/27/31` | 默认 `pageSize 50`；页数上取整；`slice` 只给当前页区间 |
| R3.2 分页栏 | `SBPagination.swift:100` | `.frame(height: 40)`；sticky 需截图验证（滚动前后底栏 y 不变） |
| R3.8 快捷键 | `SysBoxApp.swift:75-82` | ⌘G、⌥←/⌥→、⌘⌥S、⌘1–⌘8 均挂在菜单项 → 后台可用 AX `press` 菜单项作证，**不作按键实测** |
| R4.1 断点 | `OverviewView.swift:126` | `pageWidth >= 880 ? 4 : (>=600 ? 2 : 1)`，显式取列数（非 `adaptive`） |
| R4.2 卡高 | `OverviewView.swift:622` | `minHeight: 156` ≥ 门禁 148 ✓ |
| R4.4/R4.6 口径文案 | `OverviewView.swift:149/158`、`ProcessesView.swift:221/335` | help 写明「user+system+nice / 全部 N 核」；进程页列头「CPU % · 单核」+ 口径 tooltip |
| R5.1/R5.2 窗口 | `SysBoxApp.swift:21`、`RootView.swift:46` | `defaultSize 1440×900`；`minWidth 960`、**content `minHeight 668`**（窗口 960×700 = 668 + 32 标题栏，需用 AX `windows` 实测确认换算） |
| R6.2 Wi-Fi 列数 | `WiFiView.swift:123-143` | `twoColumns = pageWidth >= 880`；2 列用 `Grid` 两行两列、1 列用 `VStack`；`adaptive(minimum:360)` 仅存在于 **loading 骨架**（`:96`）→ 960 加载瞬态可能显示 2 列骨架，记 P2 观察 |
| R7.1 rail 宽 | `RootView.swift:115` | 收起 `.frame(width: 64)`；**壳层由 NavigationSplitView 改为 HStack**（`RootView.swift:1-4` 注释）= acceptance C13 的「替换壳层」回退路径 → R7.5 全回归（全屏/拖拽/交通灯/⌘1–8）为必检 |
| R7.3 选中态 | `SidebarView.swift:404+` | 3 pt 左侧 accent 条 + 浅底 |
| R7.6 标签 | `SidebarView.swift:446` | `.help(module.title)` → AX `AXHelp` 可读，R7.2 tooltip 无需 hover 截图 |
| R8.3 缓存 | `SBAppIcon.swift:17-60` | `cache`/`missing` + `Task.detached(.utility)` 读盘 ✓；但另有 `order`+`evicted` 淘汰逻辑，与 C11「键空间有界、不强制 LRU」相比属**多余实现**，风险是重复读盘 → 由 R8.5 footprint 实测兜底 |

## 6.6 测量管线自检（用 t2 `docs/screenshots-t2/v07-*` 预跑，非结论）

目的：在 QA 补拍前验证「判据能被测出来」，避免截图到了才发现工具或换算不对。

1. **倍率**：`v07-*-1440x900-*.png` 实际 1440×900 像素 = 1440×900 点窗口 → **本轮证据是 1×，不是 2×**（`plate.sh` 的 `scale:` 行会打印 1x）。因此 R1.5 的 1 pt hairline = **1 px**；acceptance §4.3「Retina 2× → 2px」在本机不成立，判定按 1× 换算。
2. **工具可用性**：`headerline.py` 在 `v07-overview-1440x900-expanded.png` 输出 `PASS: 页头区未检测到整行对比线`；`titlehi.py --x0 232 --x1 620` 输出 `PASS: 标题带只有一种底色`。两把判定器可直接用于最终证据。
3. **四卡几何（d92d725 构建，1× px）**——与 acceptance §4.1 换算一致：

| 档位 | 列数 | 卡宽（px） | 宽极差 | 卡高 | 顶/底边框 |
|---|---|---|---|---|---|
| 1440 展开（内容 1208） | 4 | 272/272/271/272 | 1 | 178 | 176 / 354 |
| 1180 展开（内容 948） | 4 | 207/207/206/207 | 1 | 178 | 176 / 354 |
| 960 展开（内容 728） | 2×2 | 322/321 | 1 | 178（两行同为 178） | 191/369、386/564 |
| 960 收起（内容 896） | **4** | 194×4 | 0 | 178 | 176 / 354 |

- 断点行为与 §4.2 完全一致：960 展开 2×2、960 收起 4 列（896 ≥ 880 的边界档按裁决走 4 列）。
- R5.4 增长：1180 单卡 207 → 1440 单卡 272 = **+31.4%**（门禁 ≥20%）；与预测 213→278 的差来自 18 px 滚动条槽（网格宽 1141 而非 1160），不影响判据。
- 卡片间距实测 18 px = 16 pt spacing + 两侧 1 px 描边 ✓（与 `SBSpace.s4 = 16` 吻合）。
4. **Wi-Fi（1440，1× px）**：第一行「当前连接 / 信号质量」x=258–817 与 838–1396（宽 560/559，差 1），**底边同为 y=505** → R6.1 第一组在 d92d725 上已成立（待 QA 补 1180 后正式判）。第二行卡片底边落在 y≈898（贴近窗口下沿），像素法无法区分「卡片底边」与「视口边缘」→ **R6.1 第二组一律用 AX frame 判定，不用像素猜**。
5. **仍缺**：Wi-Fi 1180×760 / 960×700 截图（QA 补）；进程第 2 页 + 搜索后；抽屉 1180；暗色页。

## 7. 本轮不做

- 不评判实现代码风格与性能实现细节（归 t2/t3/t5）；只在「截图看不到的行为」处引用代码作辅证（缓存、切片、快捷键、滚动态）。
- 不对 v0.6 截图下任何 v0.7 结论；不自行构建、不自行 `raise`/激活、不移动光标、不注入按键。
- 不改 `Sources/**`、不 commit、不碰 `.agent-teams/`。
