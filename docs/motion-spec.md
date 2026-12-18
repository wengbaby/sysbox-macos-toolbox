# SysBox 动效规范（Motion Spec）

| 文档属性 | 内容 |
| :--- | :--- |
| **文档版本** | v1.0（设计交付稿） |
| **撰写日期** | 2026-12-19 |
| **作者** | UI Designer（Workbuddy 专家团队 · ui-designer） |
| **上游依据** | [macOS 工具箱 PRD](2026-12-19-macos-toolbox-prd.md) v1.0（6.2 性能、6.5 可访问性、GL / PR / PX / WF / NW / QT 交互边界） |
| **姐妹文档** | [design-system.md](design-system.md)（颜色、字体、间距、组件、页面线框） |
| **适用平台** | macOS 14.0+ · SwiftUI（`matchedGeometryEffect`、`PhaseAnimator`、`contentTransition(.numericText)`、`Chart`） |
| **读者** | SwiftUI 开发、架构师、功能验证（动效与性能验收） |
| **状态** | 可直接落地：全部时长、曲线、弹簧参数与降级规则均已确定 |

> **约定**：本文档定义「什么在动、动多久、用什么曲线、怎么被打断、减少动态效果时怎么降级」。视觉令牌（颜色、字号、圆角、阴影、材质）以 [design-system.md](design-system.md) 为准；本文档代码中的 `SBColor` / `SBFont` / `SBRadius` / `SBSpace` / `SBShadow` 均引用其定义。令牌命名空间统一为 `SBMotion`。

---

## 1. 动效哲学

### 1.1 一句话

> **信号有因果。** 每一次动效都在回答「刚才发生了什么」——选中从哪移到哪、数值变了多少、操作已生效——而不是为了让界面「显得高级」。

SysBox 的视觉是「精密仪表台」（design-system §1.2），动效因此继承仪表的性格：

| 性格 | 动效表现 | 不做的 |
| :--- | :--- | :--- |
| **精确** | 时长短（80–280 ms），曲线以减速为主，位置与数值变化可预测 | 长时间缓动、夸张弹跳、旋转入场 |
| **阻尼** | 弹簧只用于「物理隐喻」：侧栏信号轨滑动、开关脉冲、Toast 落位、图表端点 | 全屏弹簧、卡片弹跳、列表逐行弹跳 |
| **克制** | 一屏同时最多 3 个非循环动效；同一区域最多 1 个带过冲的弹簧 | 无限循环装饰动画、粒子、视差 |
| **可中断** | 状态驱动（`withAnimation` / `.animation(_:value:)`），新输入立刻从当前呈现值续接 | 不可打断的串行动画队列、阻塞输入 |
| **诚实** | 数值只从旧值滚到新值，绝不从 0 假数起；图表只画真实采样 | 为好看而编造过渡数据 |
| **可降级** | 减少动态效果时保留「可理解的交叉淡入」，移除位移、缩放、过冲与循环 | 「一键全关」导致状态变化无反馈 |

### 1.2 六条硬规则

1. **动效不阻塞状态提交**：点击 / 切换的同一时刻状态已更新，动画只是视觉追认；不得用动画时长做防抖或等待。
2. **只动 GPU 友好属性**：`opacity`、`scaleEffect`、`offset`、`rotationEffect`、`trim`、`mask`、`contentTransition`。禁止在长列表中动画 `frame` 高度、`padding`、`layout`；列表行删除不做高度塌陷动画。
3. **首屏不弹跳**：页面进入以淡入 + ≤ 8 pt 位移为主；卡片入场最多 5 项 × 30 ms 错峰；**每个页面每个会话只播一次入场编排**，再次进入仅 120–200 ms 淡入，避免每次切页都「重播开场」。
4. **实时数据不闪烁**：默认 2 s 采样节奏下，读数滚动 280 ms、图表更新 300 ms；调试模式 0.5 s 或窗口被遮挡 / 低电量时关闭读数滚动与图表补间；进程大表刷新永不做行级动画。
5. **循环只留给「活着」的信号**：全应用同时最多 1 个呼吸点（工具栏采样胶囊）+ 至多 3 个骨架屏微光；暂停采样、窗口遮挡、低电量模式、减少动态效果时全部静止。
6. **无障碍优先**：`accessibilityReduceMotion` 开启时，按 §6 映射表执行；焦点环出现不做动画（键盘用户需要即时反馈）；VoiceOver 播报不等待动画结束。

### 1.3 动效的四个语义层

| 层级 | 目的 | 时长范围 | 典型 |
| :--- | :--- | :--- | :--- |
| **L1 反馈（Feedback）** | 确认指针 / 按键已被接收 | 0–140 ms | 按钮按下、行 hover、Chip 选中、焦点环 |
| **L2 过渡（Transition）** | 表达状态 A → 状态 B 的连续关系 | 140–320 ms | 页面切换、侧栏信号轨、数值滚动、Toast、筛选 |
| **L3 编排（Choreography）** | 首次进入时建立信息层级 | 300–700 ms（总时长 ≤ 900 ms） | 总览卡片错峰入场、图表描线、信道柱生长 |
| **L4 环境（Ambient）** | 持续表达「正在进行」 | 循环 1.0–1.6 s | 采样呼吸点、骨架屏微光、不确定进度旋转 |

> 任何动效必须能归入以上四层之一；归不进去的动效不做。

---

## 2. 动效令牌（Motion Tokens）

### 2.1 时长

| 令牌 | 值 | 用途 |
| :--- | :--- | :--- |
| `SBMotion.Duration.instant` | 0 ms | 焦点环出现、主题 / 字号切换、减少动态效果下的最终态 |
| `SBMotion.Duration.micro` | 80 ms | 按钮按下（press down）、焦点环消失、新项高亮起始 |
| `SBMotion.Duration.fast` | 140 ms | hover 离开、Toast 退出、移除行淡出、箭头旋转、Chip 选中 |
| `SBMotion.Duration.standard` | 200 ms | 页面切换、卡片 hover（180–200）、分段内容切换、弹窗遮罩、命令面板入场 |
| `SBMotion.Duration.moderate` | 260–280 ms | 数值滚动（280）、Signal Rail 弹簧响应（280）、图表实时补间（300 归入此档） |
| `SBMotion.Duration.slow` | 360 ms | 内联横幅展开（320–380）、信道柱单柱生长（360）、Toast 弹簧响应（320） |
| `SBMotion.Duration.deliberate` | 480 ms | 环形仪表 / 存储条生长（480–600） |
| `SBMotion.Duration.chart` | 600 ms | 折线图描线、sparkline 描线（500–600） |

> 时长只允许取上表值；组合延迟（delay）只允许 `0 / 20 / 30 / 40 / 60 / 80 / 100 ms` 六档，错峰步长 16 / 20 / 30 ms。

### 2.2 时序曲线（Cubic Bézier）

| 令牌 | 控制点 `(x1, y1, x2, y2)` | 性格 | 用途 |
| :--- | :--- | :--- | :--- |
| `standard` | `(0.20, 0.00, 0.00, 1.00)` | 快速启动、长减速（Material 式标准曲线） | 页面切换、卡片 hover、分段内容、数值滚动、命令面板 |
| `enter`（decelerate） | `(0.05, 0.70, 0.10, 1.00)` | 轻快进入、柔和落位 | Toast 入场备用、内联横幅展开、按钮 release（非弹簧场景） |
| `exit`（accelerate） | `(0.30, 0.00, 0.70, 0.20)` | 缓慢起步、快速离开 | Toast 退出、行移除、遮罩淡出、浮层关闭 |
| `chartDraw`（easeOutExpo 近似） | `(0.16, 1.00, 0.30, 1.00)` | 瞬间起步、长尾收束 | 折线描线、sparkline、环形仪表 |
| `linear` | — | 匀速 | 骨架屏微光、进度条、旋转指示器、Toast 限时进度条 |

> 不使用 `easeInOut` 作为主要过渡曲线（中段拖沓）；不使用 `spring` 做页面级大面积动画（易产生布局抖动与过冲）。

### 2.3 弹簧参数（`Animation.spring(response:dampingFraction:blendDuration:)`）

| 令牌 | response | dampingFraction | 过冲量级 | 用途 |
| :--- | :--- | :--- | :--- | :--- |
| `SBMotion.press` | 0.24 s | 0.72 | ≤ 0.5%（约 0.2 pt） | 按钮 / 图标按钮 release 回弹 |
| `SBMotion.snappy` | 0.28 s | 0.74 | ≤ 1.5%（Signal Rail 约 1 pt 横向无，纵向轻微） | Signal Rail 滑动、分段滑块、开关关联内容 |
| `SBMotion.bouncy` | 0.36 s | 0.64 | 约 4–6%（仅小尺寸元素） | 开关脉冲环（用 easing 亦可）、图表端点圆点、Chip 对勾 |
| `SBMotion.gentle` | 0.42 s | 0.86 | ≈ 0（临界阻尼） | 内联横幅高度展开、搜索框宽度展开、检查器内小位移 |
| `SBMotion.settle` | 0.50 s | 0.82 | ≤ 1% | 较大容器（弹窗内容、卡片组重排） |
| `SBMotion.toastIn` | 0.32 s | 0.78 | ≤ 2% | Toast 入场 |
| `SBMotion.toastStack` | 0.36 s | 0.86 | ≈ 0 | Toast 堆叠位移、列表容器重排 |
| `SBMotion.listFilter` | 0.34 s | 0.86 | ≈ 0 | 列表筛选行进入 |
| `SBMotion.toastOut`（曲线非弹簧） | `exit` 160 ms | — | 0 | Toast 退出 |

> **过冲上限**：任何元素位移过冲 ≤ 2 pt、缩放过冲 ≤ 1.5%；超出即视为「弹跳过度」，降 dampingFraction 不可低于 0.64。`bouncy` 不得用于卡片、面板、页面等大尺寸元素。

### 2.4 语义令牌（开发直接引用）

```swift
// SBMotion.swift — 动效令牌（与 design-system §2.8 / §4.7 配套）
import SwiftUI

enum SBMotion {
    // MARK: 时长（秒）
    enum Duration {
        static let instant: TimeInterval = 0
        static let micro: TimeInterval = 0.08
        static let fast: TimeInterval = 0.14
        static let standard: TimeInterval = 0.20
        static let moderate: TimeInterval = 0.28
        static let slow: TimeInterval = 0.36
        static let deliberate: TimeInterval = 0.48
        static let chart: TimeInterval = 0.60
    }

    // MARK: 曲线
    static let standard   = Animation.timingCurve(0.20, 0.00, 0.00, 1.00, duration: Duration.standard)
    static let enter      = Animation.timingCurve(0.05, 0.70, 0.10, 1.00, duration: Duration.standard)
    static let exit       = Animation.timingCurve(0.30, 0.00, 0.70, 0.20, duration: Duration.fast)
    static let linear     = Animation.linear(duration: Duration.standard)
    static let chartDraw  = Animation.timingCurve(0.16, 1.00, 0.30, 1.00, duration: Duration.chart)
    static let numeric    = Animation.timingCurve(0.20, 0.00, 0.00, 1.00, duration: Duration.moderate)
    static let page       = Animation.timingCurve(0.20, 0.00, 0.00, 1.00, duration: Duration.standard)
    static let hover      = Animation.timingCurve(0.20, 0.00, 0.00, 1.00, duration: 0.18)
    static let hoverOut   = Animation.timingCurve(0.20, 0.00, 0.00, 1.00, duration: Duration.fast)
    static let toastOut   = Animation.timingCurve(0.30, 0.00, 0.70, 0.20, duration: 0.16)
    static let pulse      = Animation.easeOut(duration: 0.32)
    static let shimmer    = Animation.linear(duration: 1.4).repeatForever(autoreverses: false)
    static let breathe    = Animation.easeInOut(duration: 1.6).repeatForever(autoreverses: true)
    static let spin       = Animation.linear(duration: 1.0).repeatForever(autoreverses: false)

    // MARK: 弹簧
    static let press      = Animation.spring(response: 0.24, dampingFraction: 0.72)
    static let snappy     = Animation.spring(response: 0.28, dampingFraction: 0.74)
    static let bouncy     = Animation.spring(response: 0.36, dampingFraction: 0.64)
    static let gentle     = Animation.spring(response: 0.42, dampingFraction: 0.86)
    static let settle     = Animation.spring(response: 0.50, dampingFraction: 0.82)
    static let toastIn    = Animation.spring(response: 0.32, dampingFraction: 0.78)
    static let toastStack = Animation.spring(response: 0.36, dampingFraction: 0.86)
    static let listFilter = Animation.spring(response: 0.34, dampingFraction: 0.86)

    // MARK: 减少动态效果
    /// 唯一允许的「降级后仍保留」的动效：≤ 120 ms 交叉淡入。
    static let reduceFade = Animation.easeOut(duration: 0.10)
}
```

