# SysBox（MacToolbox）v1.0.0 全仓二次审计收口 + macOS 网络诊断增强与网络修复 PRD

- **文档版本**：v1.0
- **日期**：2026-12-21
- **基线版本**：SysBox v0.9.0（commit `2e8ba1c`，macOS 14+，Swift 6 工具链 / `swiftLanguageModes: [.v5]`）
- **需求来源**：
  1. 对 v0.9.0 改造结果的二次 `/ponytail-audit` 全仓体检（验证 v0.8.1~v0.9.0 全部 20 项已落地，并识别出 10 项新发现/残余问题）
  2. 新增需求：全面增强 macOS 网络诊断能力，并构建分层、安全、可回滚的 macOS 网络修复功能（重点覆盖 TUN 模式关闭后无法联网与 `configd` 重启恢复等高频场景）

---

## 一、v0.9.0 全仓二次审计（`/ponytail-audit`）结论与目标

### 1.1 前期 20 项 PRD 复核结论
- 原 `2026-12-20-sysbox-v081-prd.md` 中的 **AU-01 ~ AU-20 全部 20 项已闭环落地**，新增 7 个测试文件共 1,276 行单测，`LaunchItemsView` / `ProcessesView` / `ProxyView` 已按职责拆分至 400 行以内。

### 1.2 本次新增与残余问题清单（共 10 项）
- **Must fix（P0，3 项）**：
  1. **IPv6 Ping 必然失败**：UI 标注支持 IPv4/IPv6 且校验放行 IPv6，但 `NetworkInfoService.ping` 只调用 macOS IPv4-only 的 `/sbin/ping`，缺少 `/sbin/ping6`。
  2. **“公网 DNS”连通性测试口径失实**：`ConnectivityService.testPublicDNS()` 失败时展示目标 `223.5.5.5`，实际执行的是不指定服务器的 `dig apple.com A`（读 `/etc/resolv.conf`），既未测试 `223.5.5.5`，也无法区分“系统 DNS 坏了”与“外网断了”。
  3. **子进程执行器并发与挂死边界隐患**：`SafeProcessRunner.execute` 在 `SIGKILL` 等待超时后仍无条件 `waitUntilExit()`（内核 `D` 态将永久卡死线程），且 `readabilityHandler = nil` 后立刻 `drainRemaining` 存在极低概率数据块乱序。
- **Should fix（P1，6 项）**：
  4. **仓库体积膨胀与构建/缓存产物入库**：源码仅 1.5 MB，但 `.git` 168 MB、`docs/` 148 MB（含 334 个追踪的 `.png`/`.dmg`/`.pyc`、4 个 `__pycache__/*.pyc`、空目录 `compare-20261221-010414/`）、`dist/` 追踪 6 个 `.dmg`（31 MB）。
  5. **网络页刷新重复执行 `netstat -rn`**：`NetworkView` 刷新时先调 `refreshNetwork()`（内部已含 `routes()`），再额外调一次 `refreshRoutes()`。
  6. **连通性检测串行耗时久（最坏 20 秒）且诊断不可取消**：网关、DNS、HTTPS 三步串行等待，Ping/DNS 无取消按钮。
  7. **`PublicIPService` 单海外节点无降级且不区分直连/代理出口**。
  8. **`WiFiService` 业务逻辑缺少非 Demo 单元测试**（现有 `WiFiNamingTests` 仅测静态枚举映射）。
  9. **`ToolsView.swift`（838 行）混装 4 个独立 Tab**，可按职责拆分为独立文件。
- **Nice to have（P2，1 项）**：
  10. **`dig` 与 macOS 真实解析链路割裂**：macOS 应用走 `mDNSResponder`（含 `scutil` scoped resolver、VPN/TUN 分流、`/etc/hosts`），而 `dig` 默认只读 `/etc/resolv.conf`，需在诊断中并行展示系统真实解析结果。

### 1.3 架构红线（严禁突破）
- **零第三方依赖**：继续保持 `Package.swift` 零外部依赖，所有诊断与修复均基于 macOS 原生系统工具与系统框架。
- **严格封闭白名单**：绝不开放任意 Shell 命令执行；所有新增提权命令（`route`、`ipconfig`、`killall`、`networksetup`）必须逐参数白名单校验。
- **不引入 NSXPC 特权 Helper / 不引入 SQLite / 无遥测无账号**。
- **先诊断、后快照、再修复、必复测**：所有会修改系统网络状态（代理、DNS、路由、接口、守护进程）的修复动作，必须先展示影响清单与风险等级，写前保存可回滚快照（适用项），修复后自动复测并写审计日志。

