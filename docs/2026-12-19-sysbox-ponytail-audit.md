# SysBox · Ponytail 全仓质量体检（Gemini）

- 生成时间：2026-12-19 17:34 (UTC+8)
- 来源：Gemini 网页版 / ask / Helium + 思考高
- 会话：https://gemini.google.com/app/c8b47e3e00785922
- 仓库：https://github.com/wengbaby/sysbox-macos-toolbox
- 说明：Gemini **无法直接抓取 GitHub 链接**（抓取失败/未索引），因此按用户要求改用仓库快照上传审计：`sysbox-repo.zip` + `sysbox-audit-bundle.txt` + `part2a-core-security-state.txt` + `part2b-services-tests.txt`（HEAD 331312f）。
- 口径：ponytail `/ponytail-audit`：先映射仓库，再按正确性→安全→真实负载稳定性→测试→性能→精简；不改文件。

## 领队采用结论（摘要）

- **P0（已接通 UI 路径）= 0**；但 `LaunchItemService.togglePrivilegedItem` 若未来接入系统级启停，会升级为本地提权 P0。
- 最高优先级修复：`runPrivilegedBatch` 的 `;` → `&&` + 错误脱敏；`sbReadTextFile`/`sbReadLogTail` 软链/FIFO/大小上限；`togglePrivilegedItem` 加固；PID 复用 fail-closed；代理/DNS 预读失败禁止伪造 `.direct`/DHCP；InputValidator 边界；Wi-Fi 阻塞调用移出主线程；代理变更串行化；文件权限 0600。
- UI 侧高价值项：DNS 编辑默认全选风险、`confirmed: true` 绕过预确认、信道图柱宽单位、ProxyView `impacts[2]` 覆盖、ProcessesView `willSet` 滞后读取。
- 该报告是审计意见，不等同于已验证漏洞；`Not checked` 项需补证据。

---

# 一、UI / App 层审计

### 读取范围说明（关键前置）

本次附件 `sysbox-audit-bundle.txt` 已成功读取，但文本在 **`Sources/MacToolboxApp/Features/Proxy/SBPortProbe.swift` 约第 43 行（共 73 行）处被截断**。实际可见内容为：

* 完整 `DIRECTORY TREE`、`AGENTS.md`、`Package.swift`、`README.md`、`Resources/Info.plist`
* 23 个完整 Swift 文件（`MacToolboxApp/Components/` 8 个、`DesignSystem/` 3 个、`Features/Access` / `LaunchItems` / `Network`（5 个）/ `Overview`（2 个）/ `Processes` / `Proxy/ProxyView.swift`）
* 截断文件：`SBPortProbe.swift`（仅前 ~42 行）
* **未读到（被截断）**：`Sources/MacToolboxCore/` 全部 40 个文件、`Sources/MacToolboxApp/Shell/` 全部 8 个文件、`SettingsView` / `ToolsView` / `WiFiView` / `FeatureComponents.swift`、`Tests/MacToolboxCoreTests/` 全部 5 个文件、`scripts/build_app.sh`、`scripts/build_dmg.sh` 及 `docs/` 下各报告[cite: 2]。

因此，本报告是对**已可见 App/UI/DesignSystem/配置层（约 8,300 行）与全仓目录树**的真实审计；所有需要落到 `MacToolboxCore` / `Tests` / `scripts` 才能拍板的项均已明确标注，绝不猜测或编造未读源码的行号。此外，附件正文不含行号前缀，短文件行号精确，600–890 行长文件的行号按文本计数可能有 ±3–5 行误差，每条均同时给出精确符号名以便定位。

**总评（Verdict）**：可见 UI/组件层架构与视觉工程质量较高（零外部依赖、有独立的 `OverviewModel` 防抖优化、大量诚实降级文案与可访问性标签），但**仍存在多个真实正确性/跨服务覆盖/权限预确认绕过与主线程 I/O 问题**；由于安全最核心的 `MacToolboxCore/` 未读到，**暂不能给出全仓放行（Release-ready）结论**，需补传 Part 2 后完成 P0 安全闭环。

---

### 1. 仓库映射（模块 / 入口 / 测试 / 构建）

* **包清单与语言模式**：`Package.swift` 声明 `swift-tools-version: 6.0`、`defaultLocalization: "zh-Hans"`、`.macOS(.v14)`、**零外部依赖**，但显式降级为 `swiftLanguageModes: [.v5]`。
* **模块划分（目录树）**：
  * `MacToolboxCore`（library，40 个 Swift 文件，`Sources/MacToolboxCore/`）：`Audit/`（1）、`Core/`（`InputValidator.swift`、`SystemCommand.swift`）、`Demo/`（1）、`Models/`（8）、`Services/`（25，含 9 个 `*Parser.swift`）、`Settings/`（1）、`State/`（`ToolboxStore.swift`、`ToolboxStore+Actions.swift`）。
  * `MacToolboxApp`（executable，35 个 Swift 文件，`Sources/MacToolboxApp/`）：`Shell/`（8，入口含 `SysBoxApp.swift`、`AppModel.swift`、`RootView.swift`、`WindowActivityMonitor.swift`、`MenuBarPanel.swift`、`CommandPalette.swift`）、`DesignSystem/`（3）、`Components/`（8，含 `Charts/SBCharts.swift`）、`Features/`（16，覆盖 8 大模块与共享组件）。
* **测试**：`Tests/MacToolboxCoreTests/` 仅 5 个核心层测试文件；无 `MacToolboxAppTests` 或 UI/ViewModel 测试目标。
* **构建与资源**：`Resources/Info.plist`（Bundle ID `com.sysbox.mactoolbox`，v0.5.0 / build 1，`LSMinimumSystemVersion` 14.0）；打包脚本 `scripts/build_app.sh`、`scripts/build_dmg.sh`；目录树中无 `.github/` CI 配置、无 `*.entitlements` 文件。
* **文档与工程辅助**：`AGENTS.md`、`README.md`、`docs/` 含 PRD、业务/技术架构、设计/动效规范、QA/复验报告、Gemini 评审与 QA harness；目录树同时包含 `.trellis/`（含 `.pyc`）、`.codegraph/codegraph.db*`、`build/MacToolbox.app/`[cite: 2]。

---

### 2. P0 / P1 / P2 / P3 问题表

#### P0（阻断级）
* **已读范围：未发现已确认 P0**（未在已读 SwiftUI/配置代码中看到可直接触发 RCE、启动必崩或静默永久损毁系统数据的路径）。
* **重要盲区**：本仓最可能出现 P0 的路径（`SystemCommand.swift` 的 `osascript` / shell 转义、`InputValidator.swift` 参数/选项注入、`LaunchItemService.swift` `O_NOFOLLOW`/废纸篓越界、`ProcessController.swift` 杀进程前 PID 身份校验、`ProxyService.swift` 写入失败回滚损坏）全部位于被截断的 `MacToolboxCore/`，详见第 7 节 `Not checked`。

#### P1（高优先级：正确性 / 权限一致性 / 性能回归 / 并发盲区）

| 编号 | 文件:行号（符号） | 问题 | 触发场景 → 错误结果 | 修复建议 | 不修后果 |
|---|---|---|---|---|---|
| P1-1 | `Features/Overview/OverviewView.swift:~340` (`cycleProxy`)；`Features/LaunchItems/LaunchItemsView.swift:~266` (`toggle`)；`Features/Processes/ProcessesView.swift:~503` (`actionsSection`) | 权限预确认边界被绕过：多处写操作直接传 `confirmed: true` 或无确认弹窗直接执行，与 `AccessAuditView` 声明的“L1 需应用内预确认 / L2 需预确认”矛盾 | 总览点「切换代理方案」直接调用 `applyProxyProfile(..., confirmed: true)` 弹出系统提权框，跳过影响清单/快照说明；进程页点「挂起」对非当前用户进程直接触发 `SIGSTOP` 与系统授权；启动项开关无预确认直接启停 | 统一走 `SBConfirmSheet` 预确认（或明确修改 `AccessAuditView` 权限等级定义并区分 L1 即时可逆动作与 L2 系统级写入）；切勿在 UI 侧硬编码 `confirmed: true` 跳过确认层 | 用户误触即可切换系统代理或挂起关键进程（如终端父进程），且“先预览影响再动手”的核心安全承诺失效 |
| P1-2 | `Features/Network/NetworkDNSTab.swift:~310–316` (`DNSEditSheet.onAppear`) | DNS 编辑弹窗默认**全选所有已启用服务**，却只预填 `services.first` 的 DNS 服务器 | Wi-Fi 使用 DHCP（空），以太网/VPN 设了内网 DNS `10.0.0.1`；用户打开「编辑 DNS…」只改 Wi-Fi 未留意全选框 → 提交时把以太网/VPN 的自定义 DNS 覆盖成 Wi-Fi 配置或清空为 DHCP | 默认仅勾选 `defaultRoute` 对应服务（或默认全不选要求手选）；多选且各服务 DNS 不一致时，输入框置空并提示「所选服务当前配置不同」 | 多网卡/VPN 用户极易一键破坏内网 DNS 解析 |
| P1-3 | `Components/Charts/SBCharts.swift:~488, 545–567` (`SBChannelChart.body` / `channelSpan`) | 信道拥塞图柱宽单位错误：分子 `ap.widthMHz`（MHz），分母 `channelSpan`（信道编号跨度） | 2.4 GHz 下 20 MHz 算出 `20/15 = 133%` 图宽（所有 AP 柱被裁剪成铺满整图）；5 GHz 80 MHz 算出 `80/200 = 40%`（真实约 `11%`，放大 ~3.6×）；6 GHz 160 MHz 算出 `66.7%`（真实约 `13.8%`，放大 ~4.8×） | 将频宽换算为信道跨度（5 MHz/信道，如 `CGFloat(ap.widthMHz) / 5.0 / channelSpan` 并对齐实际轴跨度 14/145/232），删除无用的 `widthMHz` 参数 | Wi-Fi 信道拥塞图严重失真，用户无法判断哪条信道真正空闲 |
| P1-4 | `Features/Proxy/ProxyView.swift:~539–542` (`askApplyDraft`) | 端口预检失败时用 `impacts[2] = ...` **覆盖删除**了「前后差异」条目 | 目标代理端口未启动（恰恰是最需要核对配置的场景）→ 确认弹窗里「前后差异」整行消失，被「端口预检」替换 | 改为 `impacts.append(...)` 或 `impacts.insert(..., at: 3)` | 用户在最易配错的场景下看不到代理到底改了什么字段 |
| P1-5 | `Features/Processes/ProcessesView.swift:~8, 40–45, 83–88` (`ProcessesView.body` / `refreshRows`) | Combine `willSet` 时序错位 + 全量订阅 `ToolboxStore` | `@Published` 在赋值**前**发通知，`.onReceive(store.$processes)` 内调用 `store.visibleProcesses` 读到的是**上一拍旧数组**（依赖 `processSummary` 赋值顺序才可能掩盖）；同时整页 `@EnvironmentObject store` 导致电池/网络/审计任意字段变更都重算进程视图 | 改为在 `refreshRows(from: samples)` 中直接使用回调参数，或迁出为类似 `OverviewModel` 的防抖快照模型；停止整页订阅 `ToolboxStore` | 数据滞后一拍（甚至首帧空表），且在大列表页引入无效重绘、削弱之前 D-01 优化效果 |
| P1-6 | `Features/Processes/ProcessesView.swift:~50, 537–565, 580–605` | UI 侧进程身份只按 `Int32` PID 跟踪，未绑定 `(pid, startTime)` | PID `1234` 退出并被新进程复用 → 检查器/ `cpuHistory` 曲线混入两个不同进程的数据，挂起/终止确认框虽展示旧快照信息但动作仍以 PID 为键发往核心层（核心层是否二次校验需查 `ProcessController.swift`） | UI 选中态、曲线字典与确认请求统一以 `(pid, startTime)` 结构体为键；跨刷新发现 `startTime` 变化即清空历史并提示「进程已更换」 | 高负载短命进程场景下可能看错进程曲线或误操作复用的 PID |
| P1-7 | `Features/LaunchItems/LaunchItemsView.swift:~24, 249, 283, 385, 446, 459, 496` | 主线程同步文件 I/O + 签名缓存永不失效 + 启停语义文案矛盾 | ① 点击导出 plist / 看日志尾 200 行及渲染检查器时，在主线程调用 `sbReadTextFile` / `sbReadLogTail` / `fileExists` / `isReadableFile`，若路径在慢速网络盘或 FIFO 会卡死 UI；② `signatureCache` 在刷新后不清空，可执行文件被替换仍显示旧签名；③ 行开关称「切换加载与自启动状态」，检查器按钮称「临时停止（bootout）/ 仅本次会话停止；重启后恢复自启动」 | 所有文件存在性/读取/尾读移至 `Task.detached` 或后台 actor（并在 Core 核实 `S_ISREG` + `O_NOFOLLOW` + 大小上限）；`refreshLaunchItems` 后清空或按 `(path, mtime)` 失效 `signatureCache`；统一行开关与检查器对 `bootout` vs `disable` 的文案 | 慢速/异常路径冻结界面、误判被篡改二进制的签名状态、用户误以为关闭开关已永久禁自启 |
| P1-8 | `Package.swift:1, 31` | Swift 6 工具链却降级至 `swiftLanguageModes: [.v5]`，且无 App/UI 测试目标 | 编译器跳过严格并发数据竞争检查（例如 `SBFormat` 全局 `DateFormatter`、非隔离闭包、跨线程状态）；`MacToolboxApp` 35 个文件无任何单元测试 | 逐步开启 `StrictConcurrency`（如 `swiftSettings: [.enableExperimentalFeature("StrictConcurrency")]`）并最终切回 `.v6`；新增 `MacToolboxAppTests` 覆盖 `OverviewModel`、`SBChannelChart` 坐标换算、代理校验/差异与 DNS 表单逻辑 | 潜在数据竞争与 UI 业务回归无法在编译期和 `swift test` 中暴露 |

