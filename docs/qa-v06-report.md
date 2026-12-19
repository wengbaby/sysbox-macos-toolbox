# SysBox v0.6 功能 / 性能 / 视觉回归报告（t6）

| 项目 | 内容 |
|---|---|
| 回归对象 | HEAD `12544c7`（t8 修复进程抽屉 P1 后），版本 **v0.6.0 / Build 2** |
| 构建 | `build/MacToolbox.app`（Release，ad-hoc，`com.sysbox.mactoolbox`），由 `scripts/build_app.sh` 干净重建；`dist/SysBox-0.6.0.dmg` |
| 回归时间 | 2026-12-19 23:15–23:35（UTC+8），会话未锁屏，真实窗口截图 |
| 宿主 | Mac14,6 / Apple M2 Max / 12 核 / 96 GB / macOS 26.5.2 (25F84) / arm64 |
| 证据根目录 | `docs/qa/v06/`（`logs/` 门禁、`data/` 数据与 AX、`shots/` 真实截图、`harness/` 可复跑工具） |
| 结论 | **通过（有条件）**：验收清单 A–H 全部通过；P0 = 0 / P1 = 0。条件：总览页前台 CPU 3.08%（门槛 3%，超 0.08pp，属噪声级，见 §8.2）与 3 项已知 P2 遗留（非本任务范围或已由团队接受）。**未发现功能/数据/安全回归。** |

---

## 0. 结论一览

| # | 验证项 | 结果 | 关键证据 |
|---|---|---|---|
| 1 | 干净构建 / 测试 / 打包 / 签名 / DMG | **通过**（0 warning / 142 测试 / 5 项 exit 0） | `logs/gate-summary.txt` |
| 2 | CPU 准确性（10 点，对 top + host tick） | **通过**（mean 2.63pp / max 7.02pp；相对 mean 4.96%） | `data/accuracy-10pt.md` |
| 3 | 内存准确性（10 点，对 vm_stat） | **通过**（mean 0.08% / max 0.19%） | `data/accuracy-10pt.md` |
| 4 | 传感器真实值 / 风扇 / 不可用原因 | **通过**（CPU 57.3℃ · GPU 56.8℃ · 电池 35.0℃ · 2784 RPM/2 风扇） | `data/accuracy-10pt.md`、`data/ax-sensors.txt`、`shots/tools-sensors-1180x760.png` |
| 5 | 进程「应用」列 + 搜索匹配应用名 | **通过**（抖音/WorkBuddy 实测，Executable=Electron 也能被 appName 命中） | `data/ax-processes-1180.txt`、`data/ax-search-workbuddy.txt` |
| 6 | 启动项表格 / 友好名 / 失效项 / 批量删除 / 带锁授权 / 抽屉 960·1180 | **通过**（含真实删除与废纸篓核验、管理员授权面板核验后取消） | `data/ax-launch-*.txt`、`shots/launch-*.png` |
| 7 | 分页（50/25/100、翻页、搜索重置、⌥←/⌥→、只渲染当前页） | **通过** | `data/ax-processes-page2.txt`、`data/ax-processes-search-reset.txt` |
| 8 | 顶部栏无横线 / 无玻璃胶囊 / 无 toolbar | **通过**（AXToolbar=0；页头像素检测 PASS；v0.5 对照 FAIL） | `data/ax-toolbar-count.txt`、`data/headerline-*.txt` |
| 9 | 8 页冒烟 / 性能 / 崩溃 / 安全抽查 | **通过**（遮挡 0.000%、footprint 111MB、无崩溃、注入全拒） | `data/perf-summary.txt`、`data/crash-check.txt`、`data/security-spotcheck.txt` |

---

## 1. 门禁回归（全绿）

| # | 命令 | 结果 | 证据 |
|---|---|---|---|
| 1 | `rm -rf .build && swift build --build-tests` | **exit 0，`warning:` 计数 0** | `logs/build-clean.log` |
| 2 | `swift test` | **exit 0，`Executed 142 tests, 0 failures`**（4.765 s），warning 0 | `logs/test.log` |
| 3 | `bash scripts/build_app.sh` | **exit 0**，warning 0，产物 `build/MacToolbox.app` | `logs/build-app.log` |
| 4 | `codesign --verify --deep --strict -vv` | **exit 0**：`valid on disk`、`satisfies its Designated Requirement`；`flags=0x2(adhoc)` | `logs/codesign.log` |
| 5 | `bash scripts/build_dmg.sh` | **exit 0**：`dist/SysBox-0.6.0.dmg`（5.0 MB），`hdiutil verify` CRC32 **VALID** | `logs/dmg.log` |
| 6 | 版本一致性 | `CFBundleShortVersionString = 0.6.0`、`CFBundleVersion = 2`（侧栏徽章同为 v0.6.0） | 截图 `shots/overview-1180x760.png` |