---

## 二、需求清单

> 工作量分级：**S**（≤ 0.5 人天）、**M**（0.5–1.5 人天）、**L**（2–3 人天）。

### A. 二次审计修复（AU2-01 ~ AU2-07）

#### AU2-01：修复 IPv6 Ping 失败并补充 `/sbin/ping6` 只读白名单
- **优先级**：P0
- **代码位置**：`Sources/MacToolboxCore/Core/SystemCommand.swift`；`Sources/MacToolboxCore/Services/NetworkInfoService.swift`（L207–220）
- **问题描述**：macOS 上 `/sbin/ping` 仅支持 IPv4，传入 `::1` 或 `2606:4700:4700::1111` 会直接报错 `cannot resolve`，与诊断页标注的“支持 IPv4 / IPv6”矛盾。
- **改造方案**：
  1. 在 `SystemTool` 中新增只读工具 `case ping6 = "/sbin/ping6"`（**不加入** `privilegedAllowed`）。
  2. `NetworkInfoService.ping` 通过 `InputValidator.isValidIPv6(value)` 判断路由至 `.ping6`（参数 `["-c", "\(n)", value]`；注意 macOS `ping6` 无 `-W` 毫秒参数，使用执行器 `timeout` 兜底），IPv4 与域名继续走 `.ping`。
  3. 确保 `PingOutputParser` 兼容 `ping6` 的统计行输出格式（`round-trip min/avg/max/std-dev`）。
- **可复现验收标准**：
  - 单测验证输入 `2606:4700:4700::1111` 路由到 `.ping6`、输入 `1.1.1.1` 路由到 `.ping`；解析 `ping6` 样本输出可正确提取丢包率与延迟统计。
- **工作量 / 依赖**：S / 无

#### AU2-02：修复 `SafeProcessRunner` 超时挂死与管道排水竞态
- **优先级**：P0
- **代码位置**：`Sources/MacToolboxCore/Core/SystemCommand.swift`（L395–442）
- **问题描述**：`SIGKILL` 后若子进程仍未退出，无条件调用 `process.waitUntilExit()` 会永久阻塞工作线程；且 `readabilityHandler = nil` 不保证已调度回调完成，与 `drainRemaining` 存在极低概率并发写乱序。
- **改造方案**：
  1. 仅当 `exited.wait(...) == .success` 时调用 `process.waitUntilExit()`；若 `SIGKILL` 后等待 1 秒仍超时，直接跳过 `waitUntilExit()`、关闭管道并返回 `timedOut = true`。
  2. 将 `readabilityHandler` 内的数据追加与 `drainRemaining` 统一串行化（或通过 `DispatchSourceRead` 绑定同一串行队列，在 `cancel` 后于同队列执行最终排空），彻底消除顺序竞态。
- **可复现验收标准**：
  - 现有 `AU-10` 大输出（>2 MB）与交错流测试连续跑 20 次 100% 通过且字节逐一匹配；超时测试在给定时间内可靠返回不阻塞。
- **工作量 / 依赖**：M / 无

#### AU2-03：修复网络页重复刷新 `routes` 与连通性并发化、可取消
- **优先级**：P1
- **代码位置**：`Sources/MacToolboxApp/Features/Network/NetworkView.swift`（L44–49、L62–66）；`Sources/MacToolboxCore/State/ToolboxStore+Actions.swift`（L554–566）；`Sources/MacToolboxApp/Features/Network/NetworkDiagnosticsTab.swift`
- **问题描述**：`NetworkPageView` 刷新时重复调用 `refreshRoutes()`；连通性三项检测串行执行最坏耗时 20 秒；Ping / DNS / 连通性均无取消按钮。
- **改造方案**：
  1. 移除 `NetworkPageView` 中紧跟 `store.refreshNetwork()` 的多余 `store.refreshRoutes()` 调用。
  2. 连通性/分层体检各独立探测项改为 `async let` / `withTaskGroup` 并发执行。
  3. `NetworkDiagnosticsTab` 为 Ping、DNS 查询、全链路体检增加「取消」按钮，点击后取消对应 `Task` 并立即复位 UI 状态。