#### P2（中优先级：错误处理 / 数据口径 / 稳定性 / 性能）

| 编号 | 文件:行号（符号） | 问题 | 触发场景 → 错误结果 | 修复建议 | 不修后果 |
|---|---|---|---|---|---|
| P2-1 | `ProxyView.swift:~584`；`NetworkDNSTab.swift:~169`；`OverviewView.swift:~370`；`ProcessesView.swift:~602` | 四处用 `result.message.contains("取消")` 判断用户取消授权 | 真实失败或部分回滚文案只要包含「取消」二字（如「已取消回滚，原配置可能不一致」），回调返回 `nil`，确认 Sheet 静默关闭且不显示错误 | 在 `ActionResult` 中增加强类型状态枚举（如 `outcome: .success / .cancelled / .failed`）替换字符串匹配 | 真实系统写失败可能被吞没，用户以为操作已正常取消 |
| P2-2 | `Features/Proxy/ProxyView.swift:~276–278, 352–370, 657–666` | 代理编辑/摘要多处逻辑漏洞：① 未判断 `http.enabled` 即显示「HTTPS 同 HTTP」；② 仅启 HTTPS 且 `httpsSameAsHttp == true` 时隐藏了全部 Host/Port 输入框；③ `probeTarget()` 只探测 1 个协议 | HTTP 关闭 + HTTPS 开启且默认端口一致 → 摘要误报「HTTPS 同 HTTP」且无输入框可填；HTTP 可达而 SOCKS 死端口 → 预检仍显示「可达」 | ① 条件补上 `config.http.enabled`；② HTTP 关闭时强制关闭 `httpsSameAsHttp` 或渲染 HTTPS 字段；③ 预检并发探测所有已启用协议端点并分别标状态 | 配置界面出现不可编辑死角与误导性「可达」结果 |
| P2-3 | `Features/Proxy/ProxyView.swift:~111, 446` | ① `overrideExternalChange` 在 `activeProfile == nil` 时盲选 `store.proxyProfiles.first`；② `portBinding` 用 `isNumber`（含 Unicode 数字）过滤 | 外部修改代理后用户正在编辑第 2 个方案，点「以我的方案覆盖」预填的是第 1 个方案；输入 `①`/`²` 时 `Int(...)` 返回 `nil` 把端口清零 | ① 优先使用 `selectedProfileID` 对应方案或弹出选择；② 改用 `\.isASCII && \.isNumber` 并处理超范围输入 | 覆盖到非预期方案、输入字符异常导致端口重置 |
| P2-4 | `Features/Proxy/ProxyView.swift:~161, 294` | `summaryCard` 与 `exportProfiles()` 原样展示/导出 `pacURL` | 企业/自建 PAC URL 含查询参数令牌（`?token=xxx`）时，在界面和导出 JSON 中明文暴露 | 摘要默认隐藏查询串（悬浮/点击展开），导出前脱敏或显式提示「PAC URL 可能含查询令牌」 | 截图或导出文件时可能泄露代理认证/订阅令牌 |
| P2-5 | `Features/Network/NetworkDNSTab.swift:~27–29, 184–200` | ① `asyncAfter(0.35)` 硬编码串联两个 `.sheet`；② `FlowText` 固定每行 3 项且 `id: \.self` | 系统卡顿或切页时第二个确认弹窗被 SwiftUI 丢弃或滞后弹出；380pt 窄卡内 3 个 IPv6 地址横向溢出；重复 DNS 条目产生 duplicate `ForEach` ID | ① 用单一枚举驱动 sheet 或 `.sheet(isPresented:onDismiss:)`；② 用真实 `Layout` 流式布局，改用 `enumerated()` 索引作 ID | DNS 确认弹窗偶发失灵、IPv6 布局裁切与 SwiftUI 更新异常 |
| P2-6 | `Features/Network/NetworkInterfacesTraffic.swift:~104, 176, 194` | ① 流量页标题写默认路由接口名（如 `en0`），数字却是全部接口汇总；② `Int64(store.latestThroughput.totalRxBytes)` 若底层为 `UInt64` 存在溢出陷阱；③ `"/\(first.netmask)"` 疑似把点分掩码拼成 CIDR | 多网卡/VPN 并行时标题与读数口径冲突；计数器异常/超大值触发 `Int64` 溢出 crash；出现 `192.168.1.2/255.255.255.0` | ① 标题改为「全部接口汇总（默认路由 `en0`）」；② 直接调用 `SBFormat.bytes(Double(totalRxBytes))`；③ 核查 `NetworkModels` 若为点分掩码则转为前缀长度或去掉 `/` | 数据口径误导用户、极端情况下触发整数转换崩溃 |
| P2-7 | `Features/Overview/OverviewView.swift:~163–175`；`DesignSystem/DesignTokens.swift:~323–331` | ① 总览 `netCard` 下行写死 `/ 1024` + `"KB/s"`（上行用 `SBFormat.rate`）；② `SBFormat.bytes` 全站按 1024 进位却用 `GB/TB` 十进制单位 | 50 MB/s 下载显示 `51200.0 KB/s`；1 TB SSD 在 macOS Finder/磁盘工具显示 1 TB，在 SysBox 显示约 `931.3 GB` | ① 下行统一改用 `SBFormat.rate`；② 区分磁盘十进制（1000 进位 `GB`）与内存二进制（`GiB` 或说明口径） | 大流量读数失控、与 macOS 系统盘容量对不上引发信任质疑 |
| P2-8 | `Components/SBFeedback.swift:~185–207` (`SBSkeletonBlock`) | 读取了 `@Environment(\.sbWindowActive)` 但**从未参与逻辑** | 窗口被遮挡/最小化且页面仍停留在骨架态时，`SBMotion.shimmer` 的 `repeatForever` 动画持续运行 | 在 `onAppear` 和 `onChange(of: windowActive)` 中仅当 `!reduceMotion && windowActive` 时启动动画，否则置静 | 后台/遮挡窗口可能残留无意义的合成器动画功耗 |
| P2-9 | `Components/SBToast.swift:~284–294` (`ToastProgressBar`) | 悬停暂停时 `pause()` 将 `deadlines[id]` 置 `nil` 而保留 `totals[id]`，进度条直接归零而非冻结；且 10 Hz `TimelineView` 持续重绘 | 鼠标移到带动作 Toast 上时，底部进度条瞬间清零，与注释「hover 暂停时进度冻结」不符 | `pause()` 保留暂停时的 `remaining` 并在 `ToastProgressBar` 中优先读取；或改用单个 SwiftUI `.linear` 动画替代 `TimelineView` 轮询 | 交互反馈失真且多出 10 Hz 刷新开销 |
| P2-10 | `Components/SBControls.swift:~28, 228–239` (`SBStatusKind` / `SBToggle`) | ① `SBToggle` 在 `onChange` 里先把 `pulse = true` 立刻又 `withAnimation { pulse.toggle() }` 变回 `false`，条件挂载的环瞬间消失（动画失效）；② `SBStatusKind.accent.bg` 硬编码 `.light` | 开关脉冲视觉从未完整播放；深色模式下 `.accent` 徽章底色透明度偏浅（0.072 vs 0.096） | 将显示态与动画进度拆成两个状态（或 `0 → 1` `progress`）；在 `SBStatusBadge` 中读取 `@Environment(\.colorScheme)` | 无效动画代码、深浅色令牌不一致 |
| P2-11 | `Features/Network/NetworkDiagnosticsTab.swift:~179–184, 230–242` | Ping 运行态提示行读取当前可编辑的 `trimmedPingTarget` / `pingCount` 而非发起时快照；Ping/DNS 任务未保存句柄、切页不取消 | Ping `1.1.1.1` 运行中用户把输入框改成 `8.8.8.8`，状态栏立刻撒谎称正在 Ping `8.8.8.8` | 启动时保存 `activePingTarget`/`activePingCount`；保存 `Task` 并在 `onDisappear` 取消（若底层支持中断）或明确禁用编辑 | 状态文案错位，后台堆积无用探测任务 |
| P2-12 | `Features/Access/AccessAuditView.swift:~170, 347–350` | ① `askClearLog()` 永远返回 `nil`，不检查文件删除是否失败；② 权限说明称「参数数组 + 单引号转义」，概念自相矛盾 | `audit-log.jsonl` 无写权限/被锁定时点清除仍直接关窗假装成功；单引号转义暗示底层实际仍拼接了 shell 字符串 | `clearAuditLog()` 返回 `Result`/错误并回传 `SBConfirmSheet`；核查 `SystemCommand.swift` 后修正文案与真实执行机制 | 删除失败无感知；安全说明掩盖了真实 shell 执行边界 |
| P2-13 | `Features/Network/NetworkView.swift:~43–47, 71–75` | 刷新按钮与 `refreshToken` 串行 `await refreshNetwork()` → `refreshRoutes()` → `refreshPorts()` | 三条独立只读命令耗时累加（尤其 `lsof` 偏慢时拖慢整体刷新） | 改用 `async let` 并发触发三个只读刷新（若 `ToolboxStore` 允许） | 手动刷新感知延迟变高 |
| P2-14 | `Features/LaunchItems/LaunchItemsView.swift:~28–47, 56, 149–174` | `body` 内执行 7 次遍历筛选 + `localizedCaseInsensitiveCompare` 排序；`isScanning` 定义未用，首屏加载显示空圆角容器 | 数百个 LaunchAgent/Daemon 下每次键入/悬停反复扫描排序；首次进入闪过空框 | 按 `store.launchItems` 与筛选条件缓存派生结果（仅变化时重算）；`isScanning` 时渲染骨架屏 | UI 交互开销偏高、冷加载视觉闪烁 |
| P2-15 | `Features/Processes/ProcessesView.swift:~115–120, 540–550, 568, 682` | ① `copyWithToast` 只复制不弹 Toast；② `handlePendingPID` 在 PID 已存在时不清除筛选（行可能被过滤掉看不见）；③ 每次切回进程页都重跑 1–2s `nettop`；④ CPU mini 条在单核口径下硬除以 `100.0` | 复制 PID/路径无反馈；从端口页「跳转进程」被当前搜索词挡住看不到目标；切换 tab 反复启动 `nettop`；`120%` 与 `800%` 条宽一样 | ① 补上 `toasts.show(...)`；② 先检测目标是否在 `rows` 中，不在则清筛选；③ 给 `nettop` 加最小冷却时间；④ 单核模式按当前可见最大值或标注截断 | 核心高频路径体验受损、切页引入额外 `nettop` CPU 开销 |
| P2-16 | `Components/SBConfirmSheet.swift:~60, 170–190` | 缺少 `.interactiveDismissDisabled(busy)`，且 `@FocusState private var cancelFocused` 未绑定 | 提权/删文件执行中用户按 Esc 可能关掉弹窗（任务仍脱轨执行）；危险弹窗默认焦点不在「取消」上 | 加上 `.interactiveDismissDisabled(busy)` 并将 `cancelFocused` 绑定到取消按钮在 `onAppear` 默认聚焦 | 误触回车可能确认危险操作、执行中失联状态 |
| P2-17 | `Features/Overview/OverviewModel.swift:~69–82`；`OverviewView.swift:~274, 313` | `start()` 的 3 个启动补采 `Task` 未保存并在 `stop()` 取消；`debounce(100ms)` 在持续高频变更下可能饥饿；`OverviewView` 有 2 处绕过 `snap` 直读 `store` | 快速来回切总览会叠加重复补采刷新；高频 `objectWillChange` 间隔 <100ms 时读数延迟刷新 | 保存并取消补采 `Task`；评估改为 `throttle(for: .milliseconds(150), latest: true)`；统一走 `snap.proxyProfiles` 与 `snap.settings.sleepInhibitMinutes` | 边界情况下刷新滞后或重复计算 |
| P2-18 | `DesignSystem/DesignTokens.swift:~212–218, 346–348` | `SBShadowModifier` 使用 `AnyView` 包装每层阴影；`SBFormat.rssi` 无条件取负并拼 `−\(abs(value)) dBm` | 全站每张卡片和表格失去 SwiftUI 静态类型标识（增加 diff 开销）；`rssi == 0` 或异常正值被显示为 `−0 dBm` | 用 `@ViewBuilder` 分支替代 `AnyView`；`rssi` 仅对负值格式化，非负显示 `—` | 影响列表/卡片刷新效率、异常 RSSI 掩盖传感器/API 错误 |

