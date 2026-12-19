# SysBox v0.8 120Hz 核心页性能基线与优化清单

- 时间：2026-12-20 06:40 (UTC+8)
- 范围：进程 / 启动项 / 网络（接口）/ 权限与审计 四页的滚动、切页、`displayAll`、窗口缩放；附空闲与翻页对照
- 被测构建：`build/MacToolbox.app`（2026-12-20 04:00，release `-O`，bundle v0.7.0 build 3，`sha256 20465516bbf58698b03a0405b49e77a60df789d0dfafe26a66bd96c5251c8a94`），HEAD `fa94c75`（v0.8 尚未落地）
- 结论一句话：**四页全部不达标**——HTR 96–410 ms/s（门禁 ≤5，目标 <2），单次卡死最长 **458 ms**（门禁 0 次 ≥100 ms），帧寿命 P95 25–69 ms（门禁 ≤10 ms）。主因不是 I/O，而是 **SwiftUI 属性图重算（页切换整页重建 + 2 s 采样 tick 全页 diff + 卡片离屏合成）**；主线程 XPC / `sysctl` / 图标读盘合计 **< 0.15%**。

---

## 1. 结论摘要（可直接引用）

| 维度 | 基线实测 | v0.8 门禁（PRD §5 F） | 判定 |
|---|---|---|---|
| HTR（滚动，四页） | 103.7 / 152.8 / **300.5** / 125.9 ms/s | ≤ 5（目标 <2） | ✗ 20–60 倍超标 |
| HTR（切页，四页） | **388.9 / 409.7 / 368.5 / 285.6** ms/s | ≤ 5 | ✗ 57–82 倍 |
| 单次 hitch 最大值 | 116.7 / 433.3 / 325.0 / 241.7 ms | 0 次 ≥100 ms | ✗ 每场景 2–9 次 |
| 帧寿命 P95 | 34.5 / 33.4 / 42.9 / 34.1 ms | ≤ 10 ms | ✗ |
| 帧寿命 P99 | 47.1 / 57.7 / 76.1 / 70.6 ms | ≤ 16.67 ms | ✗ |
| 交互响应（切 Tab，同步阻塞） | 304 / **358** / 281 / 165 ms | 50–100 ms | ✗ 3–7 倍 |
| 主线程 I/O（XPC/sysctl/图标） | 1–7 个 1 ms 采样（≈0.02–0.14%） | — | ✓ 已不构成热点 |
| 空闲（无交互，仅 2 s tick） | **128 hitches / 9 s，HTR 214.8** | — | ✗ 空闲即抖动 |

**三条主因（按收益排序）**

1. **页切换 = 整页销毁重建 + 200 ms 位移动画**：`RootView` 用 `.id(app.selection)` 强制重建页面，叠加 `.transition(.opacity + .offset(y:6))` 与 `.animation(SBMotion.page, value: app.selection)`，一次切换 304–358 ms 同步占用主线程，产生 425–458 ms 单帧卡死。
2. **2 s 采样 tick 驱动整页 diff**：空闲态 9 s 内 128 次 hitch、HTR 214.8 ms/s；hitch 归因 **59% = "Potentially expensive app update(s)"**（有归因行）。进程/启动项/网络页都在 tick 上重建 50 行 ~ 30 卡的视图树。
3. **离屏合成分量重**：153 次 hitch 归因为 "Potentially expensive render"（24%），另有 109 次同时命中两类。网络接口页 22–30 张双 `shadow` 卡 + 每卡 4–6 个 `.textSelection(.enabled)` 文本，滚动场景 hitch 数（208）是其它页的 4–5 倍。

---

## 2. 环境与方法（可复现）

### 2.1 环境

| 项 | 值 |
|---|---|
| 机型 / OS | MacBook Pro `Mac14,6`（M2 Max，38 核 GPU）/ macOS 26.5.2 (25F84) |
| 显示模式 | 内建 Liquid Retina XDR，当前模式 **2992×1870 @ 120.00 Hz**（可用 48/50/60/120）→ 单帧预算 8.33 ms |
| 窗口 | 1440×900 @ (175,225)；`active=false`（后台），**遮挡率 48%**（被「抖音」窗口覆盖，`occlusionState = .visible`，采样与渲染保持活跃） |
| 负载 | 进程 1,140 / 启动项 913 / 接口 30（显示 22）/ 审计 63 条；footprint 90–114 MB（peak 136 MB） |