- **可复现验收标准**：
  - 在网络页按 `⌘R` 时 `netstat -rn` 仅执行一次（v4+v6 各一条）；并发体检墙钟耗时接近最慢单项而非总和；诊断进行中点击「取消」立即回到空闲态。
- **工作量 / 依赖**：S / 无

#### AU2-04：仓库体积与 `.gitignore` 卫生治理
- **优先级**：P1
- **代码位置**：`.gitignore`、`dist/`、`docs/qa-v081/`、`docs/qa-v082/`、`docs/qa-v090/`
- **问题描述**：`.git` 已膨胀至 168 MB（源码仅 1.5 MB），追踪了 6 个 `.dmg`、334 个大截图与 4 个 Python `__pycache__/*.pyc` 文件及空对比目录。
- **改造方案**：
  1. 在 `.gitignore` 中补充忽略规则：`__pycache__/`、`*.pyc`、`dist/*.dmg`、`docs/qa-*/baseline/`、`docs/qa-*/after/`、`docs/qa-*/data/compare-*/`、`docs/qa-*/logs/`。
  2. 从 Git 索引移除 `.pyc`、空 `compare-20261221-010414/` 与冗余二进制构建产物（`git rm --cached` 保留本地文件，或按版本归档策略仅保留文本报告 `qa-v*-report.md` 与 `release-notes-*.md`）。
  3. 制定约定：后续 QA 证据仅提交 Markdown 报告与必要脚本，`.dmg` 放发布渠道而非 Git 仓库。
- **可复现验收标准**：
  - `git ls-files | grep -E '\.(pyc|dmg)$'` 输出为空；`git status` 干净；工作区可正常执行 `scripts/build_app.sh` 与 `scripts/build_dmg.sh`。
- **工作量 / 依赖**：S / 无

#### AU2-05：补齐 `WiFiService` 非 Demo 行为单测与拆分 `ToolsView.swift`
- **优先级**：P1
- **代码位置**：`Sources/MacToolboxCore/Services/WiFiService.swift`、`Tests/MacToolboxCoreTests/`、`Sources/MacToolboxApp/Features/Tools/ToolsView.swift`
- **改造方案**：
  1. 为 `WiFiService` 抽离可注入的最小硬件协议（或测试接缝），补充 `WiFiServiceTests` 覆盖：无接口、电源关闭、定位受限隐藏 SSID、扫描排序、加入失败错误码映射。
  2. 将 `ToolsView.swift`（838 行）按 4 个独立 Tab 拆分为 `ToolsView.swift`、`QuickActionsTab.swift`、`DiskToolsTab.swift`、`BatterySensorsTabs.swift`，各文件控制在 ~350 行以内，不改业务逻辑。
- **可复现验收标准**：
  - `swift test` 全部通过；`ToolsView` 拆分后 4 个子标签页功能与视觉零回归。
- **工作量 / 依赖**：M / 无

---

### B. 完善 macOS 网络诊断（ND-01 ~ ND-05）

> **设计理念**：不再只是“零散的 Ping + dig + 3 行连通性”，而是按 macOS 真实网络栈自底向上做 **6 层一键全链路体检**，精准识别 **TUN 模式残留、死代理阻断、Fake-IP 污染、DNS 割裂、网关/外网不可达** 等真实痛点，并直接映射推荐修复方案。