### 2.5 降级解析辅助

```swift
extension SBMotion {
    /// 普通动效：减少动态效果时降级为短淡入；循环动效返回 nil。
    static func resolve(_ animation: Animation, reduceMotion: Bool, loops: Bool = false) -> Animation? {
        if reduceMotion { return loops ? nil : reduceFade }
        return animation
    }
}
```

> 约定：所有 `withAnimation` / `.animation(_:value:)` 调用都通过 `SBMotion.resolve` 或显式三元判断；代码评审时以 `grep -n "withAnimation\|\.animation("` 逐处核对是否覆盖减少动态效果。

---

## 3. 动效范围与状态约定

| 动效 | 触发 | 主令牌 | 章节 |
| :--- | :--- | :--- | :--- |
| 页面切换 | 侧栏 / ⌘1–8 / 命令面板跳转 | `SBMotion.page` 200 ms | §4.1 |
| 侧栏 Signal Rail 滑动 | 选中项变化 | `SBMotion.snappy` 0.28 s / 0.74 | §4.2 |
| 卡片 hover 抬升 / 光晕 | 指针进入可交互卡片 / 键盘焦点 | `SBMotion.hover` 180 ms | §4.3 |
| 按钮 press 缩放 | 按下 / 释放 | 按下 80 ms easeOut，释放 `SBMotion.press` | §4.4 |
| 开关弹性 + 脉冲环 | 值变化 | 系统原生 + `SBMotion.pulse` 320 ms | §4.5 |
| 数值滚动 | 读数更新 | `SBMotion.numeric` 280 ms | §4.6 |
| 图表绘制 / 实时更新 | 首次可见 / 新采样 / 切换频段 | `SBMotion.chartDraw` 600 ms / 300 ms | §4.7 |
| Toast 进入 / 退出 / 堆叠 | 操作结果 | `SBMotion.toastIn` / `toastOut` / `toastStack` | §4.8 |
| 列表筛选 / 排序过渡 | 筛选 Chip / 搜索 / 排序 | `SBMotion.listFilter` / `exit` | §4.9 |
| 分段滑块 / Chip 选中 | 切换 | `SBMotion.snappy` / 140 ms | §4.10 |
| 检查器 / 弹窗 / 确认 | 选中 / 触发 | 系统原生 + 内容交叉淡入 | §4.11 |
| 内联横幅 / 搜索展开 / 命令面板 | 状态变化 | `SBMotion.gentle` / `SBMotion.standard` | §4.12 |
| 骨架屏 / 呼吸点 / 进度 | 加载 / 实时采样 | `shimmer` / `breathe` / `spin` | §4.13 |

---

## 4. 逐项动效规格

> 每项包含：**触发 → 属性变化 → 时长 / 曲线 → 中断与可逆 → 减少动态效果 → SwiftUI 实现要点**。

### 4.1 页面切换（Page Transition）

| 项 | 规格 |
| :--- | :--- |
| **触发** | 侧栏点击、`⌘1–⌘8`、命令面板选择、总览卡片 / Top 5 跳转 |
| **属性** | 仅内容区：新页面 `opacity 0 → 1`、`offset y +6 pt → 0`；旧页面 `opacity 1 → 0`（不位移、不缩放）；侧栏、工具栏不动（标题文字随页面切换直接更新，无动画） |
| **时长 / 曲线** | 200 ms，`SBMotion.page`（timingCurve 0.20, 0.00, 0.00, 1.00） |
| **方向** | 永远无水平滑动（macOS 原生惯例，不模仿 iOS 推入）；无 3D 翻转、无缩放、无遮罩擦除 |
| **中断** | 连续切换（如按住 ⌘→ 快速翻页）：新目标立即生效；SwiftUI 对同一 `.animation(value: selection)` 的新值会从当前呈现状态续接；旧页面移除动画可被新切换覆盖，不排队 |
| **状态保持** | 页面视图可随 `switch` 销毁，但筛选 / 排序 / 选中 / 滚动位置保存在 App 级 `@Observable` 页面模型与 `@SceneStorage` 中；返回时恢复，不重播入场编排 |
| **减少动态效果** | 仅 `opacity` 0 → 1，100–120 ms（`SBMotion.reduceFade`）；无 y 位移；旧页面立即移除 |
| **无障碍** | 切换后 VoiceOver 焦点移到新页面标题（`accessibilityFocused`）；标题变化即时播报；不等待动画结束 |

```swift
struct SBDetailHost: View {
    @Binding var selection: SBModule
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            switch selection {
            case .overview:   OverviewView().transition(pageTransition)
            case .processes:  ProcessesView().transition(pageTransition)
            case .launch:     LaunchItemsView().transition(pageTransition)
            case .proxy:      ProxyView().transition(pageTransition)
            case .wifi:       WiFiView().transition(pageTransition)
            case .network:    NetworkView().transition(pageTransition)
            case .tools:      ToolsView().transition(pageTransition)
            case .access:     AccessAuditView().transition(pageTransition)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(reduceMotion ? SBMotion.reduceFade : SBMotion.page, value: selection)
    }

    private var pageTransition: AnyTransition {
        reduceMotion ? .opacity : .asymmetric(
            insertion: .opacity.combined(with: .offset(x: 0, y: 6)),
            removal: .opacity
        )
    }
}
```

> **不要**在 `NavigationSplitView` 的 `List(selection:)` 上用 `.id(selection)` 强拆视图树——会丢失滚动位置并导致整页重建闪烁。用 `switch` + `.transition`，状态放模型层。

---

### 4.2 侧栏 Signal Rail 指示器（`matchedGeometryEffect`）

| 项 | 规格 |
| :--- | :--- |
| **触发** | 选中模块变化（点击、⌘1–8、命令面板、键盘 ↑↓） |
| **元素** | ① Signal Rail：3 × 18 pt 胶囊 `accent.text`，`matchedGeometryEffect(id: "signalRail", in: railNS)`；② 选中行底：`accent.selection` 圆角矩形，`matchedGeometryEffect(id: "selectionFill", in: railNS)`；两者共用一个 `Namespace`，独立 id |
| **属性** | Rail 沿侧栏左侧垂直滑动到新行（y 位移），尺寸不变；选中底在行间形变（高度不变 32 pt、位置移动）；新行图标 / 文字颜色 `text.secondary → accent.text / text.primary` 140 ms 交叉淡入；旧行反向；图标 `symbolVariant` 选中态 `.fill` 瞬时切换（可选 `.contentTransition(.symbolEffect(.replace))`，若系统版本表现稳定） |
| **时长 / 曲线** | `SBMotion.snappy`（response 0.28 s，dampingFraction 0.74）；过冲 ≤ 1.5 pt；同时最多 2 个 matchedGeometry（rail + 选中底） |
| **中断** | 快速连按 ⌘1→⌘2→⌘3：SwiftUI 从当前呈现位置续接，不跳回起点；只保留一个 rail 源（选中行才是 `isSource`） |
| **实现约束** | 侧栏用 `ScrollView { VStack(spacing: 2) { ForEach(modules) } }` 自绘行，**不用 `List`**（行复用会导致 matchedGeometry 起点错乱）；行 id 稳定；选中行出现 / 消失用条件插入，不改变容器层级；选中变化用 `withAnimation(SBMotion.resolve(SBMotion.snappy, reduceMotion: reduceMotion))` 包裹 |
| **滚动联动** | 键盘选中不可见行时 `ScrollViewReader.scrollTo(id, anchor: .center)` 用 `SBMotion.gentle`（0.42 s / 0.86），避免与 rail 弹簧叠加过冲 |
| **减少动态效果** | 不做 matchedGeometry 滑动：选中行 rail 与选中底直接出现（无位移），颜色 100 ms 交叉淡入；滚动 `scrollTo` 无动画 |
| **无障碍** | 行 `.accessibilityAddTraits(.isSelected)`；变化即时播报，不等待动画 |

```swift
struct SidebarView: View {
    @Binding var selection: SBModule
    @Namespace private var railNS
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(SBModule.groups) { group in
                    Text(group.title)
                        .sbOverline()
                        .padding(.horizontal, SBSpace.s4)
                        .padding(.top, SBSpace.s4)
                        .padding(.bottom, SBSpace.s1)
                    ForEach(group.modules) { module in
                        SidebarRailRow(module: module, isSelected: selection == module, railNS: railNS)
                            .onTapGesture {
                                guard selection != module else { return }
                                withAnimation(SBMotion.resolve(SBMotion.snappy, reduceMotion: reduceMotion)) {
                                    selection = module
                                }
                            }
                    }
                }
            }
            .padding(.horizontal, SBSpace.s2)
            .padding(.bottom, SBSpace.s3)
        }
    }
}

struct SidebarRailRow: View {
    let module: SBModule
    let isSelected: Bool
    let railNS: Namespace.ID
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    @State private var hovering = false

    var body: some View {
        HStack(spacing: SBSpace.s2) {
            rail
            Image(systemName: module.symbol)
                .font(.system(size: 14, weight: isSelected ? .semibold : .medium))
                .symbolVariant(isSelected ? .fill : .none)
                .frame(width: 18, height: 18)
                .foregroundStyle(isSelected ? SBColor.accent.text : SBColor.text.secondary)
            Text(module.title)
                .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                .foregroundStyle(isSelected ? SBColor.text.primary : (hovering ? SBColor.text.primary : SBColor.text.secondary))
            Spacer(minLength: SBSpace.s1)
            if let count = module.warningCount, count > 0 {
                Text("\(count)")
                    .font(SBFont.monoS)
                    .foregroundStyle(SBColor.status.warning.text)
                    .padding(.horizontal, SBSpace.s1_5)
                    .padding(.vertical, 1)
                    .background(SBColor.status.warning.bg, in: Capsule())
            }
        }
        .padding(.horizontal, SBSpace.s2_5)
        .frame(height: 32)
        .background {
            if isSelected {
                RoundedRectangle(cornerRadius: SBRadius.md, style: .continuous)
                    .fill(SBColor.accent.selection(for: scheme))
                    .matchedGeometryEffect(id: reduceMotion ? "sel-\(module.rawValue)" : "selectionFill", in: railNS)
            } else if hovering {
                RoundedRectangle(cornerRadius: SBRadius.md, style: .continuous)
                    .fill(SBColor.bg.hover)
            }
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .animation(SBMotion.hoverOut, value: hovering)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityLabel(module.title)
        .accessibilityValue(isSelected ? "已选中" : "未选中")
        .accessibilityHint("切换到\(module.title)，快捷键 \(module.shortcut)")
    }

    @ViewBuilder private var rail: some View {
        if isSelected {
            Capsule(style: .continuous)
                .fill(SBColor.accent.text)
                .frame(width: 3, height: 18)
                .matchedGeometryEffect(id: reduceMotion ? "rail-\(module.rawValue)" : "signalRail", in: railNS)
        } else {
            Color.clear.frame(width: 3, height: 18)
        }
    }
}
```

> **为什么减少动态效果时用不同 id**：`matchedGeometryEffect` 的滑动无法仅靠 `Animation` 关闭；给每个模块独立 id 后，选中变化退化为「旧 rail 移除 / 新 rail 插入」，再配合 `reduceFade` 即为纯淡入，且不破坏 `isSource` 唯一性。`Namespace.ID` 在 `reduceMotion` 变化时保持同一 `railNS`，无冲突。

---

### 4.3 卡片 hover 抬升与光晕