#### P3（低优先级：精简 / 规范 / 工程卫生 / 文档）

* **动效令牌与 `reduceMotion` 漂移**：`SBChip`（`SBControls.swift:~176`）与 `SBToastCenter.show/dismiss/dismissAll`（`SBToast.swift:~85, 102, 109`）未遵守 `reduceMotion`；`SBGaugeRing`（`SBCharts.swift`）和 `ProcessesView`（`0.2` / `0.8`）硬编码动画时长。建议统一走 `SBMotion.resolve`。
* **图表微缺陷**：`SBLineChartView`（`SBCharts.swift`）同时用了 `.trim` 和 `.mask { GeometryReader }` 双重裁剪，可删掉 `.mask` 省一次离屏遮罩；`SBLineChartView.hoverCard` 与 `SBChannelChart.apTooltip` 缺 `.allowsHitTesting(false)`，鼠标滑入提示框会触发底层 `onHover(false)` 造成闪烁。
* **死代码 / 冗余代码（精简）**：
  * `SBButton.swift:~55`：`isLoadingLike ? 1 : 1` 与 `0.45 : 0.45` 冗余三元。
  * `SBToast.swift:~91`：`toasts.append(item)` 后无用的 `item.onAction = onAction`。
  * `NetworkInterfacesTraffic.swift:~12–13`：未触发的 `@State private var preview` 与 `.sheet(item: $preview)`、未用的 `reduceMotion`。
  * `NetworkRoutesConnections.swift:~74, 88, 161`：空转 `ScrollViewReader`、`EmptyView()` overlay、未用 `@State private var showAll`。
  * `ProxyView.swift:~277, 505`：重复的 `config.https.enabled` 条件判断与 `Task`（已继承 `@MainActor`）内多余的 `await MainActor.run`。
  * 疑似未用组件（**需核查未读视图后才能确认删除**）：`SBSecureField`（`SBControls.swift`）、`SBNumericText.swift`、`SBStaticCardHoverModifier`（`SBCard.swift`）。
* **重复映射逻辑**：`AuditResult` 颜色/徽章在 `OverviewView.auditColor` 与 `AccessAuditView.auditRow` 各写一遍；`SBStatusKind` 前景色在 `SBConfirmSheet` 与 `AccessAuditView.permissionCard` 手写三元而未复用 `kind.text`。可收口到扩展属性。
* **本地化与并发准备**：`SBFormat`（`DesignTokens.swift:~349–357`）硬编码 `zh_CN` 且全局 `static let DateFormatter` 在 Swift 6 严格并发下非 `Sendable`（建议改用 `Date.FormatStyle` 或标注 `@MainActor`）。
* **小口径/文案**：`ProcessesView.recordHistory` 存原始 `cpuPercent` 而标题显示 `displayedCPU(sample)`（混用单核/整机口径）；`AccessAuditView:~193`「仅在本次会话保留的条目 + 本地 JSONL 追加」表述冲突；`AccessAuditView` 页面自身无回前台通知监听（需确认 `Shell/` 是否代为触发 `refreshPermissions()`）。
* **文档与仓库卫生**：详见第 6 节[cite: 2]。

---

### 3. 安全专项

仅基于已读源码与 `Info.plist` 做**有证据结论**；底层执行器均在未读的 `MacToolboxCore/` 中：

* **`Process` / 命令执行（待核查核心层）**：已读 UI 层未见直接调用 `Process()`、`system()`、`popen()` 或 `/bin/sh -c`；网络诊断页声称使用 `/sbin/ping` 与 `dig` 参数数组，但真实执行代码（`SystemCommand.swift`、`NetworkInfoService.swift`、`WiFiService.swift`、`LaunchItemService.swift`、`ProcessController.swift`）被截断，**尚未核实是否存在参数前缀注入（缺 `--` 分隔符导致以 `-` 开头的 target 当作选项）或 `osascript` shell 字符串拼接注入**。
* **AppleScript 提权**：`Info.plist` 正确声明了 `NSAppleEventsUsageDescription`；但 `AccessAuditView` 预览文案写着「参数数组 + 单引号转义」，强烈暗示底层仍通过 shell 字符串（如 `do shell script "..." with administrator privileges`）执行。**必须重点审计 `SystemCommand.swift` 对 `\`, `"`, `'`, `\n`, `\r`, `\0` 及环境变量/PATH 的处理与白名单限制**。此外，已读 UI 中 `OverviewView.cycleProxy()`、`LaunchItemsView.toggle()`、`ProcessesView.suspendProcess()` 绕过了应用内预确认 Sheet（P1-1）。
* **输入校验**：已读 UI 在 `NetworkDNSTab`（限制 ≤8 个服务器并调 `InputValidator.isValidDNSServer`）、`NetworkDiagnosticsTab`（调 `isValidDiagnosticTarget`、`isValidDNSType`）、`ProxyView`（调 `config.validate()`、`isValidHost`、`isValidPort`）均有前置校验；`SBPortProbe` 前 42 行也在建立 `NWConnection` 前校验了 host/port。**薄弱点**：`ProxyView.portBinding` 使用 Unicode `isNumber`（P2-3）；`InputValidator.swift` 本体正则表达式、IPv6 zone ID/长度限制及空字节拒绝未读到。
* **路径 / 注入**：`LaunchItemsView` 直接用 `item.plistPath` / `item.standardOutPath` / `item.standardErrorPath` 调 `sbReadTextFile`、`sbReadLogTail` 与 `NSWorkspace.activateFileViewerSelecting`。**未读到** `FeatureComponents.swift` 中这两个读文件函数的实现，必须核查是否校验 `O_NOFOLLOW`、`S_ISREG`（防止打开 `/dev/` 或 FIFO 阻塞）、路径白名单与 512 KB 字节上限。
* **敏感数据**：`ProxyView` 明示不支持代理密码且不写 Keychain，这是诚实的；但 **`pacURL` 若携带查询参数 token 会明文展示并进入导出 JSON**（P2-4）。`AccessAuditView` 声明不记录密码/环境变量明文（实际脱敏规则待核查 `AuditLogger.swift`）。`LaunchItemsView` 只展示 `environmentVariableNames`（仅键名不展示值），做法正确。
* **审计日志**：`AccessAuditView` 展示 500 条 JSONL 落盘与导出/清除功能；UI 侧清除日志时吞掉了底层可能出现的 I/O 错误（P2-12）。`AuditLogger.swift` 的文件权限（是否 `0600`）、目录权限、原子追加与脱敏正则未读到[cite: 2]。

