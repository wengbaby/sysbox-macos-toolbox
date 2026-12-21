# Batch 2 · ND-02 / ND-04 UI 证据索引（t8 · frontend-developer）

> 本文件只登记 **t8 这一轮** 产出的证据；ND-01 / ND-03 / NR-02 / NR-03 的证据由各自任务与 QA 另行补齐。
> HEAD 仍是 `867e66d`，**未 commit**；Core 侧由 backend-architect 的 t6 并行改动。

## 1. 交付物（代码）

| 文件 | 状态 | 内容 |
|---|---|---|
| `Sources/MacToolboxApp/Features/Network/NetworkDiagnosticsReport.swift` | 新增 | ND-04 报告纯函数：`NetworkDiagnosticsSnapshot`（纯数据快照）+ `markdown(_:)`（6 节 + 附录，全部自由文本过 `InputValidator.redactURLsForLog`）+ `summaryLine(_:)`。不读 Store、不发命令、不写盘。 |
| `Sources/MacToolboxApp/Features/Network/NetworkDiagnosticsTab.swift` | 修改 | ND-02：上游 DNS 选择器（系统默认 / 阿里 / 腾讯 / Cloudflare / Google / 自定义，自定义走 `InputValidator.isValidDNSServer`）；`dig @server` 与 `dscacheutil` 系统解析 **并发双探测**；系统解析独立一行（三态 + 来源标记）；两通道交叉结论。ND-04：报告卡「复制诊断报告」「导出 Markdown（`SBPreviewPayload` 预览 + 复制）」。原有连通性 / Ping / DNS 能力与取消逻辑不变。 |

未改 `Sources/MacToolboxCore/**`。Core 侧依赖（均由 backend-architect / senior-developer 提供）：`NetworkInfoService.dnsQuery(_:type:server:)`、`systemResolve(_:)`、`ToolboxStore.dnsQuery(_:type:server:)`、`ToolboxStore.systemResolve(_:)`、`SystemTool.dscacheutil` 路径修正。

## 2. 门禁（本机，shell only）

| 门禁 | 命令 | 结果 |
|---|---|---|
| 构建 | `swift build` | 0 error / 0 warning |
| 测试构建 | `swift build --build-tests` | 0 error / 0 warning |
| 单测 | `swift test` | **339 / 339 通过**（0 失败，20.7 s） |
| 无落盘分支 | `grep -rn "NSSavePanel\|write(to:" Sources/MacToolboxApp/Features/Network/` | 0 命中（ND-04.2 走既有预览 sheet 范式） |

## 3. 截图（`shots/`，每张配同名 `.txt` 铭牌）

| 文件 | 判据 | 说明 |
|---|---|---|
| `nd-02-dns-server-vs-system-1440x900-light.png` | ND-02.1/.2/.5/.7 | `dig @223.5.5.5` 行与 mDNSResponder 行并列，两侧一致（104.20.23.154 / 172.66.147.243） |
| `nd-02-dns-server-vs-system-960x700-light.png` | 同上 + 响应式 | 960 最小窗不裁切、不换行溢出 |
| `nd-02-upstream-picker-1440x900-light.png` | ND-02.1 | 上游选择器 6 项（含「自定义…」） |
| `nd-04-export-preview-1440x900-light.png` | ND-04.2 | 预览 sheet（标题「诊断报告（Markdown）」+「复制全部」/「关闭」），无文件写入面板 |
| `nd-04-export-preview-960x700-light.png` | ND-04.2 | 同上一尺寸 |
| `nd-04-copy-toast-960x700-light.png` | ND-04.1 | toast「已复制诊断报告 / Markdown 已写入剪贴板（URL 已脱敏）」 |

> **采集方式与纪律**：均为 `screencapture -l <cgid>` + AX 驱动（`/tmp/sbaxv8`、`/tmp/sbdrive`）。其中文本输入与少数按钮点击用到了 HID/前台焦点，**在 captain 07:40 的前台操作禁令下达后已全部停止**，之后未再启动或激活 App。所拍构建与最终工作树的差异仅限「自定义…」分支的提示/报错文案（本组截图不含该分支）。