| 项 | 规格 |
| :--- | :--- |
| **适用范围** | **仅可交互卡片**：ActionCard（快捷动作）、代理方案卡、网络接口卡、AP 行卡、命令面板结果卡。**静态 MetricCard 不抬升**（只做描边加深 + sparkline 端点放大，见 design-system §6.3） |
| **触发** | `.onHover` 指针进入 / 离开；键盘焦点获得时施加同一 elevated 状态 |
| **属性（进入）** | `scaleEffect 1.0 → 1.012`（锚点 center）；`offset y 0 → −2 pt`；阴影 E1 → E2（半径 3 → 14，y 1 → 6，不透明度加深）；叠加 `accent.glow` 阴影（amber400 @ 10% 浅 / 14% 深，radius 18，y 0）从 0 → 1；描边 `border.hairline → accent.border`（1 pt 不变） |
| **属性（离开）** | 反向回到静止态；离开用 140 ms（`hoverOut`），进入用 180 ms（`hover`）——进入略慢有「抬起」感，离开略快不黏手 |
| **按下** | `scale 1.012 → 0.995`，阴影回 E1，80 ms easeOut；释放回弹用 `SBMotion.press` |
| **光晕规格** | 是「轮廓受光」而非霓虹：仅 `accent.glow` 一层柔和外扩 + 描边变琥珀 40%；**不做**呼吸、不做旋转、不做彩色渐变铺底；静态时 glow 必须为 0 |
| **中断** | 指针快速划过多个卡片：每个卡片独立状态，离开即回退；SwiftUI 自动从当前值续接；不排队 |
| **性能** | 同一时刻最多 1 张卡片处于 E2（指针唯一）；阴影只作用于卡片容器，不给列表行加；`scaleEffect` / `offset` 为合成层属性；避免在 hover 修饰器里切换 `AnyView` 或重建内容 |
| **减少动态效果** | 无缩放、无位移；仅描边颜色 + 阴影 / 光晕 120 ms 交叉淡入（或直接切换） |
| **无障碍** | 可交互卡片必须可聚焦（`focusable` + `.accessibilityAddTraits(.isButton)`）；hover 仅作增强，所有信息在静止态可读 |

```swift
struct SBInteractiveCardModifier: ViewModifier {
    var radius: CGFloat = SBRadius.lg
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    @State private var hovering = false

    func body(content: Content) -> some View {
        content
            .background(SBColor.bg.surface, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(hovering ? SBColor.accent.border : SBColor.border.hairline, lineWidth: 1)
            )
            .shadow(color: .black.opacity(scheme == .dark ? 0.45 : (hovering ? 0.09 : 0.05)),
                    radius: hovering ? (scheme == .dark ? 18 : 14) : 3,
                    x: 0, y: hovering ? (scheme == .dark ? 8 : 6) : 1)
            .shadow(color: SBColor.accent.glow(for: scheme).opacity(hovering ? 1 : 0), radius: 18, x: 0, y: 0)
            .scaleEffect(hovering && !reduceMotion ? 1.012 : 1)
            .offset(y: hovering && !reduceMotion ? -2 : 0)
            .contentShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .onHover { hovering = $0 }
            .animation(reduceMotion ? SBMotion.reduceFade : SBMotion.hover, value: hovering)
    }
}

extension View {
    func sbInteractiveCard(radius: CGFloat = SBRadius.lg) -> some View {
        modifier(SBInteractiveCardModifier(radius: radius))
    }
}
```

> `SBColor.accent.glow(for:)` 定义见 design-system §2.8（`#FF8F45` @ 10% 浅 / 14% 深）。实际实现建议用两套预定义阴影 + `opacity` 过渡，避免多层阴影同时插值造成离屏渲染抖动。

---

### 4.4 按钮 press 缩放与 hover

| 项 | 规格 |
| :--- | :--- |
| **触发** | 指针按下 / 抬起；`Space` 或 `Return` 激活；hover 进入 / 离开 |
| **属性** | 按下：`scaleEffect 1.0 → 0.97`（标准按钮）/ `0.94`（28 pt 图标按钮）；主按钮底色 `accent.fill → accent.pressed`；次按钮底色 `bg.surface → bg.pressed`；释放：`scale → 1.0`，底色回 `accent.fill`（或 hover 态 `accent.hover`） |
| **时长 / 曲线** | 按下：80 ms `easeOut`；释放：`SBMotion.press`（0.24 s / 0.72，过冲 ≤ 0.5%）；hover：底色 140 ms `hoverOut`；禁用态无任何缩放与 hover |
| **行为细节** | 按下后指针移出按钮再松开：不触发动作，缩放平滑回 1；长按不循环缩放；加载态按钮宽度不变（`ProgressView` 替换图标），不缩放；焦点环出现 / 消失不做动画（`instant`） |
| **减少动态效果** | 无缩放；仅底色变化（按下 / 释放即时或 80 ms 颜色过渡）；焦点环不变 |
| **无障碍** | 按下反馈不替代 `isPressed` 的可访问状态；VoiceOver 激活不依赖动画；`.help()` 提示禁用原因 |

```swift
struct SBPressableButtonStyle: ButtonStyle {
    enum Kind { case primary, secondary, ghost, destructive, destructiveGhost }
    var kind: Kind = .primary
    var iconOnly: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        SBPressableBody(configuration: configuration, kind: kind, iconOnly: iconOnly)
    }
}

private struct SBPressableBody: View {
    let configuration: ButtonStyleConfiguration
    let kind: SBPressableButtonStyle.Kind
    let iconOnly: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled
    @State private var hovering = false

    var body: some View {
        configuration.label
            .font(SBFont.button)
            .foregroundStyle(foreground)
            .padding(.horizontal, iconOnly ? 0 : horizontalPadding)
            .frame(minWidth: iconOnly ? 28 : nil, minHeight: iconOnly ? 28 : 32)
            .background { fill }
            .overlay { stroke }
            .contentShape(RoundedRectangle(cornerRadius: SBRadius.md, style: .continuous))
            .opacity(isEnabled ? 1 : 0.45)
            .scaleEffect(pressScale, anchor: .center)
            .animation(reduceMotion ? SBMotion.reduceFade
                                    : (configuration.isPressed ? .easeOut(duration: SBMotion.Duration.micro) : SBMotion.press),
                       value: configuration.isPressed)
            .onHover { hovering = $0 }
            .animation(reduceMotion ? SBMotion.reduceFade : SBMotion.hoverOut, value: hovering)
    }

    private var pressScale: CGFloat {
        guard configuration.isPressed, isEnabled, !reduceMotion else { return 1 }
        return iconOnly ? 0.94 : 0.97
    }

    private var horizontalPadding: CGFloat { kind == .ghost ? 8 : 14 }

    private var foreground: Color {
        switch kind {
        case .primary: return SBColor.text.onAccent
        case .secondary, .ghost: return hoverMap(SBColor.text.secondary, SBColor.text.primary)
        case .destructive: return SBColor.text.inverse
        case .destructiveGhost: return SBColor.status.danger.text
        }
    }

    @ViewBuilder private var fill: some View {
        let shape = RoundedRectangle(cornerRadius: SBRadius.md, style: .continuous)
        switch kind {
        case .primary:
            shape.fill(configuration.isPressed ? SBColor.accent.pressed
                                               : (hovering ? SBColor.accent.hover : SBColor.accent.fill))
        case .secondary:
            shape.fill(configuration.isPressed ? SBColor.bg.pressed
                                               : (hovering ? SBColor.bg.hover : SBColor.bg.surface))
        case .ghost:
            shape.fill(configuration.isPressed ? SBColor.bg.pressed
                                               : (hovering ? SBColor.bg.hover : .clear))
        case .destructive:
            ZStack {
                shape.fill(SBColor.status.danger.fill)
                shape.fill(Color.black.opacity(configuration.isPressed ? 0.14 : (hovering ? 0.06 : 0)))
            }
        case .destructiveGhost:
            shape.fill(configuration.isPressed ? SBColor.status.danger.bg
                                               : (hovering ? SBColor.status.danger.bg.opacity(0.6) : .clear))
        }
    }

    @ViewBuilder private var stroke: some View {
        if kind == .secondary {
            RoundedRectangle(cornerRadius: SBRadius.md, style: .continuous)
                .strokeBorder(SBColor.border.control, lineWidth: 1)
        }
    }

    private func hoverMap(_ normal: Color, _ hovered: Color) -> Color {
        hovering ? hovered : normal
    }
}
```

> 危险实心按钮：白字 `#FFFFFF` 在 `status.danger.fill`（浅 `#B3261E` / 深 `#CC3B33`）上分别为 6.54:1 / 4.95:1（见 design-system §2.5）；按下叠加 14% 黑、hover 叠加 6% 黑，只会加深底色，对比度不下降。`iconOnly: true` 时水平内边距为 0，最小 28 × 28 pt，缩放 0.94。

---

### 4.5 开关弹性（Toggle）

| 项 | 规格 |
| :--- | :--- |
| **基础控件** | 原生 `Toggle` + `.toggleStyle(.switch)` + `.tint(SBColor.accent.fill)`；轨道与滑块位移由系统负责（macOS 原生约 0.2 s 弹性），**不自绘、不覆盖系统动画** |
| **品牌增强（脉冲环）** | 值变化瞬间，在开关外侧绘制一圈 `accent.fill` 45% 描边 3 pt 的圆角胶囊环：`scale 1.0 → 1.16`，`opacity 0.9 → 0`，320 ms `easeOut`；只播一次，不循环；`allowsHitTesting(false)` |
| **关联内容** | 开关导致的派生变化（状态徽章、卡片描边、摘要文字、行高亮）用 `withAnimation(SBMotion.snappy)`（0.28 s / 0.74）同步过渡；若伴随数字变化，数字用 `numericText`（§4.6） |
| **可选符号反馈** | 开关旁的语义图标可加 `.symbolEffect(.bounce, value: isOn)`（macOS 14），仅小图标、仅一次；开关本身不做 `symbolEffect` |
| **危险语义** | 关闭 Wi-Fi、关闭系统代理等危险开关**不染红、不抖动**；先弹确认 Sheet，确认后才切换；拒绝确认则开关保持原值（无回弹动画） |
| **中断** | 连续快速切换：脉冲环重置（先无动画复位，再播新一次）；系统开关滑块由系统处理中断 |
| **减少动态效果** | 不画脉冲环、不 `symbolEffect(.bounce)`；仅系统开关状态变化 + 关联内容 100 ms 颜色 / 透明度过渡 |
| **无障碍** | 使用原生 `Toggle` 语义；`.accessibilityLabel` + `.accessibilityValue("开"/"关")`；脉冲环 `.accessibilityHidden(true)` |

```swift
struct SBToggleRow: View {
    let title: String
    @Binding var isOn: Bool
    var help: String? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulse = false
    @State private var pulseTask: Task<Void, Never>?

    var body: some View {
        HStack(spacing: SBSpace.s3) {
            Text(title).font(SBFont.body).foregroundStyle(SBColor.text.primary)
            Spacer(minLength: SBSpace.s2)
            Toggle("", isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .tint(SBColor.accent.fill)
                .overlay {
                    if !reduceMotion {
                        Capsule(style: .continuous)
                            .stroke(SBColor.accent.fill.opacity(pulse ? 0.0 : 0.45), lineWidth: 3)
                            .scaleEffect(pulse ? 1.16 : 1.0)
                            .opacity(pulse ? 0 : 1)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
                .accessibilityLabel(title)
                .accessibilityValue(isOn ? "开" : "关")
        }
        .frame(minHeight: 32)
        .help(help ?? "")
        .onChange(of: isOn) { _, _ in
            guard !reduceMotion else { return }
            pulseTask?.cancel()
            pulse = false
            withAnimation(SBMotion.pulse) { pulse = true }
            pulseTask = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(340))
                guard !Task.isCancelled else { return }
                var t = Transaction(); t.disablesAnimations = true
                withTransaction(t) { pulse = false }
            }
        }
    }
}
```

> 脉冲环尺寸按开关轨道（约 38 × 22 pt）外扩；`Capsule` 的 `scaleEffect` 以中心为锚点。若实现中 `Toggle` 的 `overlay` 尺寸包含标签占位，需用固定 `frame(width: 40, height: 24)` 包一层容器，避免脉冲环围绕整行。

---

### 4.6 数值滚动（Numeric Roll）

| 项 | 规格 |
| :--- | :--- |
| **触发** | 实时读数更新（CPU%、内存、网速、RSSI、温度、电量、进程 CPU% 等）；详情检查器数值；扫描进度百分比 |
| **实现** | `.contentTransition(.numericText(value: value))` + `.animation(SBMotion.numeric, value: value)`；字体必须 `.monospacedDigit()`；容器宽度用 `minWidth` / 固定列宽，避免滚动时挤压布局 |
| **时长 / 曲线** | 280 ms `SBMotion.numeric`（timingCurve 0.20, 0.00, 0.00, 1.00）；数字上下滚动的方向随新旧值大小自动确定（新值大向上、小向下） |
| **节奏规则** | ① 默认 2 s 采样：每次更新都滚动；② 调试模式 0.5 s 或更新频率 > 2 Hz：**关闭滚动**（直接替换数值），避免数字拖影；③ 首次加载：直接显示最终值，**不做从 0 计数**的假动画；④ 单位（%、GB/s、dBm）不参与滚动；⑤ 筛选结果计数、表格总行数变化：不做滚动，瞬时更新；⑥ 排序后单元格数值不做滚动（避免整表闪烁） |
| **增量提示** | delta（▲ +3.1）出现 / 变化：160 ms 透明度 + 4 pt 位移；方向翻转时仅颜色与箭头交叉淡入 160 ms，不闪烁、不循环脉冲 |
| **中断** | 新值在上一轮滚动中途到达：SwiftUI 从当前呈现数字续接；若 300 ms 内连续到达 ≥ 3 次，直接跳到最后值（丢弃中间过渡） |
| **减少动态效果** | 关闭 numericText：`.contentTransition(.identity)`，`.animation(nil, value:)`；数值瞬时更新；delta 仅瞬时替换 |
| **无障碍** | 数字文本每秒最多变化 2 次，VoiceOver 读数为当前值；不在每个 tick 发公告；指标卡 `accessibilityValue` 带单位与口径 |

