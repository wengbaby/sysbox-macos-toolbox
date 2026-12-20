# SysBox v1.0.0 Batch 2 验收矩阵与范围冻结

| 项 | 内容 |
|---|---|
| 文档 | `docs/2026-12-21-sysbox-v100-batch2-acceptance.md` |
| 版本 / 状态 | v1.0 · **范围冻结**：生效后不再新增需求；只允许按 §9 追加裁决记录、按 §10 记变更 |
| 输入 | `docs/2026-12-21-sysbox-v100-network-repair-and-audit-prd.md`（下称 PRD，提交 `054f71a`）；`docs/2026-12-21-sysbox-v100-acceptance.md`（下称 B1-ACC，Batch 1 冻结判据）；`docs/qa-v100-batch1.md`（Batch 1 QA 报告） |
| 代码基线 | **`867e66d`**（Batch 1 收口 + QA 证据，v0.9.1 / Build 8；`git show 867e66d:<path>` 复现全部行号） |
| 角色 | 产品经理定判据（本文）；实施方改代码；QA 取证；UI 复核可见面；captain 决定发版 |
| 交付版本 | `v1.0.0-beta`（PRD §三 Batch 2 目标版本） |
| 一句话结论 | 本批 = **ND-01~04 + NR-02 + NR-03**，共 **64 条判据**。核心不是「多几个按钮」，而是三件硬事：① 6 层体检的**根因判定可判**（5 场景 + 3 条误报负例，§4 已钉死输入与期望）；② TUN 一键修复是**一次系统授权、一个批次**（既有三条写入路径各自弹框，直接串联 = 3+ 次授权，必须自建批次）；③ 修前快照、失败回滚、800 ms 后自动复测、审计四件套齐全。诊断服务**只出建议、不执行任何修复** |

> 本文只定义「怎样才算做完、凭什么证据算」，不写实现方案。实现方式归实施方，取证方式归 QA。

---

## 1. 范围冻结摘要

### 1.1 本批六项

| 项 | 优先级 | 交付物 | 基线位置（`867e66d`，即 Batch 2 起点） | 判据节 | 判据数 |
|---|---|---|---|---|---|
| ND-01 6 层全链路体检引擎 | P0 | 新增 `NetworkDiagnosticsService.swift` + 模型 | 均不存在；依赖 `NetworkInfoService`（353 行） | §5.1 | 14 |
| ND-02 DNS 查询增强 | P1 | `dnsQuery` 扩 server + 系统解析对照 | `NetworkInfoService.swift:230-252`（无 server 参数） | §5.2 | 8 |
| ND-03 公网出口多源降级 | P1 | `PublicIPService` 主备源 + 直连/通道双栏 | `NetworkInfoService.swift:269-302`（单源） | §5.3 | 8 |
| ND-04 脱敏诊断报告 | P1 | 复制 + 导出（复用既有预览 sheet） | 无任何导出入口 | §5.4 | 8 |
| NR-02 TUN 退出一键修复 | P0 | 新增 `NetworkRepairService.swift` | 不存在；依赖 `ProxyService`（345 行）、`NetworkInfoService` 写入路径 | §5.5 | 14 |
| NR-03 L1–L4 阶梯修复 | P0 | `NetworkRepairService` 动作层 + `NetworkRepairSection.swift` | 不存在 | §5.6 | 12 |

**合计 64 条。** 编号形如 `ND-01.4`、`NR-02.3`。

### 1.2 明确不在本批（见 §6）

| 项 | 归属 | 本批**不得**出现的产物 |
|---|---|---|
| NR-04 网络模块 UI 整合 | Batch 3 | 体检主卡片「一键体检与修复」、推荐修复按钮联动、快捷工具「网络诊断与修复…」入口、960/1440 响应式收口 |
| NR-05 诊断/修复测试套件 | Batch 3 | `NetworkDiagnosticsAndRepairTests.swift` 独立套件文件（本批测试按 §7.3 就地要求，不预设文件名） |
| AU2-05 WiFi 单测 + `ToolsView` 拆分 | Batch 3 | `WiFiServiceTests`、`ToolsView.swift` 拆文件 |
| AU2-06/AU2-07（PRD 中 P1/P2 残余） | 未排期 | — |
| PRD §四 四项延后 | v1.0 全期不做 | PF 写入、自愈守护进程、`preferences.plist` 重置、`ToolboxStore` 重构 |

### 1.3 与 Batch 1 / Batch 3 的接缝

| 关系 | 说明 | 处理 |
|---|---|---|
| Batch 1 → ND-01/NR-02 | Batch 1 已交付 `.ping6`、`.ipconfig`、`.route`（提权）、`killall` 三组、`-setnetworkserviceenabled`、`isValidBSDDevice`/`isValidTunnelInterface`/`isRepairRouteCIDR(s)`、scoped IPv6 拒绝 | **直接复用，不得重写**；NR-01 的 12 条判据在 Batch 1 已 PASS，本批不重测，但**回归门禁**要求既有 289 例全绿 |
| ND-01 → NR-02/NR-03 | 修复的「该做什么」由诊断给出；修复执行时才写系统 | 见裁决 B3：诊断服务**只输出 `recommendedRepair`，不执行** |
| NR-03 → NR-04 | L1–L4 卡片与本批的「网络修复」分段先落（可达性），Batch 3 做整合与响应式 | 见 §9 X2：**本批必须新增第 4 分段**，否则 NR-03 的 12 条 UI 判据无法取证 |

---

## 2. 基线核对（先读这节）

核对时点：**代码 `867e66d`**。本节只钉事实，不评价实现质量。

