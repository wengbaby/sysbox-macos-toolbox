# SysBox v1.0.0 Batch 1 验收矩阵与范围冻结

| 项 | 内容 |
|---|---|
| 文档 | `docs/2026-12-21-sysbox-v100-acceptance.md` |
| 版本 / 状态 | v1.0 · **范围冻结**：生效后不再新增需求；只允许按 §8 追加裁决记录、按 §9 记变更 |
| 输入 | `docs/2026-12-21-sysbox-v100-network-repair-and-audit-prd.md`（下称 PRD，随提交 `054f71a` 落地）；代码基线 **`054f71a`**（v0.9.0 收口 + PRD）；`docs/2026-12-20-sysbox-v081-acceptance.md`（下称 v081-A，继承其证据规范与门禁纪律） |
| 角色 | 产品经理定判据（本文）；实施方改代码；QA 取证；UI 复核可见面；captain 决定发版 |
| 交付版本 | `v0.9.1`（PRD §三 Batch 1 目标版本） |
| 一句话结论 | 本批 = PRD Batch 1 的**五项**：AU2-01/02/03/04 + NR-01，共 **50 条判据**（3 项 P0 + 2 项 P1，不按优先级再筛）。NR-01 **只落白名单与参数校验**，不落任何修复动作与 UI。ND-01～ND-04、NR-02～NR-05、AU2-05 **一律不进本批**，即使与本批改同一文件。PRD 与基线事实**不符 8 处**（行号、文件位置、空目录、`-W` 语义、`ping6` 解析、缺第三处重复点、`.git` 瘦身不可达、报告指针），另有 **3 条**范围/口径裁决（X5、X10、X11）；§2 逐条重钉，§8.1 给出裁决 |

> 本文只定义「怎样才算做完、凭什么证据算」，不写实现方案。实现方式归实施方，取证方式归 QA。

---

## 1. 范围冻结摘要

### 1.1 本批五项

| 项 | 优先级 | 缺陷 / 目标 | 基线位置（`054f71a`） | 判据节 | 判据数 |
|---|---|---|---|---|---|
| AU2-01 IPv6 Ping 必失败 | P0 | 功能不可用 + 文案误导 | `NetworkInfoService.swift:209-224`；`PingOutputParser.swift:30-41` | §4.1 | 9 |
| AU2-02 子进程超时挂死与排水竞态 | P0 | 线程永久阻塞 + 字节乱序 | `SystemCommand.swift:474-560` | §4.2 | 10 |
| AU2-03 重复跑 `netstat` + 串行 + 不可取消 | P1 | 重复 I/O + 交互失真 | `NetworkView.swift:48-49,64-65`；`RootView.swift:347-348`；`ToolboxStore.swift:634-672`；`NetworkDiagnosticsTab.swift:225,282` | §4.3 | 10 |
| AU2-04 仓库体积与索引卫生 | P1 | 构建/缓存产物入库 | `.gitignore`；`dist/`；`docs/qa-*/{logs,data,baseline,after}` | §4.4 | 9 |
| NR-01 提权白名单与参数校验 | P0 | 后续修复的最小权限地基 | `SystemCommand.swift:40-42,349-352`；`InputValidator.swift` | §4.5 | 12 |

**合计 50 条。** 编号形如 `AU2-01.1`、`NR-01.7`，与 PRD 需求 ID 一一对应。

### 1.2 明确不在本批（见 §5）

| 项 | 归属批次 | 本批**不得**出现的产物 |
|---|---|---|
| ND-01 6 层体检引擎 | Batch 2 | `NetworkDiagnosticsService.swift`、`NetworkHealthReport`、故障矩阵判定 |
| ND-02 指定 `@server` + 系统解析对照 | Batch 2 | `dnsQuery` 的 server 参数、`dscacheutil` 调用 |
| ND-03 公网 IP 多源降级 | Batch 2 | `PublicIPService` 主备源、直连/代理双栏 |
| ND-04 诊断报告导出 | Batch 2 | 复制/导出按钮、Markdown 报告组装 |
| NR-02 TUN 退出一键修复 | Batch 2 | `NetworkRepairService.swift`、修复批处理拼装、修前快照 |
| NR-03 L1–L4 阶梯修复 | Batch 2 | `NetworkRepairSection.swift`、风险徽章、预确认面板 |
| NR-04 网络模块 UI 整合 | Batch 3 | `SBDiagTab` 增「网络修复」段、体检主卡片 |
| NR-05 诊断与修复测试套件 | Batch 3 | `NetworkDiagnosticsAndRepairTests.swift` |
| AU2-05 WiFi 单测 + `ToolsView` 拆分 | Batch 3 | `WiFiServiceTests`、`ToolsView.swift` 拆文件 |
| PRD §四 四项延后 | v1.0 全期不做 | PF 写入、自愈守护进程、`preferences.plist` 重置、`ToolboxStore` 重构 |

### 1.3 与本批耦合的三条相邻关系（不是本批范围，但交付说明必须写）

| 关系 | 说明 | 处理 |
|---|---|---|
| NR-01 → AU2-01 | `.ping6` 由 NR-01 的「SystemTool 扩展」落位，由 AU2-01 消费 | 同批交付；`NR-01.1` 与 `AU2-01.1` 指向同一枚举项 |
| AU2-03 → ND-01 | 并发与取消是 6 层体检的执行基座 | 本批只做**现有三项连通性**的并发/取消；6 层体检的并发与取消随 ND-01 验收 |
| AU2-04 → 全部取证 | 若继续把 `docs/qa-*/logs` 入库，本批证据会与 `.gitignore` 规则自相矛盾 | QA 证据统一落 `docs/qa-v100/`，`logs/` 不入库（§6.2） |

---

## 2. 基线核对（先读这节，避免按 PRD 行号或过期前提开发）

核对时点：**代码 `054f71a`**（`git show 054f71a:<path>` 复现全部行号）。本节只钉事实，不评价实现质量。

