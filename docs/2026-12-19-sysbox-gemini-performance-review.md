# SysBox 性能优化方案 · Gemini 评审

- 生成时间：2026-12-19 03:30 (UTC+8)
- 来源：Gemini 网页版 / 模式 ask / 档位 Helium + 思考高
- 会话：https://gemini.google.com/app/7f2ec62ebdf70922
- 原始 prompt：见文末附录

## 领队采用结论

- 优先做第 1 步：移除 8 页 `.opacity(0)` 常驻，只挂当前页；保留轻量筛选状态。
- 拆分为 `AppShellState` / `ProcessStore` / `OverviewStore` / `MenuBarStore`，避免 RootView 全量订阅 `ToolboxStore`。
- 用 `NSWindow.occlusionState` / `didChangeOcclusionStateNotification` / 最小化 / 屏幕休眠做采样降频；`scenePhase` 在 macOS 不可靠。
- 进程行预格式化 + 相等性守卫，Table 单元格扁平化；先纯 SwiftUI 实测，只有进程页 >5–6% 才桥接 `NSTableView`。
- 验收看前台无交互稳态与遮挡态，不承诺滚动/拖拽/切页瞬间 CPU 上限。

---

## Gemini 原文

`sample` 里主线程 **1800/1800 样本**全落在 `SwiftUICore`（macOS 15+ 拆分出的布局核心）的 `LayoutEngineBox.sizeThatFits` / `StackLayout.placeChildren` 且无业务函数，说明瓶颈不在采样逻辑本身，而在 **SwiftUI 布局求解器被过度放大甚至陷入高频重排**。

你们关掉检查器、减少 `numericText`、去掉 `PhaseAnimator.repeatForever` 都没解决，刚好排除了“动效驱动 CPU”这一干扰项，问题核心在架构级的失效传播与常驻视图树。

---

## 1. 最可能的 3 个根因（按概率排序）

### ① 单例 `ToolboxStore` 全量广播 + `.opacity(0)` 常驻 8 个重型页面（概率 ~70%）
* **机制**：`ObservableObject` 是**对象级粗粒度失效**——30+ 个 `@Published` 中**任意一个**发生赋值（哪怕只是网络吞吐、某个隐藏页指标，或值完全没变），`objectWillChange` 就会把所有持有 `@EnvironmentObject var store` 的视图全部标脏，包括 `RootView`、`NavigationSplitView` 侧栏、**8 个已访问页面**以及菜单栏面板。
* **为什么直接炸在 `sizeThatFits / placeChildren`**：SwiftUI 中 `.opacity(0)`（以及 `.hidden()`）**只影响绘制/透明度，不移出视图树也不跳过布局**。这 8 个页面包含图表、`List`、`Table` 和大量嵌套 `HStack`/`VStack`，每次 tick 都要从 `RootView` 往下把 8 棵重型子树重新跑一遍 `sizeThatFits` 与 `placeChildren`。一旦布局树深度较深且存在弹性尺寸协商，单次 2s 刷新的布局耗时就能达到 **600–900ms**（折合持续 CPU 30–45%），且采样窗口内几乎全是布局帧。
* **为什么内存 328MB**：8 棵存活视图树的 AttributeGraph 节点、`CALayer`/图表缓存、1000+ 行的 `Table` 内部行缓存常驻不释放，外加每次整包重赋值导致的临时对象/绘制缓存膨胀。

### ② 进程页 SwiftUI `Table`（1000+ 行）整数组替换引发的 Diff 与行高/列宽重算（概率 ~20%）
* **机制**：每 2s 把 `[ProcessSample]` 整数组重新赋值（且若排序/过滤写在 `body` 里或随 `RootView` 重算），即使你当前停留在总览页，因为进程页还靠 `.opacity(0)` 挂在树上，SwiftUI `Table` 依然会在后台执行 1000+ 行的 diff 与约束求解。
* **为什么放大成布局热点**：macOS 的 SwiftUI `Table` 底层桥接 `NSTableView`，每个单元格内部仍走 SwiftUI 布局引擎。如果列里包含 `HStack` + 图标 + 文本 + `onHover`、或列宽未固定/随内容波动、或 `ProcessSample` 没有做显示值量化导致 1000 行全部被判“已变更”，就会反复触发 `LayoutEngineBox.sizeThatFits` 与 `StackLayout.placeChildren`。