| # | PRD 断言 / 前提 | 基线事实 | 结论 |
|---|---|---|---|
| 1 | Batch 1 五项已合入，可直接在其上做修复 | `867e66d` 含 `b830a7c`（ping6/执行器/白名单）、`c198ea5`（测试）、`25470fe`（scoped IPv6 + AU2-04 索引）、`867e66d`（QA 收尾）。`SystemTool` 有 `.ping6`/`.ipconfig`/`.route`；`privilegedAllowed` = `{networksetup, ipconfig, route, launchctl, dscacheutil, killall, kill, mv}`；`validateRouteDeleteArguments` 只放行 4 CIDR + default 指向 `utunN`；`allowedKillallArguments` 三组；`networksetup` 有 `-setnetworkserviceenabled`；`InputValidator` 有 4 个 NR 校验器；`isValidIPv6` 拒绝 `%`（scoped） | 依赖全部就绪。**注意**：scoped IPv6（`fe80::1%en0`）在 Core 被拒 → 体检的 IPv6 探测**不得**用 link-local 地址（见 `ND-01.2` 的实现约束） |
| 2 | NR-02「单次系统授权批处理」 | 三条写入路径**各自**一次 `runPrivilegedBatch`：`ProxyService.clearAll` → `apply` → `applyBatch`（1 批）、`NetworkInfoService.resetDNSToDHCP` → `setDNSServers`（1 批）、`flushDNSCache`（1 批，2 条命令）。**直接串联三者 = 3 次授权弹框** | 成立且是硬约束：NR-02 **必须自建一个批次**，不得串行调用三个既有方法（见裁决 B1、`NR-02.3`） |
| 3 | ND-01 修正 `testPublicDNS` 失实目标 | `NetworkInfoService.swift:323-333` 未改：`target = "223.5.5.5"` 但实际 `dnsQuery("apple.com", type: "A")`，**无 `@server`**；成功分支的 `target` 又写成 `"apple.com（DNS A 记录）"` | 成立。ND-01 负责修正；ND-02 负责让 `dnsQuery` 真正能指定服务器（两者耦合，见 §9 X3） |
| 4 | ND-02 需要 `dnsQuery` 支持 `@server` | `dnsQuery(_:type:)` 在 `NetworkInfoService.swift:230-252`，参数固定 `["+short","+time=2","+tries=1", value, recordType]`；`NetworkServiceError.invalidDNSServer` 已存在（L7） | 需扩签名；**必须向后兼容**（既有调用方：连通性测试、DNS 页、可能新增体检） |
| 5 | ND-03 公网 IP 单源 | `PublicIPService`（L269-302）：单一 `https://api.ipify.org?format=json`，`DiagnosticHTTP.session` 为 ephemeral、**无 `connectionProxyDictionary`**（跟随系统代理） | 成立。直连探测需要**另一个显式清空代理字典的会话**，不能靠环境变量（见 `ND-03.4`） |
| 6 | ND-01 L3「本地端口探活 200 ms」 | 现有 `SBPortProbe`（**App target**，`NWConnection`，默认 300 ms）不可注入、不可单测；`Network` 框架在 Core 可用但未使用 | 必须把探活抽成**可注入闭包/协议**放在 Core，否则 5 场景矩阵只能靠真机（见裁决 B2） |
| 7 | ND-01 L2「TUN 劫持路由 + 进程表判断」 | `RouteEntry` 已有 `isVPNTunnel`（`RouteOutputParser.swift:38`：utun/ppp/ipsec）与 `isDefault`；`InterfaceReader.swift:110` 已标记 utun 等虚拟前缀；`ProcessSampler.sample()`（`ProcessSampler.swift:46`）可列进程名 | 数据源齐备，无需新增解析器 |
| 8 | ND-01 L4「系统真实解析」 | `.dscacheutil` 工具的**提权**路径被 `validatePrivileged` 限死为 `["-flushcache"]`；**非提权** `run(.dscacheutil, …)` 不做参数校验 | 只读 `dscacheutil -q host -a name <domain>` 无需改白名单，也**不得**为它放宽提权白名单（`ND-02.6`） |
| 9 | NR-02/03 的审计与取消语义 | `ToolboxStore.recordAudit(...)` 受 `settingsStore.settings.auditLoggingEnabled` 控制；既有代理路径在授权取消时写一条 `result = .cancelled`、`authorization = .degradedNotExecuted` 的审计并 toast「未修改任何系统代理设置」（`ToolboxStore+Actions.swift:399-404`） | 修复动作沿用同一口径（`NR-02.6`/`NR-03.9`），**不新造**第三套取消语义 |
| 10 | NR-03「预确认弹窗 + 风险告知 + 命令预览」 | `SBConfirmRequest`（`SBConfirmSheet.swift:12-45`）已支持 `kind`、`impacts: [SBImpactItem]`、`requiresAdmin`、`confirmCheckTitle`（输入确认）、`destructive`、`footnote`、`onConfirm` | 组件齐备，无需新造；L4 的「输入确认词」用 `confirmCheckTitle` |
| 11 | ND-04「导出 Markdown」 | 全仓**无 `NSSavePanel`**；既有导出范式 = `SBPreviewPayload` 预览 sheet + `copyToPasteboard`（`FeatureComponents.swift:95`）+ 文案「预览 Markdown，可复制保存」（`AccessAuditView.swift:375-377`） | 按既有范式实现，**不新增文件写入面**（见裁决 B5） |
| 12 | 集成落点与体积 | `ToolboxStore.swift` 968 行 / `ToolboxStore+Actions.swift` 882 行 / `NetworkInfoService.swift` 353 行 / `ProxyService.swift` 345 行 / `NetworkDiagnosticsTab.swift` 347 行（`SBDiagTab` 3 段）；基线 `867e66d` **不存在** `NetworkDiagnosticsService` / `NetworkRepairService` / `NetworkRepairSection`（取证期间实施已新建，见下方工作树快照） | 修复与诊断逻辑必须落在两个新服务里（PRD §四.4 明确不重构 `ToolboxStore`）；`NetworkDiagnosticsTab` 本批上限 **420 行**（`NR-03.12`） |
| 13 | Batch 1 结转项（不影响 Batch 2 进入） | QA：`AU2-03.7` PARTIAL（DNS 取消缺运行中截图）、`AU2-04.3` 仍有 80 个 `compare-*` 在索引（captain 执行 `git rm --cached` 即可）、F4/F5/F6 三条 P3（解析用例覆盖、Ping 说明文案、忽略 SIGTERM 的子进程等超时）。门禁 289/289、G1 四构建 0 warning、DMG VALID | Batch 2 以此为回归基线；**不因结转项阻塞开工**，但 `AU2-04.3` 必须在本批交付前清掉（否则与本批 `.gitignore` 口径自相矛盾） |

**工作树快照（不构成证据，仅防误判）**：本文取证期间 Batch 2 实施已并行开工。定稿时 HEAD 仍为 `867e66d`，工作树含：`M` `Sources/MacToolboxCore/Core/InputValidator.swift`、`Sources/MacToolboxCore/Services/NetworkInfoService.swift`（`dnsQuery` 已加 `server: String? = nil`；`PublicIPService` 已改为多源 `sources[]`）；未跟踪新增 `Sources/MacToolboxCore/Services/NetworkDiagnosticsService.swift`、`NetworkRepairService.swift`、`Sources/MacToolboxCore/Models/NetworkDiagnosticsModels.swift`、`Sources/MacToolboxApp/Features/Network/NetworkDiagnosticsReport.swift`。清单会随并行推进继续变化，**以交付时的 `git status` 为准**；工作树里「已经写成什么样」不能作为任何判据的通过证据（纪律 4）。

**由此产生的四条纪律：**

1. **不得重写 Batch 1 已验收的实现。** `.ping6` 路由、执行器排水、NR-01 白名单都在 289 例测试与 QA 报告保护下；本批只**消费**它们。
2. **修复路径不得串行调用既有写入方法凑功能。** 那是 3 次授权（第 2 条事实），用户在第 2 个弹框点取消就会得到半个状态——正是 Batch 1 修掉的 AU-09 类缺陷的翻版。
3. **诊断服务不写系统。** 任何 `run`/`runPrivileged*` 出现在 `NetworkDiagnosticsService` 中都视为越界（B3）。
4. **每条证据带铭牌**（版本 / 构建时间 / 基线 commit `867e66d` / 是否注入）。修复类证据必须区分「fake 执行器」与「真机」两类，不得混用。

---

## 3. 裁决（范围冻结的核心）

### 3.1 B1 — NR-02 的「单次授权」是硬约束：自建批次，不改既有服务

**裁决**：NR-02 在 `NetworkRepairService` 内**自行拼装** `[PrivilegedCommand]` 并**只调一次** `runPrivilegedBatch`。禁止用「`clearAll` + `resetDNSToDHCP` + `flushDNSCache` 顺序调用」实现（= 3 次授权）。同时：

1. 既有 `ProxyService.apply/applyBatch/clearAll` 与 `NetworkInfoService.setDNSServers/resetDNSToDHCP/flushDNSCache` 的**批次数与语义不得改动**（它们各自只有一个批次，是既有验收面）。
2. 允许在 `NetworkRepairService` 内复用 `ProxyCommandBuilder`（`dnsArguments`/代理命令构造）与 `ProxyService.readConfigurations`、`NetworkInfoService.readDNSServers` 这些**只读/纯函数**件。
3. DNS 复原用 `networksetup -setdnsservers <svc> Empty`（既有白名单已覆盖 `Empty`），**不是**新增子命令。

