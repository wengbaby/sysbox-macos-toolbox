# SysBox · 系统匣

> **看清系统，再动手。**  
> 一款 macOS 14+ 原生 SwiftUI 系统工具箱：把开机启动项、进程、系统代理、Wi-Fi、网络与常用系统动作收进一个界面。
>
> GitHub：https://github.com/wengbaby/sysbox-macos-toolbox

![总览](docs/screenshots/overview.png)

## 功能

| 模块 | 能做什么 |
|---|---|
| **总览** | CPU / 内存 / 磁盘 / 网络四联读数、系统状态、快捷动作、Top 5 进程、最近审计 |
| **进程** | 1,000+ 进程实时列表 + 50 条/页分页；**默认按应用 A→Z**，应用列可点击切换升降序；**点击行不滚动列表**；按 CPU / 内存 / PID / 用户 / 架构排序；搜索与筛选；单核 / 整机 CPU 口径；arm64 / x86_64(Rosetta 2) 架构列；**应用列**（App 名优先）；右侧 overlay 详情；SIGTERM / SIGKILL / 挂起恢复；系统关键进程硬保护 |
| **磁盘清理** | 4 类用户空间白名单（安装包 / Xcode DerivedData / 用户缓存 / 废纸篓统计）；扫描超时/FDA 未授权/体积未测显式披露；勾选后逐项移入废纸篓 + 二次确认 + 审计；不接特权 Helper |
| **启动项** | 六类来源：用户/全局 LaunchAgents、全局/系统 LaunchDaemons、系统 Agents；**友好名 + Label 副标题**；运行状态、孤儿项、系统锁定项；**批量勾选删除、一键删除全部失效**（系统项一次管理员授权）；紧凑表格 + overlay 详情；plist 预览、签名核验、日志末尾；SysBox 自身登录项管理 |
| **系统代理** | 读取 HTTP / HTTPS / SOCKS / PAC / Bypass 与多网络服务；命名方案一键切换；修改前快照与回滚；外部代理变更感知；端口预检 |
| **网络** | 接口 12/24/全部 分页、显示全部接口只切内存过滤；流量图 hover 浮层不拦截命中、边缘自动翻转；DNS/路由/连接/诊断 |
| **Wi-Fi** | 当前 SSID/BSSID（需定位授权，未授权时如实脱敏）、RSSI/Noise/SNR、信道/频宽/速率、信号趋势、2.4/5/6 GHz 信道拥塞图、手动扫描与加入 |
| **网络** | 接口 / IP / MAC / MTU / IPv6、实时上下行与历史曲线、DNS 分域解析与修改、路由表、监听端口关联进程、Ping / DNS 查询 / 公网 IP / 连通性诊断 |
| **系统工具** | 12 项白名单快捷动作（刷新 DNS、重启 Finder/Dock、显示隐藏文件、防休眠等）、磁盘容量与可清除空间、只读大文件扫描、电池健康/循环/功率、**真实 CPU/GPU/电池温度与风扇 RPM**（不可用显示原因，不填 0） |
| **权限与审计** | 定位 / 完全磁盘访问 / 系统授权模式状态中心（ad-hoc 原因、5 项自检、能力矩阵，默认折叠）；**权限/审计拆子页**；审计 10/20/50 分页、AppKit 表、点击行表下详情、导出/清除 |
| **设置 / 菜单栏** | 深浅色、采样间隔、登录启动、菜单栏常驻、通知、数据与隐私；菜单栏 320pt 快捷面板；⌘1–8 / ⌘K / ⌘F / ⌘R；**自定义平顶栏，无 Liquid Glass 胶囊/随机横线**；**侧栏收起为 64pt 纯图标 rail** |

![传感器](docs/screenshots/sensors.png)

## 设计