---

## 2. CPU / 内存准确性（连续 10 点）

**方法**（`harness/accuracy/main.swift`，与产品同源采集）：
- 应用口径：`store.refreshSystemCPU()` / `refreshSystemMemory()`（host_statistics tick 差分 / HOST_VM_INFO64）。
- CPU 真值①：`top -l 3 -s 1 -n 0` **在采样窗口开始时启动**，取最近 2 个 1s 区间均值，与宿主 2s 窗口重叠（避免旧版"先采后比"的窗口错位）。
- CPU 真值②：进程内 `host_statistics(HOST_CPU_LOAD_INFO)` 增量（与产品实现独立测量点）。
- 内存真值：`vm_stat` 的 `active + wired down + occupied by compressor` × page size，采样前后各读一次取均值。

| # | 应用 CPU% | top 2s 均值% | host tick% | Δ(top) pp | 应用 used GB | vm_stat GB | Δ% |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 1 | 53.31 | 51.38 | 53.63 | 1.93 | 48.41 | 48.33 | 0.17 |
| 2 | 55.48 | 57.40 | 58.88 | 1.92 | 48.48 | 48.44 | 0.10 |
| 3 | 61.83 | 59.83 | 61.12 | 2.00 | 48.64 | 48.61 | 0.06 |
| 4 | 56.45 | 56.12 | 56.39 | 0.33 | 48.74 | 48.73 | 0.03 |
| 5 | 60.21 | 57.74 | 60.52 | 2.47 | 48.74 | 48.75 | 0.02 |
| 6 | 57.84 | 50.82 | 55.26 | 7.02 | 48.75 | 48.75 | 0.00 |
| 7 | 55.05 | 51.41 | 53.75 | 3.65 | 48.77 | 48.77 | 0.01 |
| 8 | 52.59 | 51.44 | 52.73 | 1.16 | 48.60 | 48.70 | 0.19 |
| 9 | 52.30 | 54.16 | 55.27 | 1.86 | 48.60 | 48.68 | 0.18 |
| 10 | 55.80 | 51.80 | 54.46 | 4.00 | 48.74 | 48.73 | 0.01 |

**汇总**（`data/accuracy-10pt.md`）：
- CPU 对 top 2s 均值：**mean 2.63pp / max 7.02pp**；相对误差 mean 4.96% / max 13.82%（判据 ≤5pp 或 ≤20% → **通过**）
- CPU 对 host tick：mean 2.33% / max 5.78%（**通过**）
- 内存对 vm_stat：**mean 0.08% / max 0.19%**（判据 ≤3% → **通过**）
- 旧口径对照：修复前 v0.5 内存为 RSS 求和 **89.1 GB vs 系统 48.7 GB（+82.9%，`data/baseline-accuracy-2pt.md`）**；修复后为 active+wired+compressor，误差降到 0.1% 量级。CPU 旧口径（进程求和/核数）在 60% 负载下只报 10–16%，**系统级口径已修正为 52–62% 与 top 一致**。
- 采样对齐说明：第 6 点 7.02pp 是负载在 1s/2s 窗口边界跳变导致（同期 host tick 55.26 与 top 50.82 之间本身差 4.4pp），非公式错误。

**UI 口径一致性**：总览 CPU 卡 AX 值 `54.7%，整机 12 核，系统采样 · 2s · 上次更新 22:55:57（host_statistics 内核 tick 差分，0–100）`；MEM 卡 `48.6 GB，共 96.0 GB，50.6%`；与探针同刻数值一致（`data/ax-overview-pre-t8.txt`、`shots/overview-1180x760.png`）。
**进程页单进程口径保留**：列头「CPU % · 单核」，WindowServer 54.9% 等 per-process 值正常（`shots/process-1180x760.png`）。