| # | PRD 断言 | 基线事实 | 结论 |
|---|---|---|---|
| 1 | AU2-01 在 `NetworkInfoService.swift:207-220`，IPv6 必然失败 | `ping` 在 **L209-224**（`.ping` 调用在 **L216**），恒调 `.ping` + `["-c", n, "-W", "1000", value]`；实测 `/sbin/ping -c 1 ::1` → `ping: cannot resolve ::1: Unknown host`（退出非 0，无统计行） | 成立。**行号后移 2 行**。失败表现为「丢包 100%」，不是「不支持 IPv6」——用户看到的是错误结论 |
| 2 | AU2-01 第 3 条「确保 `PingOutputParser` 兼容 `ping6` 统计行」 | 解析器只匹配 `min/avg/max/stddev =`（**L30**）；`ping6` 实际输出 `round-trip min/avg/max/std-dev = 0.074/0.089/0.105/0.015 ms` | **不是「确保」，是「必须新增」**：当前 ping6 输出会让 min/avg/max/stddev 全部为 nil（丢包率仍能解析）。见 `AU2-01.4` |
| 3 | AU2-01「macOS `ping6` 无 `-W` 毫秒参数」 | 成立且更糟：`ping6` 的 `-W` 是**旧包格式布尔开关**（`man ping6`: "Same as -w, but with old packet format"）。实测 `ping6 -c 2 -W 1000 ::1` → `ping6: nodename nor servname provided`——`1000` 被当成主机名 | 判据因此锁死「ping6 参数**不得含** `-W`」（`AU2-01.2`）；照抄 IPv4 参数列表必失败 |
| 4 | AU2-02 在 `SystemCommand.swift:395-442` | 实际 `execute` 在 **L474-560**：`process.waitUntilExit()` 在 **L539**，无条件调用（`SIGKILL` 后等待 1 s 超时也照样调）；`readabilityHandler = nil`（**L542-543**）后紧接 `drainRemaining`（**L544-545**） | 成立。**行号后移约 80 行**。`LockedBuffer` 有锁（`append`/`snapshot` 原子），所以竞态不是「数据损坏」，而是**字节顺序**：已调度但未执行的回调可能在排空之后才 append |
| 5 | AU2-02「现有 AU-10 大输出与交错流测试」 | 在 `Tests/MacToolboxCoreTests/QualityHardeningTests.swift:59,74,82,95`：2.5 MiB stdout / 2.5 MiB stderr / stdout·stderr 各 1 MiB 交错 | 成立，可直接作为本批回归基线（`AU2-02.6/.7/.8`） |
| 6 | AU2-03 在 `NetworkView.swift:44-49,62-66`；重复调用点在 `ToolboxStore+Actions.swift:554-566` | `NetworkView` 两处成立（**L48-49** `onChange(refreshToken)`、**L64-65** 刷新按钮）。但 `refreshNetwork()` 定义在 **`ToolboxStore.swift:634-667`**（**L665** 内部已调 `networkService.routes()`），`refreshRoutes()` 在 **L670-672**；PRD 指的 `ToolboxStore+Actions.swift:554-566` 与刷新无关 | 成立，**文件位置错**。另见第 7 条 |
| 7 | PRD 未提 | **第三个重复点**：`RootView.swift:347-348`（`refreshCurrent()` 的 `.network` 分支）同样 `refreshNetwork()` + `refreshRoutes()` | 新增判据 `AU2-03.2`：全仓「相邻重复」= 0，不按文件逐个点修 |
| 8 | AU2-03「Ping / DNS / 全链路体检均无取消按钮」 | `NetworkDiagnosticsTab.swift`：`runPing()`（**L225**）与 `runDNSQuery()`（**L282**）各自 `Task { ... }` 不留句柄；UI 文案直接写「**不可中途取消**」（**L181**）。`runConnectivityChecks`（`ToolboxStore+Actions.swift:791-810`）三项 **串行** `await` | 成立。但「**全链路体检**」在 Batch 1 **不存在**（= ND-01，Batch 2）→ 本批取消对象只有 Ping / DNS / 现有连通性，见 §8.1 X5 |
| 9 | AU2-04：`.git` 168 MB、`docs/` 148 MB、追踪 6 个 `.dmg`、334 个大截图、4 个 `__pycache__/*.pyc`、空目录 `compare-20261221-010414/` | 实测 `.git` **168 MB**、`docs/` **148 MB**、`dist/` **31 MB**、`Sources/` **1.5 MB**（与 PRD 一致）。追踪文件：`*.png` **324**、`*.dmg` **6**、`*.pyc` **4**、`docs/qa-*/logs/*` **95**（v081 63 / v082 21 / v090 11）、`docs/qa-v090/data/compare-*` **80**。`compare-20261221-010414/` **非空**（16 条 `.norm`，**未**入库） | 数量成立，**「空目录」不成立**。真正入库的是 `data/compare-20261221-010358/`（80 个 `.norm`）→ 判据按「索引内 compare 数据 = 0」（`AU2-04.3`） |
| 10 | AU2-04「仓库 168 MB 瘦身」 | 168 MB 在 **`.git` 历史**里。`git rm --cached` 只动索引与工作区**追踪状态**，**不减小 `.git`**；要减只能改写历史（`filter-repo`） | **目标不可达**：历史重写会破坏所有现存克隆与并行分支，且不可回滚 → 见 §3.4 裁决 A4 + 待决 D-1 |
| 11 | NR-01 新增 `.ping6` / `.ipconfig`，`.route` 进提权白名单，`.killall` 扩到 3 组，`networksetup` 增 `-setnetworkserviceenabled` | 基线：`SystemTool` 有 `.route`（**L26**，只读用途）但 `privilegedAllowed`（**L40-42**） = `{networksetup, launchctl, dscacheutil, killall, kill, mv}`；**无** `.ping6`、**无** `.ipconfig`；`validatePrivileged` 无 `route`/`ipconfig` 分支（`default: break`）；`.killall` 只有 `["-HUP","mDNSResponder"]`（**L349-352**）；`validateNetworksetupArguments` 无 `-setnetworkserviceenabled`；`InputValidator` **无**任何 NR-01 校验器（`isValidBSDDevice` / `isValidTunnelInterface` / `repairRouteCIDRs` 均不存在） | 全部成立。NR-01 是**从零新增**，不是修正；`.route` 属「已存在但未提权」，判据必须区分这两种状态（`NR-01.1` vs `NR-01.4`） |
| 12 | 测试基线 | `054f71a` 的 `Tests/MacToolboxCoreTests/` 共 **260** 个 `func test`（与 v0.9.0 QA 的 260/260 一致）；但 `docs/qa-v090/scripts/gates.sh:12` 的 `BASELINE_TESTS=258` 是 **v0.8.2 口径** | 本批门禁用 **260**；v100 门禁脚本必须显式覆盖 `BASELINE_TESTS`，否则少算 2 条（`§6.3`） |

**工作树快照（不构成证据，仅防误判）**：本文取证时点（HEAD `054f71a`）之后，实施已并行开工。定稿时的 `git status`：**8 个源文件 M**（`Core/SystemCommand.swift`、`Core/InputValidator.swift`、`Services/NetworkInfoService.swift`、`Services/PingOutputParser.swift`、`State/ToolboxStore.swift`、`State/ToolboxStore+Actions.swift`、`Features/Network/NetworkView.swift`、`Features/Network/NetworkDiagnosticsTab.swift`）、`.gitignore` **M**；未跟踪新增测试文件 2 个（`V100CoreTests.swift` 22 例 = AU2-01/02/NR-01、`V100NetworkDiagnosticsTests.swift` 4 例 = AU2-03）与 `docs/qa-v100/`；已暂存 **139 条** `git rm --cached`（6 `.dmg` + 95 `logs` + 4 `.pyc` + 34 `qa-v090/{baseline,after}`）。清单会随并行推进继续变化，**以交付时的 `git status` 为准**。**工作树里代码/索引「已经改成什么样」不能作为任何判据的通过证据。**

**由此产生的四条纪律：**

1. **判据不因 PRD 行号或缺陷面变化而放宽。** 上表 1/4/8 收窄的是定位与范围，不是通过标准。
2. **不许用「PRD 没写」当免责。** 第 7 条（`RootView` 第三处重复）、第 2 条（`std-dev` 解析）都在判据里落码。
3. **实现可与本文并行推进，但判据以本文为准。** 通过必须以**最终提交构建**上复现的证据为准。
4. **每条证据带铭牌**（版本 / 构建时间 / 基线 commit / 是否注入）。本批 3 项是「静默」类缺陷（无声挂死、无声乱序、无声重复 I/O），无铭牌无法排除「看的是旧构建」。

---