### ③ 存在持续布局反馈环或高频非业务失效源（概率 ~10%）
* **关键线索**：正常情况下，每 2s 跑 600ms 布局会在主线程留下空闲的 `mach_msg` 等待样本；**1800/1800 连续满载**（若 `sample` 是默认 1ms 采样且持续 ~1.8s）高度提示两种可能之一：要么刚好撞上一次耗时 >1.8s 的单次大卡顿，要么存在**逐帧自激循环**。
* **常见嫌疑点**：
  * `GeometryReader` / `PreferenceKey` 把子视图测量结果写回 `@State` 或 `ToolboxStore`，改变父容器或兄弟节点布局后再次触发测量；
  * 侧栏 `matchedGeometryEffect` 挂在共享 `Namespace` 上，被 `RootView` 频繁重建触发额外布局协商；
  * `Table` / `NavigationSplitView` 在特定约束下（如最小宽度、自定义 `Layout`、或大量子视图挂载 `.onHover`）反复协商 `ProposedViewSize`；
  * 存在除 2s 外的更高频写入（如 0.1s/0.5s 吞吐定时器、滚动/hover 状态直接写入了 `ToolboxStore`）。

> **动手前先花 15 分钟定性**：用 Xcode Instruments 的 **SwiftUI 模板**录制 10s，看 `Update Groups` 轨道是“每 2s 一根粗柱”还是“连续铺满无空隙”。后者说明必有 ③ 的自激环，先用 Cause & Effect Graph / `Self._printChanges()` 抓出触发源，否则拆完 store 仍会空转。

---

## 2. 最小改动、最大收益的修复顺序

按 **ROI 从高到低**排序，每一步都可以单独合并并验证收益：

### 第 1 步（收益最大，改动最小）：干掉 `.opacity(0)` 多页常驻，改为按当前页挂载
**原则**：只保留各页的**轻量 UI 状态**（搜索词、排序规则、选中 PID、滚动锚点），不要保留 `View` 子树。

```swift
// RootView 内：仅保留轻量状态容器，不再 ForEach(app.visited) + .opacity(0)
@ViewBuilder
private var detailContent: some View {
    switch shell.selectedTab {
    case .overview:
        OverviewPage()
            .environment(overviewStore)
    case .processes:
        ProcessesPage()
            .environment(processStore)
    case .network:
        NetworkPage()
            .environment(networkStore)
    // ... 其他页面同理
    }
}
```
* **取舍**：如果某页切回时担心白屏/慢，**保留内存中的已排序数据快照与滚动位置**（让视图建出来第一帧就有完整数据），而不是保留整棵存活视图树。这一个改动就能直接砍掉约 60–80% 的无效布局与一大块内存。
* **顺带做**：移除 `ToolboxStore` 里所有高频属性对 `RootView` 的影响。即使某页面暂时无法拆除，至少要把非当前页的采样订阅停掉。

### 第 2 步：拆分 `ToolboxStore`，迁移到 `@Observable`（macOS 14+ 原生支持）
你们最低支持 macOS 14，不需要第三方依赖，直接用 Observation 框架按**变更频率与消费作用域**拆分：

| 新 Store | 职责 | 更新频率 | 允许谁订阅 |
| :--- | :--- | :--- | :--- |
| `AppShellState` | `selectedTab`、侧栏折叠、窗口可见性、检查器开关 | 仅用户点击 | `RootView`、Sidebar |
| `OverviewStore` | 4 个 KPI 读数 + 趋势图定长环形缓冲 | 1–2s（仅总览可见时） | `OverviewPage` |
| `ProcessStore` | `[ProcessRow]`、搜索词、排序器、选中 PID | 2s（仅进程页可见时） | `ProcessesPage` |
| `MenuBarStore` | 极简聚合快照（CPU%、内存%、上下行、Top 5） | 仅菜单栏图标/弹窗需要时 | `MenuBarExtra` |
| 其他域 Store | 磁盘 / 网络 / 系统信息等 | 仅对应页挂载时 | 对应页面 |