```swift
struct SBNumericText: View {
    let value: Double
    var fractionDigits: Int = 1
    var unit: String? = nil
    var size: SBReadout.Size = .xl
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(value, format: .number.precision(.fractionLength(fractionDigits)))
                .font(size.valueFont)
                .monospacedDigit()
                .foregroundStyle(SBColor.text.primary)
                .contentTransition(reduceMotion ? .identity : .numericText(value: value))
                .animation(reduceMotion ? nil : SBMotion.numeric, value: value)
            if let unit {
                Text(unit)
                    .font(size.unitFont)
                    .foregroundStyle(SBColor.text.tertiary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
```

> 采样节流放在数据层：显示层最多每秒接收 2 次更新（调试模式除外，调试模式关闭滚动）。不要把 `Timer.publish` 直接绑到视图上让每次采样都触发过渡。

---

### 4.7 图表绘制与实时更新

#### 4.7.1 首次绘制（Draw-in）

| 图表 | 动画 | 时长 / 曲线 | 延迟 | 减少动态效果 |
| :--- | :--- | :--- | :--- | :--- |
| Sparkline | 线 `trim 0 → 1`；面积 `opacity 0 → 1`；端点圆点 `scale 0 → 1` | 线 500 ms `chartDraw`；面积 400 ms easeOut；端点 `snappy` 弹簧 | 端点延迟 420 ms | 直接终态（progress = 1），无动画 |
| 实时折线图（Rx/Tx） | 线从左向右揭开（mask 宽度 0 → 1）；面积随线显现；坐标轴 / 网格 `opacity 0 → 1` 200 ms | 线 600 ms `chartDraw`；轴 200 ms easeOut | 轴 0 ms；线 0 ms；图例 100 ms | 直接终态 |
| 环形仪表 | 进度弧 `trim 0 → value/1` | 600 ms `chartDraw`（首现）/ 240 ms easeOut（更新） | 0 ms | 直接终态 |
| 存储条 | 各分段宽度 `scaleEffect x 0 → 1`（锚点 leading），分段错峰 40 ms | 单段 480 ms easeOut | 段 i：i × 40 ms（最多 3 段） | 直接终态 |
| 信道拥塞图 | 每根 AP 柱 `scaleEffect y 0 → 1`（锚点 bottom），错峰 20 ms | 单柱 360 ms easeOut | 柱 i：min(i, 8) × 20 ms（总延迟 ≤ 160 ms） | 直接终态 |
| 矩形树图 | 仅 `opacity 0 → 1` 200 ms；不做矩形形变 | 200 ms easeOut | 0 ms | 直接终态 |
| 图例 / 读数浮层 | `opacity 0 → 1` + 4 pt 上移 | 160 ms easeOut | 100 ms | 直接出现 |

- **播放时机**：图表首次出现在可见区域时（`.onAppear` / `.task`），每个图表实例**只播一次**（`@State private var hasDrawn = false`）；同一页面再次进入不重播；切换频段 / 时间窗 / 数据源时才重新播生长（信道图、仪表）。
- **不做**：不从 0 编造数据点；不做逐点弹跳；不做持续流动的渐变光带。

#### 4.7.2 实时更新（Live Update）

| 项 | 规格 |
| :--- | :--- |
| **新采样到达** | 数据层追加新点并移除窗口最旧点（60 s / 2 s = 30 点；5 min = 150 点），`withAnimation(.easeOut(duration: 0.30))` 让曲线向左平移一格；**不重播描线**、不重置 mask |
| **高频数据** | 0.5 s 调试模式：关闭补间，直接替换数据（避免持续抖动）；采样间隔 > 2 s 时用同样 300 ms |
| **量程变化** | Y 轴自动量程变化时，折线补间 300 ms；刻度标签交叉淡入 160 ms；避免刻度数字滚动 |
| **时间窗切换** | 60 s ↔ 5 min：数据交叉淡入 200 ms（旧图淡出、新图淡入），不重播描线；Y 轴范围平滑 240 ms |
| **悬停读数** | 十字准线与圆点**直接跟随指针**（无动画，保证 1:1 跟手）；浮层卡片 `opacity 0 → 1` 100 ms、离开 100 ms 淡出；不延迟显示 |
| **暂停采样 / 窗口遮挡** | 停止数据追加与所有补间；恢复时直接跳到最新窗口（不补播中间过程） |
| **减少动态效果** | 所有更新瞬时替换；不播描线 / 不播柱生长；悬停浮层仍可 100 ms 淡入（透明度不属于位移类动效） |
| **性能** | Swift Charts 点数 ≤ 150；`.interpolationMethod(.linear)` 用于 0.5–2 s 采样（`.catmullRom` 仅用于 ≥ 1 s 且曲线平滑的 RSSI / 温度趋势，避免过冲失真）；`Chart` 不放 `.drawingGroup()`（文字会失真）；图表不可见时停止采样（`onDisappear` / `occlusionState`） |

```swift
// 实时折线图：首次描线（mask 揭开）+ 实时追加
struct SBTrafficChart: View {
    let samples: [TrafficSample]
    @State private var reveal: CGFloat = 0
    @State private var hasDrawn = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Chart(samples) { s in
            AreaMark(x: .value("时间", s.date), y: .value("速率", s.rx))
                .foregroundStyle(LinearGradient(colors: [SBColor.trace.primary.opacity(0.22), .clear],
                                                startPoint: .top, endPoint: .bottom))
            LineMark(x: .value("时间", s.date), y: .value("速率", s.rx), series: .value("序列", "Rx"))
                .foregroundStyle(SBColor.trace.primary)
                .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                .interpolationMethod(.linear)
            LineMark(x: .value("时间", s.date), y: .value("速率", s.tx), series: .value("序列", "Tx"))
                .foregroundStyle(SBColor.trace.secondary)
                .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round, dash: [5, 3]))
                .interpolationMethod(.linear)
        }
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .mask(alignment: .leading) {
            GeometryReader { geo in
                Rectangle().frame(width: geo.size.width * reveal, height: geo.size.height)
            }
        }
        .onAppear {
            guard !hasDrawn else { return }
            hasDrawn = true
            if reduceMotion { reveal = 1 }
            else { withAnimation(SBMotion.chartDraw) { reveal = 1 } }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("最近 60 秒网络流量")
        .accessibilityValue("下载平均 \(samples.avgRxText)，上传平均 \(samples.avgTxText)")
    }
}
```

```swift
// Sparkline：Shape + trim + 端点
struct SparklineLineShape: Shape {
    let values: [Double]              // 已归一化到 0...1
    func path(in rect: CGRect) -> Path {
        var p = Path()
        guard values.count > 1 else { return p }
        let stepX = rect.width / CGFloat(values.count - 1)
        for (i, v) in values.enumerated() {
            let pt = CGPoint(x: rect.minX + CGFloat(i) * stepX,
                             y: rect.maxY - CGFloat(v) * rect.height)
            if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        return p
    }
}

struct SparklineAreaShape: Shape {
    let values: [Double]
    func path(in rect: CGRect) -> Path {
        var p = Path()
        guard let first = values.first, values.count > 1 else { return p }
        let stepX = rect.width / CGFloat(values.count - 1)
        p.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY - CGFloat(first) * rect.height))
        for (i, v) in values.enumerated().dropFirst() {
            p.addLine(to: CGPoint(x: rect.minX + CGFloat(i) * stepX,
                                  y: rect.maxY - CGFloat(v) * rect.height))
        }
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}

struct SBSparkline: View {
    let values: [Double]              // 归一化 0...1
    var lineWidth: CGFloat = 2
    @State private var progress: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottomTrailing) {
                SparklineAreaShape(values: values)
                    .fill(LinearGradient(colors: [SBColor.trace.primary.opacity(0.22), .clear],
                                         startPoint: .top, endPoint: .bottom))
                    .opacity(progress > 0.02 ? 1 : 0)
                SparklineLineShape(values: values)
                    .trim(from: 0, to: progress)
                    .stroke(SBColor.trace.primary,
                            style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
                if let last = values.last, progress > 0.99 {
                    Circle()
                        .fill(SBColor.accent.fill)
                        .frame(width: 6, height: 6)
                        .overlay(Circle().stroke(SBColor.bg.surface, lineWidth: 1.5))
                        .position(x: geo.size.width - 3,
                                  y: geo.size.height * (1 - CGFloat(last)))
                        .transition(.scale.combined(with: .opacity))
                }
            }
        }
        .onAppear {
            if reduceMotion { progress = 1 }
            else { withAnimation(SBMotion.chartDraw) { progress = 1 } }
        }
        .accessibilityHidden(true)
    }
}
```

```swift
// 信道柱错峰生长
struct ChannelBar: View {
    let rssi: Double
    let minDBM: Double = -90
    let maxDBM: Double = -30
    let index: Int
    let isCurrent: Bool
    @State private var grown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            let ratio = max(0, min(1, (rssi - minDBM) / (maxDBM - minDBM)))
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(isCurrent ? SBColor.accent.fill : SBColor.trace.primary.opacity(0.32))
                .frame(height: max(2, geo.size.height * ratio))
                .frame(maxHeight: .infinity, alignment: .bottom)
                .scaleEffect(y: grown ? 1 : 0.001, anchor: .bottom)
        }
        .onAppear {
            guard !grown else { return }
            if reduceMotion { grown = true }
            else {
                withAnimation(.easeOut(duration: 0.36).delay(Double(min(index, 8)) * 0.02)) {
                    grown = true
                }
            }
        }
    }
}
```

---

### 4.8 Toast 进入、退出与堆叠

| 项 | 规格 |
| :--- | :--- |
| **出现位置** | 内容区右下角，距右 / 下 16 pt；新 Toast 出现在堆叠最下方（靠近指针），旧的上移 |
| **进入** | `opacity 0 → 1`；`offset y +16 pt → 0`；`scale 0.96 → 1.0`（锚点 bottomTrailing）；`SBMotion.toastIn`（spring response 0.32 s / damping 0.78，过冲 ≤ 2%）；总落位约 320 ms |
| **退出** | `opacity 1 → 0`；`offset y 0 → +8 pt`；160 ms `SBMotion.toastOut`（timingCurve 0.30, 0.00, 0.70, 0.20）；scale 不参与或 0.98 同步 |
| **堆叠位移** | 新增 / 移除导致其余 Toast 位置变化：`SBMotion.toastStack`（0.36 s / 0.86，无过冲）；最多 3 条；超出时最旧一条立即退出（不等待） |
| **限时与进度条** | 成功 / 信息 4 s；带动作（撤销 / 查看差异 / 仍然启用）6 s；警告 6 s；错误持久。带动作的限时 Toast 底部 2 pt 进度条：`accent.fill` 40%，宽度线性 6 s → 0；hover 时计时暂停、进度冻结，离开后从剩余时间继续 |
| **悬停** | Toast 容器 hover 不加抬升 / 不缩放；仅暂停计时与让关闭按钮 `xmark` 由 `text.tertiary` 变 `text.primary`（120 ms） |
| **中断** | 同 key 的 Toast 合并更新（标题 / 说明替换，160 ms 交叉淡入），不新增一条；手动关闭立即退出，不等待计时器 |
| **减少动态效果** | 进入 / 退出仅 `opacity` 100–120 ms；无 offset、无 scale；堆叠位置变化瞬时（或 100 ms 淡入）；进度条保留（属于信息，不是装饰） |
| **无障碍** | 插入时发送 `AccessibilityNotification.Announcement`（成功 / 信息 `.polite`，错误 `.assertive`）；VoiceOver 聚焦在 Toast 内时暂停自动消失；关闭按钮 `accessibilityLabel("关闭通知")`；错误 Toast 不自动消失 |