## 3. 四条裁决（范围冻结的核心）

### 3.1 A1 — 本批 = PRD Batch 1 五项，不按优先级再筛、不提前做邻居

**裁决**：v0.9.1 的交付物 = **AU2-01、AU2-02、AU2-03、AU2-04、NR-01**。Batch 1 含 2 项 P1（AU2-03/04），因此本批**不是**「只做 P0」（与 v0.8.1 的 A1 不同：那一批 PRD 表定只有 P0）。§1.2 九项一律不进本批。

**按文件列的越界信号**（出现任一项即退回，不进入验收）：

| 文件 | 本批允许的改动 | 明确禁止（属 Batch 2/3） |
|---|---|---|
| `SystemCommand.swift` | 新增 `.ping6`/`.ipconfig`；`.route`/`.ipconfig` 进提权白名单；`killall` 扩 3 组；`networksetup` 增 `-setnetworkserviceenabled`；`execute` 的等待与排水 | 任何修复动作的命令拼装、`NetworkRepairService` 相关类型 |
| `InputValidator.swift` | 新增 `isValidBSDDevice` / `isValidTunnelInterface` / `repairRouteCIDRs` 类校验 | 放宽既有 `isValidServiceName` / `isValidDiagnosticTarget` 等口径 |
| `NetworkInfoService.swift` | `ping` 的 `ping6` 路由 | `dnsQuery` 的 `@server` 参数（ND-02）、`testPublicDNS` 口径改写（ND-01）、`PublicIPService` 多源（ND-03） |
| `PingOutputParser.swift` | `std-dev` 兼容 | 改 `PingResult` 字段集或 UI 展示口径 |
| `NetworkView.swift` / `RootView.swift` | 删除重复 `refreshRoutes()` | 新增「体检」「网络修复」入口（NR-04） |
| `NetworkDiagnosticsTab.swift` | Ping/DNS 取消按钮与状态复位 | `SBDiagTab` 增第 4 段、体检主卡片（NR-04） |
| `ToolboxStore.swift` / `ToolboxStore+Actions.swift` | `refreshNetwork`/`runConnectivityChecks` 的重复调用与并发 | 任何修复服务接线、审计写入、快照 |
| `.gitignore` / `dist/` / `docs/qa-*/` | 索引移除与忽略规则 | 删除已发布报告、重写 Git 历史（D-1） |
| 新增文件 | 仅测试文件 | `NetworkDiagnosticsService.swift`、`NetworkRepairService.swift`、`NetworkRepairSection.swift`、`NetworkDiagnosticsModels.swift` |

### 3.2 A2 — 可测性：AU2-02 允许测试接缝，AU2-03 的纯 UI 行为走 UI 证据

**裁决**：

1. `SafeProcessRunner.execute` 基线是 `private static`，入参已是「可执行文件路径 + 参数数组」而非 `SystemTool`。为 `AU2-02.1/.2/.3` 提供 **path-based 的 `internal`（非 `public`）入口**是允许的，**本批此类接缝上限 2 处**，且必须在证据里列明位置与理由。
2. **不得为测试扩权**：不许往 `SystemTool` 里加 `sh`/`cat`/`osascript` 之类的工具，也不许为跑超时用例放宽 `privilegedAllowed`。`AU2-02.2` 的孙进程场景（`/bin/sh -c 'sleep 60 & sleep 60'`）走的是上面的 path-based 入口，**不经 `SystemTool`**——这正是保留 path 入参的理由。若实施方选择只暴露 `SystemTool` 版本，则该判据须改用等价可复现场景并在 §8.3 记录，不得直接删条。
3. `ToolboxStore.refreshNetwork` / `runConnectivityChecks` 在 Core 且执行器可注入（`SystemCommandExecuting`，`SystemCommand.swift:171-175`）→ **必须**用注入执行器做确定性单测（调用计数、区间重叠），没测不算过。
4. 纯 UI 行为（取消按钮回 idle、迟到结果不回填、按钮可用态）**以 UI 证据验收**，不要求单测。

### 3.3 A3 — 判据必须「可观察 + 有容差」，不接受「改好了」「应该没问题」

1. 每条判据能在**最终构建**上被第三方（QA/UI）独立复现，或由**已提交的单测**证明。
2. 数值判据写容差（ms / 字节 / 次数 / 条数），不用「明显」「显著」。
3. 「代码审查类」判据必须给出可执行检索命令与期望命中数（`0` / `= N`）。
4. 负例与安全红线判据**不可降级**：`AU2-01.6`、`AU2-01.8`、`AU2-02.4`、`AU2-04.5`、`NR-01.3`、`NR-01.5`、`NR-01.7`、`NR-01.9`、`NR-01.10`、`NR-01.12`。
5. **实施方不得自评**：`AU2-*`/`NR-01` 的通过结论只能来自 QA 复验或独立复核；PM 只定判据。

### 3.4 A4 — AU2-04 用「索引卫生」替代「`.git` 瘦身」，历史重写列待决 D-1

**裁决**：AU2-04 的通过标准 = **索引内不再有可再生成的产物 + 新产物被阻断 + 报告指针不破**，不以 `.git` 体积为目标：

1. 判据采用 §4.4 的 9 条（索引计数、`.gitignore` 命中、阻断实测、构建可用、指针一致）。
2. **`.git` 168 MB 保持原样**，只记录实测值；不设瘦身目标。
3. 已入库的 324 张截图**不批量删除**：它们被 `docs/visual-audit/MANIFEST.md` 与各轮评审报告引用，且删它们也不减 `.git`（第 10 条基线事实）。新增截图只允许落 `baseline/`、`after/`、`logs/`、`data/compare-*`（受忽略规则阻断）。
4. **待决 D-1**：是否在 v1.0 之后单独做一次历史重写（`git filter-repo` 摘除历史 `.dmg`/截图）。**不进本批**，由 captain 决定；本批不得执行。

---

## 4. 验收矩阵

每项给「问题 → 判据表（含容差）→ 证据 → 非目标 → 实现约束」。

### 4.1 AU2-01 IPv6 Ping 路由到 `/sbin/ping6` · P0

**问题**：UI 标注「Host（域名 / IPv4 / IPv6）」且校验放行 IPv6，但执行恒用 `/sbin/ping`（IPv4-only）。实测 `ping -c 1 ::1` 直接 `cannot resolve`，无统计行 → 解析器兜底给出 `transmitted=0/received=0/loss=100` → 界面显示「请求超时 · 丢包 100%」。**用户得到的是错误结论**（以为网络不通），不是「不支持」。同时 `ping6` 的统计行是 `std-dev`（带连字符），基线解析器只认 `stddev`。