**避免 `RootView` 全量订阅的关键写法**：
```swift
@main
struct SysBoxApp: App {
    @State private var shell = AppShellState()
    @State private var overviewStore = OverviewStore()
    @State private var processStore = ProcessStore()
    @State private var menuBarStore = MenuBarStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(shell)
                // 只往 RootView 注入 shell；不要在这里读取 processStore.processes！
                // 若子页用 @Environment 注入，注意 RootView 自身 body 绝不访问其属性
                .environment(overviewStore)
                .environment(processStore)
        }
        MenuBarExtra {
            MenuBarPanelView()
                .environment(menuBarStore) // 绝对不要注入 ProcessStore
        } label: {
            MenuBarLabelView()
                .environment(menuBarStore)
        }
        .menuBarExtraStyle(.window)
    }
}
```
* **机制差异**：`@Observable` 只在某个 `View.body` **真正读取了某个属性**时才建立依赖。只要 `RootView.body` 和侧栏只读 `shell.selectedTab`，`processStore.rows` 每秒变 10 次也不会重算 `RootView` 和侧栏 `matchedGeometryEffect`（记得把侧栏拆成独立子 `struct SidebarView: View`，避免共享作用域）。
* **过渡期不想一次全改 `ObservableObject`？** 把 `ProcessStore` 等至少拆成独立 `ObservableObject`，且只注入到对应的 `switch` 分支页面，绝不要挂在 `RootView` 上用 `@EnvironmentObject var store` 读它。

### 第 3 步：收紧发布粒度——后台计算、值量化、单次相等性守卫提交
无论是 `@Observable` 还是 `ObservableObject`，**盲目赋值相同值**或**逐字段连写 10 次属性**都会放大失效（`ObservableObject` 会连发 10 次 `objectWillChange`）。

1. **后台完成一切重活**：进程枚举、搜索过滤、排序、字符串格式化（如 `"12.3%"`、`"1.42 GB"`）全部放进 `Task.detached` / 后台 `actor`；
2. **显示精度量化（消除浮点抖动）**：例如 CPU 小于 0.1% 变化不更新文本、RSS 变化小于 0.5 MB 不更新文本，避免 1000 行全量变脏；
3. **单次原子提交 + 相等性守卫**：
```swift
struct ProcessRow: Identifiable, Equatable, Sendable {
    let id: ProcessKey        // pid + startTime，防止 PID 复用冲突
    let name: String
    let cpuText: String       // 预格式化 + 量化（0.1% 步进）
    let cpuSortKey: Int       // cpu * 10，整数比较更快
    let memText: String
    let memSortKey: Int64
    let statusCode: UInt8
}

@MainActor
func apply(snapshot: [ProcessRow]) {
    guard snapshot != rows else { return }  // 没变化直接返回，零失效
    rows = snapshot                         // 单次提交，而不是逐项 mutate
}
```
* **排查内存补充**：若进程行包含 App 图标，`NSWorkspace.shared.icon(forFile:)` 缓存的是大尺寸多分辨率 `NSImage`。**必须**按 `pid/bundlePath` 缓存缩略后的 `16×16` 或 `32×32` 位图（`TIFF`/CGImage 限制尺寸），否则几百个图标轻松吃掉 50–100MB。