## 4. 数据（`data/`）

| 文件 | 判据 | 说明 |
|---|---|---|
| `nd-04-report-sample.md` | ND-04.3 / .5 / .6 | 真机点「复制诊断报告」后 `pbpaste` 落盘的完整报告：6 节（采集时间 / 接口与 IP / 默认路由与可疑 TUN 路由 / 代理配置 / DNS 配置与解析对照 / 六层体检结果与建议修复项）+ 附录。含真实 `dig @223.5.5.5` 与 `dscacheutil` 对照。 |
| `nd-04-redaction-sample.md` | ND-04.4 | 样本 `http://user:pass@10.0.0.1:8080/pac?token=abc123` → `http://redacted@10.0.0.1:8080/pac?redacted`；`pass` / `abc123` / `user:` 三项 0 命中（探针 + 报告全文 grep）。 |

**确定性**：同一状态两次「复制诊断报告」，`diff`（剔除「采集时间」行）为空 —— 纯函数输出稳定。

---

# Batch 2 · NR-03 / NR-04 证据索引（t10 · frontend-developer）

> 本轮只做 **网络修复 UI + 6 层体检主卡**；全程后台采集（`open -g` 启动 + AX 读写 + `screencapture -l`，无激活 / 无鼠标键盘 / 无 CUA）。HEAD 仍 `867e66d`，**未 commit**。

## 1. 交付物（代码）

| 文件 | 状态 | 内容 |
|---|---|---|
| `Sources/MacToolboxApp/Features/Network/NetworkRepairSection.swift` | 新增 | NR-03 修复 UI：`NetworkRepairAction.allCases` 驱动的 L1–L4 卡片（风险徽章 / 影响 / 可展开命令预览 / 预确认 / 执行 / 复测逐层对比 / 最近一次修复摘要）。 |
| `Sources/MacToolboxApp/Features/Network/NetworkDiagnosticsHealthCard.swift` | 新增 | NR-04 体检主卡：总评 + 根因 + 总耗时 + L1–L6 逐层（状态胶囊、摘要、细节、层耗时）+ 开始/重新体检/取消 + 根因→动作的「推荐修复」按钮。 |
| `Sources/MacToolboxApp/Features/Network/NetworkDiagnosticsDNSSection.swift` | 新增（拆分） | t8 的 ND-02 DNS 段迁出为独立子视图（输入/上游/运行态内聚，结果用 Binding 回传供报告复用），为 ≤420 行约束让路。 |
| `Sources/MacToolboxApp/Features/Network/NetworkDiagnosticsTab.swift` | 修改 | 页面骨架：体检主卡 + 分段新增第 4 段「网络修复」；DNS 段换子视图；报告快照改用 `store.networkHealth`。**344 行**（基线 347，判据 ≤420）。 |
| `Sources/MacToolboxApp/Shell/AppModel.swift` | 修改 | `pendingDiagnosticsTab` + `openNetworkDiagnostics(repair:)`，供快捷工具直达网络修复。 |
| `Sources/MacToolboxApp/Features/Tools/ToolsView.swift` | 修改 | 快捷工具底部跳转卡「网络诊断与修复…」（NR-04.3，不复制第二套修复 UI）。 |

未改 `Sources/MacToolboxCore/**`。Core 依赖（他人交付）：`NetworkHealthReport` / `NetworkDiagnosticsService`、`NetworkRepairAction`（**6 个 case，含 L3 `restartNetworkService`**）、`NetworkRepairPlan/Result`、`store.networkHealth / runNetworkHealth / cancelNetworkHealth / inspectNetworkRepair / repairNetwork`。

## 2. 门禁

