# MacToolboxApp（SysBox）— SwiftUI 前端实现说明

本目录是 SysBox（系统匣）macOS 14+ 原生 SwiftUI 应用的全部源码，只依赖系统框架与同仓库的 `MacToolboxCore`（无第三方依赖）。
业务状态全部来自 `@MainActor ToolboxStore.shared`；本层只持有 UI 状态（导航、命令面板、跨页跳转上下文、Toast 中心）。

## 目录结构

| 路径 | 内容 |
|---|---|
| `DesignSystem/DesignTokens.swift` | `SBColor`（浅/深成对动态色）、`SBFont`、`SBSpace`、`SBRadius`、`SBShadow`、`SBReadout`、`SBKVRow` 文案格式 `SBFormat` |
| `DesignSystem/SBMotion.swift` | `SBMotion` 时长/曲线/弹簧令牌与 `resolve`（减少动态效果统一降级为 ≤120 ms 淡入） |
| `DesignSystem/SBEnvironment.swift` | `sbWindowActive` 环境值（窗口不可见时停用循环动效） |
| `Components/` | `SBButton` / `SBIconButton` / `SBLinkButton`（press 0.97 仅用于独立按钮）；`SBCard` / `SBWell` / `sbInteractiveCard` / `sbStaticCardHover`；`SBSegmentedTabs` / `SBChip` / `SBStatusBadge` / `SBToggle`（原生开关 + 一次性脉冲环，不乐观翻转）/ `SBCheckbox` / `SBTextField` / `SBSecureField` / `SBSearchField`；`SBInlineBanner` / `SBEmptyState` / `SBSkeletonBlock`；`SBToastCenter` / `SBToastHost`；`SBConfirmSheet`（影响清单 + 提权预确认）/ `SBTextPreviewSheet`；`SBNumericText` |
| `Components/Charts/SBCharts.swift` | `SBSparkline`、`SBLineChartView`（首次可视一次性描线 600 ms，实时追加不再重播；悬停准线跟手）、`SBGaugeRing`、`SBStorageBar`、`SBChannelChart` |
| `Shell/SysBoxApp.swift` | `@main` 入口：主窗口（`WindowGroup(id:"main")`）、独立 `Settings` 场景、`MenuBarExtra`（绑定 `AppModel.menuBarEnabled`）、全局快捷键 `⌘1…⌘8` `⌘K` `⌘F` `⌘R` |
| `Shell/RootView.swift` | `NavigationSplitView` 壳层 + 自定义侧栏 + 工具栏 + **仅当前页页宿**（切换页面会重置该页局部筛选；进程搜索/排序等在 `ToolboxStore` 中保留）+ Toast / 命令面板覆盖层 + store.toast → SBToast 桥接 + 低频镜像（不订阅整个 store） |
| `Shell/WindowActivityMonitor.swift` | `NSWindow.occlusionState` / 最小化 / App 隐藏 / 屏幕休眠 → 调用核心层 `pauseSampling()` / `resumeSampling()`；可见时立即恢复，遮挡防抖 1 s |
| `Shell/SidebarView.swift` | 品牌 Pulse Mark、分组刻度、Signal Rail `matchedGeometryEffect`（减少动态效果时按行独立 id 退化为淡入）、采样状态胶囊（唯一呼吸点） |
| `Shell/CommandPalette.swift` | ⌘K 命令面板：模块 / 白名单动作 / 代理方案 / 端口 / 进程；↑↓ 选择、↵ 执行、esc 关闭；管理类与写类动作只跳转不直接执行 |
| `Shell/MenuBarPanel.swift` | 菜单栏 320 pt 面板：四格读数 + 快捷动作 |
| `Features/Overview` | 总览：`OverviewModel` 以 100 ms 去抖把一轮采样合并为 1 次快照更新（页面不直接订阅 ToolboxStore）+ 四联指标卡（静态等宽读数 + Canvas sparkline）+ 系统状态 + 快捷动作 + Top 5 + 最近审计 |
| `Features/Processes` | 进程：搜索（防抖由 store 过滤）/ 排序 / 筛选 Chips / 虚拟化列表 / 检查器（身份、近 60 秒、端口、可执行路径）/ 受保护禁终止 / SIGTERM 与 SIGKILL 二次确认 / 每进程网速不可用显示「—」并在状态条说明原因 |
| `Features/LaunchItems` | 启动项：SysBox 自身登录项（SMAppService）+ 六类来源分段 + 筛选 + 行内开关（仅 `~/Library/LaunchAgents` 可写；系统级与 SIP 只读）+ 检查器（状态、关键字段、签名核验、plist 备份导出、日志末尾 200 行、移入废纸篓确认） |
| `Features/Proxy` | 代理：生效摘要 Chips、命名方案列表与切换、编辑表单（Host/端口/PAC/Bypass/应用服务）、端口非阻塞 TCP 预检（300 ms）、快照与回滚、外部变更横幅（差异 / 覆盖 / 仅查看） |
| `Features/WiFi` | Wi-Fi：定位未授权横幅与脱敏占位、当前连接、信号质量（RSSI/Noise/SNR/Tx Rate + 趋势）、信道拥塞图（2.4/5/6 GHz）、附近网络扫描（仅手动）与加入密码 Sheet、断开/电源确认 |
| `Features/Network` | 网络六个子页：接口 / 流量（双序列折线 + 悬停读数）/ DNS（系统服务器 + 分域解析器 + 编辑 / 恢复 DHCP 预确认）/ 路由 / 连接（端口跳转进程）/ 诊断（连通性、公网 IP 手动查询、Ping、DNS 查询） |
| `Features/Tools` | 系统工具：12 项白名单快捷动作卡（管理员动作走预确认，防休眠状态/到期时间）、磁盘（存储拆分 + 只读大文件扫描 + 常见清理位置只读提示）、电池（健康度环形 + 只读指标）、传感器（核心层未接入，诚实降级说明，不显示假读数） |
| `Features/Access` | 权限与审计：定位 / 完全磁盘访问 / 系统权限与授权模式（对话框授权模式）/ 当前账户权限模型四张卡 + 审计日志过滤、搜索、导出预览、清除确认 |
| `Features/Settings` | 设置窗口：通用 / 外观 / 菜单栏 / 采样与性能 / 权限 / 通知 / 数据与隐私 / 关于；偏好写 `SettingsStore`（UserDefaults） |
| `Features/Shared/FeatureComponents.swift` | `SBPageScroll`、`SBKVRow`、`SBSubHeading`、预览载荷、日志末尾读取、`SBRowHoverButtonStyle` 等 |