### 第 4 步：优化 SwiftUI `Table` 行更新（在决定桥接 AppKit 之前先做完）
* **禁止**在 `TableColumn` 闭包里读 `@EnvironmentObject`、读全局 store 或挂载 `.onHover`。
* **单元格压到极致扁平**：每列只放单个 `Text(row.cpuText).monospacedDigit()`，不要在 1000 行每列里塞 `HStack` + `Image` + `ProgressView`/自定义条。
* **固定列宽**（至少给出明确的 `.width(min:ideal:max:)`），减少 `Table` 在容器尺寸变化时的反复测宽。
* **滚动与窗口缩放期间暂存更新**：监听 `NSScrollView.willStartLiveScrollNotification` / `didEndLiveScrollNotification` 以及 `NSWindow.willStartLiveResizeNotification` / `didEndLiveResizeNotification`。滚动/拖拽期间只把最新 `snapshot` 存进 `pendingSnapshot` 属性，**不写入 `rows`**；结束后 flush 一次。
* **排序移到后台**：`Table(..., sortOrder: $sortOrder)` 只在 `sortOrder` 变化时通知 `ProcessStore` 去后台重排并替换 `rows`，**禁止**在 `View.body` 里写 `store.processes.sorted(using: sortOrder)`。

### 第 5 步：`Equatable` / `EquatableView` 的正确边界（别踩失效陷阱）
* **明确踩坑点**：如果一个 `View` 内部持有 `@EnvironmentObject`、`@ObservedObject`、`@Environment`，或在 `body` 里读取了 `@Observable` 属性，即使实现了 `Equatable` 并加了 `.equatable()`，AttributeGraph 的动态属性变更依然会**绕过 `==`** 直接重算 `body`。
* **唯一正确用法**：只对**纯值输入的叶子视图**使用 `Equatable` / `.equatable()`（例如图表视图、单张 KPI 卡片），里面不能藏任何 store 引用，也尽量别存闭包（闭包会让默认合成的比较失真，或需手写 `==` 排除闭包）。
```swift
struct TrendChartLeaf: View, Equatable {
    let points: [Float]          // 定长环形缓冲的轻量值拷贝
    let maxVal: Float
    // 零 @EnvironmentObject / 零 @Observable / 零闭包

    var body: some View {
        Canvas { context, size in
            // 单节点立即模式绘制，零子 LayoutEngineBox
        }
    }
}
// 调用处：TrendChartLeaf(points: overviewStore.cpuHistory, maxVal: 100).equatable()
```

### 第 6 步：`drawingGroup()` 是否适用？
* **结论：主界面、`Table`、`List`、文字密集页一律不适用。**
* **原因**：
  1. `drawingGroup()` 是在布局完成**之后**把子树拍扁成离屏 Metal 纹理，**完全不会减少 `sizeThatFits / placeChildren` 的 CPU 开销**；
  2. 它不支持嵌套 AppKit 桥接控件（`Table`、`TextField`、`NSScrollView` 等），强行包裹会出现占位符异常 或交互/清晰度故障；
  3. **反向抬高 Physical Footprint**：一张 1200×800@2x 离屏纹理约 7–8MB，多页/多区域乱加反而让内存暴涨。
* **唯一合适的位置**：极少数的纯矢量/无原生控件/高重绘叠加的局部装饰动画。对于总览页的趋势图，直接用 **`Canvas`**（单节点路径绘制）远优于 `drawingGroup()`，既无多余 `LayoutEngineBox`，又省显存。

### 第 7 步：`NSTableView` 桥接（`NSViewRepresentable`）的取舍与落地条件
* **先不要上来就重写**：先完成第 1–4 步并实测。如果“仅打开进程页、前台静置”时 CPU 依然 **>5–6%**、或滚动/排序 1000+ 行明显掉帧、或 `Table` 本身仍占 >100MB 内存，再**仅对进程页表格**做 `NSTableView` 桥接。
* **桥接时避开反模式（否则白改）**：
  * 单元格必须用纯 AppKit `NSTextField`（关闭 `drawsBackground`）和 `NSTableCellView` 复用，**绝对禁止**在 cell 里放 `NSHostingView`（那会把 `LayoutEngineBox` 请回来）；
  * 设 `usesAutomaticRowHeights = false`，固定 `rowHeight = 24`；
  * **不要每次 2s 调 `tableView.reloadData()`**。当行数和行序未变时，只遍历可见区域 `let range = tableView.rows(in: tableView.visibleRect)`，通过 `tableView.view(atColumn: col, row: row, makeIfNecessary: false)` **原地比对并修改 `textField.stringValue`**（主线程耗时可压到 **<0.2ms**）；仅当增删进程或排序变化时才调用 `beginUpdates()` / `removeRows` / `insertRows` / `moveRow` + `endUpdates()`。