```swift
struct Toast: Identifiable {
    enum Kind { case success, info, warning, error }
    let id = UUID()
    var kind: Kind
    var title: String
    var message: String? = nil
    var actionTitle: String? = nil
    var onAction: (() -> Void)? = nil
    var duration: TimeInterval? = 4.0      // nil = 持久（错误）
    var mergeKey: String? = nil            // 相同 key 合并更新
}

@Observable @MainActor
final class ToastCenter {
    var toasts: [Toast] = []

    func show(_ toast: Toast) {
        if let key = toast.mergeKey, let idx = toasts.firstIndex(where: { $0.mergeKey == key }) {
            withAnimation(SBMotion.reduceFade) { toasts[idx] = toast }
            return
        }
        withAnimation(SBMotion.toastStack) {
            toasts.append(toast)
            if toasts.count > 3 { toasts.removeFirst(toasts.count - 3) }
        }
    }

    func dismiss(_ id: UUID) {
        withAnimation(SBMotion.toastOut) { toasts.removeAll { $0.id == id } }
    }
}

struct ToastHost: View {
    @Environment(ToastCenter.self) private var center
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .trailing, spacing: SBSpace.s2) {
            ForEach(center.toasts) { toast in
                SBToastView(toast: toast)
                    .transition(transition)
            }
        }
        .padding(SBSpace.s4)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        .animation(reduceMotion ? SBMotion.reduceFade : SBMotion.toastStack,
                   value: center.toasts.map(\.id))
    }

    private var transition: AnyTransition {
        if reduceMotion { return .opacity }
        return .asymmetric(
            insertion: .opacity
                .combined(with: .offset(x: 0, y: 16))
                .combined(with: .scale(scale: 0.96, anchor: .bottomTrailing)),
            removal: .opacity.combined(with: .offset(x: 0, y: 8))
        )
    }
}
```

```swift
struct SBToastView: View {
    let toast: Toast
    @Environment(ToastCenter.self) private var center
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false
    @State private var dismissTask: Task<Void, Never>?

    var body: some View {
        HStack(alignment: .top, spacing: SBSpace.s2_5) {
            Image(systemName: iconName)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(iconColor)
                .frame(width: 18, height: 18)
            VStack(alignment: .leading, spacing: 2) {
                Text(toast.title).font(SBFont.bodyStrong).foregroundStyle(SBColor.text.primary)
                if let message = toast.message {
                    Text(message).font(SBFont.callout).foregroundStyle(SBColor.text.secondary)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: SBSpace.s2)
            if let actionTitle = toast.actionTitle {
                Button(actionTitle) { toast.onAction?(); center.dismiss(toast.id) }
                    .buttonStyle(.plain)
                    .font(SBFont.button)
                    .foregroundStyle(SBColor.accent.text)
            }
            Button { center.dismiss(toast.id) } label: {
                Image(systemName: "xmark").font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(hovering ? SBColor.text.primary : SBColor.text.tertiary)
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("关闭通知")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: 420, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: SBRadius.lg, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: SBRadius.lg, style: .continuous)
            .strokeBorder(SBColor.border.hairline, lineWidth: 1))
        .shadow(color: .black.opacity(0.16), radius: 24, x: 0, y: 8)
        .onHover { inside in
            hovering = inside
            if inside { dismissTask?.cancel() } else { scheduleDismiss() }
        }
        .onAppear {
            announce()
            scheduleDismiss()
        }
        .onDisappear { dismissTask?.cancel() }
    }

    private func scheduleDismiss() {
        guard let duration = toast.duration, duration > 0 else { return }
        dismissTask?.cancel()
        dismissTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(duration))
            guard !Task.isCancelled else { return }
            center.dismiss(toast.id)
        }
    }

    /// 需 import AppKit；错误 / 警告用高优先级，其余中等优先级
    private func announce() {
        let message = [toast.title, toast.message].compactMap { $0 }.joined(separator: "，")
        let urgent = toast.kind == .error || toast.kind == .warning
        NSAccessibility.post(
            element: NSApp as Any,
            notification: .announcementRequested,
            userInfo: [
                .announcement: message,
                .priority: (urgent ? NSAccessibilityPriorityLevel.high : .medium).rawValue
            ]
        )
    }

    private var iconName: String {
        switch toast.kind {
        case .success: return "checkmark.circle.fill"
        case .info: return "info.circle.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .error: return "xmark.octagon.fill"
        }
    }
    private var iconColor: Color {
        switch toast.kind {
        case .success: return SBColor.status.success.text
        case .info: return SBColor.status.info.text
        case .warning: return SBColor.status.warning.text
        case .error: return SBColor.status.danger.text
        }
    }
}
```

> 进度条与「hover 暂停后按剩余时间继续」的完整实现：在 `SBToastView` 内记录 `remaining: TimeInterval` 与 `startedAt: Date`；hover 时取消 task 并 `remaining -= Date().timeIntervalSince(startedAt)`；离开时重新 `scheduleDismiss()`。进度条宽度用 `.linear(duration: remaining)` 从当前比例走到 0（或直接 `TimelineView(.animation)` 仅驱动该 2 pt 条）。减少动态效果下进度条仍可显示（信息性），但去掉 Toast 的位移与缩放。

---

### 4.9 列表筛选、搜索与排序过渡

| 项 | 规格 |
| :--- | :--- |
| **适用范围** | SwiftUI 列表：启动项列表、附近网络、审计日志、连接列表、清理建议、命令面板结果。**进程大表（NSTableView）不适用逐行动画**，见下方单独规则 |
| **触发** | Filter Chip 切换、搜索输入（防抖 120 ms 后）、分段切换、排序变化 |
| **行进入** | `opacity 0 → 1` + `scale 0.98 → 1`（锚点 top）+ `offset y −4 → 0`；220 ms easeOut；可选错峰：仅前 8 行，每行 +16 ms（总延迟 ≤ 112 ms）；超过 8 行不再叠加延迟 |
| **行移除** | 仅 `opacity 1 → 0`，120 ms easeIn；**不做高度塌陷动画**（避免整表重排抖动与滚动位置跳动） |
| **容器重排** | 行位置变化由 `SBMotion.listFilter`（spring 0.34 s / 0.86，无过冲）驱动；若筛选后行数变化 > 50 行，改为整块 140 ms 交叉淡入，不做逐行过渡 |
| **排序** | 表头排序箭头 `rotationEffect` 180 ms easeOut；行重排用 140 ms 交叉淡入（不逐行飞入）；进程表排序直接替换（无动画或整表 100 ms 淡入） |
| **搜索** | 输入防抖 120 ms（IME 组合输入期间不触发）；结果更新时不做逐字符动画；空结果 → 空状态淡入 160 ms；清除搜索 → 列表恢复用同样行进入过渡 |
| **新项高亮** | 操作后新增的行（如审计日志新记录、快照新行）：背景 `accent.fill` 10% → 0，800 ms easeOut，仅一次；不滑动、不闪烁 |
| **进程大表规则** | 实时刷新：零行级动画，数值直接更新或走 numericText（§4.6）；筛选 / 搜索变化：整表 `opacity` 1 → 0.86 → 1（140 ms 总时长）或直接替换；排序：表头箭头 180 ms，行直接重排；跳转高亮（从总览 / 网络跳入并选中某进程）：该行背景 `accent.fill` 12% → 0，800 ms，并滚动到可见位置（无动画或 200 ms easeOut） |
| **中断** | 连续切换筛选：`visibleIDs` 作为 `.animation(value:)`，新值立即驱动，行从当前呈现状态续接；不排队 |
| **减少动态效果** | 行进入 / 移除仅 `opacity`（≤ 100 ms）或直接出现 / 消失；无 scale、无 offset、无错峰、无新项高亮（或改为 400 ms 静态底色淡出） |
| **无障碍** | 筛选变化后更新结果计数并通过 `accessibilityValue` / 公告播报「已显示 12 项」；焦点保持在筛选控件；列表变化不抢夺焦点 |

```swift
struct SBLaunchListView: View {
    let items: [LaunchItem]               // 已筛选、已排序
    let highlightID: UUID?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        LazyVStack(spacing: SBSpace.s2) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                SBLaunchItemRow(item: item, highlighted: item.id == highlightID)
                    .transition(.asymmetric(
                        insertion: .opacity
                            .combined(with: .offset(x: 0, y: -4))
                            .combined(with: .scale(scale: 0.98, anchor: .top)),
                        removal: .opacity
                    ))
                    .animation(
                        reduceMotion ? SBMotion.reduceFade
                                     : .easeOut(duration: 0.22).delay(Double(min(index, 7)) * 0.016),
                        value: items.map(\.id)
                    )
            }
        }
        .animation(reduceMotion ? SBMotion.reduceFade : SBMotion.listFilter, value: items.map(\.id))
    }
}
```

> 若行数很多（> 100），去掉逐行 `.animation(... value:)`，仅保留容器级 `listFilter`；否则每行都订阅数组变化会产生 O(n²) 比较开销。筛选逻辑与防抖在 ViewModel 中完成，视图只接收最终数组。

---

### 4.10 分段控件滑块与 Chip 选中

| 项 | 规格 |
| :--- | :--- |
| **分段控件** | 选中滑块（`bg.elevated` + 1 pt 描边 + E1 阴影）用 `matchedGeometryEffect(id: "segment", in: segNS)` 在分段间水平滑动；`SBMotion.snappy`（0.28 s / 0.74）；文字颜色 `text.secondary → text.primary` 140 ms 交叉淡入；滑块过冲 ≤ 1 pt |
| **分段内容** | 下方内容切换：`opacity` 交叉淡入 160 ms + `offset y 4 → 0`；**不做**整页水平滑动；内容区图表按 §4.7 规则（同一页面会话内不重播入场描线） |
| **实现选择** | 若使用原生 `Picker(.segmented)`：保留系统滑块动画，仅通过 `.tint` / 背景定制，不强行套 matchedGeometry；若自绘 `SBSegmentedTabs`（design-system §6.2），按上表实现 |
| **Chip 选中** | 背景 / 描边 / 文字颜色 140 ms 交叉淡入；对勾图标 `scale 0.8 → 1` + `opacity` 用 `SBMotion.bouncy`（0.36 s / 0.64，仅 10 pt 图标，过冲可忽略）；不整颗 Chip 弹跳 |
| **中断** | 连续点击不同分段：滑块从当前位置续接；内容只保留最新目标，旧内容淡出可被覆盖 |
| **减少动态效果** | 滑块无滑动（瞬时定位）；内容 `opacity` 100 ms；Chip 对勾直接出现；无 `bouncy` |
| **无障碍** | 分段暴露为 tabs / radio 语义（`accessibilityAddTraits(.isSelected)`）；切换后播报新选中项；滑块装饰隐藏 |

```swift
struct SBSegmentedTabs<Value: Hashable>: View {
    struct Option: Identifiable {
        let id: Value
        var title: String
        var symbol: String? = nil
    }
    let options: [Option]
    @Binding var selection: Value
    @Namespace private var segNS
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options) { option in
                let isSelected = option.id == selection
                Button {
                    guard !isSelected else { return }
                    withAnimation(SBMotion.resolve(SBMotion.snappy, reduceMotion: reduceMotion)) {
                        selection = option.id
                    }
                } label: {
                    HStack(spacing: SBSpace.s1) {
                        if let symbol = option.symbol {
                            Image(systemName: symbol).font(.system(size: 12, weight: .medium))
                        }
                        Text(option.title).font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                    }
                    .foregroundStyle(isSelected ? SBColor.text.primary : SBColor.text.secondary)
                    .padding(.horizontal, SBSpace.s3)
                    .frame(height: 26)
                    .background {
                        if isSelected {
                            RoundedRectangle(cornerRadius: SBRadius.sm, style: .continuous)
                                .fill(SBColor.bg.elevated)
                                .overlay(RoundedRectangle(cornerRadius: SBRadius.sm, style: .continuous)
                                    .strokeBorder(SBColor.border.hairline, lineWidth: 1))
                                .shadow(color: .black.opacity(0.06), radius: 2, x: 0, y: 1)
                                .matchedGeometryEffect(id: reduceMotion ? "seg-\(option.id)" : "segment", in: segNS)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(option.title)
                .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
            }
        }
        .padding(2)
        .background(SBColor.bg.sunken, in: RoundedRectangle(cornerRadius: SBRadius.md, style: .continuous))
    }
}
```