#### ND-01：macOS 6 层全链路网络体检引擎（替代原 3 项简易连通性）
- **优先级**：P0
- **代码位置**：新增 `Sources/MacToolboxCore/Services/NetworkDiagnosticsService.swift` + `NetworkDiagnosticsModels.swift`（并修正 `ConnectivityService.testPublicDNS()` 的失实目标问题）
- **体检维度（6 层并发采集，总耗时目标 < 5 秒，支持取消）**：
  1. **L1 接口与 IP 层**：检查活跃物理接口（`en0`/`en1` 等）是否 `UP & RUNNING`、是否拿到有效 IPv4/IPv6；显式告警 **自指派无效 IP（`169.254.0.0/16`）**；列出当前所有 `utun*` 隧道接口状态。
  2. **L2 路由与 TUN 残留检测**：
     - 读取默认路由（IPv4/IPv6）及 `netstat -rn`。
     - 专项检测 **TUN 分裂/劫持路由**：`0.0.0.0/1`、`128.0.0.0/1`、`198.18.0.0/15`、`198.18.0.0/16` 或 `default` 指向 `utun*` 的条目。
     - 结合进程表检查常见代理/VPN 核心进程（如 `mihomo`、`clash`、`sing-box`、`Surge`、`v2ray`、`xray`、`wireguard`、`tailscaled`、`openvpn`）是否在运行：若存在 `utun*` 劫持路由但无活跃 VPN/代理进程（或接口已无数据通道），标记为 **“疑似 TUN 退出残留路由”**。
  3. **L3 系统代理死链检测**：
     - 读取当前启用服务的 HTTP / HTTPS / SOCKS / PAC 代理配置。
     - 若代理指向本机（`127.0.0.1` / `localhost` / `::1`），执行轻量本地 TCP 端口探活（200 ms 超时）：**代理开启但本地端口无监听 → 直接标记为“死代理阻断（高置信度断网原因）”**。
  4. **L4 DNS 双通道对比（修复原 `testPublicDNS` 失实问题 + 解决 `dig` 割裂）**：
     - **配置异常检查**：检查 `scutil --dns` 与服务 DNS 是否残留 Fake-IP 段（`198.18.x.x`）或本机回环（`127.0.0.1` / `::1`）且 53 端口无监听。
     - **系统真实解析**：通过 `dscacheutil -q host -a name apple.com`（真实经过 `mDNSResponder` + `scutil` scoped resolver + `/etc/hosts`）检测系统级域名解析是否可用及返回 IP 是否落在 Fake-IP 段（`198.18.0.0/15`）。
     - **直连公共 DNS 探测**：真正执行 `dig @223.5.5.5 +short +time=2 +tries=1 apple.com A` 与 `dig @1.1.1.1 +short +time=2 +tries=1 apple.com A`（真实指定 `@server`，彻底修复旧版虚假目标问题）。
     - **交叉诊断结论**：若“直连公共 DNS 可达”但“系统真实解析失败或返回 Fake-IP”，直接定位为 **本机 DNS 配置/缓存污染（非外网断连）**。
  5. **L5 网关与直连/代理 HTTPS 对比**：
     - 网关 Ping（绕过 DNS）。
     - 公网纯 IP Ping（如 `223.5.5.5` / `1.1.1.1`，验证三层外网路由是否通畅）。
     - **直连 HTTPS vs 代理通道 HTTPS**：使用显式禁用系统代理的 `URLSessionConfiguration`（`connectionProxyDictionary = [:]`）探测直连 HTTPS，再对比跟随系统代理的 HTTPS 请求——若“直连 HTTPS 成功”但“默认通道失败”，直接确诊为 **系统代理配置故障**。
  6. **L6 根因汇总与修复建议映射**：
     - 输出结构化 `NetworkHealthReport`（状态：`正常` / `部分异常` / `已断网`，含逐层结论、置信度与根因摘要）。
     - 自动推荐最匹配的修复方案按钮（如一键跳转执行“TUN 退出后断网修复”或“清理死代理”）。
- **可复现验收标准**：
  - 单元测试通过 Mock 命令输出覆盖 5 种典型故障场景：① 正常上网；② 死代理阻断（代理开着 `127.0.0.1:7890` + 端口未监听 + 直连 HTTPS 通）；③ TUN 退出后 Fake-IP DNS 残留（DNS=`198.18.0.2` + 系统解析失败 + `dig @223.5.5.5` 成功）；④ TUN 退出后 `0/1` & `128.0/1` 指向 `utun` 残留路由；⑤ 物理断网（无默认路由 / `169.254.x.x`）。均输出准确根因与对应修复建议。
- **工作量 / 依赖**：L / 依赖 AU2-01、AU2-03

#### ND-02：DNS 查询工具增强（支持指定服务器 + 系统真实解析对照）
- **优先级**：P1
- **代码位置**：`Sources/MacToolboxCore/Services/NetworkInfoService.swift`、`Sources/MacToolboxApp/Features/Network/NetworkDiagnosticsTab.swift`
- **改造方案**：
  1. 在 DNS 查询栏增加可选的 **DNS 服务器选择器**（默认系统 / `223.5.5.5` / `119.29.29.29` / `1.1.1.1` / `8.8.8.8` / 自定义 IP，经 `InputValidator.isValidDNSServer` 校验，作为 `@<server>` 参数传给 `dig`）。
  2. 增加 **“同时对比 macOS 系统真实解析（mDNSResponder）”** 结果行（调用 `dscacheutil -q host -a name <domain>`），方便用户排查 `/etc/hosts`、scoped DNS 或 Fake-IP 劫持。