* **工程代价**：需自己用 `Coordinator` 接管 ~300–500 行的选择同步、排序表头、右键菜单、列宽持久化与 VoiceOver 无障碍标签；收益是进程页稳态 CPU 可稳稳压到 **≤2%**。

### 第 8 步：侧栏 `matchedGeometryEffect` 与 hover 清理
* 确保侧栏 `matchedGeometryEffect` 的 `@Namespace` 定义在独立的 `SidebarView` 内（而非 `RootView`），且**只有**切换 `selectedTab` 的点击回调带 `withAnimation`，严禁让数据刷新处于隐式 `.animation(...)` 事务下。
* 大面积页面hover 动效只保留在可见按钮上，避免挂在 `ForEach` / `Table` 每行上产生大量跟踪区域重算。

---

## 3. 正确监听窗口遮挡/最小化，并在遮挡时暂停 2s 采样

### 为什么不能靠 `scenePhase`
macOS 上 `scenePhase` 缺陷极多，**不能**用作后台降频依据：
* 切到其他 App（`Cmd+Tab` / 点击 Chrome）：**不触发任何事件**（仍是 `.active`）；
* 窗口最小化（`Cmd+M`）、被其他全屏窗口完全遮盖、切到别的桌面 Space：**不触发**；
* 关闭主窗口（App 仍在 Dock/菜单栏运行）：**不触发**（只触发 root view 的 `onDisappear`）；
* `.inactive` 在 macOS 上几乎不会触发；只有 `Cmd+H` 隐藏 App 才会切到 `.background`。

### 正确做法：AppKit 窗口级 `occlusionState` + `MenuBarExtra` 独立消费计数

核心思路是做一个 **消费需求驱动的 `SamplingCoordinator`**（不是简单的一个全局 `isPaused` Bool）：