### 2.2 工具链与后台注入（不抢前台、不移动光标）

- **驱动**：`/tmp/v08/sbdrive`（Swift + AX + `CGEventPostToPid`）
  - 切页：对侧栏 `AXButton` 执行 `AXPress`（`kAXPressAction`），同时测量 **AXPress 同步阻塞时长**；
  - 滚动：对内容区 `AXScrollBar` 连续写 `AXValue`（400 步 × 5 ms ≈ 200 次/秒，等效 120 Hz 连续滚动；`CGEventPostToPid` 的 `scrollWheel` 与 `AXScrollByPage` 均无效/被拒）；
  - `displayAll`：`AXPress` 网络页「显示全部接口」`AXCheckBox/AXToggle` 8 次；
  - 缩放：`AXUIElementSetAttributeValue(kAXSize)` 走 `1440×900 → 1180×760 → 960×700 → 1180×760 → 1440×900`。
- **帧与卡顿**：`xcrun xctrace record --instrument 'Hitches' --attach <pid> --time-limit 9s`（**Blank 模板 + Hitches 单仪器**，每场景 ~16 MB；完整 `Animation Hitches` 模板 10 s 会写出 **9.9 GB**，不可用），导出 `hitches`（**本进程**卡顿事件）与 `hitches-frame-lifetimes`（**显示器级**帧寿命）。
- **主线程热点**：`sample <pid> 6 1 -file …`（1 ms 采样，滚动期间）。
- **对齐**：每场景一段独立 trace（不依赖跨段对齐）；驱动脚本与 trace 一一对应。

### 2.3 HTR 口径（复制到 v0.8 验收用）

```
Hitch      = Instruments `hitches` 表中 process = MacToolboxApp 的一行（单位已量化为 8.333 ms 槽）
hitch_time = Σ 该场景窗口内所有 hitch 的 duration
HTR        = hitch_time / 窗口秒数   [ms/s]      // 本报告窗口 = 9 s
卡死       = 单次 hitch ≥ 100 ms 的计数          // 门禁 = 0
帧 P95/P99 = `hitches-frame-lifetimes` 的 duration 分位（显示器级，仅作参考，不作门禁）
```

> 说明：`hitches-frame-lifetimes` 是**显示器范围**（含其它 App 提交的帧），不能归属本进程，故只用于"这段时间显示器上的帧时延分布"参考；**门禁判定一律用本进程 `hitches`**。

### 2.4 局限（必须随结论一起引用）

1. 窗口 48% 被遮挡（无法在不打扰用户的前提下清空桌面）；`occlusionState=.visible` 保证渲染与 2 s 采样活跃，但真实全可见场景的 WindowServer 合成代价会略高。
2. 交互由 **AX 注入**而非真实触控板/鼠标：滚动为 scrollbar 位置步进（≈200 次/秒），切页为 `AXPress`。这些调用本身会经过 App 主线程，构成与真实输入同量级（或略重）的输入压力。
3. 测量期间（06:24–06:32）有**并发 release 构建**。构建结束后同口径复测：`proc-scroll` 54→61 hitch、`proc-switch` 104→97 hitch（HTR 103.7→137.0 / 388.9→400.9），**负载影响 ≤13%，量级与结论不变**。
4. **图表 hover 未测**：SwiftUI `onContinuousHover` 依赖窗口追踪区，后台窗口不产生 hover 事件（`CGEventPostToPid` 的 `mouseMoved` 不触发追踪区）。该热区仅做代码审查（见 R6），需前台 10 s 悬停扫掠复测。
5. 帧分位是显示器级样本，不是"本 App 每 vsync 的渲染耗时"；不要把 P95 当 CPU 时间。

---

## 3. 基线矩阵（每场景 9 s，单位 ms）