- **可复现验收标准**：
  - 指定 `223.5.5.5` 查询时实际参数包含 `@223.5.5.5`；非法 DNS 服务器输入在 UI 与 Core 双重拦截；能清晰展示系统解析结果与指定上游 DNS 结果的差异。
- **工作量 / 依赖**：M / 无

#### ND-03：公网出口 IP 多源降级 + 直连/代理出口标识
- **优先级**：P1
- **代码位置**：`Sources/MacToolboxCore/Services/NetworkInfoService.swift`（`PublicIPService`）
- **改造方案**：
  1. 支持主备多源依次降级（例如主源 `https://api.ipify.org?format=json`，备用纯文本/JSON 源如 `https://icanhazip.com` / `https://ip.sb` 或国内可达源），避免单一海外接口超时即报不可用。
  2. 提供“直连出口 vs 当前通道出口”双栏查询（仅用户主动点击触发），便于用户核实当前是否真的走了代理/VPN。
- **可复现验收标准**：
  - Mock 主源超时时自动切备用源并返回有效 IP；全源失败时降级提示具体原因，不编造 IP；未点击按钮时零网络请求。
- **工作量 / 依赖**：S / 无

#### ND-04：一键复制/导出脱敏网络诊断报告（Markdown）
- **优先级**：P1
- **代码位置**：`Sources/MacToolboxApp/Features/Network/NetworkDiagnosticsTab.swift`、`Sources/MacToolboxCore/Services/NetworkDiagnosticsService.swift`
- **改造方案**：
  1. 补齐此前延后的 `QT-02`：在诊断页提供「复制诊断报告」与「导出 Markdown」按钮。
  2. 报告包含：采集时间、活跃接口与 IP、默认路由与可疑 TUN 路由、代理配置（PAC URL 经 `InputValidator.redactURLsForLog` 脱敏）、DNS 配置与解析对照、6 层体检结果与建议修复项。
- **可复现验收标准**：
  - 导出内容为合法 Markdown，且所有含 `?token=` 或 `user:pass@` 的 URL 均已脱敏。
- **工作量 / 依赖**：S / 依赖 ND-01

---

### C. 新增 macOS 分层网络修复功能（NR-01 ~ NR-05）

> **核心痛点**：用户关闭代理软件的 TUN 模式后经常彻底断网，或在休眠/切换网络/VPN 异常退出后网络栈僵死。修复功能按**由轻到重、先可逆后重启**的 4 个安全等级设计，杜绝“一上来就暴力杀进程”。

#### NR-01：扩展 `SystemTool` 与提权白名单（严守最小权限与参数校验）
- **优先级**：P0
- **代码位置**：`Sources/MacToolboxCore/Core/SystemCommand.swift`、`Sources/MacToolboxCore/Core/InputValidator.swift`
- **白名单新增与校验规则**：
  1. `SystemTool` 新增只读/受控工具：
     - `.ping6 = "/sbin/ping6"`（只读，不进提权白名单）
     - `.ipconfig = "/usr/sbin/ipconfig"`（进提权白名单，**仅允许** `["set", <bsdDevice>, "DHCP"]`，`<bsdDevice>` 严格匹配 `\Aen[0-9]{1,2}\z`）
  2. `.route` 进提权白名单，**仅允许**删除明确的 TUN 分裂/Fake-IP 路由，严格校验参数形状为：
     - `["-n", "delete", "-net", <cidr>, "-interface", <utun>]` 或 `["-n", "delete", "default", "-interface", <utun>]`
     - `<cidr>` 封闭白名单：`0.0.0.0/1`、`128.0.0.0/1`、`198.18.0.0/15`、`198.18.0.0/16`
     - `<utun>` 严格匹配 `\Autun[0-9]{1,2}\z`
     - 拒绝任何非 `utun` 接口或任意网段的 `route delete`。
  3. `.killall` 提权白名单从 1 组封闭扩展为 3 组：
     - `["-HUP", "mDNSResponder"]`（刷新 DNS 缓存）
     - `["-TERM", "mDNSResponder"]`（重启 DNS 解析服务）
     - `["-TERM", "configd"]`（重启 macOS 网络配置守护进程，由 `launchd` 自动拉起）
  4. `.networksetup` 提权白名单新增：
     - `["-setnetworkserviceenabled", <validServiceName>, "on"|"off"]`