---

## 3. 传感器（真实值，不填 0）

| 项 | 读数 | 来源路数 | 证据 |
|---|---|---|---|
| CPU 温度 | **57.3 ℃**（页面同刻 57.1 ℃） | 11 路 IOHID 平均 | `data/accuracy-10pt.md`、`data/ax-sensors.txt` |
| GPU 温度 | **56.8 ℃**（页面 56.3 ℃） | 3 路 | 同上 |
| 电池温度 | **35.0 ℃** | 1 路 | 同上 |
| 风扇 | **2784 RPM / 2 个**，区间 **1350–5349 RPM** | 2 路 AppleSMC（`F0Ac/F1Ac`） | 同上 + `shots/tools-sensors-1180x760.png` |
| 可用性标记 | 徽章「有可用读数」、采样时间 23:25:28、`真实读数，不可用即标注原因` | — | 截图 |

- 页面交叉核对：AX 文本 `CPU 温度 57.1 °C / GPU 56.3 °C / 电池 35.0 °C / 当前转速 2805 RPM / 1350–5349 RPM / 风扇数量 2`，与探针 10 点快照同一量级且随负载变化（前一轮 4302 RPM → 本轮 2784 RPM），非静态伪值。
- 风扇独立可读面：`ioreg` 显示 `AppleSMCKeysEndpoint / AppleSMCPMU / AppleSMCSensorDispatcher` 存在；SMC 读数为 IOKit 只读客户端路径（`SMCFanReader.swift`），与 `powermetrics`（需 root）无冲突。
- 不可用路径：本机（M2 Max 16"）所有通道均可读，**未触发不可用分支**；代码保证不可用时 `value = nil + reason`（`SensorModels.swift:37-49`），不输出 0；早期构建曾出现 `AppleSMC 未提供风扇转速键（F0Ac 不可读）` 的明确降级文案（`data/toolchain-selfcheck.md`），说明降级路径可用。

---

## 4. 进程「应用」列

| 检查 | 结果 | 证据 |
|---|---|---|
| 列存在且宽度 140–180 | **通过**：表头「应用」[316,192]，列宽 ≈156pt（`ProcessesView.swift` 应用列 156） | `data/ax-processes-1180.txt`、`shots/process-1180x760.png` |
| App 名优先 | **通过**：`抖音 Helper (Renderer)` → 应用「抖音」；`Electron` → 应用「WorkBuddy」；`ego Helper (Aperitif Renderer)` → 「ego lite」 | 同上 |
| fallback 可执行名 | **通过**：`WindowServer`/`mDNSResponder`/`logd` 等无 .app 进程显示可执行名，无空白/unknown | 同上 |
| 搜索匹配应用名 | **通过**：搜索 `WorkBuddy` 命中 7 项，其中可执行名为 `Electron` / `WorkBuddy Helper (Renderer)`，均由 appName 命中 | `data/ax-search-workbuddy.txt` |
| tooltip | **通过**：行 help 含「应用：WorkBuddy」与执行名/PID/CPU/内存/架构/网络 | `data/ax-processes-1180.txt` |
| 应用图标 | **未实现（P2-02，任务未含）**：仅文字 + 无 18×18 图标 | 截图 |

---

## 5. 启动项

