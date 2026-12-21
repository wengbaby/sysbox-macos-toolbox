# AGENTS.md — macOS 工具箱

## 工作约定
- 所有 Markdown 文档写入 `docs/`，新结论先写 docs 再更新本索引。
- 每轮代码/文档修改必须 git commit。
- 使用 Workbuddy 专家团队：产品经理、前端、美工、UI、后端架构、业务架构、功能验证。
- 产品经理先通过 `gemini-ask` 与 Gemini 沟通产出 PRD。

## 文档索引
| 文档 | 内容 |
|---|---|
| [README.md](README.md) | 项目入口 |
| [docs/2026-12-19-macos-toolbox-prd.md](docs/2026-12-19-macos-toolbox-prd.md) | macOS 原生系统工具箱 PRD（工作代号 SysBox，Gemini 产出）：一句话摘要、背景与问题、目标与非目标、目标用户与场景、P0/P1/P2 功能需求（自启动/进程/代理/Wi-Fi/网络/磁盘/电池/传感器/快捷工具）、非功能需求、可验证验收标准、风险与未决问题、MVP 与迭代路线 |
| [docs/architecture-business.md](docs/architecture-business.md) | 业务架构（Workbuddy 许边界）：范围与 D1–D5 决策、业务域地图、47 项功能清单、关键业务流程、权限分级 L0–L3、隐私与降级矩阵、版本路线 |
| [docs/design-system.md](docs/design-system.md) | SysBox 设计系统（Workbuddy UI Designer）：精密仪表台视觉概念、颜色/字体/间距令牌、壳层与组件库、图标与各页线框、可访问性 |
| [docs/motion-spec.md](docs/motion-spec.md) | SysBox 动效规范：时长/曲线令牌、页面切换、Signal Rail、悬停/按压、数值滚动、图表、Toast 及减少动态效果降级 |
| [docs/2026-12-19-sysbox-gemini-design-tech-review.md](docs/2026-12-19-sysbox-gemini-design-tech-review.md) | Gemini 对设计/动效/SwiftUI 技术方案的评审：总体需修改、5 个翻车点、5 个实现风险、降级策略、8 条验收判据及领队采用结论 |
| [docs/2026-12-19-sysbox-gemini-performance-review.md](docs/2026-12-19-sysbox-gemini-performance-review.md) | Gemini 对前台 CPU 29–44%/328MB 的性能诊断：根因、最小改动修复顺序、NSWindow occlusion 降频、Table/Store 拆分与 10 条验收清单 |
| [docs/visual-assets.md](docs/visual-assets.md) | SysBox 品牌视觉资产：Pulse Mark 应用图标设计、生成与后处理记录、AppIcon.appiconset 规格与验证 |
| [docs/architecture-technical.md](docs/architecture-technical.md) | 技术架构与核心层实现：分层架构、Swift 并发、权限/命令安全、代理回读回滚状态机、公开 API、测试策略、已知限制 |
| [docs/gemini-tech-review.md](docs/gemini-tech-review.md) | Gemini 技术评审 5 点逐项落地：SMAppService 边界、结构化代理与回读回滚、CoreWLAN 降级、getifaddrs/nettop、进程保护与 PID 复用 |
| [docs/qa-report.md](docs/qa-report.md) | 功能验证报告（Workbuddy QA Edward）：构建/56 测试/真实窗口与 39 张截图证据、PRD 验收对照、13 项缺陷（D-01 性能阻塞、D-02 架构列、D-03 代理文案）与修复建议 |
| [docs/qa-rerun-report.md](docs/qa-rerun-report.md) | 复验报告（Workbuddy QA Edward）：D-01 性能总览 mean 2.65%、进程 4.83%、遮挡 0.03%、footprint 111MB；D-02/D-03/D-04/D-05/D-06/D-07 关闭；Release Gate 解除 |
| [docs/design-review.md](docs/design-review.md) | 设计验收走查（Workbuddy UI Designer）：品牌/颜色/字体/间距/对比度/动效证据，结论有条件通过，P0=0、5 项 P1（状态行截断、主按钮过载、来源分段溢出、页内状态丢失、证据索引） |
| [docs/design-review-rerun.md](docs/design-review-rerun.md) | 设计复核（Workbuddy UI Designer）：P1 全部关闭，设计验收通过；保留 6 项 P2（文案省略号、滚动位置表述、截图归档、深色重截等） |
| [docs/visual-review-checklist.md](docs/visual-review-checklist.md) | Gemini 视觉评审清单：8 页 + 4 浮层 + 跨页一致性共 28 条逐项判据 |
| [docs/visual-audit/MANIFEST.md](docs/visual-audit/MANIFEST.md) | 视觉评审证据包索引：20 张真实截图、尺寸/sha256/来源/构建标签、逐图 UX 观察点、5 类证据缺口 |
| [docs/2026-12-19-sysbox-gemini-visual-review.md](docs/2026-12-19-sysbox-gemini-visual-review.md) | Gemini 对 10 张 UI 截图的逐屏视觉/UX 评审：内部代号、PID 格式、磁盘/接口数据可信度、重复控件、检查器裁切等待复核项 |
| [docs/2026-12-19-sysbox-gemini-visual-review-2.md](docs/2026-12-19-sysbox-gemini-visual-review-2.md) | Gemini 第二轮视觉评审：设置页内部说明泄漏、菜单栏单位换行、Toast 堆叠重叠、命令面板占位/分组、确认 Sheet 与深色证据缺口 |
| [docs/2026-12-19-sysbox-ponytail-audit.md](docs/2026-12-19-sysbox-ponytail-audit.md) | Gemini 使用 Ponytail 口径的全仓审计：UI 层 P1/P2、核心层安全/并发/PID 复用/代理回滚/文件权限；P0 已接通路径 0，列最该先修 10 项与 Not checked |
| [docs/2026-12-19-sysbox-v06-ponytail-review.md](docs/2026-12-19-sysbox-v06-ponytail-review.md) | v0.6 Ponytail 增量审计：CPU/GPU 温度“峰值标成平均”已修；剩余进程页重复页脚、抽屉壳重复、私有传感器 API 版本风险等 P2/P3 |
| [docs/2026-12-20-sysbox-v07-ponytail-perf-review.md](docs/2026-12-20-sysbox-v07-ponytail-perf-review.md) | v0.7 列表卡顿 Ponytail 深度分析：Wi-Fi 同步 XPC 570ms→0、图标缓存 1.7GB→50MB、双触发/每键排序→后台+防抖、翻页 P95 1ms |
| [docs/2026-12-19-sysbox-v07-prd.md](docs/2026-12-19-sysbox-v07-prd.md) | SysBox v0.7 PRD：统一 52pt 顶栏/去标题高亮、总览四卡等宽与系统 CPU、1440×900 响应式窗口、进程/启动项 50 条分页、Wi-Fi 卡片等高、侧栏 64pt 图标 rail、应用图标 |
| [docs/qa-v090-report.md](docs/qa-v090-report.md) | v0.9.0 QA：260/260、三主文件 380/390/386、8/8 AX 一致、AU-20 并发 PASS |
| [docs/release-notes-v090.md](docs/release-notes-v090.md) | v0.9.0 发布说明：AU-19 拆分、AU-20 并发、260 测试 |
| [docs/qa-v082-report.md](docs/qa-v082-report.md) | v0.8.2 QA：258/258、0 warning、DMG VALID、AU-11~18 全 PASS |
| [docs/release-notes-v082.md](docs/release-notes-v082.md) | v0.8.2 发布说明：AU-11~18、258 测试、已知限制 |
| [docs/qa-v081-report.md](docs/qa-v081-report.md) | v0.8.1 QA：222/222、0 warning、DMG VALID、89 条 72 通过/11 部分/6 未取证、G2 PASS |
| [docs/design-review-v081.md](docs/design-review-v081.md) | v0.8.1 设计复核：设置假控件移除、传感器 °F、扫描取消/跳过、批量代理确认；pass（P0=0/P1=0），P2=3/P3=2 |
| [docs/release-notes-v081.md](docs/release-notes-v081.md) | v0.8.1 发布说明：AU-01~10 质量加固、222 测试、已知未取证/口径 |
| [docs/qa-v100-report-final.md](docs/qa-v100-report-final.md) | v1.0 全量 QA：390/390、0 warning、DMG VALID、150 PASS/0 FAIL/4 例外 |
| [docs/release-notes-v101.md](docs/release-notes-v101.md) | v1.0.1：进程表图标/选中/再点检查器 + 总览/DNS/电池等高等宽 |
| [docs/2026-12-21-sysbox-v101-process-ui-fix.md](docs/2026-12-21-sysbox-v101-process-ui-fix.md) | v1.0.1 进程表图标/选中高亮/再点检查器 + 总览/DNS/电池两卡等高与响应式宽度；Gemini 8a758368d238003c |
| [docs/2026-12-21-sysbox-v100-release-final.md](docs/2026-12-21-sysbox-v100-release-final.md) | v1.0 发版终稿：154 条判据、4 条例外签字（D-4/E1/E3）、发布清单 |
| [docs/release-notes-v100.md](docs/release-notes-v100.md) | v1.0 发布说明：网络诊断/修复、390 测试、已知限制 |
| [docs/design-review-v100.md](docs/design-review-v100.md) | v1.0 设计复核（终评）：G6 P1 代码关闭，通过（PASS-with-exception，运行态待取证） |
| [docs/2026-12-21-sysbox-v100-network-repair-and-audit-prd.md](docs/2026-12-21-sysbox-v100-network-repair-and-audit-prd.md) | SysBox v1.0.0：二次审计 AU2-01~07、6 层网络体检 ND-01~05、分层网络修复 NR-01~05、Batch1~3 |
| [docs/2026-12-21-sysbox-v100-acceptance.md](docs/2026-12-21-sysbox-v100-acceptance.md) | v1.0.0 Batch 1 验收矩阵与范围冻结：AU2-01/02/03/04 + NR-01 共 50 条判据、12 条基线核对、四条裁决（A1 只做五项 / A2 测试接缝 / A3 判据可观察 / A4 索引卫生替代 `.git` 瘦身）、Batch2/3 边界与接口前置、证据规范与 22 例测试门禁、G1–G5、11 条 PRD 冲突裁决（X1–X11）、待决 D-1（历史重写） |
| [docs/2026-12-21-sysbox-v100-batch2-acceptance.md](docs/2026-12-21-sysbox-v100-batch2-acceptance.md) | v1.0.0 Batch 2 验收矩阵与范围冻结：ND-01~04 + NR-02/NR-03 共 64 条判据、13 条基线核对（含「既有三条写入路径各自 1 批」）、7 条裁决（B1 单批次 / B2 可注入 / B3 诊断不写系统 / B4 复测同一套 / B5 导出复用预览 / B6 分级一致 / B7 第 4 段归本批）、5 场景 + 3 负例故障矩阵逐格期望、≥34 例测试门禁、G1–G6、11 条冲突裁决（X1–X11）、待决 D-2/D-3 |
| [docs/2026-12-21-sysbox-v100-batch3-acceptance.md](docs/2026-12-21-sysbox-v100-batch3-acceptance.md) | v1.0.0 Batch 3 验收矩阵与发版判据：NR-04 + NR-05 + AU2-05 + 全量回归共 40 条判据、12 条基线核对、7 条裁决（C1 O-1 单按钮 / C2 快照清洁构建 / C3 F5 下沉 / C4 未取证三层口径 / C5 NR-05 收口 / C6 AU2-05 双向门禁 / C7 不做第 5 段）、383 测试门槛、G1–G7、9 条差异裁决（X1–X9）、待决 D-1/D-4（真机未取证签字） |
| [docs/2026-12-20-sysbox-v081-prd.md](docs/2026-12-20-sysbox-v081-prd.md) | SysBox v0.8.1/v0.8.2 质量加固 PRD：AU-01~20（审计截断、提权 mv、超时回滚、同名 plist、扫描取消、du 软链、WiFi 主线程、假设置、批量代理、子进程执行器；P1/P2 延后） |
| [docs/2026-12-20-sysbox-v081-acceptance.md](docs/2026-12-20-sysbox-v081-acceptance.md) | v0.8.1 Batch1 验收矩阵与范围冻结：AU-01–AU-10 89 条判据（P0 全做、AU-11–20 延后）、12 条基线核对、三条裁决（只做 P0/可测性下沉/判据可观察）、27 项测试门禁、G1–G5、8 条 PRD 冲突裁决 |
| [docs/2026-12-20-sysbox-v08-prd.md](docs/2026-12-20-sysbox-v08-prd.md) | SysBox v0.8 PRD（Gemini 详细版）：内存 App/Wired/Compressed 对齐活动监视器、进程点击不滚动、流量 hover、接口/审计分页、120Hz 门禁、代理响应式、命令面板禁滚轮、磁盘清理 v1、管理员助手状态中心、P2 清账 |
| [docs/2026-12-20-sysbox-v08-performance-batch1.md](docs/2026-12-20-sysbox-v08-performance-batch1.md) | 120Hz Batch1 测量校准与 footprint 拆账：AppKit 岛前后、Commit 口径、AG/AX 占比 |
| [docs/2026-12-20-sysbox-v08-performance-batch2.md](docs/2026-12-20-sysbox-v08-performance-batch2.md) | 120Hz Batch2/3 全过程：进程/启动项/网络/审计 AppKit 岛 Round、P95 9.6/9.3/6.66/5.6–6.28、footprint 84–121MB |
| [docs/2026-12-20-sysbox-v08-ponytail-audit.md](docs/2026-12-20-sysbox-v08-ponytail-audit.md) | v0.8 两轮 Gemini ponytail-audit：UI P0（分页/DNS/跳转/图标/Toast）与 Core P0（WiFi 并发/AuditLogger symlink/HTTPS diff）修复；剩余 P1 与 120Hz 未达标 |
| [docs/2026-12-20-sysbox-v08-acceptance.md](docs/2026-12-20-sysbox-v08-acceptance.md) | v0.8 验收矩阵与范围冻结：US-01–US-11 106 条判据、P2 清账、三条裁决（管理员仅状态中心/磁盘 4 类白名单/120Hz 4 页）、门禁 G1–G6 |
| [docs/2026-12-19-sysbox-v07-acceptance.md](docs/2026-12-19-sysbox-v07-acceptance.md) | v0.7 验收矩阵与范围冻结：R1–R8 用户故事/判据/证据、窗口三档两态、断点 880/600、C1–C13 裁决 |
| [docs/design-review-v07.md](docs/design-review-v07.md) | v0.7 设计复核：顶栏统一/无高亮、四卡等宽、响应式、Wi-Fi 等高、rail、图标、分页；通过（P0=0/P1=0），P2=10 |
| [docs/qa-v07-report.md](docs/qa-v07-report.md) | v0.7 最终回归：144/144、DMG 5.3MB VALID、标题 x=46、四卡高差 0、翻页 P95 1ms、应用列默认 A→Z、Wi-Fi header Δ=0；通过（有条件） |
| [docs/design-review-v07-checklist.md](docs/design-review-v07-checklist.md) | v0.7 设计复核 283 行判据与后台取证规范 |
| [docs/2026-12-19-sysbox-ui-redesign-spec.md](docs/2026-12-19-sysbox-ui-redesign-spec.md) | Gemini 顶栏/分页/启动项表格/浮层抽屉/进程应用列/数据展示重构规范：去 Liquid Glass、50 条分页、批量删除、overlay inspector |
| [docs/design-review-v06.md](docs/design-review-v06.md) | v0.6 设计复核：顶栏无横线/玻璃胶囊、分页、启动项表格/批量/抽屉、应用列、传感器、系统 CPU/内存；有条件通过，P1=1（进程抽屉挤压主表） |
| [docs/design-review-v06-addendum.md](docs/design-review-v06-addendum.md) | v0.6 设计增量复核：进程抽屉 overlay/应用列保留/Esc/跨筛选清空/去省略号，P1 全部关闭，设计验收通过 |
| [docs/2026-12-19-sysbox-gemini-v06-final-visual.md](docs/2026-12-19-sysbox-gemini-v06-final-visual.md) | Gemini 对 v0.6 五张新截图的最终视觉验收：顶栏问题消除、分页/表格/抽屉/传感器合格；有条件通过，3 项 P1 中 2 项为旧截图/版本徽章 |
| [docs/qa-v06-report.md](docs/qa-v06-report.md) | v0.6 最终回归（Workbuddy QA Edward）：142/142 测试、CPU 对 top mean 2.63pp、内存对 vm_stat 0.08%、传感器真实值、启动项批量删除/抽屉/分页/顶栏全通过；有条件通过（总览 3.08%） |
| [docs/design-review-v06-checklist.md](docs/design-review-v06-checklist.md) | v0.6 设计复核 60+ 条判据与 15 张截图需求清单 |
| [docs/qa-polish-report.md](docs/qa-polish-report.md) | 最终回归（Workbuddy QA Edward）：98/98 测试、总览 2.30%/进程 2.96%/遮挡 0.01%/footprint 98MB；8 项安全抽查通过；遗留 3 项 P2（PR-06、Toast 文案 6s、CIDR）与 3 项 P3 |
| [docs/2026-12-19-sysbox-feature-refinement.md](docs/2026-12-19-sysbox-feature-refinement.md) | SysBox 功能细化增量 PRD（Gemini 四轮沟通）：45 条模块缺口清单、13 维交互规格框架与 6 个共性模式、自我批判 21 项与砍项、最终 14 条可落地改动（P0×4/P1×7/P2×3）含验收总表与 3 批实施顺序 |