- **可复现验收标准**：
  - 单元测试逐一验证上述合法命令放行，且所有越界参数（如 `killall -TERM Finder`、`killall -9 configd`、`route -n delete default -interface en0`、`route -n delete -net 10.0.0.0/8 -interface utun0`、`ipconfig set utun0 DHCP`）全部抛出 `CommandError.invalidArgument`。
- **工作量 / 依赖**：M / 无

#### NR-02：核心场景 —— “TUN 模式退出后断网”一键专项修复
- **优先级**：P0
- **代码位置**：新增 `Sources/MacToolboxCore/Services/NetworkRepairService.swift`；集成至 `ToolboxStore+Actions.swift`
- **完整执行流程（单次系统授权批处理，避免连弹密码框）**：
  1. **前置检查与冲突提醒**：检测是否存在仍在运行的代理/VPN 核心进程（如 Clash/Mihomo/Surge/sing-box/Tailscale）；若仍在运行，在预确认弹窗中明确提醒用户“请先退出对应代理/VPN 客户端，否则修复后配置可能被立即重写”。
  2. **写前快照**：调用 `ProxyService.readConfigurations` 与 `NetworkInfoService.readDNSServers` 保存所有活跃服务的代理与 DNS 快照（代理快照持久化入 `ProxyRepository`，支持一键回滚）。
  3. **动态拼装单次提权批处理命令**（根据诊断结果仅包含需要的步骤，并在确认面板逐条公示）：
     - 若检测到死代理或残留代理 → 关闭/清空受影响服务的系统代理（HTTP/HTTPS/SOCKS/PAC/AutoDiscovery）。
     - 若检测到服务 DNS 为 Fake-IP（`198.18.x.x`）或不可达回环（`127.0.0.1` / `::1`） → 恢复对应服务为 DHCP 自动 DNS（`networksetup -setdnsservers <svc> Empty`）。
     - 若检测到指向 `utun*` 的残留分裂/默认路由 → 按白名单执行 `route -n delete ... -interface utunX`（`allowsFailure: true`，防止已被内核回收时中断整批）。
     - 固定收尾 → `dscacheutil -flushcache` + `killall -HUP mDNSResponder`。
  4. **写后自动复测与审计**：等待 800 ms 让系统网络栈收敛，自动重跑 6 层体检（ND-01），展示“修复前 vs 修复后”对比结论，并写入一条完整的本地审计记录（含修复前快照 ID、执行动作明细、复测结果）。
- **可复现验收标准**：
  - Mock 环境下模拟“死代理 `127.0.0.1:7897` + DNS `198.18.0.2` + `0.0.0.0/1 -> utun3`”状态，执行一键修复仅调用 1 次 `runPrivilegedBatch`，批处理包含清代理 + 复原 DHCP DNS + 删除 `utun3` 路由 + 刷新 DNS 缓存；用户在授权框点取消时零修改并准确提示取消；修复后生成可回滚代理快照与审计条目。
- **工作量 / 依赖**：L / 依赖 NR-01、ND-01

#### NR-03：分层网络修复工具箱（4 级阶梯修复）
- **优先级**：P0
- **代码位置**：`Sources/MacToolboxCore/Services/NetworkRepairService.swift`、`Sources/MacToolboxApp/Features/Network/NetworkRepairSection.swift`（新建独立视图文件，避免撑大 `NetworkDiagnosticsTab.swift`）
- **4 级修复动作清单**：
  | 等级 | 动作名称 | 底层白名单命令 | 断网影响 | 适用场景 |
  | :--- | :--- | :--- | :--- | :--- |
  | **L1 轻量** | 清理失效系统代理 | `networksetup` 关闭指向不可达本地端口的代理 | 无 | 代理软件退出后浏览器报连接被拒绝 |
  | **L1 轻量** | 刷新 DNS 缓存 | `dscacheutil -flushcache` + `killall -HUP mDNSResponder` | 无 | 域名解析陈旧、Fake-IP 缓存未过期 |
  | **L2 专项** | **TUN 退出后断网一键修复** | 代理清空 + DHCP DNS + 清理 `utun` 残留路由 + 刷 DNS（单次批处理） | 极短（<1s） | 关闭 TUN/VPN 后彻底无法联网 |
  | **L3 接口** | 续租 DHCP / 重置活跃网卡 | `ipconfig set enX DHCP` 或 `networksetup -setnetworkserviceenabled <svc> off && on` | 短断网 2–5s | 拿到 `169.254.x.x`、Wi-Fi 连上但无网关/ARP 僵死 |
  | **L4 服务** | **重启系统网络服务（`configd` / `mDNSResponder`）** | `killall -TERM configd` + `killall -TERM mDNSResponder` + `dscacheutil -flushcache`（单次批处理） | **断网 3–10s** | 休眠唤醒或 TUN 异常销毁后 `SCDynamicStore` 僵死、上述 L1–L3 仍无法恢复 |