| 编号 | 判据 | 容差 |
|---|---|---|
| AU2-01.1 | 注入记录执行器的 `ping("2606:4700:4700::1111")` → 调用工具为 `.ping6` | 精确（1 次调用，工具名等值） |
| AU2-01.2 | 同上，参数**不含** `"-W"`（`ping6` 的 `-W` 是旧包格式布尔开关，带值会把计数当主机名 → 实测必失败）；执行器 `timeout` ≤ 15 s | 命中 = 0 个 `-W`；timeout 有上限 |
| AU2-01.3 | `ping("1.1.1.1")` → `.ping`；`ping("example.com")` → `.ping`（域名仍走 IPv4 工具，不回归） | 2/2 精确 |
| AU2-01.4 | 解析 `ping6` 样本（`2 packets transmitted, 2 packets received, 0.0% packet loss` + `round-trip min/avg/max/std-dev = 0.074/0.089/0.105/0.015 ms`）→ `transmitted=2, received=2, loss=0, min=0.074, avg=0.089, max=0.105, stddev=0.015` | 数值 ±1e-9；四个延迟字段**均非 nil** |
| AU2-01.5 | 解析不回归：IPv4 的 `stddev` 4 值行、3 值行（无 std-dev）、无统计行但有多条 `bytes from ... icmp_seq=` 的兜底 | 3/3 与基线一致 |
| AU2-01.6 | `.ping6` **不在** `SystemTool.privilegedAllowed`；全仓无 `runPrivileged(.ping6` 调用 | 集合断言 + grep 命中 = 0 |
| AU2-01.7 | 真机 `::1` ping：`received ≥ 1`，UI **不出现**「请求超时 · 丢包 100%」（环境若禁 ICMPv6，标「未取证」，不得记为通过） | ≥ 1 包 |
| AU2-01.8 | 非法 IPv6 文本（`:::1`、`2001:db8::1/64`、`fe80::1%en0`）→ UI 校验与 Core 均拒绝，执行器调用次数 | = 0 次 |
| AU2-01.9 | IPv4 / 域名 ping 的既有解析与 UI 字段（发送/接收/丢包/最小/平均/最大/抖动）与基线逐项一致 | 差 = 0 |

**证据**：`V100CoreTests` 的 `AU2-01` 组（.1–.5）、`logs/grep-au2-01.txt`（.6）、真机 `::1` 截图 + `ping6 -c 2 ::1` 原始输出（.7）、非法输入两态截图（.8）、既有 `PingOutputParser` 用例全绿日志（.9）。

**非目标**：不改 `PingResult` 字段与 UI 展示口径；不改 ping 次数选项（3/5/10）；不改 `-c` 与超时默认值；不新增 IPv6 专用诊断页；不改 `isValidDiagnosticTarget` 的接受面。

**实现约束**：路由判断必须复用既有 `InputValidator.isValidIPv6`（`InputValidator.swift:33`），不得自写正则；IPv4 字面量**不得**被 `isValidIPv6` 误判（现有实现基于 `inet_pton`，天然互斥，不得改写成字符串匹配）。

---

### 4.2 AU2-02 子进程超时挂死与管道排水竞态 · P0

**问题**：`SIGKILL` 后若子进程仍未退出（内核 `D` 态），无条件 `waitUntilExit()`（**L539**）会永久阻塞工作线程；`readabilityHandler = nil`（L542-543）不保证已调度回调完成，与随后的 `drainRemaining`（L544-545）争同一 fd → 后 append 的字节可能排在前，**高吞吐下字节顺序错乱**。

| 编号 | 判据 | 容差 |
|---|---|---|
| AU2-02.1 | `/bin/sleep 30`、`timeout = 0.5`：返回 `timedOut = true`，端到端耗时 | **≤ 1.0 s**；`pgrep -f "sleep 30"` = 0 残留 |
| AU2-02.2 | 孙进程持写端：`/bin/sh -c 'sleep 60 & sleep 60'`、`timeout = 0.5`：返回 `timedOut = true` 且**不阻塞调用线程**（主线程继续执行后续断言） | **≤ 1.5 s** |
| AU2-02.3 | 10 路并发上述调用全部返回 | 全部 **≤ 2.0 s**（不得串行放大） |
| AU2-02.4 | 代码审查：`waitUntilExit()` **只在**退出信号已确认（`.success`）后调用；`SIGKILL` 后 1 s 仍未确认 → 跳过 `waitUntilExit()`、关管道、返回 `timedOut = true` | grep 输出 + 行号指认；`waitUntilExit()` 出现处 = 1 且被守卫 |
| AU2-02.5 | 排水串行化：`readabilityHandler` 置空后**不得**与其并发读写同一 fd；存在唯一串行化点（同队列或同锁），且排空发生在 handler 确定结束之后 | 代码审查（须指出具体机制）+ 1 例定向测试 |
| AU2-02.6 | 2.5 MiB stdout：读取字节与源文件**逐字节一致**（`cmp`），连续 20 次 | 20/20 通过，差 = 0 |
| AU2-02.7 | 2.5 MiB stderr：同上，连续 20 次 | 20/20，差 = 0 |
| AU2-02.8 | stdout/stderr 各 1 MiB 交错：两路字节数精确相等且不串流，连续 20 次 | 20/20，两路差 = 0 |
| AU2-02.9 | 语义不回归：成功命令 `timedOut = false` 且 `exitCode` 保持；超时命令 `exitCode = -1`；`outputTruncated` 仍可观测（超 4 MiB 上限时 = true，未超时 = false） | 3/3 |
| AU2-02.10 | 无新增 public API：`git diff` 中 `public` 声明零变化（仅允许 §3.2 的 `internal` 接缝，≤ 2 处并列出） | 精确 |

**证据**：`V100CoreTests` 的 `AU2-02` 组（.1–.3/.5–.9）、`logs/grep-au2-02.txt`（.4/.10）、20 次连续跑的测试日志（.6–.8，含循环参数）、`ps`/`pgrep` 残留检查输出（.1）、`git diff --stat` 与接缝清单（.10）。

**非目标**：不改 `maxOutputBytes`（4 MiB）与默认超时；不改 `LockedBuffer` 的截断语义（`AU10.7` 已定）；不引入第三方进程库；不把超时改成可配置；不动 `runPrivilegedBatch` 的 `osascript` 路径。

**实现约束**：修法必须保持「不阻塞调用方执行器线程池」——不得在主线程用信号量同步等待；`timedOut` 后仍必须返回**已读到的**输出（用户要看到被中断命令的部分输出），不得因跳过 `waitUntilExit()` 而丢 `exitCode` 之外的既有字段。

---

### 4.3 AU2-03 重复刷新 `routes` + 串行探测 + 无取消 · P1

**问题**：`refreshNetwork()` 内部已执行 `routes()`（`ToolboxStore.swift:665`，含 v4+v6 两次 `netstat`），`NetworkView`（L49/L65）与 `RootView`（L348）在其后**又**调 `refreshRoutes()` → 每次刷新 **4 次** `netstat`（应为 2 次）。连通性三项串行（`ToolboxStore+Actions.swift:791-810`，最坏 20 s）。Ping/DNS 用无句柄的 `Task {}`，界面自认「不可中途取消」（`NetworkDiagnosticsTab.swift:181`）。