- **精密仪表台 The Instrument Bench**：暖纸白 / 阳极氧化石墨、校准琥珀、磷光青、等宽读数、通道编号。
- **交互**：侧栏 Signal Rail `matchedGeometry`、页面切换、按钮 press 弹簧、卡片光学 hover、Toast 弹簧堆叠、⌘K 命令面板、图表一次性描线、减少动态效果全量降级。
- **真实优先**：权限不足、Wi-Fi 权限限制、每进程网速不可用、传感器缺失均明确说明；写操作以核心层回读为准，不乐观翻转。

![启动项](docs/screenshots/launch-items.png)

## 安装

从 `dist/SysBox-1.0.1.dmg` 打开，把 **SysBox** 拖入「应用程序」。当前构建为本地 ad-hoc 签名；若 Gatekeeper 拦截，右键选择「打开」，或在终端执行：

```bash
xattr -dr com.apple.quarantine /Applications/SysBox.app
open /Applications/SysBox.app
```

> 正式分发需 Developer ID 签名 + 公证；当前是本地可运行构建。

## 从源码构建

要求：macOS 14+、Xcode 15+ / Swift 6 工具链。

```bash
git clone https://github.com/wengbaby/sysbox-macos-toolbox.git
cd sysbox-macos-toolbox
swift build
swift test
bash scripts/build_app.sh       # 生成 build/MacToolbox.app
open build/MacToolbox.app
```

打包 DMG：

```bash
bash scripts/build_dmg.sh       # 生成 dist/SysBox-1.0.1.dmg
```

## 权限说明

- **定位**：macOS 14+ 读取 Wi-Fi SSID/BSSID 需要定位授权；拒绝后仍可读取 RSSI、信道、速率，界面会明确提示。
- **管理员授权**：修改系统代理/DNS、刷新 DNS 缓存、结束他用户进程等操作会弹出系统授权对话框；不缓存密码、不静默提权。
- **完全磁盘访问**：可选；授权后可读取更多受保护目录，未授权时明确跳过而不是报错。
- **本地优先**：无账号、无遥测、无云同步；公网 IP / Ping / DNS 查询只在用户主动点击时发起。

## 性能

Release / Apple M2 Max / macOS 26.5.2 / 前台无交互：

| 场景 | 实测 |
|---|---:|
| 总览前台 CPU（2s 采样） | **mean 2.57%**（≤3%） |
| 进程页前台 CPU | **mean 4.26%**（≤5%） |
| 窗口遮挡 / 隐藏 | **mean 0.000%** |
| Physical Footprint | **84–121 MB**（总览/进程/审计，目标 ≤123MB） |
| 冷启动首帧 | **0.36 s**（中位） |
| CPU 准确性（10 点） | 对 top 均值误差 **2.63pp** |
| 内存准确性（10s 对齐） | 对 vm_stat 误差 **0.05%** |
| 翻页时延（signpost） | 进程/启动项 P95 **1.0ms** |
| 后台 commit 硬门禁（默认配置） | 进程 **9.6ms** / 启动项 **9.3ms** / 网络 **6.66ms** / 审计 **5.6–6.28ms**（10 行无滚动）；稳态 0 次≥100ms |
| 前台 120Hz | **未验证**：后台 active=false、遮挡 8–28%、60Hz 提交 cadence；切页 P50 159ms 仍为 P1 |

详细数据与复跑方法见 [docs/qa-v07-report.md](docs/qa-v07-report.md)。

## 已知限制（v1.0.1）