| 场景 | 帧样 | 帧 P50 | 帧 P95 | 帧 P99 | Hitch | H P50 | H P95 | H max | Σhitch | **HTR** | ≥100ms |
|---|---|---|---|---|---|---|---|---|---|---|---|
| 进程-滚动 | 879 | 21.5 | 34.5 | 47.1 | 54 | 8.3 | 50.0 | 116.7 | 933 | **103.7** | 2 |
| 进程-切页 | 749 | 24.0 | 48.5 | 143.0 | 104 | 12.5 | 133.3 | 425.0 | 3500 | **388.9** | 7 |
| 进程-缩放 | 814 | 18.2 | 29.2 | 66.2 | 41 | 8.3 | 58.3 | 116.7 | 925 | **102.8** | 1 |
| *进程-空闲（对照）* | 923 | 18.8 | 31.1 | 63.2 | **128** | 8.3 | 41.7 | 133.3 | 1933 | **214.8** | 2 |
| *进程-翻页 ×3* | 888 | 18.7 | 27.7 | 66.8 | 41 | 25.0 | 125.0 | 383.3 | 1850 | **205.6** | 3 |
| 启动项-滚动 | 891 | 18.5 | 33.4 | 57.7 | 44 | 16.7 | 116.7 | 141.7 | 1375 | **152.8** | 4 |
| 启动项-切页 | 806 | 18.2 | 48.1 | 156.4 | 84 | 12.5 | 195.8 | 433.3 | 3688 | **409.7** | 9 |
| 启动项-缩放 | 765 | 17.8 | 25.2 | 95.4 | 17 | 66.7 | 116.7 | 133.3 | 958 | **106.5** | 2 |
| 网络-滚动 | 783 | 22.0 | 42.9 | 76.1 | **208** | 8.3 | 33.3 | 179.2 | 2704 | **300.5** | 2 |
| 网络-切页 | 688 | 18.5 | 68.6 | 141.7 | 74 | 29.2 | 175.0 | 325.0 | 3317 | **368.5** | 8 |
| 网络-displayAll ×8 | 750 | 17.9 | 25.2 | 69.5 | 10 | 50.0 | 116.7 | 116.7 | 575 | **63.9** | 2 |
| 网络-缩放 | 769 | 18.0 | 27.2 | 69.5 | 25 | 25.0 | 116.7 | 125.0 | 1021 | **113.4** | 2 |
| 审计-滚动 | 866 | 23.1 | 34.1 | 70.6 | 66 | 8.3 | 58.3 | 116.7 | 1133 | **125.9** | 2 |
| 审计-切页 | 716 | 18.4 | 57.7 | 134.3 | 84 | 16.7 | 141.7 | 241.7 | 2571 | **285.6** | 7 |
| 审计-缩放 | 771 | 18.0 | 25.6 | 78.7 | 16 | 58.3 | 116.7 | 116.7 | 867 | **96.3** | 2 |
| *审计-翻页 ×3* | 933 | 18.8 | 25.3 | 52.1 | **0** | — | — | — | 0 | **0.0** | 0 |

### 3.1 读表要点

- **`displayAll` 不是问题**：8 次切换仅 10 hitch（63.9 ms/s），v0.7 已加的 `.transaction { $0.animation = nil }`（`NetworkInterfacesTraffic.swift:90-92`）生效——**这是全表唯一"接近达标"的交互**。
- **翻页**：审计页 3 次翻页 **0 hitch**（20 行/页 + 无动画）；进程页翻页 41 hitch、max **383 ms**（回顶动画 + 50 行重建）。
- **缩放**：17–41 hitch，max 116–133 ms；960×700 断点触发的重排并不比滚动更糟，但**每次 ≥100 ms 卡死都在**。
- **切页是最差交互**（HTR 285–410，max 458 ms），比滚动重 2.3–3.7 倍。
- **空闲基线高于滚动**（214.8 vs 103.7）：说明 hitch 的主体来自 **2 s tick 的全页更新**，滚动只是叠加每帧成本。

---

## 4. 交互延迟：AXPress 同步阻塞（n=12/页）