```swift
import AppKit
import SwiftUI

enum SamplingDemand: Hashable {
    case overviewMainWindow
    case processMainWindow
    case menuBarPopover
    case menuBarStatusText  // 仅需要轻量 host CPU% 系统调用，不枚举 1000+ 进程
}

@MainActor
final class VisibilityTracker: NSObject {
    private var windowVisibility: [ObjectIdentifier: Bool] = [:]
    private var observers: [ObjectIdentifier: [NSObjectProtocol]] = [:]
    private var pauseTask: Task<Void, Never>?
    private var isAppHidden = false
    private var isScreenAsleep = false

    // 回调：返回当前主窗口是否实际可见
    var onMainWindowVisibilityChange: ((Bool) -> Void)?

    override init() {
        super.init()
        let nc = NotificationCenter.default
        nc.addObserver(forName: NSApplication.didHideNotification, object: nil, queue: .main) { [weak self] _ in
            self?.isAppHidden = true
            self?.evaluate(immediatePause: true)
        }
        nc.addObserver(forName: NSApplication.didUnhideNotification, object: nil, queue: .main) { [weak self] _ in
            self?.isAppHidden = false
            self?.evaluate(immediatePause: false)
        }
        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in
            self?.isScreenAsleep = true
            self?.evaluate(immediatePause: true)
        }
        ws.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.isScreenAsleep = false
            self?.evaluate(immediatePause: false)
        }
        ws.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            self?.isScreenAsleep = true
            self?.evaluate(immediatePause: true)
        }
        ws.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.isScreenAsleep = false
            self?.evaluate(immediatePause: false)
        }
    }

    func attach(window: NSWindow) {
        let key = ObjectIdentifier(window)
        guard observers[key] == nil else { return }

        let nc = NotificationCenter.default
        let update: (NSWindow) -> Void = { [weak self] win in
            guard let self else { return }
            let visible = win.isVisible && !win.isMiniaturized && win.occlusionState.contains(.visible)
            self.windowVisibility[ObjectIdentifier(win)] = visible
            self.evaluate(immediatePause: false)
        }

        let tokens = [
            nc.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main) { note in
                guard let win = note.object as? NSWindow else { return }
                update(win)
            },
            nc.addObserver(forName: NSWindow.didMiniaturizeNotification, object: window, queue: .main) { note in
                guard let win = note.object as? NSWindow else { return }
                update(win)
            },
            nc.addObserver(forName: NSWindow.didDeminiaturizeNotification, object: window, queue: .main) { note in
                guard let win = note.object as? NSWindow else { return }
                update(win)
            },
            nc.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak self] note in
                guard let self, let win = note.object as? NSWindow else { return }
                self.detach(window: win)
            }
        ]
        observers[key] = tokens
        update(window) // 必须立即读一次初始状态，不要干等首次通知
    }

    func detach(window: NSWindow) {
        let key = ObjectIdentifier(window)
        observers.removeValue(forKey: key)?.forEach { NotificationCenter.default.removeObserver($0) }
        windowVisibility.removeValue(forKey: key)
        evaluate(immediatePause: true)
    }

    private func evaluate(immediatePause: Bool) {
        let anyVisible = !isAppHidden && !isScreenAsleep && windowVisibility.values.contains(true)
        pauseTask?.cancel()
        if anyVisible {
            // 恢复必须零延迟
            onMainWindowVisibilityChange?(true)
        } else if immediatePause {
            onMainWindowVisibilityChange?(false)
        } else {
            // 遮挡防抖 1s，避免切 Space / Mission Control 瞬时抖动反复启停
            pauseTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                self?.onMainWindowVisibilityChange?(false)
            }
        }
    }
}
```
在 SwiftUI 主窗口根部挂一个零尺寸 `NSViewRepresentable`（`WindowAccessor`），在 `viewDidMoveToWindow()` 里拿到 `self.window` 并调用 `tracker.attach(window:)`（`window == nil` 时清理旧 window 引用）。

### 必须避开的 4 个坑
1. **`occlusionState` 初始与边界行为**：attach 后一定要主动读一次 `window.occlusionState.contains(.visible)`；且别用 `didResignActive` 暂停（用户把 SysBox 放在副屏盯监控时仍希望继续刷新）。另外 Apple 文档明确说明：非矩形/透明窗口只要包围盒露出一点仍会被算作 `.visible`。
2. **`MenuBarExtra` 弹窗陷阱**：`NSApp.occlusionState` **不**把顶部菜单栏图标算作可见窗口，而 `.menuBarExtraStyle(.window)` 在部分 macOS 版本中关闭弹窗后仍可能保留视图不触发 `onDisappear`。给菜单栏弹窗**单独**挂一个 `WindowAccessor` 监听它所在 `NSPanel`/`NSWindow` 的 `occlusionState.contains(.visible)`——只有主窗口可见时才采主页面数据；只有菜单栏弹窗可见时只采 `MenuBarStore`（轻量 Top 5/KPI）；两者都不可见时彻底停掉进程列表枚举。
3. **停采不破坏 UI**：暂停时**保留内存中上一帧数据**（绝不清空 `rows`），否则切回瞬间会闪空表/占位符。恢复可见时若 `now - lastSampleTime >= 1.5s`，立即异步补采一次（UI 无缝原地更新，必要时可在角标显示“已恢复”或短暂更新时间戳），然后再进入 2s 周期循环。
4. **给定时器留 leeway 以便触发 App Nap**：循环使用 `try? await Task.sleep(for: .seconds(2), tolerance: .milliseconds(300))`（或 `DispatchSourceTimer` 配 `leeway`），并在无任何活跃 `SamplingDemand` 时彻底 `cancel()` 定时器/Task，而不是空转轮询 `if !isVisible { continue }`。

---

## 4. 目标预算与不该承诺的指标