> `Value` 需为 `Hashable`；回退 id 使用 `option.id`（需唯一）。若使用原生 `Picker(.segmented)`，请勿再叠加自定义 `matchedGeometryEffect`。

---

### 4.11 检查器、Sheet、确认弹窗与提权预确认

| 项 | 规格 |
| :--- | :--- |
| **检查器（`.inspector`）** | 打开 / 关闭使用系统原生侧滑（约 250 ms），不覆盖；内部选中对象变化（如进程表选中另一行）：检查器内容 `opacity` 交叉淡入 160 ms（无滑动、无整栏重建闪烁）；`04 · 启动参数` 等折叠区展开：内容高度系统动画 + 箭头 `rotationEffect` 180 ms |
| **检查器底部动作区** | 无入场动画；按钮按下按 §4.4；危险区不使用脉冲 / 闪烁警示（静态 `status.danger.border` 分割线 + 文案） |
| **Sheet（`.sheet`）** | 使用系统原生弹出动画（滑入 + 遮罩淡入约 200 ms）；内容不做额外整体缩放；内部影响清单逐行**不做**错峰动画；遮罩 `bg.scrim` 由系统或自定义 `opacity 0 → 1` 200 ms |
| **自定义遮罩弹窗**（仅在需要非原生布局时） | 进入：`opacity 0 → 1` + `scale 0.98 → 1`，200 ms `SBMotion.standard`；退出：`opacity → 0` + `scale → 0.99`，160 ms `exit`；遮罩 `opacity 0 → 1` 200 ms / 关闭 160 ms |
| **确认按钮启用** | 勾选「我已了解」后确认按钮由禁用 → 可用：底色 / 透明度 140 ms 交叉淡入 + `scale 0.98 → 1` 用 `SBMotion.press`；**不做**颜色闪烁或抖动 |
| **危险操作** | 确认按钮不使用呼吸 / 闪烁动画；不自动聚焦到破坏性按钮（默认焦点「取消」）；确认后按钮进入加载态（宽度不变） |
| **提权预确认** | 同 Sheet；系统认证弹窗由 macOS 呈现，应用内不添加额外动画；认证返回后 Sheet 关闭 160 ms 淡出 |
| **中断** | 弹窗打开期间底层内容不响应；`Esc` 关闭用 160 ms 淡出，不等待动画结束即释放模态；焦点回到触发控件（无动画） |
| **减少动态效果** | 系统 Sheet 保持原生（系统会自行降级）；自定义弹窗仅 `opacity` 100–120 ms，无 scale；内容全部直接出现 |
| **无障碍** | 模态 `.accessibilityAddTraits(.isModal)`；打开时焦点移入（默认取消 / 第一个输入）；关闭后焦点归还；VoiceOver 焦点不进入被遮罩的底层 |

---

### 4.12 内联横幅、搜索展开、命令面板与原生浮层

#### 4.12.1 内联横幅 InlineBanner

- **进入**：`opacity 0 → 1` + `offset y −8 → 0` + 容器高度展开（布局）；`SBMotion.gentle`（0.42 s / 0.86，无过冲）；下方内容顺次下移，不重叠。
- **退出**：`opacity → 0` 140 ms，随后高度收起（同一 `gentle` 或 240 ms easeOut）。
- **外部变更横幅**：不自动消失、不闪烁、不抖动；出现时 VoiceOver 礼貌播报标题；多条合并更新时文字 160 ms 交叉淡入，不重复展开。
- **减少动态效果**：仅 `opacity` 120 ms；高度变化瞬时（布局直接重排）。

#### 4.12.2 工具栏搜索框展开

- **聚焦**：宽度 220 → 320 pt，`SBMotion.gentle`（0.42 s / 0.86）；描边 / 焦点环即时出现；占位文字淡出 100 ms。
- **失焦**：宽度回到 220 pt（140 ms easeOut），若有内容保留清除按钮。
- **清除按钮**：`xmark.circle.fill` 随内容出现 `opacity` + `scale 0.8 → 1` 140 ms。
- **减少动态效果**：宽度瞬时变化（或直接固定 260 pt 不展开）；仅透明度变化。

#### 4.12.3 命令面板（⌘K）

| 项 | 规格 |
| :--- | :--- |
| **打开** | 遮罩 `opacity 0 → 1` 160 ms；面板 `opacity 0 → 1` + `scale 0.97 → 1`（锚点 center）+ `offset y −8 → 0`，200 ms `SBMotion.standard` |
| **关闭** | `opacity → 0` + `scale → 0.98`，140 ms `exit`；遮罩 140 ms 淡出 |
| **结果更新** | 输入防抖 100 ms；列表内容 120 ms 交叉淡入（不逐行错峰、不滑动）；选中行高亮背景 100 ms 过渡；Signal Rail 2 × 16 pt 可选 matchedGeometry（`snappy`） |
| **键盘导航** | ↑↓ 改变选中行：高亮即时跟随（100 ms 背景过渡），不滚动弹跳；`ScrollViewReader.scrollTo` 用 `easeOut 140 ms` 仅在目标不可见时触发 |
| **执行** | 面板关闭（140 ms）→ 目标页面切换（§4.1）→ 目标行高亮（§4.9）；不等待关闭动画完成再切换状态 |
| **减少动态效果** | 仅 `opacity` 100 ms 淡入 / 淡出；无 scale、无 offset |

#### 4.12.4 Popover / Menu / Tooltip

- 使用系统原生 `.popover`、`Menu`、`.contextMenu`、`.help()` 的动画，不覆写、不自定义入场；主题令牌只控制内容外观（`bg.elevated`、radius 12/16、E3 阴影）。
- `.help()` 系统 tooltip 延迟由系统决定，不另造自定义 tooltip 动效。
- 菜单项 hover 高亮由系统处理；应用内自绘下拉行 hover 用 100 ms 背景过渡。

---

### 4.13 骨架屏、呼吸点、进度与循环状态

| 元素 | 规格 | 减少动态效果 | 暂停条件 |
| :--- | :--- | :--- | :--- |
| **骨架屏微光** | `bg.sunken` 底块上叠加一条 `bg.surface` @ 60% 的高光带，从左到右 1.4 s `linear` 循环；仅首次加载预计 > 150 ms 时显示（实际显示阈值 400 ms，避免闪烁）；同屏骨架块 ≤ 6 个 | 静态 `bg.sunken` 块，无高光移动 | 窗口遮挡 / 最小化 / 低电量模式 → 暂停 |
| **采样呼吸点** | 工具栏采样胶囊内的 `●`：`opacity 1 → 0.45 → 1`，1.6 s `easeInOut` autoreverse 循环；全应用同时仅 1 个（主窗口工具栏）；菜单栏面板打开时最多再加 1 个 | 静态实心点（不呼吸） | 暂停采样、窗口遮挡、低电量模式、仅菜单栏后台时（后台不显示主窗口点） |
| **不确定进度** | 原生 `ProgressView` 或 16 pt 圆弧 `rotationEffect` 0 → 360°，1.0 s `linear` 循环 | 改为静态文字「进行中…」或静态 30% 进度条 | 任务取消 / 完成即移除 |
| **确定性进度** | 进度条宽度更新 200 ms `linear`（节流至每秒最多 5 次）；百分比数字 `numericText`（§4.6） | 宽度瞬时更新，数字不滚动 | 窗口遮挡时可暂停刷新，恢复时跳到最新 |
| **扫描 / 写入按钮加载** | 按钮内 14 pt `ProgressView` 系统旋转；文字改为进行时 | 保留系统指示器或静态文字；不做按钮缩放 | 操作结束即恢复 |
| **状态变化一次性提示** | 例如写入成功后快照列表新行：`opacity + offset −6 → 0` 200 ms；不循环 | 直接出现 | — |

> **禁止的循环**：图标旋转作为装饰、卡片呼吸发光、渐变背景流动、数字持续跳动、侧栏选中项闪烁。

---

### 4.14 滚动、窗口与系统行为

- **滚动**：原生滚动惯性，不拦截、不添加滚动触发动画（无视差、无缩放淡入、无吸顶缩放）；分区标题吸顶由原生 / 简单 `safeAreaInset` 实现，不做背景模糊渐变动画。
- **窗口尺寸变化**：原生布局重排，不做卡片位置补间；栅格列数变化瞬时生效；侧栏折叠使用 `NavigationSplitView` 系统动画，不自定义。
- **窗口失焦 / 遮挡 / 最小化**：暂停所有循环动画（呼吸点、骨架屏微光、旋转指示器）与图表实时补间；恢复前台时直接渲染最新状态（不补播）。
- **低电量模式**：同遮挡处理；采样降频按 PRD 6.2；关闭读数滚动与图表补间。
- **主题 / 字号切换**：应用内切换主题时颜色 200 ms 交叉淡入（可选）；字号切换瞬时生效（不做整窗缩放动画，避免重排抖动）；减少动态效果下均为瞬时。
- **应用启动**：主窗口出现使用系统默认；不制作启动闪屏动画；首帧直接渲染骨架或数据（PRD 冷启动 ≤ 1.2 s）。

---

## 5. 页面级动效编排（Choreography）

> 总原则：**每个页面每个会话只播一次入场编排**（用 `@SceneStorage` / 内存标记 `hasPlayedIntro[module]` 记录）；再次进入仅 §4.1 的 200 ms 淡入。入场总时长 ≤ 900 ms；错峰只作用于首屏可见的少量元素（≤ 5 个）。

### 5.1 总览（Overview）

| 时间 | 元素 | 动效 |
| :--- | :--- | :--- |
| 0 ms | 页面容器 | `opacity 0 → 1` + `offset y 6 → 0`，200 ms `page` |
| 60 ms 起 | 四联 MetricCard | 每张 `opacity + offset y 8 → 0`，200 ms easeOut，错峰 30 ms（最后一张 150 ms 起，350 ms 完成） |
| 140 ms 起 | 卡片内 sparkline | 描线 500 ms `chartDraw`（与卡片入场重叠，不等待） |
| 200 ms | 系统状态卡、快捷动作卡 | `opacity 0 → 1`，180 ms easeOut（不位移） |
| 260 ms | Top 5、最近操作 | `opacity 0 → 1`，180 ms easeOut；Top 5 行不逐行错峰 |
| 实时阶段 | 数值、sparkline | 数值 280 ms `numeric`；sparkline 新点直接追加（无补间，窗口短）；呼吸点 1.6 s 循环 |

- 快捷动作执行：按钮加载态 → 成功 Toast（§4.8）+ 最近操作列表顶部插入新行（`opacity + offset −6 → 0` 200 ms）+ 快照 / 审计计数更新（瞬时）。
- 页面被遮挡再回来：不重播，不补间。

### 5.2 进程（Processes）

| 场景 | 动效 |
| :--- | :--- |
| 首次进入 | 页面淡入 200 ms；表格无逐行入场；筛选条直接呈现 |
| 选中行 → 检查器 | 首次打开用系统 inspector 滑入；切换选中对象：检查器内容 160 ms 交叉淡入；sparkline 首次描线 500 ms，之后只追加 |
| 从总览 / 网络跳转并定位 | 页面切换 200 ms → 目标行 `ScrollViewReader` 滚动（`easeOut 200 ms`，仅不可见时）→ 行背景 `accent.fill` 12% → 0，800 ms |
| 排序 / 筛选 / 搜索 | 表头箭头 180 ms；整表 140 ms 淡入或直接替换；不做逐行动画 |
| 终止 / 挂起 | 行状态徽章交叉淡入 160 ms；成功 Toast 入；无行移除动画（进程仍在列表则更新状态） |
| 采样暂停 / 恢复 | 胶囊图标与文字 140 ms 交叉淡入；呼吸点停止 / 恢复；数值停止 / 恢复滚动 |

### 5.3 启动项（Launch Items）

| 场景 | 动效 |
| :--- | :--- |
| 首次进入 | 列表前 8 行错峰 16 ms（`opacity + offset y −4 + scale 0.98`，220 ms easeOut）；其余直接呈现 |
| 来源分段切换 | 分段滑块 `snappy`；列表 140 ms 交叉淡入（或行进入过渡，按 §4.9） |
| 选中行 → 检查器 | 内容 160 ms 交叉淡入；plist 预览不逐行打字动画 |
| 开关切换 | 系统开关 + 脉冲环 320 ms；行状态徽章 160 ms 交叉淡入；系统级项确认后同上；成功 Toast 带「撤销」 |
| 移入废纸篓 | 确认 Sheet 关闭 160 ms → 行淡出 120 ms（列表重排 `listFilter`）→ Toast「已移入废纸篓 · 可恢复」+ 撤销；撤销后行以 220 ms 进入过渡回到列表 |
| 日志预览展开 | 检查器内高度展开 `gentle`；内容淡入 160 ms |