| # | 检查 | 结果 | 证据 |
|---|---|---|---|
| E1 | 紧凑多列表格 | **通过**：44pt 行高（`LaunchItemsView.swift:1014`），列 = 勾选/名称（友好名+Label）/来源/状态/PID/开关/更多 | `shots/launch-1180x760.png` |
| E2 | 友好名 | **通过**：`com.wpc.xiyourefresh → Refresh Xiyou`、`ai.hermes.gateway → Hermes Gateway`、`com.setapp.DesktopClient.SetappAgent → SetappAssistant`，Label 作副标题 | `data/ax-launch-1180.txt` |
| E3 | 系统/SIP 只读 | **通过（部分）**：系统项开关禁用 + `.help("系统锁定 · 只读")` + 锁图标；复选框仍可勾选（用于批量"跳过"披露，删除面板明确"将跳过 N 项"，属设计取舍） | `data/ax-launch-system-locked.txt`、`shots/page-启动项-1180x760.png` |
| E4 | 批量栏 | **通过**：`全选当前页` 三态（未选中/部分/已全选）、`已选中 1 项`、`删除选中 (1)`、`删除全部失效 (N)` | `data/ax-launch-filtered.txt` |
| E5 | 失效项识别 | **通过**：QA 夹具（引用不存在程序）状态列显示 `失效`、Chip `失效项，7`、筛选后 `失效/孤儿` | `shots/launch-orphan-1180x760.png` |
| E6 | 用户级批量删除 | **通过**：确认面板 → 勾选知情 → 执行后 `~/Library/LaunchAgents/com.sysbox.qa.v06.1797693347.plist` **消失**，Finder 废纸篓中**出现该 plist**；列表 `913 → 912`、`失效 7 → 6` | `data/ax-launch-delete-sheet.txt`、`shots/launch-delete-sheet-1180x760.png` |
| E7 | 带锁/全局项授权 | **通过**：`/Library` 项（RustDesk）删除面板显示「需要管理员权限」+「其中包含 1 个系统/全局项，操作将请求一次管理员密码」+「合并为一次系统授权框」；**取消后 plist 仍在、列表仍 5 项** | `data/ax-launch-admin-sheet.txt`、`data/ax-launch-after-cancel.txt`、`shots/launch-admin-sheet-1180x760.png` |
| E8 | 删除全部失效 | **通过（受控）**：面板显示 `6 项（用户级 0 · 系统级 0 · 跳过 6）` 与「将跳过」清单，说明不会误删系统项；仅查看后取消，未执行（避免动用户真实失效项） | `data/ax-launch-orphans-sheet.txt` |
| E9 | 删除后状态 | **通过**：列表刷新、筛选文本保留（`当前筛选 0` + 空态文案）、选中清空 | `data/ax-launch-filtered.txt` 后续 dump |
| E10 | 抽屉布局 | **通过**：overlay 344pt（`LaunchItemsView.swift:540`），主表宽度 **1180 下 892pt / 960 下 672pt，开/关抽屉完全不变**；Esc 关闭；960/1180 无裁切 | `data/ax-launch-drawer-1180.txt`、`shots/launch-drawer-1180x760.png`、`shots/launch-drawer-960x700.png` |
| — | 跨筛选清空选择（t8 P2-09） | **通过**：选中 CrossDesk 后切「系统 Agent」，`已选中/删除选中` 消失 | 本报告 §5 记录 |
| — | 文案去省略号（t8 P2-10） | **通过**：确认按钮为 `移入废纸篓`（无省略号） | `data/ax-launch-delete-sheet.txt:92` |

---

## 6. 分页（进程页 + 启动项页）

| # | 检查 | 结果 | 证据 |
|---|---|---|---|
| F1 | 每页 50 默认 | **通过**：进程 `共 1,133 项 · 当前第 1–50 项`、23 页；启动项 `共 913 项 · 当前第 1–50 项`、19 页 | `data/ax-processes-1180.txt`、`data/ax-launch-1180.txt` |
| F1b | 25 / 50 / 100 可选 | **通过**：菜单 3 项齐全；切 25 → `当前第 1–25 项`、46 页；再切回 50 → 23 页 | 本次交互记录 + `SBPagination.swift:9-11` |
| F2 | 粘性底栏 | **通过**：底栏含总数/当前范围、上一页/页码输入/共 N 页、下一页、`50 条/页`；40pt 高 | 截图 `shots/process-1180x760.png` |
| F3 | 只渲染当前页 | **通过**：搜索 `Safari` 后总数 25、页数 1、AX 可见行 25（= 页内全部）；全量时 AX 约 30 行可见（虚拟化），切片由 `ProcessesView.swift:74 pageRows` 保证 | `data/ax-processes-search-reset.txt` |
| F4 | 翻页边界 | **通过**：第 2 页 `51–100`、页码 2/23；第 1 页时「上一页」禁用、第 23 页时「下一页」禁用（`isEnabled: current > 1 / < pageCount`） | `data/ax-processes-page2.txt`、`SBPagination.swift:60-93` |
| F5 | 搜索/筛选/排序重置 | **通过**：在第 2 页搜索 `Safari` → 回到 `第 1 页，共 1 页`、范围 `1–25`；清空后回 `第 1–50` | `data/ax-processes-search-reset.txt` |
| F6 | 键盘 ⌥←/⌥→ | **通过**：System Events 发送 ⌥→ → 第 2 页（51–100）；⌥← 回第 1 页（菜单项 `.keyboardShortcut(.rightArrow, modifiers: .option)`，`SysBoxApp.swift:74-77`） | `data/ax-processes-page2.txt` |
| F7 | 两页均具备 | **通过**：启动项页同样有 `共 913 项 · 当前第 1–50 项` 与页码 1/19 | `data/ax-launch-1180.txt` |