- 代理认证凭据（Keychain）未实现；当前版本不保存代理密码。
- 启动项批量删除对 `/Library` 项会弹一次管理员授权；`/System/Library`、`com.apple.*`、SIP 保护项只读并披露跳过数量。
- 历史趋势未落 SQLite 7 天归档；仅内存 120 点吞吐历史。
- 传感器已接入 IOHID/SMC（本机 M2 Max 实测 CPU/GPU/电池温度 + 2 风扇 RPM）；其他机型不可用时显示原因，不填 0。
- 应用组聚合（PR-05）、诊断报告导出（QT-02）、大文件删除/撤销为后续版本。
- 系统级启动项与 SIP 保护项只读；特权 Helper 为系统授权对话框过渡态，尚未 NSXPC 化。
- 页面切换只挂当前页以控制 CPU；进程/启动项/Wi-Fi/工具主要筛选状态保留，滚动位置与代理编辑草稿会重置。
- 进程/启动项显示 18×18 应用图标（无 .app 的 daemon 用 SF Symbol 回退；少数 daemon 显示通用图标）。
- 抽屉固定 344pt；960 最小窗下启动项 6 个来源分段会压缩省略；`/System`、SIP 项仍只读。
- **前台 120Hz 未验证**：后台 commit 默认配置已过；前台 key window/ProMotion 仍待实测，切页 P50 159ms 为 P1。
- 审计默认 10 行/页（无滚动负载），50 行/页滚动未测；网络「全部接口」重配置未复测。
- 深色模式、滚动后页头 hairline、快捷键本体在后台取证受限，已用代码/等价 AXPress 证据标注，未伪造截图。
- footprint 84–121MB，已达 ≤123MB 目标。
- 管理员助手未部署持久化 Helper（ad-hoc 签名限制），系统级操作仍走系统授权对话框。

## 文档

| 文档 | 内容 |
|---|---|
| [v1.0.1 发布说明](docs/release-notes-v101.md) | 进程图标/选中高亮/再点检查器 + 总览/DNS/电池等高等宽 |
| [PRD](docs/2026-12-19-macos-toolbox-prd.md) | Gemini 产出的完整产品需求 |
| [业务架构](docs/architecture-business.md) | 边界、功能域、权限模型、降级矩阵 |
| [技术架构](docs/architecture-technical.md) | Swift 分层、并发、安全、API、测试策略 |
| [设计系统](docs/design-system.md) / [动效规范](docs/motion-spec.md) | 视觉令牌、组件、动效时长/曲线 |
| [v1.0.1 发布说明](docs/release-notes-v100.md) / [QA 终评](docs/qa-v100-report-final.md) | 6 层网络体检、L1–L4 修复、390 测试、4 条例外 |
| [v0.8.1 质量加固](docs/release-notes-v081.md) / [QA 报告](docs/qa-v081-report.md) | AU-01~10 修复、222 测试、QA/设计复核 |
| [QA 报告](docs/qa-report.md) / [v0.7 最终回归](docs/qa-v07-report.md) | 首轮缺陷、修复后 Release Gate 与 v0.7 最终回归 |
| [v0.7 设计复核](docs/design-review-v07.md) / [验收矩阵](docs/2026-12-19-sysbox-v07-acceptance.md) | 顶栏统一/响应式/四卡/Wi-Fi/rail/应用列/分页走查 |
| [功能细化增量 PRD](docs/2026-12-19-sysbox-feature-refinement.md) | 产品经理与 Gemini 四轮打磨的 45 条缺口、14 条可落地增量 |
| [Gemini 视觉评审 1](docs/2026-12-19-sysbox-gemini-visual-review.md) / [2](docs/2026-12-19-sysbox-gemini-visual-review-2.md) | 10 屏 + 设置/浮层/深色逐屏 UI/UX 评审 |
| [Ponytail 全仓审计](docs/2026-12-19-sysbox-ponytail-audit.md) | Gemini 按 Ponytail 口径的全仓安全/正确性/性能审计 |
| [设计验收](docs/design-review.md) / [复核](docs/design-review-rerun.md) | UI 走查与 P1 关闭 |
| [Gemini 评审](docs/2026-12-19-sysbox-gemini-design-tech-review.md) / [性能诊断](docs/2026-12-19-sysbox-gemini-performance-review.md) | 外部专家评审与优化方案 |

## 团队与工具链

Workbuddy 专家团队：产品经理 Alice、业务架构师许边界、UI Designer、美工/品牌视觉、Backend Architect、Frontend Developer、QA Engineer Edward。

工程工具链：`codegraph`（代码索引）、`graphify`（知识图谱）、`trellis`（工作流/规格）均已初始化；每轮代码/文档修改均有 git commit。