| 切到 | P50 | P95 | P99 | max |
|---|---|---|---|---|
| 进程 | 303.9 | 310.6 | 312.2 | 312.2 |
| 启动项 | **357.6** | 378.5 | **446.6** | 446.6 |
| 网络 | 280.9 | 288.2 | 298.4 | 298.4 |
| 权限与审计 | 164.7 | 168.6 | 168.9 | 168.9 |

- 与 Instruments 独立测得的单帧卡死（425–458 ms）**互相印证**：页切换确实在主线程同步阻塞 165–358 ms。
- 作为对照，「总览」页切换 ≈ 150 ms，说明成本随页面行数/卡片数线性增长（审计 63 行 165 ms → 启动项 913 行分页 50 行 358 ms，差距来自表格列结构与行视图复杂度）。
- PRD 目标"点击 Tab ≤ 50–100 ms"目前差 3–7 倍。

---

## 5. 主线程热点（`sample` 1 ms，滚动 6 s）

| 页面 | 主线程忙占比 | SwiftUI/AttributeGraph | 宿主/视图构建 | AppKit | CoreAnimation | Swift/objc 运行时 | XPC/sysctl/图标 |
|---|---|---|---|---|---|---|---|
| 进程 | 36.0% | **13.8%** | 4.9% | 0.8% | 0.6% | 7.8% | **≈0.02%**（sysctl 7、XPC 1） |
| 启动项 | 46.9% | **10.2%** | 3.5% | — | — | ~9% | ≈0.1% |
| 网络 | 31.5% | 7.4% | 2.7% | 1.6% | 1.2% | 6.8% | ≈0.04% |
| 审计 | 31.7% | 6.5% | 2.5% | — | — | ~8% | ≈0.06% |

Top self-time（进程页，滚动）：`AG::Subgraph::update` 211、`AG::Graph::propagate_dirty` 208、`AG::Graph::UpdateStack::update` 215、`objc_msgSend` 81、`swift_retain/release` ~100。

**结论**：v0.7 已把 Wi-Fi XPC、图标全尺寸缓存、每键排序清干净——**主线程 I/O 不再是热点**（这与 v0.7 报告一致）。当前瓶颈 100% 在"视图树规模 × 更新频率"：`AG::*`（SwiftUI 属性图传播）+ Swift 运行时引用计数 ≈ 21%，且随页面复杂度递增（进程 13.8% > 启动项 10.2% > 网络 7.4% > 审计 6.5%）。

**Hitch 归因（全部 18 段场景共 1,154 行 hitch；其中 643 行 Instruments 给出 issue 文本）**：

| 归因 | 次数 | 占「有归因」 |
|---|---|---|
| Potentially expensive app update(s) | 381 | 59% |
| Potentially expensive render | 153 | 24% |
| 两者兼有 | 109 | 17% |
| *未给 issue 文本* | *511* | — |

→ 以 **状态更新** 为主、**离屏合成** 为辅；不是 GPU 或 I/O。

---

## 6. 可落地补丁清单（文件:行 + 最小改法）

> 以下均**未修改代码**，仅建议；每条给出证据与"最小改法"，不引入新抽象。

### R1（P0，收益最大）页切换不再整页重建 + 去掉位移过渡

- **证据**：切页 HTR 285.6–409.7 ms/s、max 425–458 ms；AXPress 同步 304–358 ms。「总览」150 ms 对照说明成本与页面规模成正比。
- **位置**：`Sources/MacToolboxApp/Shell/RootView.swift:212`（`.id(app.selection)`）、`:214`（`.transition(.opacity + .offset(y:6))`）、`:230`（`.animation(..., value: app.selection)`）。
- **最小改法**：
  1. 删除 `:230` 的 `.animation(…, value: app.selection)`；
  2. 删除 `:214` 的 `.transition(…)`，或退化为 `.transition(.opacity)` 且时长 ≤0.08 s；
  3. 保留 `:212` 的 `.id()`（页内状态隔离要靠它），但给 `pageView` 外层补 `.transaction { $0.animation = nil }`，确保切页时无隐式动画。