## Gemini 对话索引
| 日期(UTC+8) | 模式 | 档位 | 主题 | 会话链接 | 产出 |
|---|---|---|---|---|---|
| 2026-12-19 02:01 | prd | Helium+高 | macOS 原生系统工具箱 PRD（SysBox） | [打开](https://gemini.google.com/app/5eb05d3eb5a33622) | [docs/2026-12-19-macos-toolbox-prd.md](docs/2026-12-19-macos-toolbox-prd.md) |
| 2026-12-19 02:22 | ask | Helium+高 | SysBox 设计/动效/SwiftUI 技术方案评审 | [打开](https://gemini.google.com/app/8fcb4e6ae4ec11bd) | [docs/2026-12-19-sysbox-gemini-design-tech-review.md](docs/2026-12-19-sysbox-gemini-design-tech-review.md) |
| 2026-12-19 03:36 | ask | Helium+高 | SysBox 前台 CPU/内存性能诊断与 SwiftUI 修复方案 | [打开](https://gemini.google.com/app/7f2ec62ebdf70922) | [docs/2026-12-19-sysbox-gemini-performance-review.md](docs/2026-12-19-sysbox-gemini-performance-review.md) |
| 2026-12-19 16:57 | ask | Helium+高 | SysBox v0.5.0 功能细节细化（4 轮：缺口清单 → 交互规格 → 自我批判 → 增量 PRD） | [打开](https://gemini.google.com/app/ab1cc2e45348a6b4) | [docs/2026-12-19-sysbox-feature-refinement.md](docs/2026-12-19-sysbox-feature-refinement.md) |
| 2026-12-19 17:20 | ask | Helium+高 | SysBox 10 屏 UI/UX 逐屏视觉评审 | [打开](https://gemini.google.com/app/b6e164f6fab72c71) | [docs/2026-12-19-sysbox-gemini-visual-review.md](docs/2026-12-19-sysbox-gemini-visual-review.md) |
| 2026-12-19 17:40 | ask | Helium+高 | SysBox GitHub 仓库 Ponytail 全仓质量体检（快照上传） | [打开](https://gemini.google.com/app/c8b47e3e00785922) | [docs/2026-12-19-sysbox-ponytail-audit.md](docs/2026-12-19-sysbox-ponytail-audit.md) |
| 2026-12-19 20:52 | ask | Helium | SysBox 顶栏/分页/启动项/抽屉重构规范（3 张实机截图） | [打开](https://gemini.google.com/app/66e44b808f9d630b) | [docs/2026-12-19-sysbox-ui-redesign-spec.md](docs/2026-12-19-sysbox-ui-redesign-spec.md) |
| 2026-12-20 04:35 | prd | Helium+高 | SysBox v0.8 需求澄清 + 详细 PRD（11 项 + P2） | [打开](https://gemini.google.com/app/b451b9c077557399) | [docs/2026-12-20-sysbox-v08-prd.md](docs/2026-12-20-sysbox-v08-prd.md) |
| 2026-12-21 10:45 | ask | Helium+高 | SysBox 进程表图标/选中/再点检查器与卡片等高诊断 | [打开](https://gemini.google.com/app/8a758368d238003c) | [docs/2026-12-21-sysbox-v101-process-ui-fix.md](docs/2026-12-21-sysbox-v101-process-ui-fix.md) |