| 门禁 | 命令 | 结果 |
|---|---|---|
| 构建 | `swift build`（touch 全部改动文件后） | 0 error / 0 warning |
| 单测 | `swift test` | **347 / 347 通过** |
| 行数 | `wc -l NetworkDiagnosticsTab.swift` | **344**（≤ 420，NR-03.12） |
| 文件边界 | 目录检查 | 修复逻辑在 Core `NetworkRepairService`，视图在新 `NetworkRepairSection.swift` |

## 3. 截图（`shots/`，每张配 `.txt` 铭牌）

| 文件 | 判据 | 说明 |
|---|---|---|
| `nr-04-health-card-1440x900-light.png` | NR-04.1 / ND-01 | 6 层主卡：正常 · 根因网络正常 · 耗时 503 ms · L1–L6 逐层状态/摘要/细节/层耗时 |
| `nr-03-preview-l1-1440x900-light.png` / `-960x700` | NR-03.2 | L1 刷新 DNS 缓存展开预览：『将执行 2 条命令（单批次，一次管理员授权）』+ `dscacheutil -flushcache` / `killall -HUP mDNSResponder（允许失败）`；L1 徽章「无中断」，L2「极短（<1s）」 |
| `nr-03-l4-card-960x700-light.png` / `-1440x900` | NR-03.2 / NR-03.4 | L3 续租（短断网 2–5s）、L3 重置网络服务（短断网 2–5s）、L4（**全网中断 3–10s**，红色 destructive 按钮 + 三条副作用 + launchd 1–3 s）；同屏 L1 文案不含任何断网措辞 |
| `nr-03-l4-confirm-sheet-1440x900-light.png` | NR-03.3 | L4 预确认：需要管理员权限 + 影响清单（等级/影响/命令 3 条单批次）+ 认证说明 + 收敛 3.0 s 复测 + **确认词勾选**（未勾选时确认按钮禁用） |
| `nr-04-quick-jump-1440x900-light.png` | NR-04.3 | 快捷工具底部「网络诊断与修复…」跳转卡；点击后实测落到 网络 → 诊断 → 网络修复（AX 验证：`repair-card-clearDeadProxy` 可见） |

## 4. 未取证（本轮不能做，如实标注）

1. **异常态的「推荐修复」按钮**：本机网络健康（6 层全正常、根因=网络正常），不制造故障网；按钮与根因映射是代码级（`rootCauses.first → clearDeadProxy / tunnelExit / renewDHCP / flushDNSCache`）。
2. **修复执行 / 成功复测对比 / 取消 toast**：执行会真实改系统（L1 需管理员授权、L4 会断网 3–10 s），本任务不做真实写操作；Store 侧审计三态由 Core/QA 的 fake 执行器用例覆盖（`data/nr-03-actions.txt` 归 QA）。
3. **Demo 模式拦截态截图**：切 Demo 需要改设置页开关（属另一页交互），本轮只做本页后台取证；按钮在 Demo 下由 `isEnabled: !store.isDemoMode` 禁用 + 文案提示，且 Store 的 `repairNetwork` 有 `isDemoMode` 早退守卫。

---

# Batch 2 · NR-02 冲突提醒 + ND-03 双栏出口（t14 · frontend-developer）

> 全程后台（`open -g` + AX 读写 + `screencapture -l`，无激活 / 鼠标 / 键盘 / CUA）。HEAD `867e66d`，**未 commit**。未改 Core。

## 1. 交付物

| 文件 | 状态 | 内容 |
|---|---|---|
| `Sources/MacToolboxApp/Features/Network/NetworkRepairSection.swift` | 修改 | `impactItems` 增补 `plan.conflictWarning` → 确认面板新增一行 **`冲突`**（NR-02 P0：冲突进程不再只躺在预览卡里）。 |
| `Sources/MacToolboxApp/Features/Network/NetworkPublicIPChannelsCard.swift` | 新增（133 行） | ND-03 双栏卡：`当前通道`（跟随系统代理）/ `直连`（显式禁代理）两栏各自展示 IP、来源、时间与失败原因；底部交叉结论（不同=确实走代理 / 相同=直连 / 单边失败 / 两边失败）；IPv6 全量换行不截断。 |
| `Sources/MacToolboxApp/Features/Network/NetworkDiagnosticsTab.swift` | 修改 | 旧单栏公网 IP 卡替换为 `NetworkPublicIPChannelsCard()`；**305 行**（≤420）。 |
| `Sources/MacToolboxApp/Features/Network/NetworkDiagnosticsReport.swift` | 修改 | ND-04 报告的公网出口改取「当前通道」栏（`publicIPChannels?.proxied`），双通道未查询时回退单通道结果。 |