| 编号 | 判据 | 容差 |
|---|---|---|
| AU2-03.1 | 注入记录执行器，调一次 `store.refreshNetwork()`：`.netstat` 调用次数 | **= 2**（v4 + v6；基线 4） |
| AU2-03.2 | 全仓「`refreshNetwork()` 之后紧跟 `refreshRoutes()`」的调用点 | **= 0**（基线 3：`NetworkView` ×2、`RootView` ×1） |
| AU2-03.3 | 连通性三项并发：注入各 800 ms 的 fake 执行/抓取 → 总墙钟 | **≤ 1.8 s**（基线 ≈ 2.4 s）；且三个探测区间**至少两两重叠**（开始时间早于另一项结束时间） |
| AU2-03.4 | 并发不改变结果：同一 fake 输出下三项 `kind/target/success/latencyMs/message` 与基线逐项一致，展示顺序仍为 网关 → 公网 DNS → HTTPS | 差 = 0；顺序精确 |
| AU2-03.5 | Ping 取消：进行中点「取消」→ UI 回 idle（`pingRunning = false`、进度消失、按钮可用） | **≤ 200 ms**；2 s 内无新 ping 子进程（`pgrep -f ping` 采样） |
| AU2-03.6 | Ping 取消后**迟到结果 0 次回填**：结果区为空或显示「已取消」，不得出现取消后才到达的统计 | 精确 |
| AU2-03.7 | DNS 取消：同 `AU2-03.5/.6` 口径 | ≤ 200 ms；0 回填 |
| AU2-03.8 | 连续 3 轮「开始 → 取消 → 再开始」无状态残留（无永久 `running`、无结果串扰） | 3/3 |
| AU2-03.9 | 连通性测试进行中切页/离开网络页 → 不得残留 `isTestingConnectivity = true`（返回后按钮可用） | 精确 |
| AU2-03.10 | 并发实现不得用固定 `sleep`/轮询冒充：新增诊断路径中 `Task.sleep`/`usleep` | 命中 = 0（若用于 UI 收敛，须 ≤ 200 ms 并在证据中说明） |

**证据**：`V100CoreTests` 的 `AU2-03` 组（.1/.3/.4）、`logs/grep-au2-03.txt`（.2/.10）、取消前后 UI 截图两态（.5/.6/.7，含时间戳）、三轮连跑录屏或截图序列（.8）、切页用例（.9）、`pgrep` 采样输出（.5）。

**非目标**：不改 `routes()` 的 v4/v6 双查询；不改 `RouteOutputParser`；不给 `refreshRoutes()` 增加缓存；不把 `refreshNetwork` 拆成两段；不动「6 层体检」的并发（ND-01）；不改刷新按钮的图标与快捷键；不引入 `Combine`/观察者重构 Store。

**实现约束**：删除的必须是**紧随其后**的重复调用（`NetworkView` 两处、`RootView` 一处），不得顺手把 `NetworkRoutesTab` 自有的 `refreshRoutes()`（`NetworkRoutesConnections.swift:48,101`）也删掉——那是路由页唯一的数据来源。取消必须是协作式：不得用「取消后丢弃结果」冒充停止（`AU2-03.5` 的 `pgrep` 就是为此设的）。

---

### 4.4 AU2-04 仓库索引卫生与产物阻断 · P1

**问题**：索引里有可再生成产物（6 `.dmg`、4 `.pyc`、95 QA 日志、80 `compare-*.norm`），`.gitignore` 无对应规则，后续每轮 QA 都在往里加。`.git` 168 MB 与源码 1.5 MB 严重失衡。

| 编号 | 判据 | 容差 |
|---|---|---|
| AU2-04.1 | `git ls-files \| grep -E '\.(pyc\|dmg)$'` | **输出为空** |
| AU2-04.2 | `git ls-files docs/qa-v081/logs docs/qa-v082/logs docs/qa-v090/logs \| wc -l` | **= 0**（基线 95） |
| AU2-04.3 | `git ls-files 'docs/qa-v090/data/compare-*' \| wc -l` | **= 0**（基线 80） |
| AU2-04.4 | `.gitignore` 命中 7 条规则：`__pycache__/`、`*.pyc`、`dist/*.dmg`、`docs/qa-*/logs/`、`docs/qa-*/baseline/`、`docs/qa-*/after/`、`docs/qa-*/data/compare-*/` | **7/7** |
| AU2-04.5 | 阻断实测：造 6 个探针（`dist/probe.dmg`、`__pycache__/probe.pyc`、`docs/qa-v100/logs/probe.log`、`docs/qa-v100/baseline/probe.png`、`docs/qa-v100/after/probe.png`、`docs/qa-v100/data/compare-probe/x.norm`）→ `git status --porcelain -uall` 命中 | **= 0 行** |
| AU2-04.6 | 移出索引 ≠ 删本地：抽样 3 个原追踪文件在磁盘上仍存在 | 3/3 存在 |
| AU2-04.7 | 报告指针不破：`docs/qa-v090-report.md` 中对 `docs/qa-v090/baseline`/`after` 的证据指向改为「本地留存、不入库」或等价表述；`grep -rn "qa-v090/baseline\|qa-v090/after" docs/*.md` 不得再指向已不入库的路径 | 命中 0 处「已入库」断言 |
| AU2-04.8 | 构建不被规则误伤：`scripts/build_app.sh` 与 `scripts/build_dmg.sh` 均成功；`dist/*.dmg` 产出后 `git status` 仍干净 | 2/2 成功；status 干净 |
| AU2-04.9 | `.git` 体积只记录：实测值 + 基线 168 MB 对照写入报告；不设瘦身目标、**不重写历史**（D-1） | 精确记录 |

**证据**：`logs/grep-au2-04.txt`（.1–.4）、探针创建与 `git status` 输出（.5）、`ls -l` 抽样（.6）、报告 diff（.7）、两个构建脚本日志（.8）、`du -sh .git` 输出（.9）。

**非目标**：不删已入库的 324 张截图（理由见 §3.4）；不改写 Git 历史；不动 `scripts/*.sh` 的产出路径（`dist/` 仍是发布产物目录）；不改 `docs/qa-*/scripts/` 自身的入库策略（脚本属「必要脚本」，保留）；不引入 Git LFS。

**实现约束**：`git rm --cached` 必须保留本地文件（`--cached`，不得 `git rm`），否则本地 QA 证据与基线素材一并消失；`.gitignore` 规则必须用**目录级**尾斜杠形式（`docs/qa-*/logs/`），不得写成 `docs/qa-*/logs/*` 之类可被深层文件绕过的形式。

---

### 4.5 NR-01 提权白名单与参数校验 · P0

**问题**：后续修复动作（NR-02/03）需要 `ipconfig set`、`route delete`、`killall -TERM configd|mDNSResponder`、`networksetup -setnetworkserviceenabled`、`ping6`。当前 `privilegedAllowed` 无 `.ipconfig`/`.route`，`killall` 只有 1 组，`networksetup` 无该子命令，`InputValidator` 无任何对应校验器。**这是「先开最小口子、再让修复跑在上面」的地基**：本批只落校验，不落任何调用方。