### 3.2 B2 — 6 层体检必须可注入，5 场景矩阵零真实网络

**裁决**：`NetworkDiagnosticsService` 的构造必须能注入三类外部依赖：命令执行器（复用既有 `SystemCommandExecuting`）、TCP 探活（`@Sendable (String, UInt16, TimeInterval) async -> Bool` 或协议）、HTTP 抓取（复用 `DiagnosticHTTP.Fetcher`）。判据：**5 场景矩阵与 3 条误报负例全部在 `swift test` 内用 mock 输出完成**，测试期间无真实子进程、无真实网络（`pgrep -f 'ping|dig|netstat|dscacheutil'` 采样 = 0 新增）。

理由：L3 现有探活在 App target（第 6 条事实），L4/L5 有真实命令与网络；不可注入就等于把 P0 的判定力交给真机手测。

### 3.3 B3 — 诊断只出建议，修复才写系统

**裁决**：`NetworkDiagnosticsService` **只读**：只允许 `run(...)`（非提权）与注入的探测闭包；**禁止** `runPrivileged*`、禁止写文件、禁止改设置。它的输出是 `NetworkHealthReport`（含 `recommendedRepair` 枚举），由 UI 决定是否跳到修复。

**依据**：PRD §1.3 红线「先诊断、后快照、再修复、必复测」；把修复塞进体检会让「一键体检」变成隐式改系统，也破坏 Demo 模式安全。

### 3.4 B4 — 复测口径统一：同一套 6 层、可注入时钟

**裁决**：NR-02/03 的「自动复测」必须复用**同一个** `NetworkDiagnosticsService` 接口（同一份层定义与判定），输出「修复前 vs 修复后」逐层对比；等待时间（NR-02 800 ms、L3 2 s、L4 3 s）必须通过**可注入的 sleep/clock** 表达，测试中零真实等待。复测失败也必须展示（不得因为修复失败就跳过复测）。

### 3.5 B5 — ND-04「导出」复用既有预览范式，不新增文件写入面

**裁决**：按既有 `SBPreviewPayload` 预览 sheet + 「复制」实现；文案与审计导出一致（「预览 Markdown，可复制保存」）。**不新增 `NSSavePanel`**：全仓无先例、且会扩大写入面。若实施方坚持落盘，必须由用户在系统面板中显式选择路径，**禁止**静默写到桌面/下载目录。

### 3.6 B6 — 风险分级与确认强度必须一致

**裁决**：L1（无中断）→ 普通 warning + `requiresAdmin`；L3（2–5 s）→ warning + 影响清单；L4（3–10 s 全网中断）→ **`destructive: true` + `confirmCheckTitle`（输入确认词）+ 副作用清单（SSH/下载/会议/VPN）+ `launchd` 1–3 s 自动拉起的说明**。反向也判：L1 动作**不得**出现 L4 级措辞（「全网中断」），否则分级失真。

### 3.7 B7 — 本批必须新增「网络修复」第 4 分段（可达性归 Batch 2）

**裁决**：NR-03 有 12 条 UI 判据（风险徽章、命令预览、预确认、复测展示），没有可达入口就无法取证。因此本批在 `NetworkDiagnosticsTab` 的 `SBDiagTab` 新增第 4 段「网络修复」并挂 `NetworkRepairSection`；NR-04 收敛为 **体检主卡片 + 推荐修复联动 + 快捷工具入口 + 960/1440 响应式收口**。

**与 B1-ACC 的差异**：B1-ACC §1.2 曾把「`SBDiagTab` 增第 4 段」写在 NR-04 名下；本文按「可达性跟功能走」重切，记为 §9 X2。

---

## 4. 故障矩阵（ND-01 的判定力，先冻结再实现）

5 个场景 + 3 条误报负例。**场景 ①–⑤ 必须全部用 mock 输入在单测内复现**；期望列是**精确断言**，不是「大致正确」。

### 4.1 5 个故障场景

| # | 场景 | mock 输入要点 | 期望 L1–L5 结论 | 期望状态 | 期望 `recommendedRepair` |
|---|---|---|---|---|---|
| ① | 正常上网 | en0 UP+RUNNING，`192.168.1.10/24`；default → en0 gw `192.168.1.1`；无 utun 劫持路由；无代理；服务 DNS `192.168.1.1`；`dscacheutil` 返回真实 IP；`dig @223.5.5.5` / `@1.1.1.1` 成功；网关 ping 通；直连 HTTPS 200；默认通道 HTTPS 200 | 六层全 normal；无任何 warning；根因摘要为「未发现异常」 | **正常** | **nil**（无推荐修复） |
| ② | 死代理阻断 | 启用服务 HTTP/HTTPS 代理 `127.0.0.1:7890`；TCP 探活失败；直连 HTTPS 200；默认通道 HTTPS 失败；DNS 正常；路由正常 | L3 = error「死代理阻断」；L5 = error「系统代理配置故障」；L4 normal | **部分异常** | 清理失效系统代理（L1） |
| ③ | Fake-IP DNS 残留 | 服务 DNS `198.18.0.2`；`scutil --dns` 同名段；`dscacheutil` 解析失败**或**返回 `198.18.x.x`；`dig @223.5.5.5` 成功；`dig @1.1.1.1` 成功；直连 HTTPS 200；网关 ping 通 | L4 = error「本机 DNS 配置/缓存污染（非外网断连）」；L2 normal；L3 normal | **部分异常** | 复位 DHCP DNS + 刷缓存（L2 组合） |
| ④ | TUN 退出残留路由 | `0.0.0.0/1` 与 `128.0.0.0/1` → `utun3`；`utun3` 存在但无数据通道；**进程表无** mihomo/clash/sing-box/Surge/v2ray/xray/wireguard/tailscaled/openvpn；代理关闭；DNS 正常 | L2 = error「疑似 TUN 退出残留路由」，列出 `0.0.0.0/1`、`128.0.0.0/1` → utun3；L1 列出 utun3 状态；L4/L5 normal | **部分异常** | 一键修复 TUN 退出后断网（L2） |
| ⑤ | 物理断网 | en0 无 IPv4（或 `169.254.x.x`）且非 RUNNING；无 default 路由；DNS 为空；`dig` 两个服务器均超时；直连 HTTPS 失败；默认通道 HTTPS 失败 | L1 = error（无有效 IP / 自指派）；L2 = error（无默认路由）；L4/L5 = error「外网不可达」；**不得**把根因归到代理或 DNS 配置 | **已断网** | 续租 DHCP / 重置活跃网卡（L3）——**不得**推荐 L4 重启 `configd` |

### 4.2 3 条误报负例（防「诊断幻觉」）

| # | 输入 | 必须**不**发生的判定 | 依据判据 |
|---|---|---|---|
| N1 | 同上 ④，但进程表**有** `mihomo`（或 `sing-box`）在运行 | **不得**报「TUN 退出残留路由」（可能是用户正在使用）；只能报「TUN 路由生效中（代理进程在运行）」信息级 | `ND-01.5` |
| N2 | 系统代理指向 `192.168.1.5:8080`（非本机） | **不得**做端口探活、**不得**判「死代理」（避免对内网/公网主机发起探测）；结论写「未检查（非本机代理）」 | `ND-01.7` |
| N3 | 服务 DNS `198.18.0.2`，但 `dscacheutil` 解析**成功**返回真实 IP、`dig` 直连成功 | **不得**报「DNS 解析失败/已断网」；只能报「DNS 配置指向 Fake-IP 段（可疑）」warning | `ND-01.10` |