- **安全与体验要求**：
  - 每个动作卡片清晰标注风险徽章（`无中断` / `短断网 2–5s` / `全网中断 3–10s`）、底层将执行的精确命令（可展开预览）、以及「修复前预确认弹窗」（`SBConfirmSheet`）。
  - L4（重启 `configd`）使用醒目警告态确认面板，明确列出副作用（中断 SSH、下载、视频会议、VPN），并提示 `launchd` 会在 1–3 秒内自动拉起 `configd`。
  - 修复执行完成后，自动等待网络收敛（L3 等 2s，L4 等 3s）并触发一次 6 层复测，向用户明确告知“已恢复上网”或“仍异常，建议排查物理路由器/系统设置”。
- **可复现验收标准**：
  - 全部 4 级修复动作在 Demo 模式下被拦截提示不执行真实命令；真实模式下均走预确认 → 单次授权 → 审计记录 → 自动复测闭环；L4 命令严格使用白名单参数。
- **工作量 / 依赖**：L / 依赖 NR-01、NR-02

#### NR-04：网络模块 UI 信息架构与快捷入口整合
- **优先级**：P1
- **代码位置**：`Sources/MacToolboxApp/Features/Network/NetworkDiagnosticsTab.swift`、`NetworkRepairSection.swift`、`NetworkView.swift`、`ToolsView.swift`
- **改造方案**：
  1. 在「网络（⌘6）→ 诊断」页顶部将原有的「连通性」升级为 **「一键网络体检与修复」** 主卡片：
     - 展示 6 层体检结果列表（绿/黄/红状态胶囊 + 具体细节 + 耗时）。
     - 发现异常时，直接在卡片底部给出 **主推荐修复按钮**（例如「一键修复 TUN 退出后断网」），无需用户自行猜测该点哪个工具。
  2. 在「诊断」页内分段新增 **「网络修复」** 子标签（`体检` / `网络修复` / `Ping` / `DNS 查询`），集中呈现 L1–L4 分层修复卡片与最近一次修复审计摘要。
  3. 在「系统工具 → 快捷工具」的“系统级维护”分组中，可增加跳转入口「网络诊断与修复…」（点击直达 `网络 → 诊断 → 网络修复`），保持快捷工具简洁且不重复维护两套修复 UI。
- **可复现验收标准**：
  - 960 pt 与 1440 pt 窗口宽度下分段与卡片无截断、无横向溢出；所有按钮与状态徽章遵循现有 DesignTokens 规范，不新增硬编码颜色。
- **工作量 / 依赖**：M / 依赖 ND-01、NR-03

#### NR-05：网络诊断与修复自动化测试套件
- **优先级**：P1
- **代码位置**：新增 `Tests/MacToolboxCoreTests/NetworkDiagnosticsAndRepairTests.swift`
- **覆盖范围**：
  1. `SystemCommand` 新增白名单正反用例（`ping6`、`ipconfig`、`route delete` 仅限 `utun` 分裂段、`killall configd/mDNSResponder`、`networksetup -setnetworkserviceenabled`）。
  2. 6 层体检引擎的 5 种故障判定矩阵（正常 / 死代理 / Fake-IP DNS 残留 / 孤儿 TUN 路由 / 物理断网）。
  3. TUN 一键修复的命令拼装、单次批处理断言、授权取消零变更断言、快照持久化断言。
  4. L3/L4 修复动作在失败、超时、取消时的错误处理与审计记录验证。
- **可复现验收标准**：
  - 本机运行 `swift test` 全量通过，新增测试零真实网络/零提权弹窗依赖。
- **工作量 / 依赖**：M / 依赖 ND-01、NR-01、NR-02、NR-03

---

## 三、分批实施计划