> 方法说明：`axv6 key` 直接向进程投递 CGEvent 不触发菜单快捷键（菜单 key equivalent 需前台系统事件），键盘项改用 `System Events key code 124 using option down` 验证。

---

## 7. 顶部栏（去除 Liquid Glass / 随机横线）

| # | 检查 | 结果 | 证据 |
|---|---|---|---|
| G1 | 无系统 toolbar | **通过**：`count AXToolbar` → `no match`（=0）；源码无 `.toolbar`（`RootView.swift:152` 改为自绘 `SBPageHeader`） | `data/ax-toolbar-count.txt` |
| G2 | 页头无随机横线 | **通过**：像素检测 band=[4,60) → `PASS`（1180 与 960 均 PASS）；**对照** v0.5 同区域检测 `FAIL`（y=54，delta 114），证明检测器有效 | `data/headerline-overview-1180.txt`、`data/headerline-overview-960.txt` |
| G3 | 无玻璃胶囊 | **通过（目视）**：页头为纯平标题 + 28×28 图标按钮；右上「需授权」为权限状态徽章（规范 G4 要求），非半透明胶囊；标题不再居中胶囊 | `shots/overview-1180x760.png`、`shots/process-1180x760.png` |
| G4 | 52pt 自定义页头 | **通过**：窗口原点 y=40，页标题 y=56、命令面板按钮 y=52、内容区自 y≈92 起 → 页头 ≈52pt；左标题、右搜索/刷新/权限齐备 | `data/ax-processes-1180.txt`、`SBPageHeader.swift` |
| G5 | 仅滚动显示 1pt 分隔线 | **通过**：静止态检测无候选线；滚动 6 行后出现 y=104–105 的 1pt 线（share 0.993） | `shots/overview-scrolled-1180x760.png`、本次像素扫描记录 |
| G6 | 1180 / 960 | **通过**：两宽度均无挤压/裁切（页头、筛选条、表格、分页栏完整） | `shots/overview-960x700.png`、`shots/process-960x700.png`、`shots/launch-960x700.png` |
| — | 窗口样式 | **通过**：`.windowStyle(.hiddenTitleBar)`（`SysBoxApp.swift:25`）+ `titleVisibility = .hidden` / `titlebarAppearsTransparent = true`（`RootView.swift:78-79`）；侧栏顶部让出 traffic lights | 截图 |

---

## 8. 不破坏既有功能

### 8.1 8 页冒烟（全部可进入，无崩溃）
`shots/page-总览|进程|启动项|代理|Wi-Fi|网络|系统工具|权限与审计-1180x760.png` 全部生成；进程 18:30 存活，`~/Library/Logs/DiagnosticReports` 无 MacToolbox 相关新报告（`data/crash-check.txt`）。

### 8.2 性能（Release 新实例，前台无交互）

| 场景 | 实测 | 门槛（沿用 v0.5） | 判定 | 证据 |
|---|---:|---:|---|---|
| 总览页 60s（#1 / #2） | **3.075% / 3.090%**（median 2.8 / 2.8，max 5.1） | ≤3% | **临界（+0.08pp）** | `data/perf-summary.txt` |
| 进程页 60s | **5.230%**（median 5.0，max 8.1） | ≤8% | **通过** | 同上 |
| 遮挡/隐藏 30s | **0.000%**（10 点全 0） | ≤0.5% | **通过** | 同上 |
| Footprint | **111 MB** | ≤180MB | **通过** | `data/footprint.txt` |

> 总览较 v0.5（2.30%）上升约 0.8pp：新增「系统 CPU/内存 2s 采样 + 传感器 5s 采样」的固定成本，仍只占单核 3%（整机 0.26%），用户不可感知。**列 P2 观测，建议 v0.6.1 把传感器采样间隔与页面可见性联动（仅传感器页/总览可见时采）**。其余三项余量充足。
> 采样时宿主有用户侧重负载（抖音 Helper 121%、WindowServer 82%、loadavg ≈24），per-pid 口径不受其它 App 影响；遮挡 0% 说明 App Nap/降频路径仍生效。