| 编号 | 判据 | 容差 |
|---|---|---|
| NR-01.1 | `.ping6` 存在（`/sbin/ping6`）且**不在** `privilegedAllowed` | 精确（集合断言） |
| NR-01.2 | `.ipconfig` **在** `privilegedAllowed`；`["set","en0","DHCP"]`、`["set","en12","DHCP"]` 放行 | 2/2 放行 |
| NR-01.3 | `ipconfig` 负例全拒：`["set","utun0","DHCP"]`、`["set","en100","DHCP"]`、`["set","en0","Manual"]`、`["set","en0","DHCP","x"]`、`["set","en0;id","DHCP"]` | 5/5 抛 `invalidArgument` |
| NR-01.4 | `.route` **在** `privilegedAllowed`；4 个 CIDR（`0.0.0.0/1`、`128.0.0.0/1`、`198.18.0.0/15`、`198.18.0.0/16`）× `["-n","delete","-net",<cidr>,"-interface","utunN"]` 放行；`["-n","delete","default","-interface","utun0"]` 放行 | 5/5 放行 |
| NR-01.5 | `route` 负例全拒：`-interface en0`、`-net 10.0.0.0/8`、`-net 0.0.0.0/0`、`utun100`、缺 `-interface`、`-net` 值含 `;`、对具体主机 IP 的 `delete` | 7/7 抛 `invalidArgument` |
| NR-01.6 | `.killall` 三组放行：`["-HUP","mDNSResponder"]`、`["-TERM","mDNSResponder"]`、`["-TERM","configd"]` | 3/3 放行 |
| NR-01.7 | `killall` 负例全拒：`["-9","configd"]`、`["-KILL","configd"]`、`["-TERM","launchd"]`、`["-HUP","Finder"]`、`["-TERM","mDNSResponder","extra"]`；且 `CoreLogicTests` 既有断言（`-9 mDNSResponder`、`-HUP Finder`）保持绿 | 5/5 + 既有全绿 |
| NR-01.8 | `networksetup -setnetworkserviceenabled <svc> on\|off` 放行（含带空格服务名 `USB 10/100/1000 LAN`）；负例：`yes`、缺参、服务名以 `-` 开头 | 2 放行 / 3 拒绝 |
| NR-01.9 | 拒绝一律 `CommandError.invalidArgument`，且在 `privilegedScript` **构建阶段**抛出：`runPrivilegedBatch` 调用次数 = 0，无 `osascript` 进程 | 精确（fake 执行器计数 + `pgrep -f osascript` = 0） |
| NR-01.10 | `privilegedAllowed` 的增量为 `{.ipconfig, .route}` **恰好两项**；`SystemTool` 未新增 `sh`/`bash`/`osascript` 等任意执行工具 | 集合差 = 2；grep 命中 = 0 |
| NR-01.11 | 统一前置校验仍生效：新工具的任一参数含 `\n`/`\0`，或长度 > 1024 | 全拒 |
| NR-01.12 | 上述用例全部可在 `swift test` 中运行：无 root、无授权弹窗、无真实网络/真实进程操作；测试期间 `pgrep -f osascript` = 0 | 精确 |

**证据**：`V100CoreTests` 的 `NR-01` 组（.1–.8/.11）、`logs/grep-nr01.txt`（.9/.10）、`pgrep` 输出（.9/.12）、既有 `CoreLogicTests` 白名单用例全绿日志（.7）。

**非目标**：**不实现任何修复动作**（不建 `NetworkRepairService`、不拼批处理、不加 UI 入口）；不放宽既有 `isValidServiceName` / `isValidHost` / `isValidDNSServer` 口径；不增 `-setnetworkserviceenabled` 之外的 networksetup 子命令（`-setairportpower`、`-setmanual`、`-create6to4service` 等一律不加）；不给 `.route` 增 `add`/`change`/`flush`；不给 `.killall` 增 `-9`；不改 `privilegedScript` 的 AppleScript 拼接与 `ShellQuoting`。

**实现约束**：`.route` 校验必须**封闭枚举**（4 个 CIDR 的 `Set` 等值判断），不得用网段解析后做「≤ /15」之类范围判断——范围判断会放行 `198.18.0.0/14` 等未授权目标；`utun`/`en` 接口名必须整串锚定（`\A...\z`），不得用 `contains`/`hasPrefix`。

---

## 5. Batch 2 / Batch 3 边界与再入条件

### 5.1 分界表

| 项 | 优先级 | 批次 | 再入前置条件 | 与本批的耦合点 |
|---|---|---|---|---|
| ND-01 6 层体检引擎 | P0 | Batch 2（`v1.0.0-beta`） | **AU2-01、AU2-03 已合入**（ping6 路由、并发与取消基座） | 同文件 `NetworkInfoService` / `NetworkDiagnosticsTab`；L1 依赖 `ping6`，L5 依赖并发探测 |
| ND-02 指定 `@server` + 系统解析对照 | P1 | Batch 2 | ND-01（共用诊断上下文） | 需扩 `dnsQuery` 签名（见 5.2） |
| ND-03 公网 IP 多源降级 | P1 | Batch 2 | 无 | `PublicIPService` 与 `NetworkInfoService` 同文件 |
| ND-04 诊断报告导出 | P1 | Batch 2 | **ND-01**（报告内容依赖 6 层结论） | 复用 `InputValidator.redactURLsForLog` |
| NR-02 TUN 退出一键修复 | P0 | Batch 2 | **NR-01、ND-01** | 本批只给白名单，给不了批处理 |
| NR-03 L1–L4 阶梯修复 | P0 | Batch 2 | **NR-01、NR-02** | 同上 |
| NR-04 网络 UI 整合 | P1 | Batch 3（`v1.0.0`） | **ND-01、NR-03** | `NetworkDiagnosticsTab` 本批只加取消按钮 |
| NR-05 诊断/修复测试套件 | P1 | Batch 3 | **ND-01、NR-01、NR-02、NR-03** | 白名单用例以本批 `NR-01.*` 为基线，不重复造 |
| AU2-05 `WiFiService` 单测 + `ToolsView` 拆分 | P1 | Batch 3 | 无（与本批零耦合） | 无 |
| PRD §四 四项延后 | — | v1.0 全期不做 | — | 无 |

**关键纪律**：Batch 1 交付时，仓库里**不应存在** `NetworkDiagnosticsService.swift`、`NetworkRepairService.swift`、`NetworkRepairSection.swift`、`NetworkDiagnosticsModels.swift`。出现即视为越界（§3.1）。

### 5.2 Batch 2 需要改的接口（本批不得提前改）

| 现状（`054f71a`） | Batch 2 需要 | 为什么本批不能做 |
|---|---|---|
| `NetworkInfoService.dnsQuery(_:type:)`（L230）无 server 参数，`dig` 参数为 `["+short","+time=2","+tries=1", value, recordType]` | `@server` 前置参数（`["@223.5.5.5", ...]`），走 `InputValidator.isValidDNSServer` | 属 ND-02；本批改它会让「DNS 指定服务器」半成品混进 v0.9.1 |
| `ConnectivityService.testPublicDNS()`（L319-333）：`target = "223.5.5.5"` 但实际调 `dnsQuery("apple.com")`，未指定服务器 | 真打 `@223.5.5.5` + `@1.1.1.1`，并与系统解析交叉判定 | 属 ND-01（PRD 明确由 ND-01 修正）；本批只做连通性**并发与取消** |
| `PublicIPService.endpointString`（L270）单源 | 主备多源降级 + 直连/代理双栏 | 属 ND-03 |
| `NetworkDiagnosticsTab` 的 `SBDiagTab` 只有 3 段（连通性/Ping/DNS） | 第 4 段「网络修复」+ 体检主卡片 | 属 NR-04（Batch 3） |
| 无 `NetworkDiagnosticsService` / `NetworkRepairService` | 新建两个服务 + 模型 | 属 ND-01 / NR-02 |
| `ProxyService.readConfigurations(for:)`（L119）、`NetworkInfoService.readDNSServers(for:)`、`runPrivilegedBatch`、`ProxyRepository` **已存在** | NR-02 直接复用（写前快照与回滚） | 已就绪，本批无需改动——**不得**顺手接线 |

### 5.3 Batch 2/3 的验收前提（写进各自 PRD/验收文档，本批不判）

