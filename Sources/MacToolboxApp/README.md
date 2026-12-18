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
| `Shell/RootView.swift` | `NavigationSplitView` 壳层 + 自定义侧栏 + 工具栏 + 保活页宿（访问过的页面保留筛选/选中状态）+ Toast / 命令面板覆盖层 + store.toast → SBToast 桥接 |
| `Shell/SidebarView.swift` | 品牌 Pulse Mark、分组刻度、Signal Rail `matchedGeometryEffect`（减少动态效果时按行独立 id 退化为淡入）、采样状态胶囊（唯一呼吸点） |
| `Shell/CommandPalette.swift` | ⌘K 命令面板：模块 / 白名单动作 / 代理方案 / 端口 / 进程；↑↓ 选择、↵ 执行、esc 关闭；管理类与写类动作只跳转不直接执行 |
| `Shell/MenuBarPanel.swift` | 菜单栏 320 pt 面板：四格读数 + 快捷动作 |
| `Features/Overview` | 总览：四联指标卡（CPU / 内存 / 磁盘存储条 / 网络双读数）+ 系统状态 + 快捷动作 + Top 5 + 最近审计 |
| `Features/Processes` | 进程：搜索（防抖由 store 过滤）/ 排序 / 筛选 Chips / 虚拟化列表 / 检查器（身份、近 60 秒、端口、可执行路径）/ 受保护禁终止 / SIGTERM 与 SIGKILL 二次确认 / 每进程网速不可用显示「—」并在状态条说明原因 |
| `Features/LaunchItems` | 启动项：SysBox 自身登录项（SMAppService）+ 六类来源分段 + 筛选 + 行内开关（仅 `~/Library/LaunchAgents` 可写；系统级与 SIP 只读）+ 检查器（状态、关键字段、签名核验、plist 备份导出、日志末尾 200 行、移入废纸篓确认） |
| `Features/Proxy` | 代理：生效摘要 Chips、命名方案列表与切换、编辑表单（Host/端口/PAC/Bypass/应用服务）、端口非阻塞 TCP 预检（300 ms）、快照与回滚、外部变更横幅（差异 / 覆盖 / 仅查看） |
| `Features/WiFi` | Wi-Fi：定位未授权横幅与脱敏占位、当前连接、信号质量（RSSI/Noise/SNR/Tx Rate + 趋势）、信道拥塞图（2.4/5/6 GHz）、附近网络扫描（仅手动）与加入密码 Sheet、断开/电源确认 |
| `Features/Network` | 网络六个子页：接口 / 流量（双序列折线 + 悬停读数）/ DNS（系统服务器 + 分域解析器 + 编辑 / 恢复 DHCP 预确认）/ 路由 / 连接（端口跳转进程）/ 诊断（连通性、公网 IP 手动查询、Ping、DNS 查询） |
| `Features/Tools` | 系统工具：12 项白名单快捷动作卡（管理员动作走预确认，防休眠状态/到期时间）、磁盘（存储拆分 + 只读大文件扫描 + 常见清理位置只读提示）、电池（健康度环形 + 只读指标）、传感器（核心层未接入，诚实降级说明，不显示假读数） |
| `Features/Access` | 权限与审计：定位 / 完全磁盘访问 / 管理员助手过渡态 / 当前账户权限模型四张卡 + 审计日志过滤、搜索、导出预览、清除确认 |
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
8. **系统级/SIP 启动项只读**：仅 `scope == .userAgent` 提供开关/删除；其余显示只读锁并说明过渡态边界。
9. **循环动效**：全应用仅工具栏/侧栏采样胶囊 1 个呼吸点（`PhaseAnimator` 单程 easeInOut 自动往返；未套 `repeatForever`）；骨架屏微光仅加载时存在。

## 与核心层 API 的边界（已知限制，来自 docs/architecture-technical.md §13）

- 传感器（SoC/GPU/SSD/电池温度、风扇、整机功耗）核心层未实现 IOHID/SMC 读取 → 传感器页诚实显示「读数当前不可用」+ 可用性说明，仅列出可读的本机基本信息。
- 大文件扫描在 UI 层以只读 `FileManager` 枚举实现（后台 detached、可取消、跳过不可读项）；不执行删除/移入废纸篓；清理建议以只读位置提示呈现。
- 代理凭据（Keychain）未在核心模型提供字段 → 界面不显示密码输入，导出为无凭据 JSON，并在界面说明。
- 历史趋势 SQLite / 2 小时电池曲线未在核心层提供 → 仅展示实时读数与内存吞吐历史（120 点）。
- 管理员助手（特权 Helper）为过渡态 → L2 动作经核心层的系统授权对话框执行；系统级启动项只读。

## 构建

```bash
swift build                              # 调试构建（MacToolboxCore + MacToolboxApp）
bash scripts/build_app.sh                # release 构建并组装 build/MacToolbox.app（含 AppIcon/PrivacyInfo/签名）
open build/MacToolbox.app
```