### 5.4 代理（Proxy）

| 场景 | 动效 |
| :--- | :--- |
| 首次进入 | 页面淡入 200 ms；生效摘要 Chip 直接呈现；无额外编排 |
| 方案切换 | 选中行底 + Signal Rail 140 ms 淡入 / `snappy`；生效摘要 Chip 文字与状态点 160 ms 交叉淡入；快照列表顶部新行 `opacity + offset −6 → 0` 200 ms；Toast 入（带撤销）；审计计数瞬时 |
| 编辑保存 | 保存按钮加载态 → Toast；生效摘要更新 160 ms；快照新行 200 ms |
| 外部变更横幅 | 顶部高度展开 `gentle`（0.42 s / 0.86）+ 内容淡入；不自动消失；覆盖后横幅淡出 140 ms 并收起；差异 Sheet 用原生弹出 |
| 端口预检 | 提示行 `opacity` 160 ms 出现；不阻塞按钮；不闪烁 |
| 快照回滚 | 确认 Sheet 关闭 → 生效摘要 160 ms 交叉淡入 → 快照行状态（已回滚 ✓）160 ms → Toast |

### 5.5 Wi-Fi

| 场景 | 动效 |
| :--- | :--- |
| 首次进入 | 页面淡入 200 ms；RSSI 主读数直接显示最终值（不做从 0 滚动）；信号等级柱 `scaleEffect x 0 → 1`（锚点 leading）480 ms easeOut；趋势 sparkline 描线 500 ms；信道图柱错峰生长（§4.7） |
| 切换频段（2.4 / 5 / 6 GHz） | 分段滑块 `snappy`；旧柱淡出 120 ms → 新柱 360 ms 错峰生长（总延迟 ≤ 160 ms）；Y 轴标签 160 ms 交叉淡入 |
| 重新扫描 | 按钮加载态；列表顶部 2 pt 不确定进度条（或按钮内 spinner）；旧结果保留；新结果到达：列表 140 ms 交叉淡入；Toast「找到 N 个网络」 |
| 连接网络 | 点击 `[连接]` → 按钮加载态 → 成功：当前连接卡内容 160 ms 交叉淡入 + Toast；失败：Toast 错误（持久）+ 密码 Sheet 内字段错误提示 140 ms |
| 定位未授权 | 横幅按 §4.12.1 展开；SSID 占位为静态文本；无闪烁 |
| 实时信号 | 趋势图新点 300 ms 补间（2 s 节奏）；RSSI 数值 280 ms 滚动 |

### 5.6 网络（Network）

| 场景 | 动效 |
| :--- | :--- |
| 首次进入 | 页面淡入；接口卡直接呈现；流量图首次描线 600 ms（若默认标签为接口，则切到流量标签时描线一次） |
| 标签切换 | 分段滑块 `snappy`；内容 160 ms 交叉淡入 + 4 pt 上移；图表在该标签首次可见时描线一次 |
| 实时流量 | 双序列曲线每 2 s 左移补间 300 ms；主读数 280 ms 滚动；悬停十字准线直接跟随 |
| DNS 编辑 | 提权预确认 Sheet → 系统认证 → 成功后 DNS 列表 160 ms 交叉淡入 + Toast；失败 Toast 持久 |
| 诊断执行 | 点击 `[开始]`：按钮变 `[取消]`，结果区出现不确定进度；回包逐条追加（`opacity + offset 4 → 0` 140 ms，不做逐条打字）；完成：统计数字 280 ms 滚动 + 结果摘要淡入 |
| 连接 → 跳转进程 | 页面切换 200 ms → 目标进程行滚动 + 高亮 800 ms |

### 5.7 系统工具（Tools）

| 场景 | 动效 |
| :--- | :--- |
| 分段切换 | 滑块 `snappy`；内容 160 ms 交叉淡入；首次进入磁盘 / 电池 / 传感器时：存储条 480 ms 生长、仪表弧 600 ms `chartDraw`、读数直接呈现（不假滚） |
| 快捷动作执行 | 按钮加载态 → 成功 Toast（带耗时）+ 卡片元信息「上次 14:12 ✓」160 ms 交叉淡入；失败：Toast 持久 + 卡片元信息「✕ 原因」；防休眠启用后卡片描边 `accent.border` 160 ms 过渡、按钮文案切换 |
| 防休眠剩余时间 | 每分钟更新：`numericText` 280 ms；结束前 60 s 胶囊 / 文案变 `status.warning` 160 ms 交叉淡入（不闪烁） |
| 磁盘扫描 | 确定性进度条 200 ms 线性更新 + 已扫描计数 `numericText`；完成：结果区 180 ms 淡入；Treemap 仅 200 ms 淡入 |
| 清理执行 | 勾选变化：汇总条数字 280 ms 滚动、按钮可用态 140 ms 过渡；确认 Sheet → 行逐项移除（120 ms 淡出，不做高度动画）→ Toast 带「撤销」；撤销：行 220 ms 回到列表 |
| 电池 / 传感器 | 首次进入环形仪表 `trim` 600 ms；2h 趋势图描线 600 ms；实时数值 280 ms 滚动；不可用指标直接隐藏（无占位闪烁） |

### 5.8 设置（Settings）

| 场景 | 动效 |
| :--- | :--- |
| 打开 / 关闭 | 系统 `Settings` 窗口原生；无自定义入场 |
| 标签切换 | 左侧 Signal Rail `snappy`；右侧内容 160 ms 交叉淡入（不做水平滑动） |
| 开关 | 原生开关 + 脉冲环（§4.5）；关联项（如菜单栏显示指标下拉启用 / 禁用）140 ms 透明度过渡 |
| 字号 / 主题切换 | 瞬时生效（主题可 200 ms 颜色淡入）；不做整窗缩放 / 重排动画 |
| 危险操作（清除历史 / 重置） | Destructive Ghost → 确认 Sheet（§4.11）→ 成功 Toast |

### 5.9 权限与审计（Access & Audit）

| 场景 | 动效 |
| :--- | :--- |
| 进入 | 页面淡入 200 ms；权限卡直接呈现（状态变化时才过渡） |
| 从系统设置返回 | 权限状态徽章 160 ms 交叉淡入（如「未授权 → 已授权」）；不做庆祝动画 |
| 审计日志新行 | 操作完成后新行在顶部 `opacity + offset −6 → 0` 200 ms + 背景 `accent.fill` 8% → 0 800 ms |
| 回滚 | 行结果徽章 160 ms 更新为「已回滚」；Toast 带耗时 |

---

## 6. 减少动态效果与辅助功能降级

### 6.1 降级总表（`accessibilityReduceMotion == true`）

| 章节 | 默认 | 减少动态效果 |
| :--- | :--- | :--- |
| 4.1 页面切换 | 淡入 + 6 pt 上移，200 ms | 仅 `opacity` 100–120 ms，无位移 |
| 4.2 Signal Rail | matchedGeometry 滑动 + 弹簧 | 无滑动：rail / 选中底直接出现，颜色 100 ms 交叉淡入；滚动定位无动画 |
| 4.3 卡片 hover | scale 1.012 + 上移 2 pt + 阴影 / 光晕，180 ms | 无缩放、无位移；描边 / 阴影 / 光晕 100–120 ms 交叉淡入或直接切换 |
| 4.4 按钮 press | scale 0.97 + 底色，80 ms / 弹簧释放 | 无缩放；底色变化即时或 80 ms |
| 4.5 开关 | 原生开关 + 脉冲环 320 ms + 可选 symbolEffect | 原生开关（系统自行降级）；无脉冲环、无 bounce |
| 4.6 数值滚动 | numericText 280 ms | `.identity`，数值瞬时替换 |
| 4.7 图表 | 描线 600 ms、柱生长、端点弹簧、实时 300 ms 补间 | 直接终态（progress = 1）；柱高瞬时；实时更新瞬时；悬停浮层可 100 ms 淡入 |
| 4.8 Toast | 位移 + 缩放 + 弹簧；堆叠位移 | 仅 `opacity` 100–120 ms；无位移 / 缩放；堆叠瞬时；进度条保留 |
| 4.9 列表筛选 | 行 scale / offset 进入、错峰、弹簧重排、新项高亮 | 仅 `opacity` ≤ 100 ms 或直接出现 / 消失；无错峰；高亮改为静态或无 |
| 4.10 分段 / Chip | 滑块弹簧滑动；对勾 bouncy | 滑块瞬时定位；内容 100 ms 淡入；对勾直接出现 |
| 4.11 检查器 / 弹窗 | 系统滑入 + 内容 160 ms 淡入；自定义弹窗 scale | 系统原生（系统降级）；自定义弹窗仅 opacity 100–120 ms；内容直接出现 |
| 4.12 横幅 / 搜索 / ⌘K | 高度展开、宽度展开、scale 0.97 入场 | 仅 opacity 100–120 ms；宽度 / 高度瞬时变化 |
| 4.13 循环 | 呼吸点、骨架微光、旋转指示器 | 全部静止：静态圆点、静态骨架、静态文字「进行中…」 |
| 5 页面编排 | 错峰入场 + 图表描线 | 全部取消错峰与描线：页面仅淡入 100 ms，数据直接呈现 |
| 4.14 主题切换 | 200 ms 颜色淡入 | 瞬时 |

### 6.2 其他辅助功能偏好

| 偏好 | 环境值 / 通知 | 动效响应 |
| :--- | :--- | :--- |
| 降低透明度 | `@Environment(\.accessibilityReduceTransparency)` | 材质全部换实色（design-system §4.4）；不涉及动效时长，但材质上的阴影 / 高光可减少一层以保证对比度 |
| 增强对比度 | `@Environment(\.colorSchemeContrast)` | 描边加粗；hover 光晕可关闭（避免降低边缘对比度）；描边颜色直接切换不做淡入 |
| 区分而不依赖颜色 | `@Environment(\.accessibilityDifferentiateWithoutColor)` | Chip 选中对勾直接出现（不依赖 bouncy）；图表线型保持 |
| 减弱闪烁 | `NSWorkspace.shared.accessibilityDisplayShouldReduceFlash`（若可用） | 禁止一切闪烁；新项高亮改为静态无动画；Toast / 脉冲环不闪 |
| 低电量模式 | `ProcessInfo.processInfo.isLowPowerModeEnabled` | 暂停循环动画与图表补间；读数不滚动；采样降频 |
| 窗口遮挡 / 最小化 | `NSWindow.occlusionState` / `scenePhase` | 暂停循环动画、图表更新、Toast 进度计时；恢复时直接渲染最新状态 |
| VoiceOver 聚焦 Toast | `@Environment(\.accessibilityVoiceOverEnabled)` + 焦点状态 | 暂停 Toast 自动消失计时，直到焦点离开 |

### 6.3 降级实现约定

- 每个视图只读一次 `@Environment(\.accessibilityReduceMotion)`，在组合处用 `SBMotion.resolve(...)`；子组件若自行做动画，同样必须读取并降级。
- 循环动画用 `SBMotion.resolve(SBMotion.breathe, reduceMotion: reduceMotion, loops: true)` → 减少动态效果时返回 `nil`；不要只把 duration 改成 0（`repeatForever` 仍会占用渲染）。
- 系统偏好变化（用户在系统设置中切换「减少动态效果」）时 SwiftUI 环境值自动更新；依赖 `@State` 的已启动循环需在 `.onChange(of: reduceMotion)` 中停止（把驱动动画的状态置回终态）。

---

## 7. 性能预算与测量

### 7.1 预算

| 指标 | 目标 | 说明 |
| :--- | :--- | :--- |
| 帧率 | 稳定 60 fps；ProMotion 120 fps（PRD 6.2） | 单帧预算 16.7 ms / 8.3 ms |
| 同时进行的非循环动效 | ≤ 3 个 | 页面切换 + 图表描线可并行；不再叠加卡片错峰（或错峰属于同一编排） |
| 带过冲弹簧 | 每个区域同一时刻 ≤ 1 个 | Signal Rail 与 Toast 同时出现属不同区域，允许 |
| 循环动画 | 呼吸点 1 个 + 骨架微光 ≤ 3 块（或 ≤ 6 个骨架块共用 1 个 shimmer） | 仅此两类允许无限循环 |
| 实时数据补间 | 采样 ≤ 2 Hz；图表点数 ≤ 150 | 0.5 s 调试模式关闭补间 |
| `matchedGeometryEffect` | 同时 ≤ 2 组（侧栏 rail / 选中底计 1 组，分段滑块计 1 组） | 不在列表行、表格中使用 |
| 阴影动画 | 仅单张 hover 卡片 | 列表行禁止 `.shadow()` |
| 动画资源 | 0 个视频 / Lottie / GIF | 全部 SwiftUI 代码实现，不增加包体 |