- **预期**：切页 hitch 从"每次 1 帧 400 ms+"降为"首帧一次重绘"；AXPress 同步 304→预计 <150 ms。

### R2（P0）2 s tick 只在"可见切片真正变化"时发布

- **证据**：空闲 9 s 有 128 hitch / HTR 214.8 / max 133 ms；59% 有归因 hitch 指向 "expensive app update(s)"。
- **位置**：`Sources/MacToolboxCore/State/ToolboxStore.swift:394-399`
  ```swift
  latestProcesses = samples
  processSummary = ProcessSummary(samples: samples)      // 394-395：每 tick 重建
  if isProcessListPublishingEnabled { processes = samples }   // 397-399：每 tick 发布
  ```
- **最小改法**：发布前做**可见切片摘要比对**（不要全量 1,140 行比较）：
  ```swift
  if isProcessListPublishingEnabled, !Self.sameVisibleDigest(samples, processes) { processes = samples }
  ```
  `sameVisibleDigest` 只比对「前 50 行 (pid, cpu%, rss, start) + 总行数 + summary」；`processSummary` 同样仅在摘要变化时重建。
- **预期**：空闲 hitch 直接归零；滚动期间 tick 抖动叠加消失（进程页滚动 54→预计 <30）。

### R3（P1）卡片双阴影收敛为单层描边

- **证据**：153 次 "expensive render"（24%，另有 109 次与 update 同时命中）；`SBCard` 同屏 4–30 张。
- **位置**：`Sources/MacToolboxApp/Components/SBCard.swift:123-125`（两层 `.shadow`：常态 radius 3 + hover radius 14/18 + glow 层 18）；`Sources/MacToolboxApp/Components/SBControls.swift:129`（分段控件选中态 `shadow radius 2`，随 `matchedGeometryEffect` 每帧重绘）。
- **最小改法**：常态取消 `:123` 的 shadow（已有 1 px hairline 描边）；删除 `:124` 的 glow 层；`SBControls.swift:129` 去掉 shadow。
- **预期**："expensive render" 类 hitch 减半；网络页滚动 208→预计 <120。

### R4（P1）网络接口页：惰性容器 + 停用卡片内文本选择

- **证据**：`net-scroll` **208 hitch**（四页最差），帧 P95 42.9 ms；网络页 `其它` self-time 10.6% + malloc 1.7%（每卡多次分配）。
- **位置**：`Sources/MacToolboxApp/Features/Network/NetworkInterfacesTraffic.swift:85-91`（`LazyVGrid` 被 `SBPageScroll` 的**非惰性 VStack** 包住 → 22–30 张卡全部实例化）；`Sources/MacToolboxApp/Features/Shared/FeatureComponents.swift:43-48`（`SBKVRow` 默认 `.textSelection(.enabled)`，每卡 4–6 处）。
- **最小改法**：
  1. 接口页改用 `ScrollView { LazyVGrid(…) }`（把 `SBPageScroll` 换成 `ScrollView + LazyVGrid`，头部控件用 `.safeAreaInset(edge: .top)` 保留）；
  2. `SBKVRow` 在卡内传 `selectable: false`，只在主 IPv4 行保留可选中。
- **预期**：网络页滚动 hitch 208→预计 <80；与 `displayAll`（10 hitch）同量级。

### R5（P2）分段控件的 `withAnimation` 不要波及内容区

- **证据**：网络页切 Tab（接口↔流量）与切页同属最差层级；`matchedGeometryEffect` 在动画期间每帧更新指示层。
- **位置**：`Sources/MacToolboxApp/Components/SBControls.swift:106-112`（`withAnimation(snappy) { selection = option.id }`）+ `:129`（`matchedGeometryEffect`）。
- **最小改法**：删掉 `withAnimation`，改为在指示层 `.animation(SBMotion.snappy, value: selection)`；调用点 `Sources/MacToolboxApp/Features/Network/NetworkView.swift:19-26` 的 `switch app.networkTab` 外层加 `.transaction { $0.animation = nil }`。

### R6（P2，需前台复测）图表 hover 只重算浮层