- ND-01 的 5 类故障矩阵（正常 / 死代理 / Fake-IP DNS 残留 / 孤儿 TUN 路由 / 物理断网）以 **本批 `AU2-01.1`、`AU2-03.1`、`NR-01.4`** 的命令形状为输入前提。
- NR-02 的「单次 `runPrivilegedBatch`」以 **`NR-01.9`**（拒绝发生在构建阶段）为前置：否则用户会先看到授权框再看到失败。
- NR-05 的测试套件必须**复用**本批 `NR-01.*` 用例，不得重写一套并行白名单断言（否则两套口径迟早分叉）。

---

## 6. 度量与证据规范

### 6.1 环境

- **功能与核心类判据**：本机优先（Apple Silicon / macOS 14+），Debug 与 `-O` 均可，但**同一判据的前后对比必须同构建配置**。
- **`AU2-02.1/.2/.3` 的耗时**：须写明机器与负载（`loadavg`）；超时用例的「≤ 1.0 s」按执行器内部计时，不手掐秒表。
- **`AU2-03.5/.6/.7` 的取消**：UI 证据必须带时间戳（`SBFormat.time` 或录屏帧号），否则「≤ 200 ms」不可判。

### 6.2 证据目录（冻结）

```
docs/qa-v100/
  shots/   au2-01-ipv6-ping-960x700-light.png       # <项>-<场景>-<WxH>-<appearance>
           au2-03-ping-cancel-before/after-960x700-light.png
           au2-01-invalid-ipv6-960x700-light.png
  data/    au2-01-ping6-samples.txt                  # ping6 原始输出（含 std-dev 行）
           au2-02-timeout.tsv                        # 超时/并发耗时原始数据
           au2-03-netstat-count.tsv                  # 基线与本批的 netstat 调用计数
           au2-04-probe.txt                          # 6 个探针 + git status 输出
  logs/    build.log  test.log  gate-summary.txt  grep-*.txt
```

- **`logs/` 不入库**（这正是 AU2-04.4 的规则）：交付时只提交 `shots/`、`data/` 与 Markdown 报告；`logs/` 留在本地，把关键行摘要写进报告。
- 每张截图配同名 `.txt` 铭牌：版本 / 构建时间 / **基线 commit `054f71a`** / 窗宽 / 外观 / 是否注入。
- `grep-*.txt` 存放代码审查类判据的检索命令**与**输出（`AU2-01.6`、`AU2-02.4/.10`、`AU2-03.2/.10`、`AU2-04.1–.4`、`NR-01.9/.10`）。**没有 grep 输出的审查类判据不计入。**

### 6.3 工具

| 用途 | 工具 | 变更 |
|---|---|---|
| 构建 / 测试 / 静态门禁 | `docs/qa-v090/scripts/gates.sh` | 复制为 `docs/qa-v100/scripts/gates-batch1.sh`，**必须设 `BASELINE_TESTS=260`**（基线 258 是 v0.8.2 口径） |
| 构建产物 | `scripts/build_app.sh`、`scripts/build_dmg.sh` | 复用，日志落 `logs/` |
| 计时（超时/并发） | 测试内 `Date`/`ContinuousClock` 打点，输出 TSV | 新增 |
| 子进程残留 | `pgrep -f` + `ps -o pid,stat,comm` | 新增（`AU2-02.1/.3`） |
| 索引计数 | `git ls-files` + `grep -c` | 新增（`AU2-04.*`） |

### 6.4 新增测试门禁清单（260 基线 + 新增 ≥ 22 例）

测试只能落在 `MacToolboxCore`。下表 16 行覆盖 50 条判据中的可测部分；**断言总数不得低于 22 条**（一行可含多例）。

| 序号 | 覆盖对象 | 必须覆盖的行为 | 对应判据 |
|---|---|---|---|
| 1 | `NetworkInfoService.ping` | IPv6 → `.ping6`；IPv4/域名 → `.ping` | AU2-01.1/.3 |
| 2 | 同上 | `ping6` 参数不含 `-W` | AU2-01.2 |
| 3 | `PingOutputParser` | `std-dev` 4 值行 → 四个延迟字段非 nil | AU2-01.4 |
| 4 | `PingOutputParser` | `stddev` / 3 值 / 回包兜底 不回归 | AU2-01.5 |
| 5 | `SystemTool` | `.ping6` ∉ `privilegedAllowed` | AU2-01.6 |
| 6 | `SafeProcessRunner` | 超时（`sleep 30`）≤ 1.0 s 返回 + 无残留 | AU2-02.1 |
| 7 | 同上 | 孙进程持写端 ≤ 1.5 s 返回 | AU2-02.2 |
| 8 | 同上 | 10 路并发全部 ≤ 2.0 s | AU2-02.3 |
| 9 | 同上 | 2.5 MiB stdout 逐字节一致（20 次） | AU2-02.6 |
| 10 | 同上 | 2.5 MiB stderr 逐字节一致（20 次） | AU2-02.7 |
| 11 | 同上 | 1 MiB + 1 MiB 交错不串流（20 次） | AU2-02.8 |
| 12 | 同上 | `timedOut`/`exitCode`/`outputTruncated` 语义不回归 | AU2-02.9 |
| 13 | `ToolboxStore.refreshNetwork` | 单次刷新 `.netstat` = 2 | AU2-03.1 |
| 14 | `ToolboxStore.runConnectivityChecks` | 三项区间重叠 + 总墙钟 ≤ 1.8 s + 结果与顺序不回归 | AU2-03.3/.4 |
| 15 | `validatePrivileged` — `ipconfig`/`route`/`killall`/`networksetup` | 正例 12 / 负例 20（§4.5 全表） | NR-01.2–.8 |
| 16 | `privilegedScript` | 越界在构建阶段抛 `invalidArgument`，批次未提交 | NR-01.9 |

> 表外仍必做、但不要求单测的判据：`AU2-01.7`（真机）、`AU2-02.4/.5/.10`（审查）、`AU2-03.2/.5–.10`（grep + UI）、`AU2-04.*`（git 与构建脚本）、`NR-01.10–.12`（grep + `pgrep`）。

---

## 7. 门禁与失败处理

| 门禁 | 内容 | 通过条件 |
|---|---|---|
| **G1 构建** | `swift build -c release` + `scripts/build_app.sh` + `scripts/build_dmg.sh` | **0 warning / 0 error**；DMG 校验通过（沿用 v0.9.0 口径） |
| **G2 测试** | `swift test` | **260 基线全绿不减** + §6.4 新增 ≥ 22 例全绿 |
| **G3 证据** | §4 逐条判据 | 每条都有 §6.2 规范内证据；**缺一条即该条不通过** |
| **G4 负例与安全红线** | `AU2-01.6/.8`、`AU2-02.4`、`AU2-04.5`、`NR-01.3/.5/.7/.9/.10/.12` | 全部真实跑过（白名单用纯函数断言；`osascript` 零进程） |
| **G5 独立复核** | QA 复验 + 可见面 UI 复核（`AU2-01.7`、`AU2-03.5–.9`） | 两者 verdict 均为 pass；**实施方不得自评**；PM 不参与实现 |

**失败处理**：