---

### 4. Swift 并发 / 性能专项

* **`@MainActor` 与 Swift 6 并发安全**：`Package.swift` 退回 `.v5` 模式关闭了严格数据竞争校验（P1-8）；`SBFormat` 全局 `DateFormatter` 非 `Sendable`；`SBPortProbe` 采用 `NSLock` + `@unchecked Sendable`（后半段截断，需核查 `withCheckedContinuation` 是否保证超时/cancel 仅 resume 一次）；`SBToastCenter` 正确标记 `@MainActor @Observable`。
* **`Task` 生命周期与泄漏**：
  * `OverviewModel.start()` 创建的 3 个延迟补采 `Task` 未持有句柄取消（P2-17）。
  * `NetworkDiagnosticsTab` 的 Ping/DNS `Task` 未跟踪句柄，切页不会取消或提示仍在运行（P2-11）。
  * `SBToastCenter`、`ProxyView.scheduleProbe()` 与 `SBToggle` 均保存并正确 cancel 了 `Task`。
  * `ProcessesView` 与 `NetworkDNSTab` 中多处 `DispatchQueue.main.asyncAfter` 未在 `onDisappear` 取消（`NetworkDNSTab` 尤为脆弱，P2-5）。
* **轮询与更新频率**：
  * `OverviewModel` 防抖合并了 `ToolboxStore` 变更，方向正确，但 `debounce(100ms)` 在连续发布下存在饥饿风险（P2-17）。
  * `ProcessesView` 仍直接 `@EnvironmentObject` 订阅整个 `ToolboxStore`，且在 Combine `willSet` 时读旧数组（P1-5），每次切回还触发 `nettop` 采样（P2-15）。
  * `NetworkView` 串行刷新三个网络子请求（P2-13）。
  * `ToastProgressBar` 在可见期维持 10 Hz `TimelineView`（P2-9）；`SBSkeletonBlock` 忽略 `sbWindowActive`（P2-8）。
* **内存与主线程布局**：
  * `LaunchItemsView` 在主线程同步读 plist/日志与 `FileManager` 检查（P1-7），并在 `body` 内做 7 遍扫描+排序（P2-14）。
  * `SBShadowModifier` 使用 `AnyView` 擦除卡片/表格类型（P2-18）。
  * `SBSparkline` 与 `SBStorageBar` 使用 `Canvas`（好评，避免网格内 `GeometryReader`）；`SBLineChartView` 仍有双重 `GeometryReader` 裁剪；`SBChannelChart` 在 Wi-Fi 密集环境下为每个 AP 构建 SwiftUI `ZStack` 而非 `Canvas`。
  * `ProcessesView` 在 `tableContainer` 外层仅挂 1 个 `GeometryReader`，每行无 `GeometryReader`，且只为选中 PID 保留最多 30 点 `cpuHistory`，内存控制意识良好[cite: 2]。

---

### 5. 测试覆盖与缺失

* **现有结构**：`Package.swift` 仅配置 `MacToolboxCoreTests`（5 个测试文件，未在本批截断前读到内容，具体断言质量见 `Not checked`）。
* **明确缺失的测试层**：
  * **无 `MacToolboxAppTests`**：全部 35 个 App/UI/ViewModel 文件零自动化测试。已发现的多个 P1/P2（`SBChannelChart` MHz/信道换算、`ProxyView.askApplyDraft` 覆盖 diff、`configSummaryLine` 在 HTTP 关闭时误报、`OverviewView.netCard` 写死 KB/s、`DNSEditSheet` 默认覆盖所有服务、`SBFormat.bytes` 进制、`SBToggle` 脉冲失效）全都在 UI/表示层，**单测可轻松 100% 拦住却没有任何防线**。
  * **缺少状态机/契约测试点**：`ActionResult` 取消枚举替代字符串匹配、进程 `(pid, startTime)` 复用保护、`OverviewModel` 快速切页生命周期、跨服务 DNS 差异合并[cite: 2]。

---

### 6. 构建 / 发布 / 文档 / 工程规范

* **构建与打包**：`Package.swift` 未声明 `resources:`（`Info.plist` / `AppIcon` / `PrivacyInfo.xcprivacy` 无法通过 `swift run` 自动带入，全靠未读的 `scripts/build_app.sh`）；目录树无 `.github/` CI（无自动 `swift test` / `swift build`）；目录树可见 `build/MacToolbox.app/Contents/Resources/PrivacyInfo.xcprivacy`，但 `Resources/` 源目录下并无该文件（推测由脚本内联生成）。
* **签名与分发**：`README.md` 坦诚当前为本地 ad-hoc 签名并提示用户手动 `xattr -dr com.apple.quarantine`；无 `*.entitlements` 文件；正式分发需 Developer ID 签名、Hardened Runtime 与 Notarization。
* **仓库卫生（目录树可见）**：存在 `.trellis/scripts/common/__pycache__/*.pyc`（6 个 Python 字节码）、`.codegraph/codegraph.db*`（含 `-shm` / `-wal` 活文件）、`build/MacToolbox.app/`（以及前轮 zip 中可见 `dist/SysBox-0.5.0.dmg` 4.87 MB、`docs/qa/profiles/` 9.2 MB、`graphify-out/` 9.4 MB）。建议将构建产物、DMG、profile 采样文本、`.pyc`、`.codegraph/*.db*` 加入 `.gitignore` 并移出版本库/快照（注意需区分工作区残留与已 git-track 文件）。
* **文档漂移**：`README.md` 安装命令仍写 `git clone <repo>` 与旧本地目录名 `cd mac工具箱`；`AGENTS.md` 顶部文档索引包含 `docs/2026-12-19-sysbox-gemini-visual-review-2.md`，下方「Gemini 对话索引」表漏列该条目；`AccessAuditView` 的 L1/提权文案与实际调用路径（P1-1、P2-12）不一致[cite: 2]。

---

### 7. 最该先修的 10 项 / 可延后项 / Not checked

#### 最该先修的 10 项（按风险收益排序）
1. **补完 `MacToolboxCore` 安全审计后再发布**（重点核查 `SystemCommand.swift` shell/AppleScript 转义与 `InputValidator.swift`，以及 `ProcessController.swift` / `LaunchItemService.swift`）。
2. **修复 `DNSEditSheet` 默认全选覆盖全部网络服务 DNS（P1-2）**——防止多网卡/VPN 一键毁掉内网解析。
3. **统一预确认边界，移除 UI 侧绕过确认的 `confirmed: true`（P1-1）**——重点是 `OverviewView.cycleProxy()` 与 `ProcessesView.suspendProcess()` / `LaunchItemsView.toggle()`。
4. **修复 `SBChannelChart` 柱宽 MHz ÷ 信道数单位错位（P1-3）**——当前 2.4/5/6 GHz 图表严重失真。
5. **修复 `ProxyView.askApplyDraft` `impacts[2]` 覆盖「前后差异」（P1-4）**与 `configSummaryLine` / `httpsSameAsHttp` / `portBinding`（P2-2/P2-3）。
6. **修复 `ProcessesView` `willSet` 滞后读取 + 拆出轻量快照模型（P1-5）**，并补上 `(pid, startTime)` 身份绑定（P1-6）。
7. **把 `LaunchItemsView` 同步文件 I/O 移出主线程、修复 `signatureCache` 失效并统一 `bootout`/自启动文案（P1-7）**。
8. **用强类型 `ActionResult.outcome` 替换全仓 4 处 `contains("取消")`（P2-1）**，同时让 `AccessAuditView.askClearLog()` 正确透传删除错误（P2-12）。
9. **开启 Swift 6 严格并发诊断并补建 `MacToolboxAppTests`（P1-8）**——优先覆盖上述 UI 层计算与状态逻辑。
10. **修掉明显的数据与弹窗问题**：`NetworkDNSTab` 的 `0.35s` 硬编码 sheet 串联与 `FlowText`（P2-5）、`OverviewView.netCard` 写死 `KB/s` 与 `SBFormat.bytes` 磁盘 1000/1024 口径（P2-7）、`NetworkTrafficTab` 标题接口范围与 `Int64` 转换（P2-6）[cite: 2]。

#### 可以延后的项
* `SBShadowModifier` 去 `AnyView`、`SBLineChartView` 去双重 `.mask`、动效 token / `reduceMotion` 细枝末节（`SBChip`、`SBToastCenter`、`ProcessesView` 硬编码时长）。
* `SBToggle` 脉冲环动画修复、`ToastProgressBar` 悬停冻结（及替代 10 Hz `TimelineView`）、`SBSkeletonBlock` 绑定 `sbWindowActive`。
* `SBCharts` tooltip `.allowsHitTesting(false)`、各视图零散死代码清理（`preview`、`showAll`、`isLoadingLike`、`item.onAction`）、`AuditResult` / `SBStatusKind` 扩展收口。
* `README.md` `cd mac工具箱` / `AGENTS.md` 索引表微调、`SBFormat` 本地化与 `zh_CN` 适配、CI 与 `.gitignore` 清理（建议发布前顺手做了即可，不阻塞功能修复）[cite: 2]。