## 与 Gemini 评审结论的对应（docs/2026-12-19-sysbox-gemini-design-tech-review.md）

1. **深浅色独立标定**：全部颜色来自 `SBColor` 的动态成对令牌（本文件是唯一 hex 来源）。
2. **数据卡不缩放**：`SBMetricCard` / `sbStaticCardHover` 仅描边加深；`sbInteractiveCard` 仅描边 + 底色 + 光晕（无 scale/offset）。press 0.97 / 0.94 仅用于 `SBButtonStyle` 包裹的独立按钮。
3. **numericText 克制**：仅总览四联核心读数（`SBNumericText`）使用 `.contentTransition(.numericText)`；0.5 s 调试间隔或减少动态效果时退化为 `.identity`。其余读数使用 `.monospacedDigit()`。
4. **图表**：`SBLineChartView` 只在首次可见时一次性 600 ms 描线；实时追加直接重绘（不做 300 ms 补间、不重播描线）；悬停准线直接跟随指针。
5. **减少动态效果**：`SBMotion.resolve`/`SBMotionScope` 统一降级；页面切换仅 opacity；Signal Rail 使用逐行 id 去除滑动；Toast / 弹窗 / 图表 / 骨架 / 呼吸点 / 数字滚动全部降级或静态。
6. **写操作不乐观翻转**：开关通过 `Binding(get:set:)` 只上报目标值，界面值始终来自 `ToolboxStore` 回读结果；确认 Sheet 的 `onConfirm` 在核心层返回失败时保留 Sheet 并显示错误文案，不显示成功。
7. **Wi-Fi 脱敏 / 进程网速 nil**：`current.ssid == nil` 且未授权定位 → 显示「已隐藏（需定位权限）」+ 定位横幅，不渲染为空列表冒充无信号；每进程网速不可用 → 列显示「—」，状态条显示核心层给出的 unavailable 原因，不以 0 填充。
8. **系统级/SIP 启动项只读**：仅 `scope == .userAgent` 提供开关/删除；其余显示只读锁并说明「系统授权对话框模式」边界。
9. **循环动效**：工具栏/侧栏采样胶囊使用**静态实心圆**（已移除呼吸动画——QA D-01 证明工具栏内连续动画会引发布局风暴）；骨架屏微光仅加载时存在。
10. **数字滚动**：总览四联读数已改为静态等宽读数。A/B 实测 `SBNumericText` 的 280 ms numericText 动画使总览前台 CPU 从 ~2.5% 升至 ~19%（同一进程/采样条件），为满足 AC-10，总览暂不启用数字滚动；`SBNumericText` 组件保留供低风险场景或后续性能更好时启用。
11. **页面状态**：为消除隐藏页布局风暴，只挂载当前页；切换页面会重置该页局部 UI 状态（搜索词、检查器选中、筛选 Chips）。进程页搜索/排序/用户与架构筛选保存在核心 `ToolboxStore`，跨页保留。

## 与核心层 API 的边界（已知限制，来自 docs/architecture-technical.md §13）