> 矩阵的用法：`ND-01.13` 要求 5 场景的状态、逐层 level、`recommendedRepair` 三列与上表**逐格一致**；N1–N3 各有独立断言。任何一格偏差即该条不通过——「大致识别」不算。

---

## 5. 验收矩阵

### 5.1 ND-01 6 层全链路体检引擎 · P0

**问题**：现有诊断只有「网关 ping + 一条不指定服务器的 dig + 一次 HTTPS」，无法区分「DNS 坏了」「代理死了」「TUN 路由残留」「物理断网」——这正是 TUN 用户最常见的四种困境（PRD §B 设计理念）。

| 编号 | 判据 | 容差 / 口径 |
|---|---|---|
| ND-01.1 | `NetworkDiagnosticsService` 可注入执行器 + TCP 探活 + HTTP 抓取；构造实例并调用一次体检（全 fake）期间，真实子进程与真实网络请求 | 新增子进程 **0**、fetcher 仅命中注入实现（计数 = 注入次数） |
| ND-01.2 | L1：en0 UP+RUNNING 且有有效 IPv4 → normal；`169.254.x.x` → warning 且文案含「自指派」；接口非 RUNNING 或无 IPv4 → error | 3/3 精确；**实现约束**：不得用 link-local IPv6（`fe80::…`，Core 已拒绝 `%`）做探测目标 |
| ND-01.3 | L1 列出全部 `utun*` 接口及其状态，且 utun 不算作物理接口（不参与「物理接口是否拿到 IP」判定） | 列表含全部 utun，数量与 mock 一致 |
| ND-01.4 | L2：识别 `0.0.0.0/1`、`128.0.0.0/1`、`198.18.0.0/15`、`198.18.0.0/16` 或 `default` → `utun*` 的劫持路由，输出命中的 destination + interface | ≥1 条命中 → warning；命中集合精确 |
| ND-01.5 | L2：有劫持路由**且**无活跃代理/VPN 进程 → 「疑似 TUN 退出残留路由」；**有**同名进程在运行 → 不报残留（N1） | 进程名单大小写不敏感、允许带路径后缀（`/Applications/…/mihomo`） |
| ND-01.6 | L3：代理指向 `127.0.0.1`/`localhost`/`::1` 且端口探活失败 → 「死代理阻断」error（高置信度）；探活成功 → 不报死代理 | 探活超时 ≤ 200 ms（注入实现按调用参数断言） |
| ND-01.7 | L3：代理指向非本机 host → **不做探活**（探活闭包调用次数 = 0），层结论为「未检查（非本机代理）」（N2） | 精确 |
| ND-01.8 | L4：`scutil --dns`/服务 DNS 含 `198.18.x.x` 或 `127.0.0.1`/`::1`（且对应 53 无监听）→ warning「DNS 配置异常」；文案必须能与「外网不可达」区分 | 关键词：配置异常 / 外网不可达 不得混用 |
| ND-01.9 | L4 三通道并列且字段独立：系统真实解析（`dscacheutil`）、`dig @223.5.5.5`、`dig @1.1.1.1`；每条含 ok/耗时/摘要 | 3 条独立记录，不得合并为单一 bool |
| ND-01.10 | L4 交叉结论：直连 DNS 成功 + 系统解析失败或返回 `198.18.x` → 「本机 DNS 配置/缓存污染（非外网断连）」；N3（系统解析成功）→ 只报「配置指向 Fake-IP 段（可疑）」 | 两例精确 |
| ND-01.11 | L5：直连 HTTPS 与默认通道 HTTPS **分别**探测；直连成功+默认失败 → 「系统代理配置故障」；两者都失败 → 「外网不可达」 | 2/2；直连探测必须显式绕过系统代理（同 `ND-03.4` 口径） |
| ND-01.12 | L5：网关 ping 与公网纯 IP ping（`223.5.5.5`/`1.1.1.1`）结果入层结论；网关通+公网不通 → 上游/运营商结论，不归因代理 | 精确 |
| ND-01.13 | L6 汇总：`NetworkHealthReport` 含 `status ∈ {正常, 部分异常, 已断网}`、逐层结论（layer/level/detail/durationMs）、根因摘要、`recommendedRepair`；§4.1 五场景三列**逐格一致** | 5/5 场景 + N1–N3 负例 |
| ND-01.14 | 并发与取消：各探测注入 300 ms 延迟 → 单次体检墙钟 **≤ 1.5 s**（前提：6 层并发且层内独立探测也并发；若某层内串行，须在证据中说明并把该判据上限放宽到 ≤ 2.4 s）；真机 ≤ 5 s；取消后 ≤ 300 ms 返回 cancelled，且此后 1 s 内无新增子进程（`pgrep` 采样） | 墙钟 + 采样；放宽须附「串行说明」证据 |

**证据**：`NetworkDiagnosticsTests` 类 5 场景 + 3 负例（`data/nd-01-matrix.txt` 记录逐格对照）、注入计数断言、真机一次体检耗时与取消录屏/时间戳、`logs/grep-nd01.txt`（诊断服务无 `runPrivileged`）。

**非目标**：不做 PF 检测/修改；不做后台周期体检；不做多网卡优先级推荐；不引入第三方网络库；不改 `RouteOutputParser`/`InterfaceReader`/`ProcessSampler` 的既有解析口径。

**实现约束**：L1–L5 全部只读（`run` 非提权 + 注入闭包）；`recommendedRepair` 只做枚举映射（清理代理 / DNS 复位 / TUN 修复 / DHCP 续租 / 重启网络服务），**不得**由诊断服务直接执行。

---

### 5.2 ND-02 DNS 查询支持指定服务器 + 系统解析对照 · P1

**问题**：`dnsQuery` 无法指定服务器（L4 的交叉诊断因此做不到），用户在 UI 上看到的「公网 DNS」其实是系统 resolver 的结果；`/etc/hosts`、scoped resolver、Fake-IP 劫持都看不出来。

| 编号 | 判据 | 容差 |
|---|---|---|
| ND-02.1 | `dnsQuery` 支持可选 `server`；指定时 `dig` 参数含独立 `"@223.5.5.5"`，且该参数位于目标名之前 | 参数形状精确 |
| ND-02.2 | 指定 `223.5.5.5` → 记录执行器断言包含 `@223.5.5.5`；未指定 → 参数**不含** `@`（回退系统 resolver，与基线一致） | 2/2 |
| ND-02.3 | 非法 server：`1.1.1.1;id`、`223.5.5.5/24`、`not-an-ip`、长度 > 45 → UI 与 Core 双重拒绝，执行器调用 | = 0 次 |
| ND-02.4 | 签名向后兼容：既有调用方（连通性测试、DNS 页）编译与行为不变；既有 DNS 用例全绿 | 0 破坏 |
| ND-02.5 | 系统真实解析对照：`dscacheutil -q host -a name <domain>` 结果作为**独立**一行展示，三态（有记录/无记录/失败）文案明确 | 3/3 |
| ND-02.6 | `dscacheutil` 走**只读**路径（`run`）；`validatePrivileged(.dscacheutil)` 仍只允许 `["-flushcache"]`（不放宽） | 集合/断言 + grep |
| ND-02.7 | 结果模型带来源标记（system / 指定 server / 默认），UI 不得把系统解析写成「公共 DNS」 | 精确 |
| ND-02.8 | 单项超时不影响整体：`dig` 超时 → 该行「超时」，系统解析行仍展示；两项总耗时 ≤ 单项超时 × 1.5（并发） | 计时 + 两态截图 |