#### Not checked（本次未读到 / 待补传）
附件在 `SBPortProbe.swift` 第 ~43 行截断，以下全部未检查（**不可视为已通过**）：
* `Sources/MacToolboxApp/Features/Proxy/SBPortProbe.swift`（第 43–73 行）
* `Sources/MacToolboxCore/` 全部 40 个文件（最关键：`Core/SystemCommand.swift`、`Core/InputValidator.swift`、`Audit/AuditLogger.swift`、`Settings/AppSettings.swift`、`State/ToolboxStore.swift`、`State/ToolboxStore+Actions.swift`、`Services/LaunchItemService.swift`、`ProxyService.swift`、`ProxyCommandBuilder.swift`、`ProxyRepository.swift`、`ProcessController.swift`、`ProcessSampler.swift`、`NetworkInfoService.swift`、`WiFiService.swift`、`QuickActionService.swift`、`SystemToolsService.swift`、`PermissionService.swift`、9 个 `*Parser.swift` 及 8 个 `Models/*.swift`）
* `Sources/MacToolboxApp/Shell/` 全部 8 个文件（`SysBoxApp.swift`、`AppModel.swift`、`RootView.swift`、`WindowActivityMonitor.swift`、`MenuBarPanel.swift`、`CommandPalette.swift`、`SidebarView.swift`、`AppModule.swift`）
* `Sources/MacToolboxApp/Features/Settings/SettingsView.swift`、`Tools/ToolsView.swift`、`WiFi/WiFiView.swift`、`Shared/FeatureComponents.swift`（含 `sbReadTextFile` / `sbReadLogTail`）
* `Tests/MacToolboxCoreTests/` 全部 5 个测试文件
* `scripts/build_app.sh`、`scripts/build_dmg.sh` 及 `docs/qa/` 实测/安全探针文档
* 未实际运行 `swift build` / `swift test` / app 实机行为验证[cite: 2]。

> **补完审计的最小方式**：由于单条长文本附件在约 300 KB 左右被截断，建议你把上面未读部分拆成 **2 个 ≤ 200 KB 的 `.txt` 文件**（如 `part2a-core-security-state.txt` 只放 `SystemCommand`、`InputValidator`、`AuditLogger`、`AppSettings`、`ToolboxStore*`、`LaunchItemService`、`Proxy*`、`ProcessController`、`QuickActionService`、`SystemToolsService`、`scripts/build_*.sh`、`FeatureComponents.swift`；`part2b-services-shell-tests.txt` 放剩余 `Services/`、`Shell/`、`Settings/Tools/WiFi` 与 `Tests/`），我即可补齐真正的 P0 安全专项与全仓闭环结论。

---

# 二、核心层 / 服务层 / 测试 / 安全闭环审计

### 总体结论（Verdict）

结合已读的 UI 层（`sysbox-audit-bundle.txt`）与本次补齐的核心层、服务层、构建脚本和全部 5 个测试文件，**已读路径内未发现可直接由外部输入触发的命令注入 / Shell RCE（P0 = 0）**——`SafeProcessRunner` 的 `posixSingleQuote` + `appleScriptEscaped` 双重引用与固定 `PATH` 经逐行验证在语法上是成立的[cite: 3]。

但**距离“安全可靠可放行”仍有多个高风险缺口**，主要集中在 5 类真实问题：
1. **潜在提权与文件越界**：`LaunchItemService.togglePrivilegedItem`（未接 UI 但为 `public` API）缺少符号链接/属主/扩展名校验，`sbReadTextFile` 用 `lstat` 查软链本身大小后跟链读取，`sbReadLogTail` 无 `O_NOFOLLOW`/`S_ISREG`[cite: 3]。
2. **批处理失败静默吞没**：`runPrivilegedBatch` 用 `; ` 而非 `&&` 拼接多条提权命令，前序命令失败会被末尾命令的退出码 0 掩盖[cite: 3]。
3. **静默回退导致配置丢失**：代理与 DNS 在预读快照失败时静默降级为空/`.direct`，回滚时可能直接清空用户原有配置[cite: 3, 4]。
4. **PID 复用防护存在多重漏口**：`sampleSingle` 丢弃了 `libproc` 精确启动时间、`startTime == nil` 直接放行、容差宽达 5 秒、`ProcessGuard` 校旧名不校活名、管理员 `kill` 在密码框等待期间无二次身份校验[cite: 3, 4]。
5. **敏感数据与权限落盘 + 主线程阻塞**：`pacURL` 允许 `user:pass@` 与查询令牌，报错对象 `CommandError.nonZeroExit(executable: joined)` 会泄漏完整命令行；JSON/JSONL 文件无 `0600` 权限；`WiFiService.join` 在 `@MainActor` 同步阻塞 2–15s[cite: 3, 4]。

> **行号说明**：纯文本附件不含行号前缀，表中 `~` 行号按附件内文件正文偏移估算，每条均附精确符号名以便检索定位；前轮已确认的 UI 层问题仅在与核心层产生闭环/修正时并入，未重复展开全部 UI 细节[cite: 2, 3, 4]。

---

### 一、7 项重点核查专项结论

* **1. `SystemCommand.swift`（Process / 提权 / 转义 / 超时 / 输出上限）**：
  * **命令注入（已阻断）**：非提权路径直接传 `Process.arguments`（不经 shell），固定 `PATH=/usr/bin:/bin:/usr/sbin:/sbin` 并替换整个环境字典，无 `DYLD_*` 或 `PATH` 劫持[cite: 3]。提权路径 `posixSingleQuote`（拒 `\0`/`\n`/`\r`，`'` → `'\''`）再经 `appleScriptEscaped`（`\` → `\\`、`"` → `\"`），在 AppleScript 还原后交给 `/bin/sh` 仍保持严格单引号字面量，**无直接 Shell 注入**[cite: 3]。
  * **参数/选项注入（部分漏口）**：`validatePrivileged` 仅细检了 `.launchctl` 的首个子命令和 `.kill` 的信号+`pid > 1`，**未限制 `.networksetup` / `.killall` / `.dscacheutil` / `.pmset` 的参数**（且 `.pmset` 无调用方却进了提权白名单，`.sleep` 混入生产枚举）；`.kill` 也未在执行器层拦截 `ownPID` 或关键系统进程名[cite: 3]。`codesign --verify --verbose=2 path` 缺少 `--`[cite: 3]。
  * **命令拼接与退出码（高危设计缺陷）**：`joined = shellFragments.joined(separator: "; ")`，前序命令失败但末尾成功时 `osascript` 返回退出码 0 且 `do shell script` 吞掉 stderr，上层无法得知部分失败[cite: 3]。
  * **超时 / 取消 / 输出截断**：未接入 `withTaskCancellationHandler`，Swift `Task` 取消后子进程仍跑到超时；进程退出后仅盲等 `usleep(25_000)` 就摘除 `readabilityHandler`，高负载或大输出时可能丢失尾部字节；超过 4 MB（提权 256 KB）静默截断且无 `truncated` 标志[cite: 3]。
  * **错误信息泄漏**：`nonZeroExit(executable: joined, ...)` 把整条拼接命令行塞进 `executable`，`lastPathComponent` 取最后一段会把敏感 URL/参数拼进错误文案并写入审计日志[cite: 3]。
* **2. `InputValidator.swift`（全部用户输入校验）**：
  * **扎实项**：`isValidDNSServer` / `isValidIPv4` / `isValidIPv6` 用 `inet_pton`；`isValidDiagnosticTarget` 校验 `value == target` 且仅允许 IP/主机名（拦截 `;`、`$(...)`、`-c` 等）；`isValidServiceName` 拒绝前导 `-` 与 shell 元字符[cite: 3]。
  * **真实漏口**：`isValidLaunchLabel` 与 `isValidHostname` 的正则使用 `$`（ICU 正则会匹配**末尾 `\n` 之前**），直调 `isValidLaunchLabel("com.foo\n")` 返回 `true`；`isValidBypassEntry` 允许**前导 `-`** 且不检 `value == entry`；`isValidPACURL` 的 `file://` 分支不拒 `host`、不拒 `..`、不校 `.pac`，且 `http`/`https` 允许 `user:pass@` 内嵌凭据，也不拒首尾空白；`parsePort` 用 Unicode `isNumber`；`isExecutableFile` 文档声称"不能是符号链接逃逸目标"，实现却只调用会跟链的 `fileExists` + `isExecutableFile`；`isValidIPAddress` 会静默 trim 空白；`maskSecret` 全仓生产代码零调用[cite: 3]。
* **3. `ProcessController.swift`（PID 复用与二次校验）**：
  * **确实做了二次校验，但存在 5 个缺口**：`sample()` 用 `PROC_PIDTBSDINFO` 取内核微秒级 `startTime`，但 `sampleSingle(pid:)` **只用 `ps` 秒级 `etime` 推算**；容差放宽到 **`5.0` 秒**；`sample.startTime == nil` 时检查被静默跳过（fail-open）；`ProcessGuard.protectionReason` 只检旧快照的 `sample.name`，未重检 `live.name`；L2 提权分支 `privilegedSignal` 在弹出 Touch ID/密码框等待期间若原 PID 退出被复用，`/bin/kill` 会无校验地打向新进程[cite: 3, 4]。此外 `terminateProcessWithEscalation`（公共方法）等待退出仅检 `kill(pid, 0)`，`suspendedPIDs` 仅按 `Int32` 存储且永不清理[cite: 3]。
* **4. `LaunchItemService.swift`（符号链接 / 越界 / 废纸篓 / 系统保护）**：
  * `userAgent` 路径保护较好（`validateUserAgentLocation` 做了双端 `standardizedFileURL` 与 `resolvingSymlinksInPath()` 且用 `trashItem` 可恢复删除），但仍有 TOCTOU 窗口、未拒绝同目录符号链接、未校验解析后的真实扩展名，且对悬空符号链接依赖 `fileExists`[cite: 3]。
  * **`togglePrivilegedItem`（`public`，当前 UI 未调用）是严重潜在风险**：仅校验 `hasPrefix(item.scope.directoryPath + "/")`，无扩展名检查、无 `standardizedFileURL`、无 `resolvingSymlinksInPath()`、无属主/权限检查——一旦 `/Library/LaunchAgents/` 下存在指向用户可写文件的符号链接，调用即以 root `bootstrap` 恶意 plist[cite: 3]。
  * **`LaunchdPlistParser.item`**：先 `Data(contentsOf:)` 整文件读入内存再判定 `<= 2 MB`，无 `typeRegular` 检查[cite: 4]。
  * **`FeatureComponents.swift` 的 `sbReadTextFile` / `sbReadLogTail`**：`sbReadTextFile` 对软链拿到的是目标路径字符串长度（几十字节）从而绕过 512 KB 上限跟链读取任意大文件；`sbReadLogTail` 无 `O_NOFOLLOW`/`S_ISREG`（遇 FIFO 可永久卡死主线程，遇软链可读敏感文件），且按字节截断后 `String(data:encoding:.utf8)` 遇到半个中文字符会直接返回 `nil`[cite: 3]。
  * **`setLaunchItemEnabled` 文案矛盾证实**：Core 实际执行了 `launchctl disable` + `bootout`（**跨重启生效**），而 `LaunchItemsView` 检查器声称「临时停止（bootout），重启后恢复自启动」[cite: 2, 3]。
