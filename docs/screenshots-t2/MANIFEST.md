# t2 证据包：壳层 / 二级头 / 侧栏 rail / 应用图标 / 分页（v0.7）

| 项 | 内容 |
|---|---|
| 任务 | t2 [shell-ux]（frontend-developer · attempt 1） |
| 构建 | SysBox v0.7.0，`scripts/build_app.sh`（release，ad-hoc 签名通过） |
| 证据时间 | 2026-12-20（见每个 `.txt` 铭牌） |
| 截图目录 | `docs/screenshots-t2/`（每张 PNG 配同名 `.txt` 铭牌：页/⌘N/侧栏状态/窗口帧/像素/构建） |
| 操作约束 | 收口阶段的验证改为**后台**（`screencapture -l` + AX `AXPress`/`setAttributeValue`），不激活窗口、不移动鼠标；早前完成的 ⌘1–⌘8 / 全屏 / 拖拽取证发生在该约束下达之前，已在此标注 |

## 1. 截图清单（23 张）

| 组 | 文件 | 用途 |
|---|---|---|
| 8 页顶栏 | `v07-{overview,processes,launch,proxy,wifi,network,tools,access}-1440x900-expanded.png` | R1/R2 页头统一、标题无底色 |
| 三档 × 两态 × 三页 | `v07-{overview,processes,launch}-{1440x900,1180x760,960x700}-{expanded,rail}.png` | R5 响应式、R7 rail |

> 960 档为窗口被最小尺寸钳制后的真实尺寸（请求 960×500 → 实际 960×700）。

## 2. 实测数据（AX 坐标，窗口原点 200,120，侧栏 232）

### 2.1 页头（52 pt，8 页一致）

| 页面 | 侧栏按钮 | 标题 | 搜索按钮 | 权限徽章 |
|---|---|---|---|---|
| 总览 | 448,135 (22×22) | 478,136 | 1488,132 | 1560,135 (64×22) |
| 进程 | 448,135 | 478,136 | 1524,132 | 1560,135 |
| 启动项 | 448,135 | 478,136 | 1488,132 | 1560,135 |
| 代理 | 448,135 | 478,136 | 1488,132 | 1560,135 |
| Wi-Fi | 448,135 | 478,136 | 1524,132 | 1560,135 |
| 网络 | 448,135 | 478,136 | 1524,132 | 1560,135 |
| 系统工具 | 448,135 | 478,136 | 1524,132 | —（浅层 dump 截断，标题/按钮与其余 7 页同值） |
| 权限与审计 | 448,135 | 478,136 | 1524,132 | 1560,135 |

- 标题 x=478 = 内容左缘 432 + 16 + 22 + 8 ✓；标题 y=136 与按钮 y=132（28 高，中心 146）同一基线（R1.2 / A2 / A3）。
- 权限徽章右缘 = 1560+64 = **1624 = 窗口右缘 1640 − 16** ✓。
- 搜索按钮 x 在 1488/1524 之间只差「该页是否显示刷新按钮」（28+8=36）✓（规范允许“刷新仅需要的页”）。

### 2.2 横线（`docs/qa/v06/harness/headerline.py`，band=[4,60)）

| 状态 | 输出 |
|---|---|
| 静止 | `PASS: 页头区未检测到整行对比线` |
| 滚动后 | `candidate y=50 canvas (241,240,236) share=1.000 / y=51 (220,217,210) share=1.000` = **仅 y=51 一条 1 pt hairline** |

### 2.3 二级头（44 pt，`SBPageSubheader`）

- 进程页：chips 行 y=326 时窗口 776,265 → 相对 61（26 高，中心 74 = 52+22）→ 行高 **44**，左内边距 24（chips 左缘 = 内容左缘 + 24）。
- 启动项页：分段 tabs 容器相对 y=59（52 + (44−30)/2），chips 相对 y=105（96 + 9）→ **两条 44 pt 行**：52–96、96–140，左缘 x=456 = 432+24 ✓。

### 2.4 侧栏 rail（64 pt）

- rail 容器 AXGroup **64×892**；8 个模块按钮 **40×32**、x=37（rail 左缘 25 + 12），逐个带 `AXHelp=切换到X，快捷键 ⌘N`（tooltip）与 `accessibilityValue 已选中/未选中`。
- 选中态：3 pt 左侧 accent 条 + 浅底（截图 `*-rail.png` 可见）。
- 顶部 28 pt 交通灯安全区 → 「展开侧栏」按钮 y=74；底部采样状态 + 设置 + 版本徽章（截图 rail 列可见）。
- 展开态宽度 232（品牌头 x=41 = 25+16）。