**证据**：`dnsQuery` 新增参数的单测（2 正例 + 4 负例）、参数形状断言、DNS 页两态截图（系统 vs 指定 `223.5.5.5` 差异）、`logs/grep-nd02.txt`。

**非目标**：不做 DNS over HTTPS/TLS；不做服务器列表持久化；不改 `isValidDNSServer` 的接受面；不改 `dig` 超时（`+time=2 +tries=1`）；不改 DNS 页的记录类型集合。

**实现约束**：`server` 必须经 `InputValidator.isValidDNSServer`；`@` 拼接**不得**拼接用户原串（防 `@1.1.1.1 extra` 注入），若支持 IPv6 服务器，需在证据里说明 `dig` 的写法（`@2606:4700:4700::1111` 环境实测）。

---

### 5.3 ND-03 公网出口 IP 多源降级 + 直连/通道标识 · P1

**问题**：单一海外接口超时即「不可用」；且不区分「当前出口是代理还是直连」，用户无法核实自己是否真的走了代理。

| 编号 | 判据 | 容差 |
|---|---|---|
| ND-03.1 | 主源失败（超时/5xx/非法体）→ 自动切备用源并返回有效 IP；结果标注实际来源（provider 字段 = 真正响应的源） | 至少 2 源；切换 1 次 |
| ND-03.2 | 全源失败 → `unavailable(reason)` 含逐源失败摘要；**不得**编造 IP | 精确 |
| ND-03.3 | 未点击按钮 → fetcher 调用 = 0；页面停留 30 s 不自动查询（无定时器） | = 0 |
| ND-03.4 | 双栏：**直连出口**探测使用 `connectionProxyDictionary = [:]` 的会话；**当前通道出口**使用跟随系统代理的会话（默认行为）；两栏各自独立按钮/结果 | 代码审查 + 两个 fetcher 注入断言 |
| ND-03.5 | 两值不同 → 提示「当前经代理/VPN」；相同 → 提示「直连」；任一失败 → 只展示成功的一栏，另一栏写明失败原因 | 3/3 |
| ND-03.6 | 超时预算：单源 ≤ 6 s；全源串行 ≤ 18 s 或并发 ≤ 6 s；查询期间显示「查询中」，可重试 | 精确 |
| ND-03.7 | 响应体非 IP（HTML/空/JSON 异常）→ 丢弃并降级下一源，UI 不出现 HTML 片段 | 1 例 |
| ND-03.8 | 不新增遥测、不自动上报；UA 与既有 `SysBox/1.0 (manual public IP query)` 口径一致 | grep + 代码审查 |

**证据**：`PublicIPService` 新增用例（主源超时切备用、全源失败、非法体、零自动请求）、双栏 fetcher 注入断言、UI 两态截图（一致/不一致）、`logs/grep-nd03.txt`。

**非目标**：不做地区/运营商识别；不做出口 IP 历史；不做测速；不缓存上次结果到磁盘；不改 `PublicIPState` 的既有四种状态语义（可加字段，不得删）。

---

### 5.4 ND-04 一键复制/导出脱敏诊断报告 · P1

**问题**：诊断结论只存在于界面，用户无法带着证据去求助（论坛/客服/同事），且复制原始配置容易带出 PAC URL 里的凭据或 token。

| 编号 | 判据 | 容差 |
|---|---|---|
| ND-04.1 | 「复制诊断报告」→ 剪贴板内容为合法 Markdown（有标题/表格或列表结构），并 toast「已复制」 | 结构断言 + 剪贴板读回 |
| ND-04.2 | 「导出 Markdown」→ 走既有 `SBPreviewPayload` 预览 sheet（标题含「诊断报告」，可复制保存）；不新增静默写文件路径 | 截图 + grep（无 `NSSavePanel` 静默分支 / 无 `write(to:` 到固定路径） |
| ND-04.3 | 报告必含六节：采集时间 / 活跃接口与 IP / 默认路由与可疑 TUN 路由 / 代理配置 / DNS 配置与解析对照 / 6 层结果与建议修复项 | 6/6（缺一即失败） |
| ND-04.4 | 脱敏：样本 `http://user:pass@10.0.0.1:8080/pac?token=abc123` → 报告中不含 `pass`、`abc123`、`user:`；`InputValidator.redactURLsForLog` 同口径 | 逐项断言 = 0 命中 |
| ND-04.5 | 报告与当前 UI 同一次体检结果一致：同一次点击后界面与报告的状态/层结论逐项相等（不得二次采集产生漂移） | 差 = 0 |
| ND-04.6 | Markdown 生成为纯函数（输入 `NetworkHealthReport` + 配置快照 → 输出 String）：同一输入两次输出除时间戳外逐字相等；可在 Core 单测 | 2 次 diff = 0（除时间） |
| ND-04.7 | 未体检/体检中：按钮禁用或报告明确写「尚未执行体检」；不得导出半成品 | 精确 |
| ND-04.8 | 报告不含明文命令路径以外的系统隐私（不含用户名/家目录以外的绝对路径可选）；不写审计日志、不落盘 | grep + 代码审查 |

**证据**：脱敏样本单测（`data/nd-04-redaction-sample.md` 输入输出对照）、6 节结构断言、预览 sheet 截图、两次生成 diff、禁用态截图。

**非目标**：不做 HTML/PDF 导出；不做自动上传；不改 `redactURLsForLog` 规则；不新增网络请求（导出纯本地）。

---

### 5.5 NR-02 「TUN 模式退出后断网」一键专项修复 · P0

**问题**：关掉代理的 TUN 模式后经常彻底断网——残留的 `0/1`、`128/1` 路由把流量吸到已消失的 utun，或 Fake-IP DNS 指向不存在的 `198.18.0.2`。用户只能靠猜或重启系统。