* **5. `ProxyService.swift`（多服务写入 / 回滚 / 快照 / 凭据日志）**：
  * 正常路径具备「预读 → 单次批量提权 → 回读校验 → 失败自动回滚 → 快照留档」闭环[cite: 3]。
  * **但有 5 个实质漏洞**：① `readConfigurations` / `readConfiguration` 读取失败时静默返回 `.direct`，写入失败自动回滚或手动回滚可能**清空原配置**[cite: 3]；② 提权批次用 `; ` 拼接，部分失败易被掩盖[cite: 3]；③ `setProxyEnabled` 在多服务配置不同时循环调 `apply`（弹 N 次密码框，中途失败无跨服务回滚）[cite: 3]；④ `rollbackLastProxyChange` 用内存数组直接覆盖磁盘快照，可能抹掉并发新增的快照，且 `ProxyService.rollback(to:)` **并未像 UI 承诺的那样在回滚前自动保存当前快照**[cite: 2, 3]；⑤ `ProxyRepository` 静默吞掉写盘错误（`try?`），且 JSON 与 `audit-log.jsonl` 均未设 `0600` 权限，`pacURL` 凭据/令牌可进入文件与错误日志[cite: 3]。
* **6. `ToolboxStore.swift`（并发 / 重入 / 任务取消）**：
  * **`isApplyingProxy` 是普通 `Bool` 无锁/无计数**：并发调用 `applyProxy` / `rollbackToSnapshot` 会提前置 `false`，导致 `ProxyChangeMonitor` 把自家写入误报为外部变更并并发写 `networksetup`[cite: 3]。
  * **`refreshAll()` 未设 `refreshInFlight` 且 9 项串行**：可与 `refreshPeriodic()` 并发重叠，触发 `ProcessSampler.previous` 乱序覆盖导致 CPU% 跳变[cite: 3, 4]。
  * **`clearDemoData()` 漏清 9 个状态字段**（`suspendedPIDs`、`proxyProfiles`、`proxySnapshots`、`externalProxyChange`、`lastProxyError`、`launchItemsError`、`errorMessage`、`lastKnownProxyConfigurations`、`toast`）[cite: 3]。
  * **未跟踪的任务与 `deinit`**：`handleProxyStateNotification()`、`setDemoMode(false)` 均启动了未保存句柄的 `Task`；`ProxyChangeMonitor.deinit` 未同步排空 `queue` 即释放，`passUnretained(self)` 存在并发回调时的 use-after-free 风险[cite: 3, 4]。
* **7. 测试覆盖评估**：
  * 5 个测试文件对解析器、正常/取消/回读不匹配代理状态机、`ShellQuoting` 基础用例、架构读取、电池口径与 `ProcessFilter` 覆盖较好[cite: 4]。
  * **但上述已发现的 P1/P2 缺陷几乎全部处于测试盲区**：`SafeProcessRunner.execute` 零测试；`LaunchItemService` 与 `LaunchdPlistParser` 零测试；`NetworkInfoService.setDNSServers` / `flushDNSCache` 零测试；`InputValidator` 缺 `\n`/前导 `-`/软链/`file://`/URL userinfo/Unicode 数字用例；`ProcessController` 缺 `startTime == nil` / `<5s` 复用 / `live.name` 保护测试；`PMSetBatteryParser` 漏测 `"discharging"`；`PermissionService` 漏测 >32 组；`ProxyChangeMonitor`、`WiFiService`、`QuickActionService`、`sbReadTextFile`/`sbReadLogTail` 及整个 `MacToolboxApp` 层均零测试[cite: 4]。

---

### 二、P0 / P1 / P2 / P3 全仓合并问题表

> 说明：前轮已报告且本次无新证据变化的纯 UI 项（如 `SBChannelChart` 柱宽、`OverviewView` 写死 KB/s、`SBToast`/`SBSkeletonBlock`/`SBShadowModifier`）仅在“最该先修的 10 项”与“可延后项”中统一排序引用，下表聚焦核心层/服务层/构建/测试新发现及闭环项。

#### P0（阻断级）
* **当前已接通 UI 路径：0 项已确认 P0**（未见可直接外部触发的 RCE、启动必崩或静默永久删系统文件）[cite: 2, 3, 4]。
* *注*：`LaunchItemService.togglePrivilegedItem` 的 root 符号链接风险（见 P1-1）如未来直接接入 UI 将立即升级为 **P0 本地提权**[cite: 3]。

#### P1（高优先级）

| 编号 | 文件:~行号（符号） | 问题 | 触发场景 → 错误结果 | 修复建议 | 不修后果 |
|---|---|---|---|---|---|
| P1-1 | `Services/LaunchItemService.swift:~208–241` (`togglePrivilegedItem`) | `public` 方法仅用 `hasPrefix(dir + "/")` 校验系统级 plist，无符号链接解析、无扩展名/目录层级/属主/权限检查 | 未来 UI 或调用方接入 `/Library/LaunchAgents/evil.plist`（指向用户可写 plist 的软链）→ 以 root 执行 `launchctl bootstrap` 加载任意 plist[cite: 3] | 改用 `standardizedFileURL`、`deletingLastPathComponent == dir`、`lstat` 拒绝符号链接、校验 `.plist`、属主为 `root` 且非组/其他用户可写（权限 `0644`/`0600`）[cite: 3] | 一旦启用系统级启停入口即构成 P0 本地提权漏洞 |
| P1-2 | `Features/Shared/FeatureComponents.swift:~107–126` (`sbReadTextFile`, `sbReadLogTail`) | ① `sbReadTextFile` 对软链做 `attributesOfItem`（`lstat`）测得的是软链自身数十字节长度，随后跟链读全文；② `sbReadLogTail` 无 `O_NOFOLLOW`/`S_ISREG` 且 UTF-8 截断丢字 | 用户在启动项检查器导出指向大文件/敏感文件的 plist 软链，或点开指向 FIFO 的日志 → 绕过 512 KB 限制 OOM、泄露 `~/.ssh` 等文件或主线程永久卡死[cite: 2, 3] | 改用 POSIX `open(path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)` + `fstat` 校验 `S_ISREG` 与真实大小后读取，移至后台线程；尾读用 `String(decoding:as:UTF8.self)` 或跳过残缺首字节[cite: 3] | 恶意或异常 LaunchAgent 可冻结界面、耗尽内存或诱导预览敏感文件 |
| P1-3 | `Core/SystemCommand.swift:~215, 248` (`runPrivilegedBatch`) | 多条提权命令用 `; ` 拼接而非 `&&`，且失败时把整条 `joined` 命令行放进 `CommandError.nonZeroExit(executable:)` | 批次中前序命令失败而末条命令成功（如 `dscacheutil` 失败但 `killall` 成功，或前一个 `networksetup` 报错）→ `osascript` 返回退出码 0 且吞掉 stderr，静默误报成功；报错时 `lastPathComponent` 可能泄露 PAC 查询令牌/凭据[cite: 3] | 改用 `&&`（仅对明确允许忽略的命令如 `bootout` 显式加 `\|\| true`）；`nonZeroExit` 的 `executable` 改为固定标签 `"privileged-batch"` 并脱敏 URL[cite: 3] | DNS 刷新/代理多服务写入发生静默部分失败，并可能向 UI/日志泄露令牌 |
| P1-4 | `Services/ProxyService.swift:~56–96`；`Services/NetworkInfoService.swift:~90–134` | 预读代理/DNS 失败时静默回退为空数组或 `.direct`，随后在失败/手动回滚时把它当“修改前快照”写回系统 | 单次 `networksetup -get*` 超时或异常 → 应用失败自动回滚时把用户原本配好的代理/静态 DNS/忽略列表清空成直连/DHCP[cite: 3, 4] | 读取失败抛出明确错误并中止写入，绝不用空/`.direct` 伪造 `pre` 快照[cite: 3, 4] | 系统偶发命令超时会反过来摧毁用户的网络配置 |
| P1-5 | `Services/ProcessController.swift:~29–77`；`Services/ProcessSampler.swift:~128–158` | PID 复用防护 5 重漏口：`sampleSingle` 只用 `ps` 秒级 `etime`（丢失内核微秒 `startTime`）、`5.0s` 宽容差、`startTime == nil` 跳过校验、`ProcessGuard` 只校旧名、`privilegedSignal` 等密码期间无复核 | 短命进程 5s 内 PID 被复用（或调用方传 `startTime == nil`，或 L2 提权输密码期间 PID 复用给新进程/关键服务）→ 终止或挂起错误进程[cite: 3, 4] | `sampleSingle` 同样读取 `PROC_PIDTBSDINFO`；将容差收紧至 `< 0.5s` 且 `startTime == nil` 时 fail-closed 拒发信号；对 `live.name` 再跑一次 `ProcessGuard`；在提权命令内无法原子校验时，至少在 UI 明确披露过渡态限制[cite: 3, 4] | 高负载或管理员操作下存在误杀其他进程甚至关键服务的风险 |
| P1-6 | `Core/InputValidator.swift:~41–46, 74–94, 97–105, 141–160` | 多处校验缺陷：`isValidLaunchLabel`/`isValidHostname` 用 ICU `$`（接受尾随 `\n`）；`isValidBypassEntry` 允许多种奇怪字符及前导 `-`；`isValidPACURL` 允许 `user:pass@`、不校 `file://` host/`..`、静默 trim；`isExecutableFile` 未按注释拦截软链 | 传入 `"com.a\n"`、`"-setwebproxy"`、`"https://u:p@host/p.pac"`、`"file://evil/../../etc/passwd"` 或软链路径均通过校验[cite: 3] | 正则改 `\A...\z` 并禁尾随换行；`isValidBypassEntry` 拒前导 `-` 且要求 `value == entry`；`isValidPACURL` 拒 `userinfo`、要求 `value == text`、`file://` 仅限空/localhost host 且无 `..`；`isExecutableFile` 用 `lstat` 核实 `.typeRegular` 或修正文档边界[cite: 3] | 校验层被绕过，引发选项注入、凭据落盘或与注释安全承诺不符 |
| P1-7 | `Services/WiFiService.swift:~245–270` (`join`, `setPower`, `disconnect`) | CoreWLAN 的阻塞 IPC 调用 `iface.associate(to:password:)`、`setPower` 在 `@MainActor` 同步执行 | 密码错误或 AP 无响应时 `associate` 阻塞 2–15s → 整个桌面窗口冻结无响应（无法取消或切换页面）[cite: 4] | 移入 `Task.detached` / 后台串行队列执行（避免并发访问 `CWInterface`），UI 展示可取消等待态[cite: 4] | 加入 Wi-Fi 失败时主界面直接卡死转圈 |
| P1-8 | `State/ToolboxStore.swift:~34, 289–307`；`State/ToolboxStore+Actions.swift:~288–382` | `isApplyingProxy` 为无锁 `Bool` 且 `refreshAll()` 未设 `refreshInFlight` | ① 两个代理写入/回滚重叠 → 前者结束提前清 `isApplyingProxy`，误报外部变更且并发写系统配置；② `refreshAll()` 与 `refreshPeriodic()` 重叠 → `ProcessSampler.previous` 被乱序覆盖产生虚假 CPU% 尖峰[cite: 3, 4] | 引入串行异步锁/操作队列管理代理变更（或计数 `activeProxyMutations: Int`）；让 `refreshAll()` 与 `refreshPeriodic()` 共享防重入守卫或取消前一轮周期采样[cite: 3, 4] | 并发操作下出现状态错乱、误报外部代理变更和 CPU 读数失真 |
| P1-9 | `Features/Network/NetworkDNSTab.swift:~310–316`；`OverviewView.swift:~340`；`LaunchItemsView.swift:~266`；`ProcessesView.swift:~503`（Part 1 闭环） | 前轮已确认未解决的高危交互问题：`DNSEditSheet` 默认全选覆盖所有网卡 DNS；多处写操作绕过预确认硬传 `confirmed: true`；`SBChannelChart` 柱宽单位错位；`ProxyView` 覆盖 `impacts[2]`；`ProcessesView` `willSet` 滞后读取[cite: 2] | 多网卡/VPN 用户误改全网卡 DNS；总览一键切代理/进程页直接挂起他用户进程；信道图放大 3.6–4.8×；端口不通时确认窗隐藏配置 diff[cite: 2] | 分别按前轮修复：默认只勾默认路由网卡；统一走 `SBConfirmSheet`；换算 MHz÷5；改 `impacts.append`；用 `onReceive` 回调值并拆模型[cite: 2] | 直接影响核心正确性与“先看清再动手”的产品底线 |