### 2.5 窗口

| 判据 | 实测 |
|---|---|
| 首启（删 `com.sysbox.mactoolbox` 后） | **1440×900**（`applyInitialFrameIfNeeded`，见 §4 说明） |
| 最小 | 请求 800×500 → 实际 **960×700**，再拖不缩 |
| 1180 / 960 档 | 1180×760 / 960×700（截图一致） |

### 2.6 R7.5 回归（五项）

| 项 | 结果 |
|---|---|
| ⌘1–⌘8 | **8/8 PASS**（1 总览 / 2 进程 / 3 启动项 / 4 代理 / 5 Wi-Fi / 6 网络 / 7 系统工具 / 8 权限与审计，逐项读回页头标题） |
| ⌘⌥S 与页头按钮 | 双向切换通过（rail ⇄ 232），切换后无残影、页头按钮位置不变 |
| 全屏 / 退全屏 | 0,0 **2992×1870**（页头 y=15、侧栏按钮 x=248、搜索按钮 2876），退出后回到 1440×900 |
| 窗口拖拽 | 拖页头空白区 (900,68)→(1000,168)：窗口 5,42 → **105,142**（位移与拖拽一致） |
| 交通灯 | 三色按钮 [13,50]/[36,50]/[59,50] 16×16，均在 rail 顶部安全区内，未被内容遮挡（截图为彩点态） |

### 2.7 应用图标

- 进程页：抖音 / MacToolboxApp / DeepSeek Harness 显示真实 bundle 图标；WindowServer、launchd、netop 等无 `.app` 进程显示 SF Symbol（gearshape / terminal），无白块。
- 启动项页：CrossDesk / Setapp 系列 / Audio Routing Kit / RustDesk / SogouInput 显示真实图标；V2rayN LaunchAgent、Hermes Gateway 等无 `.app` 项回退 SF Symbol。
- 视图 18×18（`.frame(width: 18, height: 18)`），缓存键 = bundlePath，LRU ≤512，读盘在 `Task.detached`，主线程只做 `NSImage(data:)`；失败包记入 missing 集合不再重试。

### 2.8 分页

- 默认 50 条/页、可选 25/50/100；粘性底栏 40 pt（截图与 AX 文案「共 913 项 · 当前第 1–50 项」「1 / 共 19 页」「50 条/页」）。
- 翻到第 2 页 = 「当前第 51–100 项」✓；表格只渲染 `pager.slice(rows)`（代码：`pageRows` / `pageItems`）。
- 搜索/筛选/排序/来源切换 → `refreshRows()` + `resetPaging()`（回第 1 页 + 滚回顶部 + 启动项清空跨页选择）；启动项筛选从 body 挪到快照（一次遍历算 4 个 chip 计数 + 排序），body 不再遍历 940+ 行。
- 翻页打点：`os_signpost(.event, log: .pointsOfInterest, name: "PageChange", "page=/size=/total=")`，在进程/启动项 `.onChange(of: pager.page)` 触发（R3.5 测量锚点，供 QA 取 P95）。

### 2.9 构建 / 测试

| 门禁 | 结果 |
|---|---|
| `swift build -c release` | 0 warning |
| `swift test` | **142 tests / 0 failures** |
| `scripts/build_app.sh`（APP_VERSION=0.7.0） | Asset Catalog + PrivacyInfo + ad-hoc 签名校验通过 |
| `grep -rn "ToolbarItem\|\.toolbar {" Sources/MacToolboxApp` | **0 命中**（R1.6；原注释里的 `ToolbarItem.principal` 字样已改写） |

## 3. 本轮未验证 / 需 QA 接手

1. **翻页 P95 ≤100ms、滚动帧率、footprint**：signpost 已埋，但我这边用 AX 逐次点「下一页」会把**目标进程的 AX 缓存**顶起来（实测 10 次翻页后 RSS 由 176 MB → 1.79 GB，停手后回落 -285 MB；同时新起进程空载 150 MB）。这属取证方式造成的假阳性，**内存/帧率必须由 QA 在不做密集 AX 遍历的前提下测**（`ps -o rss=` 前后取中位数 + signpost/xctrace）。
2. **搜索回第 1 页的端到端点击**：`⌘F`/点击聚焦未能在后台复现（收口阶段禁用前台输入），逻辑以代码 + v0.6 QA `ax-processes-search-reset.txt` 为准，建议 QA 用自己的 AX 输入通道复测。
3. **截图叠图/A2 判定**：本轮给出的是 AX 坐标表（8 页同值），未做像素叠图（矩阵 C5 已判定叠图不可测）。
4. **深色主题截图**：本轮只出浅色；暗色顶栏无高亮沿用 v0.6 结论。