| 编号 | 判据 | 容差 |
|---|---|---|
| NR-02.1 | 前置冲突提醒：检测到代理/VPN 进程在运行 → 预确认面板列出进程名并提示「请先退出对应客户端，否则修复后配置可能被立即重写」；未检测到 → 无该段 | 2/2 |
| NR-02.2 | 写前快照：`readConfigurations` 采集代理快照并**持久化**（重建 service 后仍可读回），含每服务 HTTP/HTTPS/SOCKS/PAC；采集失败 → 中止、零写入 | 快照可读回；失败例 0 写入 |
| NR-02.3 | **单次授权**：完整修复流程 `runPrivilegedBatch` 调用次数 = 1（2 个受影响服务仍 = 1） | = 1（fake 计数） |
| NR-02.4 | 批次内容按诊断动态拼装且顺序固定：清代理 → `-setdnsservers … Empty` → `route -n delete … -interface utunX`（`allowsFailure: true`）→ `dscacheutil -flushcache` + `killall -HUP mDNSResponder` | 命令集合 + 顺序精确 |
| NR-02.5 | 只含需要的步骤：无死代理 → 无代理命令；DNS 正常 → 无 `-setdnsservers`；无残留路由 → 无 `route` | 3 例（各缺一） |
| NR-02.6 | 授权取消：零变更（fake 终态 = 修复前）+ 1 条 `result=cancelled` 审计 + toast 含「未修改」；`loadSnapshots()` 数量与修复前**相同**（不留可回滚快照） | 4 项精确 |
| NR-02.7 | 失败回滚：批次非零退出/超时 → 代理按快照回滚、DNS 回写修复前值（快照里已有），文案含失败原因 + 回滚结果；回滚失败必须明说「请手动检查」 | 2 例（非零/超时） |
| NR-02.8 | 复测：修复后经**可注入时钟**等待 800 ms，自动重跑同一 6 层体检，输出「修复前 vs 修复后」逐层对比 + 状态变化；复测失败也展示 | 注入时钟断言 sleep=0.8s；对比字段齐全 |
| NR-02.9 | 审计 1 条成功记录：含快照 ID、动作清单（命令形状，不含明文家目录/凭据）、修复前摘要、复测结论；`privilegeLevel ≥ L2`、`authorization = systemAuthorizationDialog` | 字段齐全 |
| NR-02.10 | Demo 模式：`demoBlocked()` 拦截，`runPrivilegedBatch` 调用 = 0，UI 明确「演示模式不执行」 | = 0 |
| NR-02.11 | 只有 1 次提权批次：fake 调用序列中 `runPrivilegedBatch` = 1、`runPrivileged`（单条）= 0 | 精确 |
| NR-02.12 | 范围最小化：3 个服务仅 1 个有死代理 → 批次只含该服务的代理命令；未命中的服务不出现在任何命令里 | 精确 |
| NR-02.13 | 幂等：修复进行中重复点击被忽略（按钮禁用/guard）；连续两次修复各自基于当时状态，不产生重复快照叠加（第二次快照 = 第一次修复后的状态） | 2 项精确 |
| NR-02.14 | 修前状态读取失败（`networksetup -getwebproxy` 报错）→ 中止并提示，零写入（与 `ProxyService` 预读失败口径一致） | 1 例 |

**证据**：`NetworkRepairTests`（fake 执行器）覆盖 .2–.7/.9/.11–.14；批次命令清单打印（`data/nr-02-batch.txt`）；UI 截图：预确认面板（含进程提醒）/ 修复中 / 修复后对比 / 取消后；`pgrep` 与 osascript 计数（真机一次）；审计导出片段。

**非目标**：不做后台自愈；不改 `ProxyService`/`NetworkInfoService` 的既有写入方法；不处理 PF/防火墙；不动 `/etc/resolv.conf`（macOS 由 `networksetup` 管服务 DNS）；不重启 `configd`（那是 L4，NR-03）；不写 `preferences.plist`。

**实现约束**：整批必须能在**一次** `privilegedScript` 内表达（既有 `PrivilegedCommand` 支持 `allowsFailure`）；`route` 删除的 `destination` 必须来自诊断命中的白名单 CIDR，不得重新从路由表自由取值；`networksetup` 服务名必须来自 `listServices` 的真实服务名。

---

### 5.6 NR-03 分层网络修复工具箱（L1–L4） · P0

**问题**：从「代理端口死了」到「`configd` 僵死」的修复手段差 4 个数量级，一上来就杀进程会把用户的 SSH/下载/会议一起干掉。需要按「由轻到重、先可逆后重启」分级，并让用户看清代价。

| 编号 | 判据 | 容差 |
|---|---|---|
| NR-03.1 | 动作齐备且映射白名单（**6 个入口**：L1×2、L2、L3×2、L4）：L1 清理失效代理（`networksetup` 关代理）；L1 刷 DNS（`dscacheutil -flushcache` + `killall -HUP mDNSResponder`）；L2 = NR-02 一键；L3 续租 DHCP（`ipconfig set enX DHCP`）**或** 服务重启（`-setnetworkserviceenabled off/on`）；L4 重启服务（`killall -TERM configd` + `killall -TERM mDNSResponder` + `dscacheutil -flushcache`） | 6 个入口逐一可触发，命令形状精确 |
| NR-03.2 | 每个动作卡片显示：风险徽章（无中断 / 短断网 2–5 s / 全网中断 3–10 s）、影响说明、可展开的**精确命令预览**（L1×2、L3×2、L4 共 5 张卡片；L2 卡片复用 NR-02 流程，入口必须存在） | 5/5 卡片 + L2 入口；徽章文字精确 |
| NR-03.3 | 预确认：所有写动作走 `SBConfirmSheet`，`requiresAdmin = true`；L4 额外 `destructive = true` + `confirmCheckTitle`（输入确认词）+ 副作用清单（SSH/下载/会议/VPN）+ 「`launchd` 1–3 s 自动拉起」 | L4 五项齐全；其余三项至少 impacts |
| NR-03.4 | 风险分级不串味：L1 动作文案**不含**「全网中断/SSH 中断」；L4 必须含 | 正反各 1 例 |
| NR-03.5 | 每次动作 = **1** 个提权批次：L1 刷 DNS = 1、L1 清代理 = 1、L3 续租 = 1、L3 服务重启 = 1、L4 = 1（批内 3 条命令） | 5/5 = 1 |
| NR-03.6 | 收敛与复测：动作后按级别等待（**本文件规定**：L1 ≤ 0.5 s、L3 2 s、L4 3 s，全部**可注入时钟**）并触发 6 层复测，展示结论（恢复/仍异常） | 3 档精确；注入时钟断言；L1 的实际值须在证据中写明 |
| NR-03.7 | 审计：每动作 1 条（成功/失败/取消），含动作名、等级、命令形状、复测结论；取消 = `result=cancelled` | 3 态各 1 例 |
| NR-03.8 | Demo 模式：L1/L3/L4 五个动作全部拦截，`runPrivilegedBatch` 调用 = 0（L2 的 Demo 拦截由 `NR-02.10` 判） | = 0 |
| NR-03.9 | 取消授权：零变更 + `cancelled` 审计 + toast「未修改任何系统设置」；与 `NR-02.6` 同口径 | 精确 |
| NR-03.10 | 失败可读：非零退出/超时 → 明确「未恢复/部分恢复」+ 下一步建议（如「建议排查物理路由器」），不得静默 | 2 例 |
| NR-03.11 | 动作隔离：L1/L3/L4 可单独执行，不依赖 NR-02 状态；NR-02 内部**不得**调用 L3/L4 动作（一键修复不重启 configd） | 代码审查 + 调用序列断言 |
| NR-03.12 | 文件边界：逻辑在 `NetworkRepairService.swift`，视图在新 `NetworkRepairSection.swift`；`NetworkDiagnosticsTab.swift` ≤ **420 行**（基线 347） | 行数 + 目录检查 |

**证据**：5 动作的 fake 批次断言（`data/nr-03-actions.txt`）、L4 确认面板截图（含输入确认与副作用）、L1 卡片截图（无中断徽章）、复测对比截图、Demo 拦截截图、审计三态导出、行数检查。

**非目标**：不做「全部修复」一键串行执行（避免 LLM 式连招）；不做定时自愈；不做 PF；不做 `-setmanual` 静态 IP 配置；不改动作顺序之外的既有代理/DNS 服务；不给 L4 增加「跳过确认」选项。

**实现约束**：L4 的批次必须严格三命令且顺序固定（`configd` → `mDNSResponder` → `flushcache`）；`killall -TERM configd` 的 `allowsFailure` 为 **false**（它不存在说明系统异常，必须暴露失败），`mDNSResponder` 可为 true（精简系统可能缺）。

---

## 6. Batch 3 边界与再入条件