#### P2（中优先级）

| 编号 | 文件:~行号（符号） | 问题 | 触发场景 → 错误结果 | 修复建议 | 不修后果 |
|---|---|---|---|---|---|
| P2-1 | `Services/BatteryReader.swift:~14` (`PMSetBatteryParser.parse`) | `lower.contains("charging") && !lower.contains("not charging")` 误匹配 `"discharging"` | IOKit 不可用降级 `pmset -g batt` 且机器在用电池放电 → `isCharging` 错误报告为 **`true`**[cite: 4] | 改为 `!lower.contains("discharging") && !lower.contains("not charging") && lower.contains("charging")` 并补单测[cite: 4] | 放电中误报正在充电 |
| P2-2 | `Services/PermissionService.swift:~8–19` (`isAdminUser`) | `getgroups(32, &groups)` 固定上限 32 | 企业 AD/域账户附属组 >32 个 → `getgroups` 返回 `-1 (EINVAL)`，管理员被误判为「标准账户」[cite: 4] | 先调 `getgroups(0, nil)` 动态分配缓冲区[cite: 4] | 部分企业用户权限状态误报 |
| P2-3 | `Services/NetworkInfoService.swift:~96–134, 215, 264, 279` | ① `setDNSServers` 未去重输入，但读回 parser 会去重 → 重复项引发误回滚；② `PublicIPService`/`ConnectivityService` 每次新建 `URLSession` 不调 `finishTasksAndInvalidate()`；③ `testPublicDNS` 失败时硬编码报 `223.5.5.5` 但实际查系统默认 DNS | 输入 `1.1.1.1, 1.1.1.1` → 多弹一次回滚授权；频繁检测泄漏内存/连接；断网时错误指责 `223.5.5.5` 故障[cite: 4] | 写前对 DNS 列表保序去重；复用静态/共享 ephemeral `URLSession` 或 `defer { session.finishTasksAndInvalidate() }`；修正 `testPublicDNS` target 文案[cite: 4] | 无谓回滚、连接资源泄漏、误导排障 |
| P2-4 | `Services/ProxyService.swift:~158–187`；`ToolboxStore+Actions.swift:~325–345, 405–420` | ① `rollback(to:)` 不保存回滚前快照（与 `ProxyView` 提示矛盾）；② `rollbackLastProxyChange` 用内存列表覆盖磁盘；③ `setProxyEnabled` 多服务异构配置循环弹 N 次密码框无整体回滚 | 回滚后想“撤销回滚”发现无快照；多服务开代理中途取消导致半开半关[cite: 2, 3] | `rollback` 写入前追加快照（或改 UI 文案）；出栈改为仓库原子操作（基于 `id` 删除）；多服务异构配置提示需逐项授权或先聚合展示[cite: 2, 3] | 与界面承诺不符、代理半修改态 |
| P2-5 | `Services/ProxyRepository.swift:~60–67`；`Audit/AuditLogger.swift:~136–150` | ① `try? data.write(...)` 静默丢弃写盘错误；② `proxy-profiles.json`、`proxy-snapshots.json`、`audit-log.jsonl` 均无 `0600` 权限；③ `AuditLogger.appendToFile` 每次整文件读入重写 | 磁盘满或目录只读 → UI 仍弹「已保存方案」且记审计成功；同机其他本地账户可读代理 URL/操作记录[cite: 3] | 返回/抛出写错误；落盘后设置 `[.posixPermissions: 0o600]`（含新建目录 `0700`）；`AuditLogger` 超过阈值再重写，日常用 `FileHandle` 追加[cite: 3] | 伪成功、同机多用户下敏感配置/审计可读 |
| P2-6 | `Core/SystemCommand.swift:~35–37, 261–287, 304–384` | ① `validatePrivileged` 未限 `.networksetup`/`.killall`/`.dscacheutil`/`.pmset` 参数，`.pmset` 未使用却在白名单；② 忽略 Swift `Task` 取消；③ `usleep(25_000)` 管道收尾竞态且 4 MB 截断无标记 | 高负载时 `ps`/`launchctl` 尾部被切丢；切页取消任务后子进程继续占资源[cite: 3] | 收窄 `privilegedAllowed` 并补各工具子命令校验；接入 `withTaskCancellationHandler` 终止子进程；改用 EOF `DispatchGroup` 等待 + `truncated` 标志[cite: 3] | 提权攻击面偏宽、偶发截断解析不全、后台残留进程 |
| P2-7 | `Services/ProxyChangeMonitor.swift:~16–58` | `SCDynamicStoreContext` 用 `passUnretained(self)` 且 `deinit` 未同步排空 `queue` | 若 `deinit` 恰与串行队列上的回调并发执行 → `takeUnretainedValue()` 野指针崩溃（use-after-free）[cite: 4] | 在 `SCDynamicStoreContext` 配 `retain`/`release` 或改用独立弱引用盒，并在 `stop()` 里 `queue.sync {}` 排空（避免持锁死锁）[cite: 4] | 释放监听对象时存在竞态崩溃风险 |
| P2-8 | `Services/LaunchdPlistParser.swift:~84–90`；`Services/LaunchItemService.swift:~167–171, 247–261`；`ToolboxStore+Actions.swift:~158, 233` | ① 枚举时先 `Data(contentsOf:)` 再验 2 MB 上限且不检 `typeRegular`；② `setUserAgentEnabled` 把 `5: Input/output error` 一律当已加载；③ `codesign` 缺 `--` 且将 ad-hoc 标为“签名有效”；④ 启停/新增回读用 `|| $0.label == item.label` 匹配 | 恶意大 plist 占内存/FIFO 卡死；同名 label 跨 scope 匹配错条目；未签名自签软件显示“签名有效”；开关行为与 `LaunchItemsView`“临时停止”文案相反[cite: 2, 3, 4] | 读前用 `lstat` 检 `typeRegular` 与大小；仅凭明确 `"already"` 判已加载；`codesign` 加 `--` 并区分 ad-hoc 与 Developer ID；回读严格按 `plistPath` 匹配；修正 UI 文案[cite: 2, 3, 4] | 枚举鲁棒性差、错误误判、安全徽章误导 |
| P2-9 | `State/ToolboxStore.swift:~492–518`；`State/ToolboxStore+Actions.swift:~447–468` | `clearDemoData()` 漏清 `suspendedPIDs`/`proxyProfiles`/`proxySnapshots`/`externalProxyChange`/错误消息等 9 项；`handleProxyStateNotification()` 未保存 `Task` 句柄；`ToolboxStore.isRefreshing` 未覆盖 `refreshPorts()` | 退出演示模式后短时残留演示方案/挂起标/横幅；快速代理变动堆积多次 `readConfigurations`；端口页刷新按钮无加载态[cite: 2, 3] | 补全 `clearDemoData()` 并重新加载真实 `proxyProfiles`/`proxySnapshots`；保存并防抖取消 `proxyNotifyTask`；为 `refreshPorts()` 加独立 busy 状态[cite: 3] | 演示/真实切换残留脏状态、多余系统调用 |
| P2-10 | `Services/InterfaceReader.swift:~112–121, 132`；`Services/ProcessArchitectureReader.swift:~197`；`Services/NettopParser.swift:~107` | ① `linkAddress` 未校 `8 + nlen + alen <= sdl_len` 越界风险；② `IPv4AddressInfo.netmask` 为点分十进制而 UI 拼成 `"/255.255.255.0"`；③ `architectureFromFile` 用 `lstat` 导致软链可执行文件一律返回 `nil`；④ `NettopParser` 写死 `interval = 1.0` | 异常 `sockaddr_dl` 越界读；IP 卡片显示错格式子网掩码；Homebrew/系统软链二进制缺架构回退；卡顿时网速偏高/偏低[cite: 2, 4] | 加 `sdl_len` 边界检查；掩码转 CIDR 前缀或去 `/`；`architectureFromFile` 经安全上限后允许解析软链目标头（保持 `typeRegular` 防 FIFO）；实测 `nettop` 采样间隔[cite: 2, 4] | 偶发越界/格式错误与速率偏差 |
| P2-11 | `Services/WiFiService.swift:~157, 250`；`ToolboxStore+Actions.swift:~480–510` | `readCurrent` 在 `note == nil` 时不清空旧 `snapshot.message`；`joinWiFi`/`disconnectWiFi` 审计记为 `L2 / systemAuthorizationDialog`（实际走 CoreWLAN 无授权弹窗）；`locationManagerDidChangeAuthorization` 不触发 `ToolboxStore` 刷新 | 重连后仍显示旧报错；审计记录授权方式与事实不符；系统设置里开启定位后界面不自刷新[cite: 4] | `snapshot.message = note`；准确记录授权方式；通过回调联动 `refreshPermissions()`/`refreshWiFi()`[cite: 4] | 状态与审计失真 |
| P2-12 | `Core/InputValidator.swift:~11, 37, 176`；`scripts/build_app.sh:~37, 106, 112`；`scripts/build_dmg.sh:~14` | ① `parsePort` 用 Unicode `isNumber`，`isValidIPAddress` 静默 trim，`maskSecret` 未接入；② `build_app.sh` 用弃用的 `--deep` 签名、忽略 `codesign --verify` 失败、直接把 `$VERSION` 拼进 `PlistBuddy` 命令、内联生成 `PrivacyInfo.xcprivacy`；③ `build_dmg.sh` 固定 `.dmg-staging` 且 `TMP_DIR` 无 `trap` 清理 | 含特殊字符版本号破坏 plist；构建失败可能仍打绿色勾；正式分发签不上或漏签嵌套组件[cite: 3] | 改 `isASCII && isNumber`、严格 trim；版本参数校验，拆出正式 `Resources/PrivacyInfo.xcprivacy`，签名校验失败即非 0 退出，使用 `mktemp -d` + `trap`[cite: 3] | 构建/发布可靠性与合规性不足 |