### 7.2 测量与验证方法

1. **Instruments**：Time Profiler + SwiftUI 模板 + Hangs；重点看页面切换、进程表滚动、图表更新、Toast 出现时的帧率与 View Body 调用次数。
2. **`os_signpost`**：为 `motion.page`、`motion.sidebar`、`motion.toast`、`chart.draw`、`chart.liveUpdate` 打点；在 Instruments 的 Points of Interest 轨道核对实际时长与令牌一致（±20 ms）。
3. **帧率**：Core Animation FPS / Instruments Animation Hitches；120 Hz 屏上检查 ProMotion 自适应。
4. **可访问性检查**：系统设置开启「减少动态效果」「降低透明度」「增强对比度」，逐页录屏核对 §6 总表；Xcode Accessibility Inspector 检查标签。
5. **低电量 / 遮挡**：低电量模式下观察循环动画与图表刷新是否停止；最小化 / 被其他窗口完全遮挡 30 s 后查看 CPU 与图表是否仍在更新（应停止）。
6. **动效验收脚本化（可选）**：Debug 构建提供 `SBAnimationDebug` 开关：慢放 0.25×（仅调试）逐帧核对缓动与过冲；发布构建禁用。

### 7.3 常见性能陷阱（实现时禁止）

- 在 `ForEach` 行内使用 `.shadow()`、`.blur()`、`.drawingGroup()` 或 `.mask()` 做 hover / 入场。
- 在列表筛选时为每一行单独挂 `.animation(_:value: 整个数组)`（O(n²) 比较）；用容器级动画 + 轻量 transition。
- 用 `TimelineView(.animation)` 驱动整个图表 / 卡片组（应使用采样定时器 + `withAnimation`）。
- 在 `matchedGeometryEffect` 上套 `List` 复用行。
- 对 `.frame(height:)` / `layout` 做长列表删除动画。
- 把 `repeatForever` 动画留在已消失 / 被遮挡的视图上（必须 `.onDisappear` 停止或依赖环境降级）。
- 在 0.5 s 调试模式下仍启用 numericText / 图表 300 ms 补间 / 行过渡。
- 用 `DispatchQueue.main.asyncAfter` 串联多段动画（不可中断）；改用状态驱动 + `.animation(_:value:)` 或 `PhaseAnimator` / `KeyframeAnimator`。

---

## 8. SwiftUI 实现工具箱

> §4 已给出各动效的完整或核心代码；本节汇总可复用的基础件与模式。所有代码面向 macOS 14 / Swift 5.9，可直接放入 `DesignSystem/SBMotion.swift` 与 `Components/`。
>
> **代码质量说明**：文档内全部 Swift 代码块已用 `swiftc -parse` 逐段语法检查，并以最小桩类型（`SBColor` / `SBFont` / `SBModule: String, CaseIterable, Identifiable` 等）在 `arm64-apple-macos14.0` 目标下 `swiftc -typecheck` 通过；`SBModule` 需为 `enum`（`overview / processes / launch / proxy / wifi / network / tools / access`），暴露 `title / symbol / shortcut / warningCount / groups`。Toast 通知桥接需 `import AppKit`，`@Observable` 需 `import Observation`（或经 SwiftUI 传递导入）。

### 8.1 减少动态效果的组合读取

```swift
struct SBMotionScope {
    let reduceMotion: Bool
    /// 普通过渡：降级为短淡入
    func animation(_ base: Animation) -> Animation { reduceMotion ? SBMotion.reduceFade : base }
    /// 循环动画：降级为 nil
    func loop(_ base: Animation) -> Animation? { reduceMotion ? nil : base }
    /// 无动画场景（焦点环、主题切换等）返回 nil
    func none() -> Animation? { nil }
}
```

```swift
extension View {
    /// 在视图内一次性读取环境并执行带降级的动画
    func sbAnimate<V: Equatable>(_ animation: Animation, reduceMotion: Bool, value: V, _ body: @escaping () -> Void) {
        withAnimation(reduceMotion ? SBMotion.reduceFade : animation) { body() }
    }
}
```

### 8.2 `PhaseAnimator` 脉冲环（可选替代 §4.5 的 Task 复位）

```swift
// macOS 14+：用 PhaseAnimator 驱动一次性脉冲，无需手动复位
struct SBPulseRing: View {
    let trigger: Bool
    var body: some View {
        Capsule(style: .continuous)
            .stroke(SBColor.accent.fill, lineWidth: 3)
            .phaseAnimator([Phase.idle, Phase.pulse], trigger: trigger) { content, phase in
                content
                    .scaleEffect(phase == .pulse ? 1.16 : 1.0)
                    .opacity(phase == .pulse ? 0.0 : 0.45)
            } animation: { phase in
                phase == .pulse ? SBMotion.pulse : nil
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
    enum Phase: CaseIterable { case idle, pulse }
}
```

> `PhaseAnimator` 会在 `trigger` 变化时从当前阶段推进到下一阶段；若系统行为与预期有差异，使用 §4.5 的显式 `Task` 版本（已给出）。两种实现二选一，不要叠加。

### 8.3 卡片与按钮

- 卡片：`SBInteractiveCardModifier`（§4.3）。
- 按钮：`SBPressableButtonStyle`（§4.4）。
- 图标按钮：同一 `SBPressableButtonStyle`，`frame(width: 28, height: 28)`，按下缩放 `0.94`（把 `scale` 参数化）。

### 8.4 读数与图表

- `SBNumericText`（§4.6）、`SBTrafficChart` / `SBSparkline` / `ChannelBar`（§4.7）。

### 8.5 Toast

- `ToastCenter` / `ToastHost` / `SBToastView`（§4.8）。

### 8.6 侧栏与分段

- `SidebarView` / `SidebarRailRow`（§4.2）、`SBSegmentedTabs`（§4.10）。

### 8.7 列表

- `SBLaunchListView`（§4.9）。

### 8.8 页面宿主

- `SBDetailHost`（§4.1）。

### 8.9 调试慢放（仅 Debug）

```swift
#if DEBUG
extension SBMotion {
    /// 仅调试：0.25× 慢放，用于逐帧核对缓动与过冲；Release 构建不编译
    static func debugSlow(_ animation: Animation) -> Animation {
        ProcessInfo.processInfo.environment["SB_SLOW_MOTION"] == "1" ? animation.speed(0.25) : animation
    }
}
#endif
```

> `Animation.speed(_:)` 返回新动画；仅在 Debug 包裹使用，不进入 Release 路径。

---

## 9. 验收清单（动效与性能）

> 功能验证 / 设计评审逐项打勾；建议配合 Debug 慢放与系统「减少动态效果」开关各走一遍。

**页面与导航**
- [ ] 页面切换仅内容区 200 ms 淡入 + 6 pt 上移，侧栏 / 工具栏不动；无水平滑动。
- [ ] 每页入场编排仅首次播放一次；再次进入不重播；返回页面筛选 / 滚动 / 选中状态保留。
- [ ] 侧栏 Signal Rail 用 `matchedGeometryEffect` 滑动，过冲 ≤ 2 pt；快速连按 ⌘1→⌘8 不跳回、不排队；减少动态效果时无滑动。
- [ ] 分段滑块 / 命令面板高亮平滑；无多余 `matchedGeometryEffect` 用于列表行。

**反馈**
- [ ] 可交互卡片 hover：180 ms 内 scale 1.012 / 上移 2 pt / E2 + 极轻琥珀光晕；静态指标卡不抬升；同屏最多 1 张 E2。
- [ ] 按钮按下 0.97 缩放（图标 0.94），释放弹簧过冲 ≤ 0.5%；禁用态不缩放。
- [ ] 开关为原生 `.switch` + 琥珀 tint；值变化有一次性脉冲环 320 ms；无循环；危险开关不染红、先确认。
- [ ] 焦点环出现无动画；键盘操作全程可见。

**数据与图表**
- [ ] 读数更新使用 `numericText` 280 ms；首次加载不从 0 假滚；0.5 s 调试模式 / 减少动态效果下不滚动。
- [ ] 图表首次描线 500–600 ms `chartDraw`；每图表每会话一次；实时追加 300 ms 左移，不重播描线；悬停准线跟手无延迟。
- [ ] 信道柱错峰 20 ms、总延迟 ≤ 160 ms；环形仪表 / 存储条按 §4.7 时长；减少动态效果直接终态。
- [ ] 数值单位、delta 箭头、状态点与颜色变化符合 design-system；无假数据动画。

**反馈消息与列表**
- [ ] Toast 右下入场（+16 pt / scale 0.96 / 弹簧 0.32 s），退出 160 ms；最多 3 条；堆叠位移无过冲；带动作的 hover 暂停计时；错误不自动消失。
- [ ] 列表筛选行进入 220 ms（前 8 行 16 ms 错峰）、移除 120 ms 淡出、无高度塌陷；> 50 行变化用整块 140 ms 淡入；进程大表无逐行动画。
- [ ] 排序箭头 180 ms 旋转；搜索防抖 120 ms 后过渡；新项高亮 800 ms 一次性。
- [ ] 内联横幅展开 `gentle` 0.42 s；搜索框 220 → 320 pt；⌘K 面板 200 ms 入场 / 140 ms 退出。
- [ ] 弹窗使用原生 Sheet 优先；自定义弹窗 scale 0.98 → 1；确认按钮启用无闪烁；破坏性按钮无呼吸。

**循环与性能**
- [ ] 全应用同时仅 1 个采样呼吸点（1.6 s）；骨架微光 1.4 s 且 ≤ 3 块；无其他装饰循环。
- [ ] 窗口遮挡 / 最小化 / 低电量：循环动画与图表更新停止；恢复后直接渲染最新状态。
- [ ] Instruments 核对：页面切换、进程表滚动（> 200 行）、图表实时更新、Toast 出现时无掉帧（60 fps / 120 fps 达标）。
- [ ] `os_signpost` 实测时长与令牌偏差 ≤ ±20 ms。
- [ ] 无逐行 `.shadow()` / `.blur()` / `.drawingGroup()`；无 `repeatForever` 泄漏到消失视图。

**减少动态效果 / 辅助功能**
- [ ] 开启「减少动态效果」：无弹簧、无位移、无缩放、无数字滚动、无图表描线、无循环；仅保留 ≤ 120 ms 淡入；§6.1 逐项核对通过。
- [ ] 开启「降低透明度」：无材质残留（design-system §4.4）；动效仍正常。
- [ ] 开启「增强对比度」：描边加粗、光晕关闭或减弱；文字对比度不下降。
- [ ] VoiceOver：Toast 插入即播报（错误 assertive、其余 polite）；聚焦 Toast 时暂停消失；页面切换后焦点到新页面标题。
- [ ] 系统偏好运行中切换：已启动循环立即停止 / 恢复，无需重启应用。

---

## 10. 交付说明与待确认项

| 事项 | 对接方 | 说明 |
| :--- | :--- | :--- |
| 动效令牌文件 `SBMotion.swift` | 开发 / 架构师 | 与 `DesignTokens.swift` 同目录；用到的 `SBColor.accent.glow(for:)` / `.border` / `.selection(for:)` 已在 design-system §2.8 给出 |
| `matchedGeometryEffect` 与侧栏实现 | 开发 | 侧栏必须自绘行（非 `List`）；命名空间在 `SidebarView` 持有并向下传递 |
| 图表实现选型 | 开发 | Sparkline 用 `Shape + trim`；实时折线用 Swift Charts + mask；信道图用 `Canvas` 或 `Chart` 矩形标记；矩形树图 P1 可仅淡入 |
| 采样频率与补间开关 | 架构师 / 开发 | 数据层需暴露当前采样间隔与「调试模式」状态；显示层据此关闭 numericText / 图表补间 |
| 窗口遮挡 / 低电量监听 | 架构师 | 提供全局 `AppActivityMonitor`（occlusion、lowPower、scenePhase），驱动循环与图表暂停 |
| 动效验收 | 功能验证 | 按 §9 清单 + Debug 慢放（§8.9）逐项核对；记录到验证报告并关联 PRD AC-10（性能）/ AC-12（可访问性） |

---

**UI Designer** · SysBox 动效规范 v1.0 · 2026-12-19 · 状态：可直接落地（Ready for developer handoff）