- 传感器（SoC/GPU/SSD/电池温度、风扇、整机功耗）核心层未实现 IOHID/SMC 读取 → 传感器页诚实显示「读数当前不可用」+ 可用性说明，仅列出可读的本机基本信息。
- 大文件扫描在 UI 层以只读 `FileManager` 枚举实现（后台 detached、可取消、跳过不可读项）；不执行删除/移入废纸篓；清理建议以只读位置提示呈现。
- 代理凭据（Keychain）未在核心模型提供字段 → 界面不显示密码输入，导出为无凭据 JSON，并在界面说明。
- 历史趋势 SQLite / 2 小时电池曲线未在核心层提供 → 仅展示实时读数与内存吞吐历史（120 点）；应用组聚合（PR-05）与诊断报告导出（QT-02）为后续版本，已在进程页 / 诊断页显式标注。
- **系统权限与授权模式 = 系统授权对话框模式 · 未部署持久化 Helper**（既定架构，不是待安装项）：当前构建为 SwiftPM + ad-hoc 本地签名，无稳定 Team ID / Developer ID 与公证，常驻 Helper 无法建立 `setCodeSigningRequirement` 信任锚点（每次重编 CDHash 变化会导致后台项审批失效），因此 L2 动作统一经核心层的 macOS 系统授权对话框执行（每次认证、不缓存凭据），系统级启动项只读；取得 Developer ID 并公证后再升级为常驻 Helper，当前不提供安装入口。

## 性能（t9 / QA D-01 修复记录）

实测环境：Mac14,6 / Apple M2 Max / 12 核 / 96 GB / macOS 26.5.2 / Release 包 / 屏幕解锁、窗口前台、无交互稳态。CPU 用 `ps` 累计 CPU 时间差分（`ps -o time=`，45 s 窗口）计算，随后用 `top`/`sample` 复核。

| 场景 | QA 修复前（t7） | t9 后 | 目标 |
|---|---:|---:|---:|
| 总览前台（2 s 采样） | 29–44% | **≈2.7%（2.4–3.0%）** | 0.8–2.5%（接近，略高 0.2–0.4pp） |
| 进程页前台（2 s 采样） | 29–44% | **≈5.0%（5.0–5.3%）** | 3–8% |
| 窗口遮挡 / App 隐藏 | 偏高（无降频） | **0.00%** | ≤0.5% |
| Physical Footprint（总览 / 进程页） | 328 MB | **56–83 MB / 100–127 MB** | ≤180 MB |

结构性改动：
1. `RootView` 不再 `@EnvironmentObject ToolboxStore`；工具栏/侧栏/主题只读低频镜像（权限、设置、演示模式、启动项计数），避免 30+ `@Published` 任意变化驱动整窗重算。
2. 页面宿由 `ForEach(visited)+opacity(0)` 改为**只渲染当前页**；隐藏页不再参与 body 求值/布局。
3. `WindowActivityMonitor` 监听 `NSWindow.occlusionState`、最小化、App 隐藏、屏幕休眠 → 核心层 `pauseSampling()`；恢复可见零延迟 `resumeSampling()`（`scenePhase` 在 macOS 不可靠）。
4. 进程页 `onAppear` 调 `store.setProcessListPublishingEnabled(true)` 并立即 `refreshProcesses()`；离开时关掉全量发布。总览/菜单栏改读 `store.processSummary`（总数/CPU 合计/内存/Top5），不再推动 1000+ 行数组。
5. `OverviewModel` 合并一轮采样内的多次发布（100 ms debounce + 20 ms 合并）为一次 snapshot；四联读数改静态 `SBReadout`；CPU/MEM/NET sparkline 与存储条改为 `Canvas` 绘制，去掉卡片内 `GeometryReader`。
6. 进程表缓存过滤/排序结果（仅在数据或筛选变化时排序一次）；CPU mini 条形去除逐行 `GeometryReader`；检查器曲线只记录当前选中 PID；架构/用户 tooltip、检查器打开时隐藏次要列。
7. 启动补采：`OverviewModel` 在 0.8/2.0/4.0 s 各补读一次，修复 `refreshAll` 的磁盘/电池/系统信息发布落在去抖窗口内导致的初始空卷问题。

限制：前台无交互稳态以外（快速滚动、窗口 resize、搜索输入、ProMotion 动画）CPU 会瞬时升高，不作为门禁；首次进入进程页会触发一次 nettop 双采样（约 1–2 s 的额外 CPU）。页面切换会重置局部 UI 状态（筛选/选中），如需保留请后续迁移到 AppModel。

## 构建

```bash
swift build                              # 调试构建（MacToolboxCore + MacToolboxApp）
bash scripts/build_app.sh                # release 构建并组装 build/MacToolbox.app（含 AppIcon/PrivacyInfo/签名）
open build/MacToolbox.app
```