- **证据**：`SBCharts.swift:296-318` 中 `onContinuousHover` 直接写卡片级 `@State normalizedX`，hover 期间按事件频率（120 Hz）重算整个卡片 body（含 `cardHeight` 布局与 `pointCount` 扫描）。后台无法触发追踪区，**未取得实测数字**。
- **位置**：`Sources/MacToolboxApp/Components/Charts/SBCharts.swift:299-317`。
- **最小改法**：把 `crosshair + card` 抽成子视图，仅该子视图读 `normalizedX`；`onContinuousHover` 内做 60 Hz 节流（比较 `CACurrentMediaTime()`，<16 ms 丢弃）。

### R7（P2）行视图固定高度 + 去掉 hover 隐式动画

- **证据**：进程页 50 行 `Button` + `@State hovering/highlightOpacity`（`ProcessesView.swift:919/1053/1069`），行内 6+ 文本需测量；缩放场景 max 116 ms。
- **位置**：`Sources/MacToolboxApp/Features/Processes/ProcessesView.swift:919`、`:1069`。
- **最小改法**：`ProcessRow` 外层加 `.frame(height: 32)`（固定行高，跳过文本测量）；`onHover` 分支加 `.transaction { $0.animation = nil }`。

### R8（P2）图标解码搬离主线程 + O(1) 触碰

- **证据**：`SBAppIconStore.icon(for:)` 在 `@MainActor` 上执行 `NSImage(data:)`（72 px PNG 解码）；`touch()` 用 `order.firstIndex(of:)` 对 512 项线性查找（50 行/次渲染 → 25k 次比较）。
- **位置**：`Sources/MacToolboxApp/Components/SBAppIcon.swift:33`（主线程解码）、`:47`（线性下标）。
- **最小改法**：`iconData` 改为返回 `CGImage`（`Task.detached` 内 `CGImageSourceCreateImageAtIndex` 72 px），主线程仅 `NSImage(cgImage:size:)`；`touch` 改为 `order` 用环形缓冲 + `[String: Int]` 记录槽位，或直接删除 LRU 顺序（键空间 ≈ 已安装 app 数，本就有界，与 v0.8 P2-5"清理过期 LRU 注释"一致）。
- **预期**：主线程忙占比 −1–2 个百分点；翻页/切页首帧更快（不影响已命中的缓存路径）。

### R9（P3）翻页/筛选回顶去掉动画

- **证据**：进程页翻页 41 hitch、max **383 ms**；审计页翻页 **0 hitch**（无动画 + 20 行）。
- **位置**：`Sources/MacToolboxApp/Features/Processes/ProcessesView.swift:342`、`:351`；`Sources/MacToolboxApp/Features/LaunchItems/LaunchItemsView.swift:533`（`.easeOut(0.15)`；进程页两处为 0.15/0.2）。
- **最小改法**：回顶改为无动画 `proxy.scrollTo(…, anchor: .top)`；`reduceMotion == false` 时最多保留 0.08 s。

### R10（P3，现状确认）命令面板禁滚轮已实现

- `Sources/MacToolboxApp/Shell/CommandPalette.swift:154`、`:380-413`（`ScrollWheelBlocker` + `NSEvent.addLocalMonitorForEvents(.scrollWheel)`）已满足 PRD「命令面板禁滚轮」，**无需新增代码**，可直接判 P2 关闭。

---

## 7. 复测口径建议（写进 v0.8 验收）

1. **保留 idle 对照**：每次验收必须先录 9 s 空闲基线。当前空闲 HTR 就 214.8 ms/s——任何"滚动 HTR 3 ms/s"的读数若没有 idle 对照，都无法排除 tick 抖动被动画合并掩盖。
2. **门禁三层**：① `≥100 ms` hitch 计数 = 0；② HTR ≤5 ms/s（目标 <2）；③ 帧 P95 ≤10 ms（仅显示器级参考，用于发现"没卡死但一直不跟手"）。
3. **每场景 9 s、同脚本同顺序**（本报告 §2.2 四段），并记录：窗口尺寸、遮挡率、`sample` 忙占比、是否并发构建。
4. **修复顺序建议**：R1 + R2（切页与 tick，覆盖 62% 归因）→ R3 + R4（render，覆盖 23%）→ R5/R9（动画波及）→ R7/R8（行与图标细节）→ R6（前台补测 hover）。
5. **验收期望值（按本基线推算）**：R1+R2 后切页 HTR 388→<80；R3+R4 后网络滚动 208→<80、全局 render 归因减半；四页滚动 HTR 预计落在 20–40 ms/s 区间，仍需 R5/R9 才可能压到 ≤5。