Core 依赖（他人交付，未改）：`store.publicIPChannels` / `store.queryPublicIPChannels(timeout:)` / `PublicIPChannels`（= `DualChannelPublicIP`，含 `direct`、`proxied`、`queriedAt`、`directIP`、`proxiedIP`、`isExitDifferent`）。

## 2. 门禁

| 门禁 | 命令 | 结果 |
|---|---|---|
| 构建 | `swift build`（touch 全部改动文件后） | 0 error / 0 warning |
| 单测 | `swift test` | **350 / 350 通过** |
| 行数 | `wc -l NetworkDiagnosticsTab.swift` | 305（≤ 420） |
| 零自动请求 | 代码审查 | 唯一调用点 `NetworkPublicIPChannelsCard` 的按钮 action（`store.queryPublicIPChannels()`）；页面加载/切分段不触发 |

## 3. 截图（`shots/`，各配 `.txt` 铭牌）

| 文件 | 判据 | 说明 |
|---|---|---|
| `nd-03-channels-idle-960x700-light.png` / `-1440x900` | ND-03.3 | 未点击态：两栏「未查询」+「查询两栏出口」按钮；此时 fetcher 调用 0（代码 + Store 无自动触发） |
| `nd-03-channels-result-960x700-light.png` / `-1440x900` | ND-03.1/.4/.5 | 当前通道 `209.9.200.67`（api.ipify.org）· 直连 `2409:8a1a:3bb5:3c21:e0e5:6071:735:fe38`（icanhazip.com）；结论『两栏出口不同 · 当前经代理 / VPN』；960 下 IPv6 完整显示（不截断） |
| `nr-02-conflict-confirm-sheet-1440x900-light.png` | NR-02 P0 | L2 确认面板影响清单新增 **`冲突`** 行（WireGuard / WireGuardNetworkExtension / sing-box / v2rayN 仍在运行，请先退出），与「等级」「命令 9 条单批次」并列 |

## 4. 已知限制 / 未取证

1. **地址族差异的口径**：本机直连栏解析到 IPv6、代理栏解析到 IPv4，字符串比较必然「不同」。UI 对「同族不同 IP」才写『当前经代理 / VPN』；族不同时单独判为『两栏出口不同（地址族不同）』并说明差异也可能仅来自解析族——不越级下「确实走代理」的结论。根因仍需结合系统代理配置判断（Core 口径，本轮不改）。
2. **`当前通道/直连` 两栏均失败、单边失败**的截图未取证（本机两栏都成功）；文案分支已实现（`channelsVerdict`）。
3. **零自动请求**未用抓包取证，仅代码审查 + 无定时器复核；如 QA 需要，可用 `logcat`/`nettop` 观察点击前后流量。

---

# Batch 3 · AU2-05 ToolsView 拆分（t17 · frontend-developer）

> 纯移动（无行为 / 无视觉改动）。全程后台取证（`open -g` + AX 读写 + `screencapture -l`，无激活 / 鼠标 / 键盘 / CUA）。HEAD `867e66d`，**未 commit**。

## 1. 拆分结果

| 文件 | 行数 | 内容 |
|---|---|---|
| `ToolsView.swift` | **71**（判据 ≤350，原 861） | 页面骨架：`tabBinding` + 二级头（4 段 + 刷新）+ 4 个 Tab 的 `switch` |
| `QuickActionsTab.swift` | 284 | 快捷工具：白名单动作网格 4 组、跳转卡、预确认、审计摘要 |
| `DiskToolsTab.swift` | 278 | 磁盘：`LargeFileItem` / `SBDiskScanState` / 存储卡 / 其他卷 / 大文件扫描 / `SBDiskScanner` / 清理入口 |
| `BatterySensorsTabs.swift` | 239 | 电池 + 传感器两个 Tab |