*基准假设：Apple Silicon（M1–M4，Activity Monitor 单核满载记为 100%）、系统约 1,000 个进程、2s 采样间隔、Release 构建且未挂载 Xcode 调试器。Intel Mac CPU 通常是同条件下的 1.5–2.5 倍。*

| 场景 | 当前 | 仅做第 1–4 步（纯 SwiftUI） | 叠加第 7 步（`NSTableView` 原地刷新） |
| :--- | :--- | :--- | :--- |
| **前台总览页 CPU**（稳态 2s 刷新） | 29–44% | **0.8–2.5%** | **0.8–2.5%** |
| **前台进程页 CPU**（稳态 2s 刷新） | 29–44% | **3.0–8.0%** | **0.5–2.0%** |
| **窗口遮挡/最小化 CPU**（静态图标 / 仅轻量系统 CPU%） | 偏高 | **0–0.3%** / **0.2–0.6%** | **0–0.3%** / **0.2–0.6%** |
| **Physical Footprint**（8 页切换后稳态） | 328 MB | **~110–175 MB**（含缩略图标缓存） | **~85–135 MB** |

### 哪些指标不要对外承诺
1. **不要承诺纯 SwiftUI `Table` 在进程页稳稳 ≤2.5% CPU**：在 macOS 14/15/26 不同版本及高进程变动率下，SwiftUI `Table` 的内部 diff 与行高测量浮动较大，若业务强求进程页 ≤2.5%，必须留出 `NSTableView` 桥接余地。
2. **不要承诺交互态 CPU 上限**：用户快速滚动、拖拽分栏条、搜索输入、ProMotion 120Hz 动画或窗口 live resize 期间 CPU 必定冲高，只应承诺**前台无交互稳态**和**遮挡后台态**。
3. **不要承诺切页瞬间内存立刻跌回基线**：`libmalloc`、SwiftUI AttributeGraph 内存池与 Core Animation 缓存是惰性回收的，验收应看多轮切页静置 60s 后的**稳态平台值**是否不再增长。
4. **不要承诺跨进程数量/跨机型完全一致的固定值**：运行 Docker/Xcode（1,500+ 进程）的机器与刚开机的机器（300 进程）在枚举和内存基线上差异明显。
5. **不要承诺拆掉 `.opacity(0)` 后切页绝对 0ms**：首次建视图会有约 16–50ms 的一次性开销（数据预热可将其压到肉眼几乎无感），这是用极低切页成本换取常驻 CPU/RAM 下降的合理取舍。

---

## 5. 给开发者的 10 条可验证检查清单

1. **定性验证（风暴 vs 死循环）**：用 Xcode Instruments SwiftUI 模板录制 10s，导出截图标注 `Update Groups` 是每 2s 周期尖峰还是持续连续块；若是连续块，必须先给出引发循环的视图/属性名再开始重构。
2. **零 `.opacity(0)` 多页常驻**：全局检索 `ForEach(app.visited)`、`.opacity(0)`、`.hidden()`；通过 Xcode Debug View Hierarchy 确认主内容区同一时刻只挂载 **1 个**页面子树。
3. **非当前页零重算验证**：在 `#if DEBUG` 下给各页面及 `RootView`、`SidebarView` 的 `body` 加计数器或 `Self._printChanges()`；停留在 Overview 静置 10s（5 个采样周期），断言 `RootView`、`SidebarView`、`ProcessesPage` 及其他 6 页的 `body` 调用次数均为 **0**。
4. **切断全量 `ToolboxStore` 订阅**：全局 grep `@EnvironmentObject.*ToolboxStore`（或 `ToolboxStore`），确认无任何页面再订阅含 30+ 高频属性的聚合对象，且 `MenuBarExtra` 绝不依赖 `ProcessStore`。
5. **单次提交与主线程耗时预算**：在进程刷新提交入口加 `OSSignposter` 或时间戳打点，确认枚举/过滤/排序/字符串格式化全在后台线程执行，主线程单次 commit **<2ms**，且每个 2s 周期内最多触发 **1 次**状态变更（且无值变化时为 **0 次**）。
6. **`Table` 细胞扁平与滚动暂存验证**：代码审查确认 `TableColumn` 内无 `@EnvironmentObject`、无 `.onHover`、无嵌套图表/多子视图堆叠；快速连续滚动 5s 时打点确认快照被暂存至 `pendingSnapshot`，停滚后再落盘，Instruments Hitches 无连续 >16ms 掉帧红条。
7. **`Equatable` 防绕过审查**：对每个使用 `.equatable()` 的视图，确认其属性不含 `@EnvironmentObject`、`@ObservedObject`、`@Environment`、未解包的 `@Observable` 或捕获可变对象的闭包，并在值未变时通过 `Self._printChanges()` 验证 `body` 确实跳过执行。
8. **5 场景可见性矩阵实测**：每项操作后等 5s，同时核对采样日志与 Activity Monitor CPU：
   * 被其他不透明窗口完全遮盖（不按 `Cmd+H`）→ 进程列表采样暂停，CPU ≤0.5%；
   * `Cmd+M` 最小化 → 暂停；
   * 切至另一桌面 Space → 暂停；
   * 主窗遮挡时打开 `MenuBarExtra` → 立即补采并恢复轻量采样，关闭后再次暂停；
   * 主窗恢复可见 → 旧数据无闪烁保留，1 个周期内完成即时补采。