| 项 | 批次 | 再入前置条件 | 本批留下的接口 |
|---|---|---|---|
| NR-04 网络 UI 整合 | Batch 3 | **ND-01、NR-03 已合入** | `NetworkHealthReport.recommendedRepair`、`SBDiagTab` 第 4 段（B7）、`NetworkRepairSection` |
| NR-05 诊断/修复测试套件 | Batch 3 | **ND-01、NR-01、NR-02、NR-03 已合入** | 本批的 5 场景矩阵、NR-02/03 批次断言可直接扩成独立套件；**不得重写**第二套白名单/诊断断言 |
| AU2-05 WiFi 单测 + `ToolsView` 拆分 | Batch 3 | 无 | 无 |
| PRD §四 四项延后 | v1.0 全期不做 | — | — |

**Batch 3 需要复用、本批不得提前做的**：体检主卡片（一键体检 + 推荐修复按钮联动）、960/1440 响应式收口、快捷工具「网络诊断与修复…」入口、`NetworkDiagnosticsTab` 的分段视觉重构（本批只加第 4 段，不重排其余 3 段）。

---

## 7. 度量与证据规范

### 7.1 环境

- 功能与核心类判据：本机优先（Apple Silicon / macOS 14+），Debug 与 `-O` 均可，同一判据前后对比同构建配置。
- 真机类（`ND-01.14`、`NR-02`/`NR-03` 的真机一次）：必须写 `loadavg`，并注明「真实授权一次」还是「fake 执行器」。
- 计时类（`ND-01.14`、`NR-02.8`、`NR-03.6`）：单测内用注入时钟断言**等待参数**，真机计时只作辅助证据。

### 7.2 证据目录（冻结）

```
docs/qa-v100/
  batch2/
    shots/   nd-01-matrix-960x700-light.png
             nd-02-dns-server-vs-system-960x700-light.png
             nd-03-direct-vs-proxy-960x700-light.png
             nd-04-export-preview-960x700-light.png
             nr-02-confirm-running-proxy-960x700-light.png
             nr-02-before-after-960x700-light.png
             nr-03-l4-confirm-960x700-light.png
             nr-03-l1-card-960x700-light.png
    data/    nd-01-matrix.txt              # 5 场景 + 3 负例逐格对照
             nd-04-redaction-sample.md     # 脱敏输入/输出对照
             nr-02-batch.txt               # 批次命令清单（形状）
             nr-03-actions.txt             # L1/L3/L4 五动作 + L2 的批次与时钟断言
             gate-summary-batch2.txt
    logs/    build.log test.log static.log grep-*.txt   # 不入库
```

- 每张截图配同名 `.txt` 铭牌（版本 / 构建时间 / **基线 `867e66d`** / profile / 外观 / 是否注入）。
- 修复类截图必须标「fake 执行器」或「真机一次授权」，不得混用（纪律 4）。

### 7.3 新增测试门禁（**≥ 34 例**，落在 `MacToolboxCore`）

| 序号 | 覆盖对象 | 必须覆盖的行为 | 对应判据 |
|---|---|---|---|
| 1 | `NetworkDiagnosticsService` L1 | 三项分支（正常/169.254/无 IPv4）+ utun 列表 | ND-01.2/.3 |
| 2 | 同上 L2 | 4 类劫持路由命中 + 进程在运行不报残留 | ND-01.4/.5 |
| 3 | 同上 L3 | 本机代理探活失败/成功 + 非本机不探活 | ND-01.6/.7 |
| 4 | 同上 L4 | 配置异常、三通道、交叉结论（含 N3） | ND-01.8–.10 |
| 5 | 同上 L5 | 直连/默认通道四种组合 + 网关/公网 ping | ND-01.11/.12 |
| 6 | 同上 L6 | 5 场景状态 + 逐层 level + 推荐修复（逐格） | ND-01.13 |
| 7 | 同上 | 并发墙钟与取消 | ND-01.14 |
| 8 | `dnsQuery(server:)` | 2 正例 + 4 负例 + 向后兼容 | ND-02.1–.4 |
| 9 | DNS 对照/来源标记 | 系统解析三态 + 来源标记 | ND-02.5/.7 |
| 10 | `PublicIPService` | 主源超时切备用 / 全源失败 / 非法体 / 零自动请求 | ND-03.1–.3/.7 |
| 11 | 直连/通道会话 | 代理字典清空与默认会话分别注入 | ND-03.4 |
| 12 | 报告生成纯函数 | 6 节结构 + 脱敏 + 两次一致 | ND-04.3/.4/.6 |
| 13 | `NetworkRepairService` 快照 | 持久化回读 + 采集失败零写入 | NR-02.2/.14 |
| 14 | 同上 批次 | 单批次 + 动态拼装 + 顺序 + 最小化 | NR-02.3–.5/.11/.12 |
| 15 | 同上 取消/失败 | 取消零变更不留快照 / 失败回滚代理+DNS | NR-02.6/.7 |
| 16 | 同上 复测/审计 | 800 ms 注入时钟 + 审计字段 | NR-02.8/.9 |
| 17 | `NetworkRepairService` 动作层 | L1/L3/L4 五动作各 1 批（L2 见 NR-02.3）+ 收敛时钟 + 审计三态 | NR-03.5–.7 |
| 18 | 同上 隔离/幂等 | 动作互不依赖、重复点击忽略 | NR-02.13、NR-03.11 |

> 表内 18 行按「一行至少 2 例」计，**断言用例数不得低于 34**。测试文件名不预设（NR-05 在 Batch 3 才冻结套件形态）。

### 7.4 工具

| 用途 | 工具 | 变更 |
|---|---|---|
| 构建/测试/静态门禁 | `docs/qa-v100/scripts/gates-batch1.sh` | 复制为 `gates-batch2.sh`，`BASELINE_TESTS=289`（Batch 1 收口口径） |
| 6 层矩阵 | 新增 `scripts/nd01-matrix-probe.sh`（可选） | 或直接引用单测输出 |
| 脱敏核对 | `grep` 断言 + `data/nd-04-redaction-sample.md` | 新增 |
| 批次/时钟 | 单测内 fake 执行器与注入时钟 | 新增 |

---

## 8. 门禁与失败处理

| 门禁 | 内容 | 通过条件 |
|---|---|---|
| **G1 构建** | `swift build -c release` + `scripts/build_app.sh` + `scripts/build_dmg.sh` | **0 warning / 0 error**；DMG VALID（沿用 Batch 1 口径） |
| **G2 测试** | `swift test` | **289 基线全绿不减** + §7.3 新增 ≥ 34 例全绿 |
| **G3 证据** | §5 逐条判据 | 每条都有 §7.2 规范内证据；缺一条即该条不通过 |
| **G4 安全与负例** | 5 场景矩阵、N1–N3、`NR-02.3/.6/.10/.11`、`NR-03.4/.5/.8/.9` | 全部真实跑过：场景用 mock、批次用 fake、Demo 用真机 UI |
| **G5 真机一次** | 真机各执行一次 NR-02 与 L4（用户授权） | **允许标「未取证」**（需 captain 批准），但不得伪造；其余判据不因此降级 |
| **G6 独立复核** | QA 复验 + UI 复核可见面 | 两者 verdict 均 pass；**实施方不得自评**；PM 不参与实现 |

**失败处理**：