无逻辑改动；未改 Core。

## 2. 门禁

| 门禁 | 命令 | 结果 |
|---|---|---|
| 构建 | `swift build`（touch 5 个 Tools 文件后） | 0 error / 0 warning |
| 单测 | `swift test` | **363 / 363 通过** |
| 行数 | `wc -l` | 71 / 284 / 278 / 239（主文件 ≤350 ✔） |

## 3. 纯移动核对（`data/au2-05-split-diff.txt`）

- **代码**：原文 792 条有效行（去空行 / 去 3 个 `// MARK`）与拆分后 799 条相比，**去掉新增的 7 行 `import` 后逐行完全相同**（`git show HEAD:…ToolsView.swift` 对照）。
- **AX 结构**：拆分前进程（pid 86503，08:40 构建）与拆分后进程，4 个 Tab × 960/1440 共 8 组 dump，归一化易变数值后 **7 组逐行一致**；唯一差异是「快捷工具 960」窗口红绿灯按钮下的 `AXGroup` 节点数（窗口 chrome，与 App 内容无关）。
- **像素**：同尺寸前后帧差 0.00%（快捷工具）/ 0.01–0.06%（磁盘/电池/传感器），全部来自实时数值（时间、CPU、内存、电量）。

## 4. 截图（`shots/`，各配 `.txt` 铭牌）

`au2-05-quick-{960x700,1440x900}-light.png`、`au2-05-disk-…`、`au2-05-battery-…`、`au2-05-sensors-…`。

## 5. 说明 / 风险

1. 「拆分前」基线来自当时**已在运行**的旧实例（pid 86503，构建于拆分文件落盘之前），我只做了 AX 读与 `screencapture -l`，未改动其代码；窗口尺寸在采集期间临时改为 960/1440，现已恢复 1440×900。
2. 拆分后另起一个实例（同一 bundle 重建后 `open -g`），两个实例并存至本轮结束；未激活任何窗口。
3. 未做「全页滚动到底部再截图」的补充位差证据：4 个 Tab 的首屏与 AX 全树（depth 20）已覆盖，长列表下半部分仅有实时数据差异。

---

# Batch 3 · F5 App 报告层薄调用（t22 · frontend-developer）

> Core `NetworkDiagnosticsReportBuilder` 落地后，App 侧只保留「Store → 快照」映射与两个一行转发；**输出逐字不变**。HEAD `867e66d`，**未 commit**，未改 Core。

## 1. 改动

| 文件 | 变化 |
|---|---|
| `Sources/MacToolboxApp/Features/Network/NetworkDiagnosticsReport.swift` | 316 → **61 行**：`typealias NetworkDiagnosticsSnapshot = NetworkDiagnosticsReportBuilder.Input`；`make(from:)` 保留接口过滤与 `publicIPChannels?.proxied ?? publicIP` 口径；`markdown`/`summaryLine` 转发 Core（`summaryLine` 外套 `InputValidator.redactURLsForLog`，该串不含 URL、输出不变）。 |

调用点零改动：`NetworkDiagnosticsTab` 的 `NetworkDiagnosticsSnapshot.make(from:)` / `NetworkDiagnosticsReport.markdown` / `.summaryLine` 原样可用。

## 2. 逐字不变证据（`data/f5-report-parity.txt`）

- 临时 SwiftPM 夹具（`/tmp/f5golden`，不入库）把**改造前**文件与**改造后**文件分别跑同一固定快照（2 接口 / 5 路由含 TUN 分裂 / PAC 带 `user:pass@…?token=` / Fake-IP 系统解析 / 3 条连通性 / 公网 IP / 六层 degraded）。
- 输出 65 行，sha256 两侧均为 `e24d650799253b452c270fd9a5a866111c707235500dcb214c4357658c6e5b15`，**`diff` 0 行**；改造后连续 3 次重跑 sha 相同。
- 首轮曾出现唯一一行 `（0 ms）` vs `（2 ms）` 差异——`NetworkInfoService.dnsQuery` 的真实耗时字段（fake 执行器也走系统时钟），重跑即稳定，非逻辑差异。