| 批次 | 目标版本 | 包含需求 | 核心目标 | 预计工作量 |
| :--- | :--- | :--- | :--- | :--- |
| **Batch 1（审计 P0 + 安全白名单）** | `v0.9.1` | AU2-01 ~ AU2-04、NR-01 | 修掉 IPv6 Ping、子进程挂死/竞态、仓库 168 MB 瘦身，并落地网络修复所需的严格白名单校验 | ~2–2.5 人天 |
| **Batch 2（诊断升级 + 修复引擎）** | `v1.0.0-beta` | ND-01 ~ ND-04、NR-02、NR-03 | 完成 6 层全链路体检、真实双通道 DNS 对照、TUN 退出一键修复与 L1–L4 分层修复核心服务 | ~4–5 人天 |
| **Batch 3（UI 整合 + 补测收口）** | `v1.0.0` | NR-04、NR-05、AU2-05 | 落地体检与修复 UI 闭环、补齐诊断/修复与 `WiFiService` 单测、拆分 `ToolsView.swift` 并全量 QA 验收 | ~2.5–3 人天 |

---

## 四、暂不纳入范围（延后项）

1. **自动修改或关闭 macOS PF 防火墙（`pfctl -d` / 改 `/etc/pf.conf`）**：PF 规则可能由企业安全软件或系统策略托管，误关风险高；本期仅支持只读检测提示，不自动写入 PF。
2. **后台常驻自动断网自愈守护进程**：违反“用户显式触发、不做后台静默系统修改”的红线，所有修复均由用户点击并确认后执行。
3. **重置整个系统网络偏好目录（删除 `/Library/Preferences/SystemConfiguration/preferences.plist` 等）**：破坏性过大（会抹掉全部已保存的 Wi-Fi/VPN/代理/静态 IP 配置），明确禁止纳入自动修复。
4. **重写 `ToolboxStore` 为多 Store 拆分架构**：当前 964 行仍可控且已通过发布去重消除性能热点，本期保持稳定，仅将新增网络诊断/修复逻辑独立封装在 `NetworkDiagnosticsService` 与 `NetworkRepairService` 中，避免继续膨胀 `ToolboxStore`。

---

## 五、QA 验收总表

| ID | 优先级 | 涉及模块 | 一句话验收判据 |
| :--- | :--- | :--- | :--- |
| AU2-01 | P0 | SystemCommand / Network | IPv6 地址 Ping 自动路由至 `/sbin/ping6` 且正确解析延迟与丢包 |
| AU2-02 | P0 | SystemCommand | `SIGKILL` 超时不阻塞 `waitUntilExit()`，高吞吐排水无乱序 |
| AU2-03 | P1 | NetworkView / Diagnostics | `⌘R` 不再重复跑 `netstat -rn`，体检并发提速，Ping/DNS 可中途取消 |
| AU2-04 | P1 | Repo / `.gitignore` | `.pyc` 与历史 `.dmg` 移出 Git 追踪，`.gitignore` 阻断后续垃圾产物入库 |
| AU2-05 | P1 | WiFiService / ToolsView | 补齐 `WiFiService` 行为单测，`ToolsView.swift` 拆分为 4 个独立文件 |
| ND-01 | P0 | NetworkDiagnosticsService | 6 层体检精准识别死代理、Fake-IP DNS、孤儿 TUN 路由、物理断网并推荐修复项 |
| ND-02 | P1 | NetworkDiagnosticsTab | DNS 查询支持指定 `@server` 并同步对照 `mDNSResponder` 系统真实解析 |
| ND-03 | P1 | PublicIPService | 公网 IP 支持多源降级，区分直连与当前代理通道出口 |
| ND-04 | P1 | NetworkDiagnosticsTab | 一键复制/导出脱敏 Markdown 诊断报告（URL 凭据与查询串已遮蔽） |
| NR-01 | P0 | SystemCommand / Validator | `ipconfig`、`route delete`（仅 `utun` 分裂段）、`killall configd` 等白名单精确校验且越界必拦截 |
| NR-02 | P0 | NetworkRepairService | TUN 退出后断网一键修复：快照 + 单次提权批处理 + 800ms 后自动复测 + 写审计 |
| NR-03 | P0 | NetworkRepairService / UI | L1–L4 阶梯修复全部支持预确认风险告知、命令预览、自动复测与审计记录 |
| NR-04 | P1 | Network UI / ToolsView | 诊断页展示 6 层体检与推荐修复按钮，新增「网络修复」子标签且 960/1440 宽无溢出 |
| NR-05 | P1 | CoreTests | 新增网络诊断与修复测试套件，覆盖白名单、5 类故障矩阵与修复闭环并全量通过 |