## 4. 实现要点（与代码对应）

| 文件 | 变更 |
|---|---|
| `Shell/RootView.swift` | 去掉 `NavigationSplitView`，改 `HStack { 侧栏(232/64) + 内容区 }`；`.frame(minWidth: 960, idealWidth: 1440, minHeight: 668, idealHeight: 900)`（内容 668 = 窗口 700 − 32 标题栏）；首启窗口尺寸在拿到 NSWindow 后显式设一次 1440×900（本布局下 `defaultSize` 会被内容最小尺寸覆盖）；`ignoresSafeArea(.top)` 让页头与交通灯同带 |
| `Shell/SidebarView.swift` | 新增 `SidebarRailView`（64 pt：8 图标 + tooltip + 选中态 + 28 pt 交通灯安全区 + 展开/采样/设置 + 版本）与 `SidebarRailButton`；展开态仍为原 232 pt |
| `Shell/SBPageHeader.swift` | 新增 `SBPageSubheader`（44 pt，左右 24 pt）与 `SBSubheaderText`；页头本身未改结构（标题仍为纯 `Text`） |
| `Shell/AppModel.swift` | 新增 `sidebarExpanded`（⌘⌥S / 页头按钮共用） |
| `Shell/SysBoxApp.swift` | `defaultSize` 1440×900；导航菜单新增「跳转页码…（⌘G）」「展开/收起侧栏（图标栏）（⌘⌥S）」；Commands 内不读取可观察状态（读取会让 SwiftUI 重建菜单并丢掉 ⌘1–⌘8） |
| `Shell/WindowActivityMonitor.swift` | `WindowAccessor` 改为在 `viewDidMoveToWindow` 上报窗口（换壳后原实现取不到窗口） |
| `Components/SBAppIcon.swift`（新） | 图标缓存（LRU ≤512、bundlePath 键、后台读 `.icns` → LaunchServices 回退、Data 跨线程）、`SBAppIcon` 18×18 视图、`sbAppBundlePath(in:)` |
| `Components/SBPagination.swift` | 新增 `focusTrigger`（⌘G）与 `SBPagerSignpost`（PageChange） |
| `Features/Processes/ProcessesView.swift` | 两行筛选条合并为 1 条 44 pt 二级头（chips + CPU 口径 + 搜索 + 刷新）；应用列加 18×18 图标；状态行补架构/筛选计数；⌘G/PageChange 接入 |
| `Features/LaunchItems/LaunchItemsView.swift` | `controlsBar` → 两条 44 pt 行（来源说明+分段+刷新 / chips+搜索）；筛选与排序改快照 `rows`（body 不再遍历 940+ 行）；chip 计数一次遍历；行内加 18×18 图标；PID 改 `Text(verbatim:)`（修 v0.6 遗留的「85,165」千分位） |

> `Features/Overview/OverviewView.swift`、`Features/WiFi/WiFiView.swift`、`Features/Shared/FeatureComponents.swift` 的改动属于 t3（并发写入），不在本任务内。

---

## 5. t6 追加：网络 / 系统工具 / 权限与审计 二级头统一 44 pt（R2.2 收口）

| 项 | 内容 |
|---|---|
| 任务 | t6 · attempt 1 |
| 改动文件 | `Features/Network/NetworkView.swift`、`Features/Tools/ToolsView.swift`、`Features/Access/AccessAuditView.swift`（仅这三个） |
| 取证方式 | **后台**：AXPress 切页 + `kAXSizeAttribute` 改尺寸 + `screencapture -l <CGWindowID>`；全程未激活窗口、未注入键盘/鼠标 |

### 5.1 几何（AX，窗口 30,30 · 侧栏 232 · 内容左缘 262）

| 页面 | 说明文本 | 首个分段 | 刷新按钮 | 行高推断 |
|---|---|---|---|---|
| 网络 | 286,97 250×14 | 1106,91 50×26 | 1418,90 28×28 | 文本中心 104 → 44；分段容器 89 → 52+(44−30)/2 |
| 系统工具 | 286,97 242×14 | 1094,91 93×26 | 1418,90 28×28 | 同上 |
| 权限与审计 | 286,97 461×14 | —（无分段） | 「重新检测」在右槽 | 同上 |