- 按项回退到实施方，**不整包打回**。
- **任意一项 P0 失败 → v0.9.1 不发版。** AU2-03/AU2-04 为 P1：若失败，可进 `v1.0.0` 已知问题，但**必须在 release notes 写明**，且不得因此把 `NR-01` 的越界改动当作交换条件。
- **不接受以「顺手修掉 Batch 2/3 某项」换取本批某条通过**：越界改动一律回退后再判（§3.1 表）。
- 新增测试导致 260 例中任一失败 → 视为该条未完成；除非能证明既有用例断言的是**旧缺陷行为**，须由 captain 批准并在 §8.2 记录，不得实施方自行删改用例。

---

## 8. 裁决记录与待决事项

**待决：1 项（D-1）。** 四条范围裁决（§3.1 A1 / §3.2 A2 / §3.3 A3 / §3.4 A4）依据 PRD 正文与代码基线自行拍定，不需要上行确认。

### 8.1 与 PRD 的冲突清单（实施方按本文件执行）

| 编号 | PRD 位置 | 冲突 | 本文裁决 |
|---|---|---|---|
| X1 | AU2-01（`NetworkInfoService.swift:207-220`）、AU2-02（`SystemCommand.swift:395-442`）、AU2-03（`ToolboxStore+Actions.swift:554-566`） | 行号整体偏移；AU2-03 指向的文件与刷新逻辑无关（实为 `ToolboxStore.swift:634-672`） | 以 §2 实测行号为准；判据不变 |
| X2 | AU2-01「macOS `ping6` 无 `-W` 毫秒参数」 | 成立，但原因是 `-W` 在 `ping6` 上是**旧包格式布尔开关**：`ping6 -c 2 -W 1000 ::1` → `nodename nor servname provided` | `AU2-01.2` 锁死「参数不含 `-W`」，并写明原因，避免后人「补上 `-W` 保持对称」 |
| X3 | AU2-01「确保 `PingOutputParser` 兼容 `ping6` 统计行」 | 基线只认 `stddev`，`ping6` 输出 `std-dev` → 当前**不兼容** | `AU2-01.4` 单列一条判据；不接受「ping6 只看看丢包率」当作兼容 |
| X4 | AU2-03 只列 `NetworkView` 两处重复 | `RootView.swift:347-348` 是第三处 | `AU2-03.2` 改为「全仓相邻重复 = 0」，不按文件点修 |
| X5 | AU2-03 要求给「全链路体检」加取消 | 全链路体检属 ND-01（Batch 2），Batch 1 无此对象 | 本批取消对象 = Ping / DNS / 现有三项连通性；6 层体检的取消随 ND-01 验收 |
| X6 | AU2-04「空目录 `compare-20261221-010414/`」 | 该目录非空（16 条 `.norm`，**未**入库）；真正入库的是 `data/compare-20261221-010358/`（80 个 `.norm`） | `AU2-04.3` 按「索引内 compare 数据 = 0」判 |
| X7 | AU2-04「仓库 168 MB 瘦身」 | `git rm --cached` 不减 `.git`；要减只能重写历史（破坏性、影响所有克隆） | 裁决 A4：判据改为索引卫生 + 产物阻断；`.git` 只记录。历史重写列 **D-1**，本批不做 |
| X8 | AU2-04「移除冗余二进制构建产物」未提报告指针 | 移出 `docs/qa-v090/{baseline,after}` 会让 `docs/qa-v090-report.md:10` 的证据指向悬空 | `AU2-04.7` 要求同步修正报告措辞，否则不算完成 |
| X9 | NR-01 描述为「扩展 `SystemTool`」 | `.route` 基线**已存在**（只读用途），缺的是提权授权与参数校验；`.killall`/`networksetup` 是扩白名单；`.ping6`/`.ipconfig` 是新增；`InputValidator` 校验器全部缺失 | 判据按「新增 / 提权 / 扩组」三类分别断言（`NR-01.1`、`NR-01.4`、`NR-01.6`、`NR-01.8`） |
| X10 | PRD 未提测试基线 | `gates.sh` 的 `BASELINE_TESTS=258` 是 v0.8.2 口径；实测 `054f71a` 为 **260** | §6.3：v100 门禁脚本必须显式设 `BASELINE_TESTS=260`，否则门禁少算 2 条 |
| X11 | PRD 未提工作树状态 | 取证时工作树已有 8 个源文件未提交改动、新增 22 例测试文件与 139 条暂存删除 | 纪律 3：一切通过以**最终提交构建**为准，工作树状态不构成证据 |

### 8.2 实施中若发现新的 P0 级缺陷

按纪律：**不夹带**。记入 §8.3 追加行，由 captain 决定是并入本批（批注 `AU2-0x+`）还是进 Batch 2。判据一经追加即适用同一门禁。

### 8.3 追加裁决（append-only）

| 日期 | 编号 | 内容 | 决定人 |
|---|---|---|---|
| — | — | 暂无 | — |

### 8.4 待决事项

| 编号 | 内容 | 影响 | 需谁决定 |
|---|---|---|---|
| D-1 | 是否在 v1.0 之后单独做一次 Git 历史重写（`git filter-repo` 摘除历史 `.dmg` / 截图），把 `.git` 从 168 MB 降到可接受量级 | 重写会变更所有历史 commit hash，破坏现有克隆与并行分支；须先归档、再广播、再全员重克隆 | captain |

---

## 9. 变更记录

| 版本 | 日期 | 变更 |
|---|---|---|
| v1.0 | 2026-12-21 | 初稿：范围冻结（**Batch 1 五项、50 条判据**）、12 条基线核对（含 8 处 PRD 事实不符与 3 条范围/口径裁决）、四条裁决（A1 五项不做邻居 / A2 可测性接缝 / A3 判据可观察 / A4 索引卫生替代 `.git` 瘦身）、逐项判据与证据、Batch 2/3 边界与接口前置、证据规范与 22 例测试门禁、G1–G5 门禁、11 条冲突裁决（X1–X11）、待决 D-1 |

> 本轮按团队约定**只写文档、不 `git commit`**：`AGENTS.md` 的「每轮修改必须 commit」由 captain 统一提交，避免与并行实现分支抢写。

---

## 10. PM 签署

| 项 | 内容 |
|---|---|
| 签署人 | 产品经理（product-manager / Workbuddy Alice） |
| 日期 | 2026-12-21 |
| 签署标的 | **范围与判据**（§1、§3、§4、§5、§7），不签署任何「已通过」结论 |
| 冻结结论 | v0.9.1 Batch 1 = **AU2-01/02/03/04 + NR-01（50 条判据）**；Batch 2/3 九项**整体延后**，同文件也不并入；NR-01 只落白名单与校验，不落任何修复动作；AU2-01/02 为 P0，任一失败即不发版 |
| 不签署事项 | 「Batch 1 完成」「网络诊断/修复完成」「v0.9.1 可发布」——一律需 QA 复验 + 独立复核后由 captain 决定 |
| 效力 | 与 PRD 冲突时以本文 §8.1 为准；PRD 正文的缺陷描述保留为历史依据，行号与缺陷面以 §2 为准 |
| 转交 | 判据实现 → 后端/前端；证据取证 → QA；可见面（IPv6 Ping、取消按钮）→ UI；`AU2-04.7`（报告指针）与 `AU2-04.9`（`.git` 体积口径）为**新增要求**，实施方如判断不可做须在 §8.3 提出，不得静默跳过 |