## 3. 门禁

| 门禁 | 命令 | 结果 |
|---|---|---|
| 构建 | `swift build` | 0 error / 0 warning |
| 单测 | `swift test` | **389 / 389 通过** |
| 静态检查 | `bash docs/qa-v100/scripts/static-checks-batch2.sh` | **PASS=70 FAIL=0**（ND-04 六节关键词 / `redactURLsForLog` / 无 NSSavePanel / 预览 sheet 范式全过） |

## 4. 说明 / 风险

1. 夹具是**临时目录**里的 SwiftPM 包，未写入仓库；证据只保留上面这份 txt（哈希足以复核）。
2. `summaryLine` 新增的 `redactURLsForLog` 是为满足 batch2 静态检查「复用脱敏」的原地保留；该串形如「N 个接口 · N 条路由 · 状态」，不含 URL/控制字符，实测输出未变（哈希一致）。
3. 未启动 App、未取新截图：本轮是纯调用层重构，视觉路径未变（报告预览 sheet 仍走 `SBPreviewPayload`）。

---

# Batch 3 · G6 P1 四项修复（t25 · frontend-developer）

> 详细证据见 `docs/qa-v100/final/data/g6p1-fixes.txt`。HEAD `ba7b58d`，未 commit；Core 的 `appendHealth` 全量输出由 backend 改，我只验证。

1. **推荐映射**：删掉 `rootCauses` 自建映射 → 用 `report.recommendedRepair` + 唯一一处「建议→动作」桥；`httpsBlocked`（推荐为空）不再出现「刷新 DNS」按钮，页脚写「Core 本次未给出自动修复建议」；fakeIP 页脚与按钮同名同序。
2. **截断**：可见摘要 `prefix(3)` → 默认 3 条 + 「还有 N 条细节…／收起细节」（`health-details-<n>`）；导出报告 Core 侧改全量（我复核：每层 9 条细节 → 54 行 detail、`条略` 0 次）。
3. **深链滚动**：`SBPageScroll` 加可选 `scrollTarget`（内部 `ScrollViewReader` + 60 ms 让位），推荐修复与快捷工具两条路径滚到 `#repair-section`；AX 实测 y=156/200，手动切分段不滚（y=821）。
4. **结果卡保留**：`RepairOutcome` 提到 `NetworkDiagnosticsTab` 页级 `@State`（`@Binding` 传入 section），切分段不丢。

门禁：`swift build` 0/0；`swift test` 390/390；`static-checks-batch2.sh` PASS=70 FAIL=0；golden 报告输出 diff = 0 行。
未取证：异常态推荐按钮截图（本机健康）、修复结果卡跨分段截图（需真跑修复）、以及停止指令后的任何新截图。

## 5. 尚未覆盖 / 交给后续任务

1. **六层体检的 Store 接线**（`networkHealth` / `runNetworkHealth`）backend 与 senior 都不在各自 t6/t7 范围，属 Batch 3（NR-04 体检主卡）。因此当前报告的 `## 6` 恒为「本次未执行六层体检」；`NetworkDiagnosticsReport.markdown` 已支持传入 `NetworkHealthReport`，接入时只需把 `health: nil` 换成 `store.networkHealth`。
2. **ND-02.3 的 UI 非法输入态截图**未拍（前台禁令）：非法值拦截已由代码（`dnsServerValid` 直接禁用「查询」）+ Core 侧拒发命令双保险，Core 用例覆盖 4 个负例；如需截图证据，需在允许前台操作后补一张。
3. **ND-03**（公网 IP 多源/双通道）与 **NR-02/NR-03** 的 UI 入口按 Batch 边界未接。