---

## 8. Not checked / 风险

- 未测：真实触控板滚动帧率、前台（`active=true`）下的合成代价、深色模式、外接 60 Hz 屏、图表 hover（见 §2.4-4）、菜单栏面板、设置页。
- 「遮挡 48%」意味着 WindowServer 侧合成路径与全可见不同；**修复后必须在前台全可见窗口复测一次**。
- 本基线是 v0.8 落地**之前**的 v0.7.1 构建（HEAD `fa94c75`）；v0.8 若已经改动 `RootView`/`ToolboxStore`/`NetworkInterfacesTraffic`，行号需按新文件校正（语义不变）。
- 报告未更新 `AGENTS.md` 文档索引、未 `git commit`（本任务约定只写报告与 `/tmp` 脚本，交付由领队入库）。
- 测量结束后工作区出现 v0.8 实施改动（`git status`）：`SBCharts / SBAppIcon / SBControls / SBPagination / AccessAuditView / LaunchItemsView / NetworkInterfacesTraffic / OverviewModel / OverviewView / ProcessesView / ProxyView / FeatureComponents / CommandPalette`。本报告所有"文件:行"以 `fa94c75`（04:00 构建同源）为准；**R3/R4/R5/R8 可能已被在途改动覆盖**，落地前先 `git diff` 对一次，避免重复改或回退别人刚修的部分。

---

## 附录 A：脚本与原始数据（`/tmp`，临时可重建）

| 路径 | 作用 |
|---|---|
| `/tmp/v08/sbdrive.swift` → `sbdrive` | AX/`CGEventPostToPid` 驱动：`dump / press / appear / tablat / scrollaction / setbar / barstep / resize / resizecycle / clickxy / occlusion / windows / menus` |
| `/tmp/v08/run_measure.sh` | 主测量编排：4 页 × {scroll, switch, (displayall), resize} + `sample` + `tablat` |
| `/tmp/v08/run_extra.sh` | 追加：idle 对照、翻页、构建后复测 |
| `/tmp/v08/parse_frames.py` | 解析 `hitches` / `hitches-frame-lifetimes`（schema 列序 + XML `ref` 解析），输出 P50/P95/P99、HTR、≥100 ms 计数 |
| `/tmp/v08/parse_sample.py` | 解析 `sample`：主线程 idle/busy、self-time 热点、子系统分桶 |
| `/tmp/v08/measures/*.xml` / `sample-*.txt` / `tablat-*.log` | 本次全部原始导出与驱动日志（trace 导出后已删除，单场景约 16 MB） |

## 附录 B：复现命令（最小集）

```bash
# 0) 前台先确认 120 Hz 模式（本机 2992×1870 @120）
# 1) 切到进程页（后台 AX）
/tmp/v08/sbdrive press "进程"; sleep 2

# 2) 录 9 s，同时驱动 5 s 滚动
xcrun xctrace record --instrument 'Hitches' --attach $(pgrep -f MacToolboxApp|head -1) \
  --time-limit 9s --output /tmp/v08/m/scroll.trace --no-prompt &
sleep 2.6
/tmp/v08/sbdrive barstep --steps 400 --gap 5 --to 1
/tmp/v08/sbdrive barstep --steps 400 --gap 5 --to 0
wait
xcrun xctrace export --input /tmp/v08/m/scroll.trace \
  --xpath '/trace-toc/run[@number="1"]/data/table[@schema="hitches"]' > /tmp/v08/m/scroll.hitches.xml
python3 /tmp/v08/parse_frames.py /tmp/v08/m
```