9. **内存基线与多轮切页泄漏验证**：Release 包在 8 个页面间完整往返切换 **3 轮**（每页停 5s），停在 Overview 静置 60s 后执行终端 `footprint <PID>` 与 `vmmap -summary <PID>`：要求 Physical Footprint **≤180MB**，第 3 轮与第 1 轮差值无持续上升（若 `CG raster data` / `IOAccelerator` 偏高，核查图标缩略图尺寸与 `drawingGroup`）。
10. **无 `drawingGroup` 误用 + Release 基准报告**：全局 grep `drawingGroup` 确认未包裹 `Table`、`List`、主内容区或文字页；最终验收在 **Release 构建、无 Debugger 附加**条件下分别记录 Overview / Processes / Occluded 各 60s 的 CPU 均值、峰值与 Physical Footprint，并同时注明机型、macOS 版本与当时系统总进程数。

---

如果你们手头已经有那份 QA 的 `sample` 文本（栈顶 30–50 行调用链），或者 `RootView` / `ProcessTable` 的精简代码片段，贴过来我可以帮你直接定位是不是还藏着那 10% 概率的布局自激环。

## 附录：原始 prompt

```text
你是资深 SwiftUI/macOS 性能专家。请给一份可直接落地的修复方案，不要泛泛而谈。

我们的 SysBox macOS 14+ 应用（SwiftUI，无第三方依赖）前台 CPU 持续 29–44%，目标 ≤2.5–5%；Physical Footprint 328MB，目标 ≤180MB。QA 的 sample 显示主线程 1800/1800 样本落在 SwiftUICore 的 LayoutEngineBox.sizeThatFits / StackLayout.placeChildren，业务函数不在热点。

已知结构：
- 单例 @MainActor ObservableObject `ToolboxStore`，有 30+ 个 @Published 属性；每 2 秒 `refreshProcesses()` 重新赋值 `[ProcessSample]`（约 1000–1027 条），同时更新网络吞吐等。
- `RootView` 用 `@EnvironmentObject var store`，内部 `NavigationSplitView` + `ForEach(app.visited)` 同时保留最多 8 个页面，用 `.opacity(0)` 隐藏非当前页，所有页面都各自 `@EnvironmentObject` 订阅同一个 store；每个页面有复杂图表/List/Table。
- 进程页用 SwiftUI `Table` 显示 1000+ 行，带搜索/排序/检查器；总览有 4 个 numericText 大读数 + 趋势图；侧栏有 matchedGeometry 指示器；每页有 hover 动效。
- 已有 `scenePhase`，但没有窗口 occlusion/minimize 降频；菜单栏面板也订阅 store。
- 已尝试：把进程页检查器关掉、减少 numericText、去掉 PhaseAnimator repeatForever 都未解决。
```