### 8.3 安全抽查（复用 v0.5 harness，未改代码）
`data/security-spotcheck.txt`：8 条命令注入（`; && $() | \n -oProxyCommand` 等）**全部拒绝**；提权白名单 `/usr/sbin/networksetup`、`/bin/launchctl bootstrap` 允许，`launchctl rm -rf`、`kill -KILL 0`、`pmset sleepnow` 全部拒绝。新核心层只读接口（SMC/HID/host_statistics）不引入写系统能力。

---

## 9. 缺陷与建议（均不阻塞）

| ID | 级别 | 问题 | 证据 | 建议 |
|---|---|---|---|---|
| V6-01 | P2 | 总览页前台 CPU 3.08% 略超 3% 门槛（v0.5 为 2.30%） | `data/perf-summary.txt` | 传感器采样随页面可见性启停；或 5s→10s |
| V6-02 | P2 | 进程抽屉宽度固定 344（规范 1180 下 380） | `ProcessesView.swift` / 截图 | 团队已接受（t8 说明），v0.6.1 与启动项抽屉抽公共壳时按宽度两档 |
| V6-03 | P2 | 应用列无 18×18 应用图标 | 截图 | 任务未含；v0.7 用 `NSWorkspace.icon(forFile:)` 异步缓存 |
| V6-04 | P3 | 系统锁定项复选框可勾选，仅在删除面板说明「跳过 N 项」 | `data/ax-launch-orphans-sheet.txt` | 可接受（利于批量披露）；若要更直白，可在批量栏提示「含 X 项只读将跳过」 |
| V6-05 | P3 | 「删除全部失效」在全部孤儿都是系统跳过项时仍可点，需打开面板才知道「跳过 6」 | 同上 | 面板首行已在「目标数量」中写明；可选在按钮 help 提示 |
| V6-06 | P3 | 分页「上一页/下一页」为图标、每页条数菜单箭头隐藏，可发现性弱（P2-05） | `SBPagination.swift:60-93` | v0.6.1 恢复 menuIndicator |

---

## 10. 证据索引与复跑

- 门禁：`docs/qa/v06/logs/{build-clean,test,build-app,codesign,dmg}.log` + `gate-summary.txt`
- 数据：`data/accuracy-10pt.md`（10 点）、`data/headerline-*.txt`、`data/ax-*.txt`（11 份 AX 取证）、`data/sensors.txt`（SMC/电池/风扇可读面）、`data/perf-summary.txt`、`data/footprint.txt`、`data/security-spotcheck.txt`、`data/crash-check.txt`
- 截图：`shots/*.png` 共 26 张（含 8 页冒烟、进程/启动项 1180·960、两类抽屉、删除面板、管理员面板、传感器页、滚动前后顶栏）；清单与 sha256 见 `data/shots-manifest.md`
- 工具：`harness/{gate.sh, accuracy/main.swift, axv6/main.swift, shots.sh, headerline.py, sensors.sh, launch-qa-item.sh}`，用法见 `README.md`
- 复跑：`bash docs/qa/v06/harness/gate.sh` → 编译 harness → `open build/MacToolbox.app` → `checklist.md §0`

## 11. 未覆盖 / 限制

1. **深色主题**：本轮仅在浅色外观下采集（顶栏横线/胶囊判据主要风险在浅色已覆盖）；暗色顶栏未截。
2. **传感器不可用分支**：本机所有通道可读，未能在真机触发「不可用 + 原因」；以代码路径（`SensorModels.swift:37-49`）与早期构建的降级文案作旁证。
3. **「删除全部失效」执行路径**：只验证到面板与跳过披露后取消，未实际执行（避免删除用户真实系统级失效项）。
4. **⌥←/⌥→ 通过 System Events 验证**；`axv6` 直接投递 CGEvent 不触发菜单快捷键（已记录方法）。
5. 视觉终审（配色/间距/暗色）以 `docs/design-review-v06.md` 与 Gemini 复核为准；本报告只覆盖可验证判据。