- 左缘 286 = 内容左缘 262 + **24** ✓；刷新右缘 1446 = 窗口右缘 1470 − **24** ✓。
- 与进程/启动项同一组件 `SBPageSubheader`（44 pt / 左右 24），三页内容与操作均未改动：
  - 网络：`en0 · N 个接口 · M 条路由 · 网关 X`（原两行标题合并为单行说明，`网络` 标题不再重复）+ 6 分段 + 刷新
  - 系统工具：`白名单动作封闭集 · 每个动作执行后写入本地审计` + 4 分段 + 刷新
  - 权限与审计：`权限中心 · 隐私授权独立于写入权限分级；…自动刷新` + 「重新检测」（页头 52 pt 保持不变，`权限中心` 由页内 overline 移到二级头说明）

### 5.2 截图（后台）

| 文件 | 尺寸 |
|---|---|
| `v07-network-1440x900-expanded.png` / `v07-network-960x700-expanded.png` | 1440×900 / 960×700 |
| `v07-tools-1440x900-expanded.png` / `v07-tools-960x700-expanded.png` | 1440×900 / 960×700 |
| `v07-access-1440x900-expanded.png` / `v07-access-960x700-expanded.png` | 1440×900 / 960×700 |

每张配同名 `.txt` 铭牌（含取证方式与窗口帧）。

### 5.3 门禁（t6 复跑）

| 门禁 | 结果 |
|---|---|
| `swift build -c release --product MacToolboxApp` | 0 warning |
| `swift test` | 142 / 0 failures |
| 改动范围 | `git status` 仅上述 3 个源文件（无其他页面、无 git commit） |

---

## 6. t10 追加：启动项顶区合并为单行 44 pt（设计复核 P1 收口）

| 项 | 内容 |
|---|---|
| 任务 | t10 · attempt 1 |
| 改动文件 | `Features/LaunchItems/LaunchItemsView.swift`（只此一个） |
| 变化 | 页面顶区由「scopeSubheader + filterStrip」两条 44 pt 行 → **只保留一个 44 pt `SBPageSubheader`**（六来源分段 + 刷新）；chips（第三方/失效项/运行中/最近新增）与搜索下沉到表格卡片内的 `cardFilterBar`（40 pt，位于批量栏之上，左右 12 pt，与批量栏同高） |
| 不变量 | 搜索仍可用（`focusSearchFlag`/⌘F 未变）、4 个 chip 计数、分页与跨页选择逻辑、批量删除入口、登录项条 |

### 6.1 几何（AX，后台取证；窗口 20,40 · 侧栏 232 · 内容左缘 252）

| 元素 | 坐标 | 推断 |
|---|---|---|
| 二级头说明「六类来源 · 共 913 项 · 失效 6」 | 276,107 147×14 | x = 252+**24** ✓；中心 y=114 → 相对 **74 = 52+22** → 行高 **44** ✓ |
| 分段「全部」 | 433,101 50×26 | 容器 y=99 → 相对 59 = 52+(44−30)/2 ✓ |
| 刷新 | 1148,100 28×28 | 右缘 1176 = 窗口右缘 1200 − **24** ✓ |
| chip「第三方，26」 | 288,197 74×26 | 卡片内（卡片左 276 + 12）→ 页面顶区再无第二条 44 pt 行 |
| 搜索框 | 984,202 170×16 | 同一卡片行 ✓ |
| 批量栏文案 | 288,244 | 卡片第二行（40 pt）✓ |

### 6.2 截图（后台，`open -g` + AXPress + kAXSizeAttribute + `screencapture -l`）

| 文件 | 尺寸 | 备注 |
|---|---|---|
| `v07-launch-1440x900-expanded.png` | 1440×900 | 6 个分段全可读 |
| `v07-launch-1180x760-expanded.png` | 1180×760 | 主档，6 个分段全可读 |
| `v07-launch-960x700-expanded.png` | 960×700 | 最小窗：分段标题截断（「全…/用户 Ag…」），与系统工具页 960 行为一致，属窄宽既有降级 |

> 截图里交通灯为灰、开关为「关」态外观：窗口处于**非 key**状态（后台取证）时 AppKit 的控件呈现，非状态异常；1180/1440 两张同理。

### 6.3 门禁（t10 复跑）

| 门禁 | 结果 |
|---|---|
| `swift build -c release --product MacToolboxApp` | 0 warning |
| `swift test` | 142 / 0 failures |
| 改动范围 | 仅 `LaunchItemsView.swift`（未碰其他页面、未 git commit） |