- 按项回退，不整包打回。
- **任一 P0（ND-01 / NR-02 / NR-03）失败 → `v1.0.0-beta` 不发版**；ND-02/03/04 为 P1，可进 v1.0.0 已知问题但须在 release notes 写明，且不得以「先放行、后面补」为由跳过 G4。
- **不得为过判据而放宽安全面**：把 `dscacheutil`/`dig` 塞进提权白名单、给 `.killall` 加 `-9`、允许任意 `route delete`、允许任意 `networksetup` 子命令——出现任一即整批退回。
- 新增测试导致 289 例任一失败 → 视为该条未完成；若既有用例断言的是**旧行为**，须 captain 批准并在 §9.3 记录，不得实施方自行删改用例。
- **诊断服务里出现 `runPrivileged` → 该条直接判失败**（B3 红线），不接受「只是复用一下」。

---

## 9. 裁决记录与待决事项

**待决：2 项（D-2、D-3）。**

### 9.1 与 PRD 的冲突清单（实施方按本文件执行）

| 编号 | PRD 位置 | 冲突 / 事实 | 本文裁决 |
|---|---|---|---|
| X1 | NR-02「单次系统授权批处理」 | 既有三条写入路径各自 1 批（`clearAll`/`resetDNSToDHCP`/`flushDNSCache`），串行调用 = 3 次授权 | 裁决 B1 + `NR-02.3/.11`：自建 1 批；不改既有方法的批次数 |
| X2 | NR-04 含「诊断页分段新增网络修复子标签」 | 该分段是 NR-03 的可达前提；放到 Batch 3 会让 NR-03 的 12 条 UI 判据在 Batch 2 无法取证 | 裁决 B7：第 4 段归 **Batch 2**；NR-04 收敛为体检主卡片 + 推荐修复联动 + 快捷入口 + 响应式 |
| X3 | ND-01 修 `testPublicDNS` vs ND-02 改 `dnsQuery` | 两者同处一文件且强耦合：ND-01 的 L4「直连公共 DNS」必须能指定服务器，而 `@server` 能力属 ND-02 | 允许 **ND-02 先落 `server` 参数**，ND-01 直接消费；两者判据各自独立，不因先后顺序放水 |
| X4 | PRD ND-01「总耗时 < 5 秒」 | 真机 6 层含外部网络（HTTPS/DNS），5 s 受网络影响 | `ND-01.14` 双口径：mock 注入 ≤ 1.5 s（硬判据，层内串行时 ≤ 2.4 s）+ 真机 ≤ 5 s（辅助，超时需注明环境） |
| X5 | PRD ND-04「导出 Markdown」 | 全仓无 `NSSavePanel`，既有范式是预览 + 复制 | 裁决 B5：复用 `SBPreviewPayload`；不新增静默写盘。若要落盘必须用户显式选路径 |
| X6 | PRD NR-02 只要求「代理快照持久化 + 可回滚」 | 但同一步骤也采集了 DNS 快照；失败时若只回滚代理，会留下「DNS 已改、代理已回滚」的半状态 | `NR-02.7` 要求失败时**代理 + DNS 都回滚**；成功后的「一键回滚」UI 仍只针对代理（不扩大 UI 面） |
| X7 | PRD NR-03 L3「`ipconfig set enX DHCP` **或** `networksetup … off && on`」 | 二选一不明确，验收会漂 | `NR-03.1` 允许实现选一种**或两种都做**，但每个动作的批次计数与徽章必须与其真实命令一致；不得把「off && on」写成 2 次批次 |
| X8 | PRD ND-01 L2 进程名单（8 个） | 名单是启发式，不是安全边界 | `ND-01.5` 只要求「名单内进程在运行 → 不报残留」；**不要求**穷举所有代理进程（新客户端漏报属已知限制，写进 release notes） |
| X9 | 未提 | scoped IPv6（`fe80::1%en0`）已在 Batch 1 被 Core 拒绝 | `ND-01.2` 实现约束：体检不得用 link-local 做探测目标；如需链路本地检测，只能取接口地址做**存在性**判断，不发包 |
| X10 | 未提测试基线 | Batch 1 收口为 **289** 例（`gates-batch1.sh` 口径见 QA 报告） | `§7.4`：`gates-batch2.sh` 必须显式 `BASELINE_TESTS=289` |
| X11 | 未提 Batch 1 结转 | `AU2-03.7` PARTIAL、`AU2-04.3` 80 个 compare 文件仍在索引 | `AU2-04.3` 必须在 Batch 2 交付前清（captain 一条命令）；`AU2-03.7` 补截图或 §9.3 裁决，不阻塞本批 |

### 9.2 实施中若发现新的 P0 级缺陷

**不夹带**：记入 §9.3，由 captain 决定并入本批（批注 `+`）或进 Batch 3。判据一经追加即适用同一门禁。

### 9.3 追加裁决（append-only）

| 日期 | 编号 | 内容 | 决定人 |
|---|---|---|---|
| — | — | 暂无 | — |

### 9.4 待决事项

| 编号 | 内容 | 影响 | 需谁决定 |
|---|---|---|---|
| D-2 | `AU2-04.3` 的 80 个 `docs/qa-v090/data/compare-*` 是否在 Batch 2 交付前 `git rm --cached` | 关系到 B1-ACC 的 AU2-04 是否完整收口；一条命令即可，但属 Batch 1 归属 | captain |
| D-3 | `AU2-03.7`（DNS 取消运行中截图）是补证据还是按「代码同构」裁决关闭 | 影响 Batch 1 的最终 verdict，不影响 Batch 2 开工 | captain / QA |

---

## 10. 变更记录

| 版本 | 日期 | 变更 |
|---|---|---|
| v1.0 | 2026-12-21 | 初稿：范围冻结（ND-01~04 + NR-02/03，**64 条判据**）、13 条基线核对（含「三条写入路径各自 1 批」与 5 项依赖 API 现状）、7 条裁决（B1 单批次 / B2 可注入 / B3 诊断不写系统 / B4 复测同一套 / B5 导出复用预览 / B6 分级一致 / B7 第 4 段归本批）、5 场景 + 3 负例故障矩阵（逐格期望）、逐项判据与证据、Batch 3 边界、证据规范与 ≥34 例测试门禁、G1–G6、11 条冲突裁决（X1–X11）、待决 D-2/D-3 |

> 本轮按团队约定**只写文档、不 `git commit`**。

---

## 11. PM 签署

| 项 | 内容 |
|---|---|
| 签署人 | 产品经理（product-manager / Workbuddy Alice） |
| 日期 | 2026-12-21 |
| 签署标的 | **范围与判据**（§1、§3、§4、§5、§6、§8），不签署任何「已通过」结论 |
| 冻结结论 | `v1.0.0-beta` Batch 2 = **ND-01~04 + NR-02 + NR-03（64 条判据）**；诊断只出建议、修复必单批授权 + 快照 + 回滚 + 复测 + 审计；NR-04/NR-05/AU2-05 整体延后；P0 任一失败即不发版 |
| 不签署事项 | 「Batch 2 完成」「TUN 断网已解决」「v1.0.0-beta 可发布」——一律需 QA 复验 + 独立复核后由 captain 决定 |
| 效力 | 与 PRD 冲突时以本文 §9.1 为准；与 B1-ACC 的差异仅 §9.1 X2 一处（第 4 段归属），其余继承 B1-ACC 的证据规范 |
| 转交 | 判据实现 → 后端/前端；5 场景矩阵与批次断言 → QA（可按 §7.3 预置用例）；风险分级与命令预览可见面 → UI；`NR-02.3`（单批次）与 `ND-01.13`（逐格一致）为**本批最易失败的两条**，实施方如判断不可做须在 §9.3 提出，不得静默降级 |