#### P3（低优先级：精简 / 规范 / 卫生 / 文档）

* **冗余与死代码**：`SystemTool.sleep`（仅测试用却留在生产白名单枚举）[cite: 3]；`LaunchItemService.removeUserAgent` 中冗余条件 `|| !label.isEmpty`[cite: 3]；`ProcessSampler.sample` 重复赋值 `sample.uid = row.uid`[cite: 4]；`PingOutputParser` 空 `if` 块[cite: 4]；`SCUtilDNSParser` 不可达的 `case "search domain":`[cite: 4]；`ProxyCommandBuilder.clearAll2ForTest` 未使用[cite: 4]；`ToolboxStore+Actions.swift` 的 `terminateProcessWithEscalation`（未接线且依赖旧 PID 检查）[cite: 3]；`InputValidator.maskSecret` 全仓未调用[cite: 3]；前轮 UI 侧死代码（`SBButton.isLoadingLike`、`SBToast` 末尾赋值、空 `ScrollViewReader`、`showAll`、未使用 `preview`）[cite: 2]。
* **解析器与数据小缺陷**：`SCUtilDNSParser` 未合并 `resolver #` 在 scoped 段里的重复编号[cite: 4]；`LsofParser` 的 `listening || protocolName == "TCP"` 兜底过宽[cite: 4]；`WiFiService.isSecure` 遗漏部分加密枚举值（如 `3, 5, 8, 9, 10, 12, 15`）[cite: 4]；`NetworksetupOutputParser.isErrorOutput` 仅匹配两种英文错误子串[cite: 4]；`ProcessGuard.protectedNames` 区分大小写[cite: 4]。
* **测试结构与环境耦合**：`MacToolboxCoreTests` 混入了 6 个依赖真实宿主机环境的测试（无 Wi-Fi/电池或 CI 沙箱会挂），建议拆为独立集成测试 target 或用环境变量开关控制[cite: 4]。
* **工程卫生与 Swift 6 演进**：`Package.swift` 降级至 `.v5` 且无 `MacToolboxAppTests`[cite: 2, 3]；仓库无 `.github/` CI 工作流与 `*.entitlements`[cite: 2]；`README.md` 仍留 `cd mac工具箱`，`AGENTS.md` 对话索引表漏列第 2 轮视觉评审[cite: 2]；快照/目录树包含 `.pyc`、`.codegraph/codegraph.db*`、`build/MacToolbox.app/` 等产物[cite: 2]。
* **前轮 UI 精简项**：`SBShadowModifier` 去 `AnyView`、`SBLineChartView` 去双重 `.mask`、`SBToggle` 脉冲环修复、`ToastProgressBar` 悬停冻结、`SBSkeletonBlock` 绑定 `sbWindowActive`、`reduceMotion` 统一、`SBFormat` 本地化与 `DateFormatter` 并发注解[cite: 2]。

---

### 三、最该先修的 10 项（按风险收益排序）

1. **修复 `SystemCommand.runPrivilegedBatch`：`"; "` 改为 `"&&"`，并在 `nonZeroExit` 中脱敏/隐藏 `joined` 命令行（P1-3）**[cite: 3]。
2. **修复 `sbReadTextFile` / `sbReadLogTail` 的软链绕过大小上限、敏感文件读取与 FIFO 主线程卡死，并将文件读取移出主线程（P1-2）**[cite: 2, 3]。
3. **加固 `LaunchItemService.togglePrivilegedItem`（`lstat` 拒软链、严格目录匹配、属主/权限检查）及 `LaunchdPlistParser` 预读大小/类型检查（P1-1、P2-8）**[cite: 3, 4]。
4. **堵住 `ProcessController` / `ProcessSampler` 的 PID 复用漏口（`sampleSingle` 用内核微秒启动时间、`startTime == nil` 拒发信号、容差收紧、复核 `live.name`）（P1-5）**[cite: 3, 4]。
5. **消除 `ProxyService` 与 `NetworkInfoService` 的“预读失败假装 `.direct`/DHCP”逻辑，避免回滚清空用户原配置（P1-4）**[cite: 3, 4]。
6. **修复 `InputValidator` 漏洞（`\A...\z` 拒尾随 `\n`、bypass 禁前导 `-`、PAC URL 禁 `userinfo` 与严格 `file://`、`isExecutableFile` 匹配注释）与 `SystemCommand.validatePrivileged` 全白名单校验（P1-6、P2-6）**[cite: 3]。
7. **修复 `DNSEditSheet` 默认全选覆盖所有网卡 DNS、统一移除 UI 侧绕过确认的 `confirmed: true`、修复 `SBChannelChart` 柱宽与 `ProxyView` 覆盖 `impacts[2]`（P1-9）**[cite: 2]。
8. **将 `WiFiService.join`/`setPower`/`disconnect` 移出 `@MainActor` 防界面冻结，并补齐 `ToolboxStore` 并发锁（`isApplyingProxy` 计数/串行、`refreshAll` 防重叠）及 `ProxyChangeMonitor` `deinit` 竞态（P1-7、P1-8、P2-7）**[cite: 3, 4]。
9. **落盘文件加 `0600` 权限、透传 `ProxyRepository` 与 `clearAuditLog` 写/删错误，用强类型 `ActionResult.outcome` 替换字符串 `contains("取消")`，修正 `PMSetBatteryParser` 放电误报与 `PermissionService` >32 组 bug（P2-1、P2-2、P2-5）**[cite: 2, 3, 4]。
10. **补齐核心缺口测试**（`SafeProcessRunner.execute`、`LaunchItemService`、`InputValidator` 边界、`ProcessController` 复用/nil、`NetworkInfoService.setDNSServers`、`PMSetBatteryParser` 放电、`MacToolboxAppTests`），并拆分宿主机实时测试[cite: 2, 4]。

---

### 四、可以延后的项

* **代码卫生与精简**：清理死代码（`SystemTool.sleep` 移入测试辅助、冗余 `|| !label.isEmpty`、`clearAll2ForTest`、空 `if` 块、UI 侧 `isLoadingLike`/`showAll`/`preview`）、`terminateProcessWithEscalation` 下线或重构[cite: 2, 3, 4]。
* **UI 与动效打磨**：`SBShadowModifier` 去 `AnyView`、`SBLineChartView` 去 `.mask`、`SBToggle` 脉冲环、`ToastProgressBar` 冻结与去 10 Hz 轮询、`SBSkeletonBlock` 绑定 `sbWindowActive`、`SBCharts` tooltip `.allowsHitTesting(false)`、`SBFormat` 十进制/二进制口径与 `Date.FormatStyle`[cite: 2]。
* **解析器边缘情况**：`SCUtilDNSParser` 重复 index 合并、`WiFiService.isSecure` 全枚举覆盖、`NettopParser` 动态时间差、软链可执行文件 Mach-O 架构读取、`InterfaceReader` 掩码转 CIDR[cite: 2, 4]。
* **工程/发布配套**：`Package.swift` 逐步开启 `StrictConcurrency` 并切 `.v6`、拆出独立 `Resources/PrivacyInfo.xcprivacy`、`build_app.sh` 去掉 `--deep` 并接入 Developer ID / 公证 / `.entitlements`、补 `.github/` CI、更新 `README.md`/`AGENTS.md`、清理 `.pyc`/`.codegraph` 等产物[cite: 2, 3]。

---

### 五、Not checked（仍未读到，不可视为已通过）

* `Sources/MacToolboxCore/Models/`（8 个文件，尤其 `LaunchItem.swift` 中的 `LaunchAgentDraft.validationError`、`ProxyModels.swift` 中的 `ProxyConfiguration.validate()` 与 `summary`、`NetworkModels.swift` 中的 `DNSResolverInfo.id`、`ActionModels.swift`）[cite: 2]
* `Sources/MacToolboxCore/Demo/DemoDataProvider.swift`[cite: 2]
* `Sources/MacToolboxApp/Shell/`（8 个文件：`SysBoxApp.swift`、`AppModel.swift`、`AppModule.swift`、`CommandPalette.swift`、`MenuBarPanel.swift`、`RootView.swift`、`SidebarView.swift`、`WindowActivityMonitor.swift`——需关注全局热键、窗口遮挡降频 wiring 与菜单栏直达写操作是否绕过预确认）[cite: 2]
* `Sources/MacToolboxApp/Features/Settings/SettingsView.swift`、`Features/Tools/ToolsView.swift`、`Features/WiFi/WiFiView.swift`[cite: 2]
* `Sources/MacToolboxApp/Features/Proxy/SBPortProbe.swift` 后半段（第 43–73 行，需确认 `withCheckedContinuation` 超时/取消不会 double-resume 或 leak）[cite: 2]
* `docs/` 下各历史报告、`docs/qa/harness/*` 与实际编译/运行验证（未执行 `swift build`、`swift test` 或实机 App 行为验证）[cite: 2]
