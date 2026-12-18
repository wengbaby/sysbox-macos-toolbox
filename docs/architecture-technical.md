# macOS 原生系统工具箱（SysBox）· 技术架构与核心层实现

- 版本：v1.0（与业务架构、设计系统配套）
- 编写：backend-architect（Workbuddy Backend Architect 角色）
- 日期：2026-12-19
- 输入依据：`docs/2026-12-19-macos-toolbox-prd.md`（PRD）、`docs/architecture-business.md`（业务架构）、`docs/design-system.md` / `docs/motion-spec.md`（设计）、`docs/2026-12-19-sysbox-gemini-design-tech-review.md`（Gemini 评审）
- 交付范围：`Package.swift`、`Sources/MacToolboxCore/**`、`Tests/MacToolboxCoreTests/**`、`Sources/MacToolboxApp/main.swift`（占位，前端已替换为 `Shell/SysBoxApp.swift` 等）、`Resources/Info.plist`、`scripts/build_app.sh`、本文档、`docs/gemini-tech-review.md`
- 不在本文档实现范围（由其他角色负责）：`Sources/MacToolboxApp/**` 的界面实现（frontend-developer）、`Resources/Assets.xcassets/**`（visual-designer）、`docs/qa/**` 与验收报告（qa-engineer）

---

## 1. 架构目标与红线落地

| 业务红线 | 技术落地 |
|---|---|
| R1 最小权限、不静默提权 | 只读走公开框架/白名单命令；写操作只开放当前用户可写项；L2 写操作每次经由**系统管理员授权对话框**（osascript `with administrator privileges`），不缓存密码；关键进程硬拦截在 `ProcessGuard` |
| R2 真实、不伪造 | 所有采集/解析失败均返回「不可用 + 原因」或空状态：`PerProcessNetworkState.unavailable(reason:)`、`WiFiSnapshot.message`、`lastProxyError`、`launchItemsError`；不填 0、不显示假成功；写操作必须回读校验 |
| R3 可逆、可回滚 | 代理/DNS 写入前自动保存快照，回读不一致自动回滚；失败不写入快照栈；用户级 LaunchAgent 删除走 `FileManager.trashItem` 移入废纸篓；防休眠/隐藏文件开关可逆 |
| R4 隐私、本地优先 | 全部状态落在 `~/Library/Application Support/SysBox/`、`UserDefaults`；无第三方 SDK、无遥测；外发仅限用户主动触发的 Ping / DNS 查询 / HTTPS 连通性 / 公网 IP 查询，且界面明示 |
| R5 护栏与禁区 | 不提供通用 `runShell(command:)` 与任意命令输入；不写风扇/充电/SMC；不提供 `rm -rf`；`/System/Library` 项只读；不终止 `PID 0/1`、`kernel_task`、`WindowServer`、`loginwindow` 与自身 |

---

## 2. 总体架构

```mermaid
flowchart TB
    subgraph UI["表现层（前端：Sources/MacToolboxApp，SwiftUI）"]
        V1[Overview / Processes / LaunchItems]
        V2[Proxy / WiFi / Network / Tools / Settings]
    end
    subgraph STATE["统一状态层（@MainActor ObservableObject）"]
        ST["ToolboxStore.shared<br/>@Published 状态 + async 动作"]
        SS["SettingsStore<br/>UserDefaults"]
        AL["AuditLogger<br/>JSONL"]
    end
    subgraph SVC["核心服务层（MacToolboxCore/Services）"]
        LS[LaunchItemService]
        PS[ProcessSampler / ProcessController]
        TS[ThroughputTracker / PerProcessNetworkService]
        PXS[ProxyService / ProxyChangeMonitor]
        WFS[WiFiService]
        NWS[NetworkInfoService / ConnectivityService / PublicIPService]
        SYS[SystemToolsService / BatteryReader / QuickActionService]
        PERM[PermissionService]
    end
    subgraph INFRA["基础设施层（Core）"]
        CMD["SystemCommandExecuting<br/>SafeProcessRunner（Process 参数数组）"]
        VAL[InputValidator / ShellQuoting]
        REPO[ProxyRepository / LocalDataLocation]
    end
    subgraph OS["macOS 公开框架与白名单系统工具"]
        FW["SMAppService · CoreWLAN · CoreLocation · SystemConfiguration<br/>IOKit · libproc/sysctl · getifaddrs · URLSession"]
        CLI["networksetup · launchctl · ps · lsof · nettop · scutil<br/>route · netstat · ping · dig · codesign · plutil · defaults<br/>killall · qlmanage · dscacheutil · pmset · vm_stat"]
    end
    UI --> ST
    ST --> SS
    ST --> AL
    ST --> SVC
    SVC --> CMD & VAL & REPO
    SVC --> FW
    CMD --> CLI
```

**分层职责**

- **表现层**：只读 `ToolboxStore` 的 `@Published` 属性、调用公开 `async` 方法；不直接调用 `Process`、不解析命令输出。
- **状态层**：`ToolboxStore`（唯一状态源，注入所有服务）；`SettingsStore`（偏好持久化）；`AuditLogger`（追加式审计）。
- **服务层**：每个业务域一个或多个服务，封装「读取 → 解析 → 写操作 → 回读 → 审计素材」。服务无 UI 依赖（仅 `AppKit/NSWorkspace` 用于打开目录/系统设置）。
- **基础设施层**：`SystemCommandExecuting` 统一命令执行契约；`InputValidator` 纯函数校验；`ProxyRepository` JSON 存储；所有解析器为纯静态函数，可单测。
- **系统层**：公开框架优先；必须调用 CLI 时只允许 `SystemTool` 白名单内的绝对路径。

**目录结构（核心层）**

```
Package.swift                     # macOS 14+，library MacToolboxCore + executable MacToolboxApp + 测试目标
Sources/MacToolboxCore/
  Core/SystemCommand.swift        # SystemTool 白名单、CommandResult/CommandError、ShellQuoting、SafeProcessRunner
  Core/InputValidator.swift       # 输入校验（端口/Host/IP/PAC URL/Bypass/服务名/DNS/Label/路径）
  Models/*.swift                  # ActionResult/Toast/权限、LaunchItem、Process、Throughput、Proxy、WiFi、Network、System 模型
  Services/LaunchdPlistParser.swift / LaunchctlOutputParser.swift / LaunchItemService.swift
  Services/PSOutputParser.swift / ProcessSampler.swift / ProcessController.swift
  Services/InterfaceReader.swift / NettopParser.swift / PerProcessNetworkService.swift
  Services/NetworksetupOutputParser.swift / ProxyCommandBuilder.swift / ProxyRepository.swift / ProxyService.swift / ProxyChangeMonitor.swift
  Services/WiFiService.swift
  Services/RouteOutputParser.swift / SCUtilDNSParser.swift / PingOutputParser.swift / NetworkInfoService.swift
  Services/BatteryReader.swift / LsofParser.swift / SystemToolsService.swift / QuickActionService.swift / PermissionService.swift
  Services/PingOutputParser.swift / InterfaceCounterReader(InterfaceReader.swift) / NettopParser.swift / PerProcessNetworkService.swift
  Settings/AppSettings.swift      # AppSettings + SettingsStore
  Audit/AuditLogger.swift         # AuditEntry + AuditLogger
  Demo/DemoDataProvider.swift     # 演示模式确定性示例数据
  State/ToolboxStore.swift        # 状态 + 刷新/自动刷新/演示模式
  State/ToolboxStore+Actions.swift# 进程/启动项/代理/Wi-Fi/DNS/快捷动作
Tests/MacToolboxCoreTests/        # 56 个 XCTest 用例（纯逻辑 + 只读实机冒烟）
Sources/MacToolboxApp/            # 前端实现（核心层阶段曾放最小 main.swift 占位，已被前端替换）
Resources/Info.plist              # Bundle 元数据与隐私授权文案
scripts/build_app.sh              # swift build → 组装 .app → actool → 隐私清单 → ad-hoc 签名
```

---

## 3. Swift 并发模型

| 组件 | 隔离模型 | 说明 |
|---|---|---|
| `ToolboxStore` | `@MainActor final class : ObservableObject` | 所有状态写入在主线程；公开动作 `async`，内部 `await` 服务后回到主线程更新 `@Published`。供 SwiftUI `@EnvironmentObject` / `@StateObject` 直接使用 |
| `SettingsStore` / `AuditLogger` / `QuickActionService` | `@MainActor ObservableObject` | 设置与审计文件只在主线程读写；`QuickActionService` 持有 `IOPMAssertionID` 与到期 `Task` |
| `WiFiService` | `@MainActor NSObject : CLLocationManagerDelegate` | CoreWLAN 当前状态同步读取；`scan()` 用 `Task.detached(priority: .userInitiated)` 在后台扫描后回主线程；`CLLocationManager` 授权变化仅触发 `objectWillChange` |
| `SafeProcessRunner` | `struct : SystemCommandExecuting, @unchecked Sendable` | 每次执行切到 `DispatchQueue.global(qos: .userInitiated)`，用 `withCheckedThrowingContinuation` 桥接；管道读取用 `LockedBuffer`（`NSLock`）避免数据竞争 |
| `ProcessSampler` / `PerProcessNetworkService` / `ProxyService` / `NetworkInfoService` / `LaunchItemService` / `SystemToolsService` | `final class : @unchecked Sendable` | 依赖均为不可变 `let`；`ProcessSampler` 的 CPU 基线表受 `NSLock` 保护；其余服务无可变共享状态 |
| 模型 | 全部 `Sendable`（struct/enum） | `ProcessSample`、`LaunchItem`、`ProxyConfiguration`、`WiFiSnapshot` 等可跨 actor 传递 |

- Package 采用 `swift-tools-version: 6.0` + `swiftLanguageModes: [.v5]`：在 Swift 6 编译器下以 Swift 5 语言模式构建，保留 `Sendable` 标注与 `@MainActor` 隔离，同时避免前端接入期被严格并发诊断阻塞；后续可平滑迁移 `.v6`。
- 自动刷新：`startAutoRefresh()` 创建单一 `Task`，循环 `refreshPeriodic()` → 按 `settings.refreshInterval`（0.5–30 s，`normalized` 钳制）休眠；`refreshPeriodic` 只做轻量操作：`refreshProcesses()` + `refreshThroughput()`，每 5 个周期刷新一次 Wi-Fi 当前状态；`refreshAll()` 才读取启动项/代理/DNS/磁盘。窗口不可见时的降频由前端调用 `stopAutoRefresh()/startAutoRefresh()` 控制（PRD F-18）。
- 并发保护：`refreshInFlight` 防重入；`isScanningWiFi` 防重复扫描；`perProcessNetworkBusy` 防重复采样；`isApplyingProxy` 隔离自身写入触发的 `SCDynamicStore` 通知。

---

## 4. 权限边界与最小权限

| 等级 | 核心层动作 | 通道 | 降级/失败 |
|---|---|---|---|
| L0 只读 | 进程/吞吐/Wi-Fi 当前状态/接口/路由/DNS resolver/磁盘/电池/系统信息/启动项枚举/代理读取 | libproc、getifaddrs、CoreWLAN、IOKit、`ps`、`networksetup -get*`、`scutil`、`route`、`lsof` 等 | 失败返回空 + `lastXxxError`/`message`；不崩溃 |
| L1 用户级写入 | 自有进程信号（TERM/KILL/STOP/CONT）、用户 `~/Library/LaunchAgents` 增/删/启停、SMAppService 本 App 登录项注册、防休眠断言、重启 Finder/Dock/SystemUIServer、Finder 隐藏文件、QuickLook 缓存、打开目录/设置、删除代理方案/保存方案 | `kill(2)`、`launchctl bootstrap/bootout/enable/disable`、`SMAppService.mainApp`、`IOPMAssertion*`、白名单 `killall`、`defaults`、`qlmanage`、`FileManager.trashItem` | 结构化错误 + Toast；执行后 `refreshLaunchItems()` 回读对账 |
| L2 管理员授权 | 代理写入、清空代理、回滚快照、DNS 修改/恢复 DHCP、刷新 DNS 缓存、**他用户/root 进程信号** | `runPrivilegedBatch`（单次 osascript `do shell script … with administrator privileges` 批处理，合并多条 networksetup 命令只弹一次授权） | 用户取消 → `CommandError.authorizationCancelled`，不修改、不写快照、审计 `cancelled/degradedNotExecuted`；失败自动回滚 |
| L3 禁止 | 终止 `PID 0/1`、`kernel_task`、`WindowServer`、`loginwindow`、自身进程；读写 `/System/Library` 启动项；通用 shell；任意路径写入；任意 kill 信号；硬件写入；静默 `rm -rf` | 不提供入口 | `ProcessGuard` / `LaunchItemScope.isSystemProtected` 直接拦截 |

**过渡态决策（与 Gemini 评审、业务架构 §7.4 对齐）**

- 目标态为 `SMAppService.daemon` + `NSXPCConnection` 强类型白名单特权助手；本仓库当前**未交付该 Helper**（需要 Developer ID 签名与独立嵌入的 daemon bundle），因此：
  - `PermissionSnapshot.adminHelperStatus = "未安装（过渡态：使用系统授权对话框）"`；
  - 系统级 `/Library/LaunchAgents`、`/Library/LaunchDaemons` 启停与删除在 `ToolboxStore` 中显式降级为**只读失败**（`setLaunchItemEnabled`/`deleteLaunchItem` 返回 `failure` 并写审计 `degraded`），`LaunchItem.canModify == false`，不显示假成功；
  - 代理/DNS 等 L2 写操作通过系统管理员授权对话框执行白名单命令（每批一次授权，不缓存）；
  - `LaunchItemService.togglePrivilegedItem` 已实现 launchctl 参数校验与调用通道，但**不暴露给 `ToolboxStore`**（等 Helper 落地后接入）。
- 应用**不启用 App Sandbox**（Developer ID 分发路径，PRD §3.2 明确不做 MAS 沙盒版）；Hardened Runtime 由 `scripts/build_app.sh` 的 `CODESIGN_IDENTITY` 分支启用 `--options runtime`。
- 隐私授权：`Resources/Info.plist` 提供 `NSLocationUsageDescription` / `NSLocationWhenInUseUsageDescription` / `NSAppleEventsUsageDescription`；定位仅在 `WiFiService.requestLocationAuthorization()`（由前端在进入 Wi-Fi 模块且用户触发时调用）申请。

**进程护栏（`ProcessGuard`）**：`pid <= 0`、`pid == 1`、名称属于 `launchd/kernel_task/WindowServer/loginwindow`、`pid == getpid()` 一律 `.blocked`。`ProcessController.sendSignal` 在发送前用 `ps -p` 重新采样目标，比较 `startTime`（±5 s）与 `uid`：不一致返回 `.failed("PID 可能被复用，已中止")` 或 `.notFound`。

---

## 5. 命令执行安全

### 5.1 白名单

`SystemTool` 枚举（绝对路径）即白名单：`networksetup`、`scutil`、`dscacheutil`、`launchctl`、`killall`、`kill`、`ping`、`dig`、`lsof`、`nettop`、`pmset`、`ps`、`plutil`、`codesign`、`defaults`、`qlmanage`、`vm_stat`、`route`、`netstat`、`sleep`（仅超时测试）。业务代码无法传入任意路径。

### 5.2 普通执行（`SafeProcessRunner.run`）

- `Process.executableURL` + `arguments: [String]`，**不经 shell、不拼字符串**；
- 精简环境：`PATH=/usr/bin:/bin:/usr/sbin:/sbin`、`LANG/LC_ALL=en_US.UTF-8`、`HOME/USER/LOGNAME`，不继承调用方环境（防令牌泄漏）；
- 标准输入 `/dev/null`，`cwd = HOME`；
- 超时：10 ms 轮询 `isRunning`，超时后 `terminate()` → 250 ms 宽限 → `SIGKILL`，返回 `timedOut = true`（`CommandResult.checkSuccess()` 抛 `CommandError.timedOut`）；
- 输出：`readabilityHandler` + `LockedBuffer` 上限 4 MiB，UTF-8 损失性解码；不抛出非零退出（调用方决定是否 `checkSuccess()`）。

### 5.3 受控提权（`runPrivilegedBatch`）

1. 校验每条 `PrivilegedCommand`：工具必须属于 `SystemTool.privilegedAllowed = {networksetup, launchctl, dscacheutil, killall, kill, pmset}`；参数 ≤ 64 个、单个 ≤ 1024 字符、禁止 NUL/CR/LF；
2. 子命令白名单：`launchctl` 仅 `bootstrap / bootout / enable / disable / kickstart / print-disabled`；`kill` 仅 `-TERM / -KILL / -STOP / -CONT / -HUP` 且 PID > 1；
3. 每个参数经 `ShellQuoting.posixSingleQuote`（`'` → `'\''`）引用，命令用 `; ` 连接（顺序执行、最后一次退出码决定结果，业务层同时扫描 `** Error` 输出并回读校验）；
4. 构造 AppleScript：`do shell script "<appleScriptEscaped(cmd)>" with administrator privileges`，交给 `/usr/bin/osascript`（超时 = 业务超时 + 90 s 授权等待）；
5. 错误归一化：stderr 含 `-128` / `User canceled` → `CommandError.authorizationCancelled`；`not authorized`/`-60007` 等 → `authorizationFailed`；其余 → `nonZeroExit`。

> 引用只解决「已校验参数被当作字面量」；**所有业务参数在进入 builder 前仍须经过 `InputValidator`**（Host/端口/PAC URL/Bypass/服务名/DNS/Label/路径）。

### 5.4 输入校验（`InputValidator`）

- 端口：纯数字 1–65535；
- Host：主机名（RFC 标签规则）或 IPv4/IPv6（`inet_pton`）；拒绝空白、`;`、`$()`、URL 形态；
- 诊断目标：域名或 IP，拒绝 `127.0.0.1; touch /tmp/pwn`、`` `id` ``、`&&`、换行等（AC-07 单测覆盖）；
- PAC URL：`http`/`https`（host 必须合法，IPv6 方括号自动去壳）或 `file://`（非空路径）；拒绝 `javascript:`/`ftp:`、空白、控制字符、`"'`$\;|&<>`；
- Bypass：`[A-Za-z0-9*._/:~\-\[\]]+` 且含字母数字、拒绝 `..`；`parseBypassDomains` 忽略无效行；
- 服务名：非空、不超 200、不以 `-` 开头，允许空格与中文，拒绝控制字符与 ``;|&$`\ "'<>()``；
- Launch Label：`^[A-Za-z0-9][A-Za-z0-9._-]{0,127}$`；可执行路径必须为绝对路径且无 `..`，且 `isExecutableFile` 校验存在/可执行；
- DNS 服务器：IPv4/IPv6 字面量（`inet_pton`），拒绝端口后缀；DNS 查询类型白名单 `A/AAAA/CNAME/MX/TXT/NS/SOA/SRV/PTR`；
- 用户级 LaunchAgent 路径护栏：解析符号链接后仍须位于 `~/Library/LaunchAgents` 同一目录且后缀 `.plist`；
- `sanitizeForLog` 去控制字符并截断；`maskSecret` 用于遮罩。

---

## 6. 代理写入 / 回读 / 回滚状态机

```mermaid
sequenceDiagram
    participant U as 用户/前端
    participant S as ToolboxStore
    participant P as ProxyService
    participant E as SafeProcessRunner(提权)
    participant N as networksetup
    participant R as ProxyRepository
    U->>S: applyProxy(config, services, confirmed)
    S->>P: apply()
    P->>P: validate config & services（InputValidator）
    P->>P: 预读 pre-configurations（-getwebproxy 等 6 项/服务）
    P->>E: runPrivilegedBatch(所有服务的 -set* 命令)
    E->>N: osascript(do shell script … with administrator privileges)
    alt 用户取消
        E-->>P: CommandError.authorizationCancelled
        P-->>S: 取消（不写快照）
    else 写入失败或输出含 ** Error
        P->>E: tryRestore(pre)（必要时再次授权）
        P-->>S: ProxyServiceError.applyFailed(rolledBack:)
    else 写入返回成功
        P->>P: 回读 post-configurations 并 normalizedEquals 比较
        alt 回读不一致
            P->>E: tryRestore(pre) 并回读确认
            P-->>S: verificationFailed(services, rolledBack:)
        else 一致
            P->>R: appendSnapshot(修改前快照，cap 20)
            P-->>S: ProxySnapshot
            S->>S: refreshProxy()、审计(rollbackAvailable)、Toast
        end
    end
```

- **写入命令构造**（`ProxyCommandBuilder.commands`）：启用协议先 `-setwebproxy/-setsecurewebproxy/-setsocksfirewallproxy` 再 `-setwebsproxystate on`；未启用只写 `…state off`；PAC 启用 `-setautoproxyurl` + `-setautoproxystate on`，否则 `-setautoproxystate off`；`-setproxyautodiscovery on|off`；`-setproxybypassdomains …`（空列表传 `Empty`）。因此**关闭态、空值与清空动作均被显式写入**，回滚能恢复「关」与「空」。
- **回读比较**：`ProxyConfiguration.normalizedEquals` 对关闭态的 host/port 不敏感、PAC 关闭时忽略 URL；忽略列表逐项比较。
- **快照**：`ProxySnapshot` 包含修改前每个受影响服务的完整 `ProxyConfiguration` 与原因；`ProxyRepository` 以 JSON 存 `proxy-snapshots.json`（最多 20 条）与 `proxy-profiles.json`，字段不含任何密码；方案（`ProxyProfile`）支持名称/绑定服务；导出/保存前校验。
- **回滚**：`rollbackLastProxyChange` 取栈顶快照恢复，成功后出栈；`rollbackToSnapshot` 按指定快照恢复并回读校验；`clearAllProxies` 等价于应用 `.direct`。
- **外部篡改感知**：`ProxyChangeMonitor` 以 `SCDynamicStoreCreate` 监听 `State:/Network/Global/Proxies` 与 `State:/Network/Service/.*/Proxies`；回调防抖 400 ms 后 `detectExternalProxyChange()` 比较当前读取与 `lastKnownProxyConfigurations`，生成 `ExternalProxyChange`（差异列表 + 快照式配置 + 时间），不自动写回；`dismissExternalProxyChange()` 仅关闭横幅并接受新基线。`isApplyingProxy` 期间忽略通知，避免自身写入触发误报。
- **PX-05 Keychain 凭据**：当前 `ProxyConfiguration` 不包含密码字段（无明文落盘）；Keychain 集成不在本次核心层范围，列入 §13 后续项。

---

## 7. 各域实现要点

### 7.1 开机自启动（D1）

- `LaunchItemService.listItems()`：枚举 `~/Library/LaunchAgents`、`/Library/LaunchAgents`、`/Library/LaunchDaemons`、`/System/Library/LaunchAgents`、`/System/Library/LaunchDaemons` 下 `.plist`（`LaunchdPlistParser` 解析 Label / Program / ProgramArguments / RunAtLoad / KeepAlive / StartInterval / StartCalendarInterval / 日志路径 / WorkingDirectory / EnvironmentVariables 名称 / Disabled）；同时读取：
  - `launchctl list`（GUI 域运行态：PID 或 `-` 加载未运行、上次退出码）；
  - `launchctl print system` 的 `services = { … }` 表（系统域运行态）；
  - `launchctl print-disabled gui/<uid>` 与 `launchctl print-disabled system`（禁用状态）。
- `LaunchctlOutputParser.merge` 合并状态优先级：`systemProtected` 不参与写；`orphaned`（无 Program/ProgramArguments 或可执行文件不存在）优先于运行态；`disabled` 覆盖运行态；否则 `running`（有 PID）/`loaded`/`notLoaded`。
- **SMAppService**：`loginItemStatus()`、`registerLoginItem()`、`unregisterLoginItem()` 仅操作 `SMAppService.mainApp`（本 App 自身）；`openLoginItemsSettings()` 打开 `x-apple.systempreferences:com.apple.LoginItems-Settings.extension`。第三方 BTM 项无公开写 API，不提供伪造开关。
- **用户级 LaunchAgent 添加**：`LaunchdPlistParser.buildPlistData(for:)` 生成 XML plist → 写入 `~/Library/LaunchAgents/<label>.plist`（已存在则拒绝）→ `plutil -lint` → `launchctl bootstrap gui/<uid> <path>`（若已加载先 `bootout` 后重试一次）→ `launchctl enable` → 回读 `launchctl list` 合并 → Store 再 `refreshLaunchItems()` 对账。
- **用户级启停**：启用 = `launchctl enable` + `bootstrap`（已加载则 `kickstart -k`）；禁用 = `launchctl disable` + `bootout`；Store 回读校验：启用后状态应为 `running/loaded`，禁用后应为 `disabled`，否则报「回读不一致」。
- **删除用户 LaunchAgent**：`bootout`（忽略未加载错误）→ `FileManager.trashItem` 移入废纸篓（返回废纸篓 URL，可恢复）→ 回读确认条目消失。
- 签名核验（按需）：`codesign --verify --verbose=2 <program>` → "签名有效/未签名/签名校验失败/不可用"。

### 7.2 进程监控（D2）

- `ProcessSampler.sample()`：`ps -axo pid=,ppid=,uid=,user=,%cpu=,rss=,etime=,comm=` 作为全量基线（可见 root 进程与完整路径）；对每个进程叠加 libproc：
  - `proc_pidinfo(PROC_PIDTBSDINFO)` → 精确启动时间（`pbi_start_tvsec/usec`）；
  - `proc_pidinfo(PROC_PIDTASKINFO)` → `pti_resident_size`（RSS）、`pti_threadnum`、`pti_total_user + pti_total_system`；
  - `proc_pid_rusage(RUSAGE_INFO_CURRENT)`（缓冲区按 `rusage_info_t?` 重新绑定传入）→ `ri_phys_footprint`（仅 > 0 时展示，否则 nil）；
  - CPU%：与上一采样比较 CPU 时间差 / 墙钟差 × 100（单核口径，可 >100）；首次或无权限读取 taskinfo 的进程使用 `ps` 的 `%cpu`；线程数无权限时为 **nil**（不填 0）。
- `PSOutputParser` 纯解析；`ProcessFilter.apply` 纯过滤/排序（CPU、内存、名称、PID、用户；搜索匹配名称/PID/用户/可执行路径；主键相同按 PID 升序）。
- 进程操作：`ProcessController.sendSignal` 支持 TERM/KILL/STOP/CONT；关键进程 `.blocked`；属主非当前用户走提权 `kill -SIGNAL pid`；执行前 PID+启动时间+uid 复核防复用；`terminateProcessWithEscalation` 实现 TERM → 等 2.5 s → 仍存活则 KILL；挂起记录 `suspendedPIDs`；`revealProcessInFinder` 通过 `NSWorkspace.activateFileViewerSelecting`。
- 已知限制：运行架构（arm64/x86_64）暂未采集（`ps` 在该 macOS 版本无 `arch` 关键字，列为后续项）。

### 7.3 系统/每进程网络吞吐

- **系统级**（始终可用）：`InterfaceCounterReader.read()` 读取 `getifaddrs` AF_LINK `if_data`（32 位字节/包计数、MTU、标志）；`ThroughputTracker` 只统计 `isUp && !loopback` 且排除 `lo/utun/awdl/llw/gif/stf/anpi/bridge/ap/vmenet/feth` 的接口。`CounterMath.delta32`：正常相减；`previous > 2^31 && current < 2^31` 视为 32 位回绕按 2^32 计算；其他下降视为接口重置返回 0；接口消失即丢弃基线（热插拔）。输出 `rxBytesPerSecond/txBytesPerSecond` 与自 tracker 创建起的累计收发字节。Store 保留最近 120 个采样（`throughputHistory`）。
- **每进程**（可选，尽力而为）：`PerProcessNetworkService.sample()` 调用 `nettop -P -L 2 -s 1 -n -x -J bytes_in,bytes_out`，解析两个采样块（`NettopParser`，支持带引号含逗号的进程名与 `name.pid` 拆分），按 1 s 间隔差分、只保留速率 >0 的进程、按总速率降序。任何失败（不可执行、超时、非零退出、采样不足、解析为空）→ `PerProcessNetworkState.unavailable(reason:)`，Store 的 `processNetworkRates` 为空，前端应显示「—/不可用」而非 0。Store 仅在启动后与用户点击时采样，不放入 2 s 周期循环。

### 7.4 Wi-Fi（D4，CoreWLAN）

- `WiFiService.readCurrent()`：读取 `CWWiFiClient.shared().interface()`；无接口 → `isAvailable = false` + 「未检测到活跃 Wi-Fi 接口」；电源关闭 → 提示；否则读取 SSID/BSSID/RSSI/Noise/SNR（RSSI − Noise）/信道/频宽（raw 1–4 → 20/40/80/160 MHz）/频段（`channelBand` 1/2/3 或按信道号回退）/Tx Rate/PHY（802.11a/b/g/n/ac/ax/be）/安全类型/国家码/硬件地址。
- 定位降级：macOS 14+ 未授权时 `ssid()/bssid()` 为 nil → `ssidRedacted = true`，保留 RSSI/信道/速率等指标，`message` 给出可操作说明（未请求/已拒绝/受限制），`authorizationStatus` 通过 `CLLocationManager` 读取；`requestLocationAuthorization()` 仅在未决定且用户触发时调用 `requestWhenInUseAuthorization()`；`openLocationSettings()` 打开系统设置定位服务。
- 扫描：`scan()` 在 `Task.detached` 调用 `scanForNetworks(withSSID: nil)`；结果映射为 `WiFiNetwork`（安全类型按 `supportsSecurity` 强度优先选择；`isSecure` 按是否仅开放判断），缓存 `CWNetwork` 供加入。无定位时扫描结果 SSID 为空并给出说明。Store `scanWiFi()` 仅手动触发并防重入。
- 加入/断开/电源：`join(network:password:)` 只接受扫描缓存中的 `CWNetwork`，SSID 被隐藏或需要密码而未提供时拒绝；`associate(to:password:)` 错误码映射为可读中文（超时/关联被拒/认证失败/不支持等）；密码只在调用栈内传给 CoreWLAN，不落盘、不写日志。`disconnect()` → `disassociate()`；`setPower(_:)` → `setPower(_:error:)`，失败给出系统设置建议。
- 审计：加入/断开/电源操作记录 L2 + `systemAuthorizationDialog`；结果仅基于 CoreWLAN 返回，不虚报成功。

### 7.5 网络与 DNS（D3/D5）

- 接口：`InterfaceInfoReader` 聚合 `getifaddrs` AF_LINK/AF_INET/AF_INET6 → 名称、UP/RUNNING、回环/虚拟、MAC（`sockaddr_dl` LLADDR）、IPv4 地址 + 掩码、IPv6 地址（去 link-local 与 `%scope`）+ 前缀长度、MTU、类型说明、是否默认路由接口；`isInternal` 标记系统内部接口（前端默认折叠）。
- 默认路由：`route -n get default` → `RouteOutputParser.parseDefaultRoute`；路由表：`netstat -rn -f inet` / `-f inet6` → `parseRoutes`（识别 default 与 `utun*/ppp*/ipsec*` VPN 徽章）；实际执行 `refreshNetwork()` 时一并刷新。
- DNS：`scutil --dns` → `SCUtilDNSParser`（servers/domain/search domain/flags/scoped）；每服务 DNS：`networksetup -getdnsservers <service>`（"There aren't any…" → `[]`）。写入：`ProxyCommandBuilder.dnsArguments`（空列表 → `Empty` 恢复 DHCP）→ 提权批量 → 回读每条服务与期望完全一致，否则自动恢复修改前配置并报 `verificationFailed`。
- 刷新 DNS 缓存：`dscacheutil -flushcache` + `killall -HUP mDNSResponder`（同一次授权；`No matching processes` 视为成功）。
- 诊断（全部用户主动触发，目标校验后才执行）：`ping -c N -W 1000 <target>` → `PingOutputParser`（transmitted/received/loss/min/avg/max/stddev）；`dig +short +time=2 +tries=1 <target> <type>`；连通性 `ConnectivityService`：网关 Ping、`apple.com A` 解析耗时、HTTPS `https://www.apple.com/library/test/success.html` 延迟；`PublicIPService.query()` 仅 `queryPublicIP()` 显式调用时请求 `https://api.ipify.org?format=json`（6 s 超时，校验返回为合法 IP；失败 `.unavailable(reason:)`）。这些请求不携带本机标识（仅 User-Agent `SysBox/1.0 (manual public IP query)`）。

### 7.6 系统扩展工具（D6）

- 磁盘：`FileManager.mountedVolumeURLs` + URLResourceValues（总量/立即可用/重要用途可用/加密/可移除/内部/本地/格式）；`usedBytes = total − available`；`purgeableBytes = importantUsageAvailable − available`；跳过虚拟/非本地卷；APFS 快照数暂不统计并标注说明。
- 系统信息：`sysctlbyname`（`machdep.cpu.brand_string`、`hw.model`、`hw.memsize`、`kern.osversion`）+ `ProcessInfo`（系统版本、逻辑核数、主机名、uptime）+ 编译架构。
- 电池：IOKit `AppleSmartBattery`（DesignCapacity、AppleRawMaxCapacity/NominalChargeCapacity、CycleCount、Temperature/100、Voltage、Amperage/InstantAmperage、ExternalConnected、IsCharging）+ `IOPSCopyPowerSourcesInfo`（百分比/电源状态/充电/电池健康字符串）；`powerWatts = |voltage × amperage| / 10^6`；健康度 = 当前最大容量 / 设计容量 × 100；台式机无电池返回 `BatteryInfo.noBattery`（`hasBattery = false`，不填假值）；IOKit 不可用时降级 `PMSetBatteryParser.parse("pmset -g batt")` 并标注。
- 端口占用：`lsof -iTCP -sTCP:LISTEN -nP` → `LsofParser`（COMMAND/PID/USER/NODE NAME，`*:7000`、`[::1]:3000`、`127.0.0.1:8888`）；普通用户仅能看到有权限的进程，属系统限制。
- 内存压力（只读）：`vm_stat` → `VMStatParser`（page size、free/active/inactive/wired/compressor）；`sysctlbyname("vm.swapusage")` 取已用交换区；`levelDescription` 仅作参考提示，**不执行 purge/释放**。
- 快捷动作（`QuickActionService`，白名单封闭集，无任意命令输入）：刷新 DNS 缓存（需授权）、重启 Finder/Dock/SystemUIServer、防休眠（`IOPMAssertionCreateWithName(kIOPMAssertionTypeNoDisplaySleep)` + 到期 Task 自动 `IOPMAssertionRelease`，默认 60 分钟，设置可调）、切换 Finder 隐藏文件（`defaults write com.apple.finder AppleShowAllFiles` + 重启 Finder）、重置 QuickLook（`qlmanage -r`）、打开 `~/Library/LaunchAgents` / `/Library/LaunchDaemons` / `/etc/hosts` / 系统设置网络、查看内存压力。每项带 `effectDescription`、`underlyingOperation`、`requiresAdminAuthorization`、`privilegeLevel`、`symbolName` 元数据供 UI 卡片直接展示。
- 权限探测：`PermissionService.isAdminUser()`（主组/附加组 admin）、`fullDiskAccessState()`（探测 `~/Library/Safari`、`~/Library/Mail`、`~/Library/Messages`、TCC.db 可读性，标注「探测」）、`snapshot(locationAuthorization:)`。

---

## 8. 错误处理与降级

| 错误类型 | 触发 | 用户可见处理 |
|---|---|---|
| `CommandError.toolNotAllowed / invalidArgument` | 未在白名单或参数非法 | 直接抛出/返回；UI Toast 错误；不执行 |
| `CommandError.timedOut` | 命令超时 | `CommandResult.timedOut` → 调用方转 `ActionResult.failure` 或域错误；不重试循环 |
| `CommandError.authorizationCancelled` | 用户取消管理员授权 | Store 返回失败「已取消管理员授权，未执行任何更改」、Toast info、审计 `cancelled/degradedNotExecuted`；不写快照 |
| `CommandError.authorizationFailed / nonZeroExit` | 授权失败/命令失败 | 结构化中文说明 + 自动回滚（代理/DNS） |
| `ProxyServiceError` | 超时/输出错误/回读不一致/回滚失败 | `applyFailed(rolledBack:)` / `verificationFailed(services:rolledBack:)` → `handleProxyApplyFailure` 写审计（`rolledBack` 或 `rollbackFailed`），Toast 错误并提示手动回滚 |
| `NetworkServiceError` | 目标/服务器非法、空服务、回读不一致、命令失败、超时 | 校验错误直接拒绝；写失败自动恢复；Toast |
| `LaunchItemError` | 草稿非法、路径越界、已存在、写失败、plutil/laxctl 失败、系统锁定、过渡态不支持 | 拒绝/失败 + Toast；回读不一致给警告，不显示假成功 |
| 采集失败（ps/scutil/netstat/lsof/nettop/dig/ping） | 命令不可用/超时/无权限 | 保留旧列表或空数组 + `errorMessage` / `unavailable(reason:)` / `lastProxyError` / `launchItemsError`；`lastRefreshAt` 仍更新；应用不崩溃 |

- 写操作串行化：同一域写动作在 `ToolboxStore` 中由 `isApplyingProxy` / `isScanningWiFi` / `perProcessNetworkBusy` / `refreshInFlight` 守护，避免并发写入与状态错乱（业务架构 §9.4）。
- 所有 Store 动作返回 `ActionResult`（`success/message/detail/timestamp`），并设置 `toast: ToastMessage?`；前端监听 `store.$toast` 展示后调用 `dismissToast()`。
- **演示模式**（`settings.demoMode`）：`setDemoMode(true)`/`loadDemoData()` 填充确定性示例数据（不读取、不写系统）；演示模式下所有写动作返回「演示模式仅展示示例数据，未执行真实操作」，避免演示操作影响真实系统。

---

## 9. 数据与隐私

| 数据 | 位置 | 说明 |
|---|---|---|
| 偏好设置 | `UserDefaults` 键 `sysbox.settings.v1`（JSON） | `AppSettings`：theme、refreshInterval（归一化 0.5–30）、autoRefreshEnabled、menuBarShowCPU/Throughput、temperatureUnit、demoMode、auditLoggingEnabled、historyRetentionDays（1–30）、showInternalInterfaces、sleepInhibitMinutes（1–720） |
| 代理快照 | `~/Library/Application Support/SysBox/proxy-snapshots.json` | 最多 20 条，ISO8601 日期；无密码字段 |
| 代理方案 | `~/Library/Application Support/SysBox/proxy-profiles.json` | 名称/配置/绑定服务；无密码字段 |
| 审计日志 | `~/Library/Application Support/SysBox/audit-log.jsonl` | 追加式 JSONL；主线程内存保留最多 500 条并滚动重写；`AuditEntry` 字段：id、timestamp、module、action、target、result、rollbackState、privilegeLevel、authorizationMethod、detail（截断/控制字符清理）；支持导出 Markdown、清除 |
| 运行时采集 | 内存 | 不落盘；退出即释放 |
| 生成的 .app 隐私清单 | `Contents/Resources/PrivacyInfo.xcprivacy`（`scripts/build_app.sh` 生成） | `NSPrivacyTracking=false`、无收集数据类型、声明 UserDefaults/DiskSpace/SystemBootTime/FileTimestamp API 原因码 |

禁止记录：管理员密码（从不收集）、代理密码（模型无密码字段）、环境变量明文、完整敏感命令行。`AuditLogger` 的 `clear()` 会删除本地文件。

---

## 10. 公开 API（供 SwiftUI 直接使用）

### 10.1 统一状态模型 `ToolboxStore`

```swift
@MainActor public final class ToolboxStore: ObservableObject {
    public static let shared: ToolboxStore
    public init(settingsStore: SettingsStore? = nil, auditLogger: AuditLogger? = nil,
                executor: any SystemCommandExecuting = SafeProcessRunner.shared,
                proxyRepository: ProxyRepository = ProxyRepository(), startProxyMonitor: Bool = true)

    // 全局
    public let settingsStore: SettingsStore
    public let auditLogger: AuditLogger
    public var settings: AppSettings { get }
    @Published public internal(set) var isRefreshing: Bool
    @Published public internal(set) var lastRefreshAt: Date?
    @Published public internal(set) var isDemoMode: Bool
    @Published public internal(set) var errorMessage: String?
    @Published public var toast: ToastMessage?
    public func dismissToast()
    public func setDemoMode(_ enabled: Bool)
    public func startAutoRefresh(); public func stopAutoRefresh(); public func refreshAll() async
}
```

**进程（D2）**

| 属性 / 方法 | 类型 | 说明 |
|---|---|---|
| `processes` | `[ProcessSample]` | 全量真实采样（PID、名称、父 PID、命令路径、用户、uid、CPU%、RSS、footprint、线程数可选、启动时间、属主、是否受保护及原因） |
| `processSearchText` / `processSort` / `processSortAscending` / `processUserFilter` / `processOnlyOwned` | 可写绑定 | 直接绑定搜索框/表头/筛选控件 |
| `visibleProcesses` | `[ProcessSample]` | 过滤 + 排序后的结果（Table 数据源） |
| `processUsers` | `[String]` | 用户筛选项 |
| `suspendedPIDs` | `Set<Int32>` | 由本应用挂起的 PID |
| `refreshProcesses()` | `async` | 采集一次；失败置 `errorMessage` |
| `terminateProcess(_:force:confirmed:)` | `async -> ActionResult` | TERM（force=false）/KILL（force=true）；必须 confirmed=true |
| `terminateProcessWithEscalation(_:confirmed:)` | `async -> ActionResult` | TERM → 等 2.5 s → KILL |
| `suspendProcess(_:)` / `resumeProcess(_:)` | `async -> ActionResult` | SIGSTOP / SIGCONT |
| `revealProcessInFinder(_:)` | 同步 | 在 Finder 中显示可执行文件 |

**系统吞吐 & 每进程网络**

| 属性 / 方法 | 说明 |
|---|---|
| `latestThroughput: ThroughputSample` | `rxBytesPerSecond`、`txBytesPerSecond`、`totalRxBytes`、`totalTxBytes`、`timestamp`、`interfaceCount` |
| `throughputHistory: [ThroughputSample]` | 最近 120 个采样（由 `refreshThroughput()`/周期刷新追加） |
| `perProcessNetwork: PerProcessNetworkState` | `.available(samples: [ProcessNetworkRate], sampledAt:)` 或 `.unavailable(reason:)` |
| `processNetworkRates: [Int32: ProcessNetworkRate]` | 便于表格按 PID 查速率；不可用时为空 |
| `refreshThroughput()` / `refreshPerProcessNetwork()` | `async`；后者单次约 1–2 s（nettop 两采样），由 UI 手动触发 |

**启动项（D1）**

| 属性 / 方法 | 说明 |
|---|---|
| `launchItems: [LaunchItem]` | 六类来源全集；`isThirdParty`、`isSystemLocked`、`canModify`（仅用户级为 true）、`state`、`stateSummary`、`pid`、`lastExitCode`、`signatureStatus` 等 |
| `loginItemStatus: LoginItemRegistrationState` | `SMAppService.mainApp` 状态 |
| `launchItemsError: String?`、`launchItemsLoaded: Bool` | 加载状态 |
| `refreshLaunchItems()` | `async` |
| `setLaunchItemEnabled(_:enabled:confirmed:)` | 仅 `.userAgent`；执行后回读校验；系统级/系统锁定返回失败 |
| `deleteLaunchItem(_:confirmed:)` | 仅 `.userAgent` → 移入废纸篓并回读确认 |
| `addUserLaunchAgent(_:confirmed:)` | 写入 `~/Library/LaunchAgents` + plutil + bootstrap + 回读 |
| `registerLoginItem()` / `unregisterLoginItem()` | SMAppService 本 App 登录项 |
| `openLoginItemsSettings()` / `verifySignature(for:)` | 深链 / 按需 codesign 核验 |

**系统代理（D3）**

| 属性 / 方法 | 说明 |
|---|---|
| `proxyServices: [NetworkService]` | 网络服务（名称 + 是否启用） |
| `proxyConfigurations: [String: ProxyConfiguration]` | 每个启用服务当前配置（http/https/socks/pac/autoDiscovery/bypass） |
| `proxyProfiles: [ProxyProfile]`、`proxySnapshots: [ProxySnapshot]` | 命名方案 / 回滚栈（最新在后） |
| `externalProxyChange: ExternalProxyChange?` | 检测到的外部改写（差异 + 时间 + 当前配置）；`dismissExternalProxyChange()` |
| `lastProxyError: String?`、`proxyLoaded: Bool` | 读取/写入失败信息 |
| `refreshProxy()` | `async` |
| `applyProxy(_:to:confirmed:reason:)` | 校验 + 快照 + 一次授权写入 + 回读 + 自动回滚 |
| `setProxyEnabled(_:for:confirmed:)` | 批量开关（保留端点；关闭时同时关闭 PAC/WPAD） |
| `clearAllProxies(for:confirmed:)` | 一键直连（清空 bypass） |
| `rollbackToSnapshot(_:confirmed:)` / `rollbackLastProxyChange(confirmed:)` | 回滚指定快照 / 栈顶并出栈 |
| `saveProxyProfile(name:configuration:services:)` / `deleteProxyProfile(id:)` / `applyProxyProfile(_:to:confirmed:)` | 方案管理 |

**Wi-Fi（D4）**

| 属性 / 方法 | 说明 |
|---|---|
| `wifi: WiFiSnapshot` | `isAvailable`、`current: WiFiCurrentInfo?`、`networks: [WiFiNetwork]`、`isScanning`、`lastScanAt`、`message`、`locationAuthorization` |
| `isScanningWiFi` | 扫描中标志 |
| `refreshWiFi()` / `scanWiFi()` | `async`；扫描只手动触发 |
| `joinWiFi(_:password:)` / `disconnectWiFi()` / `setWiFiPower(_:)` | `async -> ActionResult` |
| `requestLocationAuthorization()` / `openLocationSettings()` | 延迟申请定位 / 打开系统设置定位服务 |

**网络 / 诊断（D3/D5）**

| 属性 / 方法 | 说明 |
|---|---|
| `interfaces: [NetworkInterfaceInfo]`、`displayedInterfaces` | 接口列表（按设置折叠内部接口） |
| `defaultRoute: DefaultRouteInfo?`、`routes: [RouteEntry]` | 默认路由 / 完整路由表（含 VPN 徽章标记） |
| `dnsResolvers: [DNSResolverInfo]`、`dnsServiceServers: [String: [String]]` | 分域 resolver / 各服务 DNS 服务器 |
| `connectivityResults: [ConnectivityResult]`、`isTestingConnectivity` | 网关、公网 DNS、HTTPS 结果 |
| `publicIP: PublicIPState` | `.idle` / `.loading` / `.success(ip:provider:queriedAt:)` / `.unavailable(reason:)` |
| `refreshNetwork()` / `refreshRoutes()` | `async` |
| `setDNSServers(_:for:confirmed:)` / `resetDNSToDHCP(for:confirmed:)` | 校验 + 一次授权 + 回读 + 自动恢复 |
| `refreshDNSCache(confirmed:)` | 刷新 DNS 缓存（L2） |
| `runConnectivityChecks()` / `queryPublicIP()` | 仅用户触发 |
| `ping(_:count:)` / `dnsQuery(_:type:)` | 纯诊断，返回结构化结果，不自动外发 |

**系统工具（D6）**

| 属性 / 方法 | 说明 |
|---|---|
| `diskVolumes: [DiskVolumeInfo]` | 总量/立即可用/重要用途可用/已用/可清除估算/加密/可移除/是否内部 |
| `battery: BatteryInfo?` | 是否有电池、百分比、充放电状态、设计/最大容量、健康度、循环次数、温度、电压、电流、功率、状态、来源 |
| `systemInfo: SystemInfo?` | 型号、芯片、系统版本与 build、内存、逻辑核、主机名、架构、uptime |
| `portBindings: [PortBinding]` | lsof 监听端口（命令、PID、用户、协议、地址、端口） |
| `memoryPressure: MemoryPressureInfo?` | vm_stat / swap 采样 |
| `permissions: PermissionSnapshot` | 是否管理员、助手状态、定位授权、FDA 探测 |
| `sleepInhibitState` / `hiddenFilesShown` | 防休眠 / Finder 隐藏文件当前状态（来自 QuickActionService） |
| `refreshSystem()` / `refreshPorts()` / `refreshPermissions()` / `refreshQuickActionStates()` | `async` |
| `performQuickAction(_:)` | `QuickActionKind` 白名单动作 |
| `openSystemSettings(_:)` | 深链到登录项/定位/完全磁盘访问/网络/Wi-Fi/通知/隐私 |
| `auditEntries: [AuditEntry]`、`exportAuditLog() -> String`、`clearAuditLog()` | 审计中心数据/导出/清除 |

**SwiftUI 绑定示例**

```swift
@main struct SysBoxApp: App {
    @StateObject private var store = ToolboxStore.shared
    var body: some Scene {
        WindowGroup { RootView().environmentObject(store) }
    }
}
// 在视图中：
// @EnvironmentObject var store: ToolboxStore
// Table(store.visibleProcesses) { ... }   // 表头改变 store.processSort / processSortAscending
// .task { await store.refreshAll(); store.startAutoRefresh() }
// .onReceive(store.$toast) { toast in ... }
// 写操作：let r = await store.applyProxy(cfg, to: ["Wi-Fi"], confirmed: true)
```

### 10.2 其他公开类型（摘要）

- `SystemTool`、`CommandResult`、`CommandError`、`PrivilegedCommand`、`ShellQuoting`、`SystemCommandExecuting`、`SafeProcessRunner`（`Core/SystemCommand.swift`）
- `InputValidator`（`Core/InputValidator.swift`）
- 解析器：`LaunchdPlistParser`、`LaunchctlOutputParser`、`PSOutputParser`、`ProcessGuard`、`NettopParser`、`CounterMath`、`ThroughputTracker`、`NetworksetupOutputParser`、`ProxyCommandBuilder`、`SCUtilDNSParser`、`RouteOutputParser`、`PingOutputParser`、`LsofParser`、`VMStatParser`、`PMSetBatteryParser`、`WiFiNaming`
- 服务：`LaunchItemService`、`ProcessSampler`、`ProcessController`、`PerProcessNetworkService`、`ProxyService`、`ProxyRepository`、`ProxyChangeMonitor`、`WiFiService`、`NetworkInfoService`、`ConnectivityService`、`PublicIPService`、`SystemToolsService`、`BatteryReader`、`QuickActionService`、`PermissionService`
- `SettingsStore` / `AppSettings` / `AppTheme` / `TemperatureUnit`；`AuditLogger` / `AuditEntry` / `AuditResult` / `AuditRollbackState`；`DemoDataProvider`
- 测试替身（测试目标内）：`FakeCommandExecutor`、`FakeProxyExecutor`、`ThrowingExecutor`

---

## 11. 测试策略与结果

- 框架：XCTest（`swift test`）。测试目标 `MacToolboxCoreTests` 仅依赖 `MacToolboxCore`，不触发真实写操作或管理员授权。
- 分层：
  1. **纯逻辑单测**（大多数）：输入校验、Shell 引用与提权命令校验、plist 解析/生成、launchctl 输出解析与状态合并、ps/etime 解析与进程过滤排序、吞吐差分/回绕/重置/热插拔、nettop CSV 与速率、networksetup 解析、代理命令构造、代理配置校验与差异、DNS/route/ping/lsof/vm_stat/pmset 解析、设置持久化、审计日志持久化与脱敏、演示模式、命令超时/非零退出（`sleep` 超时 0.4 s）。
  2. **状态机替身测试**：`FakeProxyExecutor` 模拟 networksetup 读写；验证「应用成功 → 快照生成 → 回读通过」「用户取消 → 不写快照、状态不变」「回读不一致 → 自动回滚并抛 `verificationFailed(rolledBack: true)`」「回滚快照」「清空直连」「多服务合并单次授权」。
  3. **只读实机冒烟**（本机执行，不写系统）：`ProcessSampler` 返回真实进程且包含测试进程自身/关键进程护栏；`InterfaceCounterReader` 返回计数器；`ToolboxStore.testLiveReadOnlyRefreshOnThisMac` 验证进程、吞吐、Wi-Fi 当前状态、接口/路由/DNS、系统信息/磁盘/权限、启动项枚举、代理读取在本机全部可用。
- 结果（2026-12-19，macOS 26.5 / Swift 6.3.3 / arm64）：`swift build` 通过（core + app 目标）；`swift test` **56 个用例，0 失败**（约 2.5 s）。

```bash
swift build                      # 构建 MacToolboxCore 与 MacToolboxApp
swift test                       # 56 个 XCTest
swift build --target MacToolboxCore
scripts/build_app.sh             # 组装 build/MacToolbox.app（release + ad-hoc 签名）
```

- 未做自动化 E2E/真实写系统测试：L2 写操作会弹出系统管理员授权并改变本机网络配置，按业务架构不放入单元测试；由功能验证角色在独立验收阶段手动执行并记录（`docs/qa-report.md`）。
- 安全回归用例：AC-07 注入目标被 `isValidDiagnosticTarget` 拒绝；`ShellQuoting` 注入字符串被引用；`validatePrivileged` 拒绝非白名单工具/非法子命令/`kill -9 1`；`ProcessGuard` 拦截 `WindowServer`/`launchd`；未确认操作被 Store 拒绝。

---

## 12. 与 Gemini 评审要点的对应（详见 `docs/gemini-tech-review.md`）

| 评审要点 | 实现 |
|---|---|
| ① SMAppService 只管自身；第三方 LaunchAgent 仅当前用户可写，执行后 `launchctl` 对账；系统级/Apple 只读 | `LaunchItemService`（mainApp 注册/状态、用户级 bootstrap/bootout/enable/disable、`refreshLaunchItems` 回读）；`LaunchItem.canModify == scope.isUserWritable`；Store 对系统级返回只读失败并审计 `degraded` |
| ② 代理/DNS 解析结构化输出、写入需管理员授权、失败不乐观、回滚覆盖空值与关闭态 | `NetworksetupOutputParser`、`ProxyCommandBuilder`（显式 state off / bypass Empty）、`ProxyService.apply` 回读 + 自动回滚；测试替身覆盖取消/不一致/回滚 |
| ③ CoreWLAN 无定位时 nil → 权限/脱敏状态；扫描后台 + 手动触发 | `WiFiCurrentInfo.ssidRedacted` + `message`；`WiFiService.scan()` `Task.detached`；Store `scanWiFi()` 仅手动、`isScanningWiFi` 防重入 |
| ④ 系统吞吐 getifaddrs 始终可用；每进程 nettop 失败标 unavailable（不报 0） | `InterfaceCounterReader` + `ThroughputTracker`；`PerProcessNetworkState.unavailable(reason:)`；Store `processNetworkRates` 为空 |
| ⑤ 进程保护 kernel_task/launchd/WindowServer/root 他用户不可杀；PID+启动时间复合键 | `ProcessGuard`、`ProcessController.sendSignal` 重采样校验启动时间（±5 s）与 uid；他用户/root 走提权并明确授权 |

---

## 13. 已知限制与后续工作

1. **特权助手（`SMAppService.daemon` + XPC）未交付**：系统级 LaunchAgent/LaunchDaemon 的启停/删除、`/Library` plist 删除目前只读或走系统授权对话框；目标态需 Developer ID 签名、嵌入 daemon、Team ID/CDHash 校验与强类型白名单 XPC。`LaunchItemService.togglePrivilegedItem` 已预留但未暴露。
2. **代理显式 `$HOME` 单次 osascript 的多命令批处理**：`do shell script` 用 `; ` 连接；业务层通过输出扫描 + 回读校验兜底；未来 Helper 落地可改为 XPC 强类型调用。
3. **代理凭据（PX-05 Keychain）**：模型无密码字段；需后续用 `Security.framework` 增加 Keychain 读写与导出剔除。
4. **每进程网络吞吐**：依赖 `nettop` 两采样（约 1–2 s），无特权助手时可能受限/不可用；Store 明确标注不编造。CPU 能耗、GPU 等未纳入。
5. **进程运行架构**：`ps` 在当前 macOS 无 `arch` 关键字，未采集 arm64/x86_64 字段。
6. **APFS 快照与可清除空间**：可清除空间来自系统 `volumeAvailableCapacityForImportantUsageKey`；本地 Time Machine 快照占用未统计（标注说明，v1.1+ 只读快照计划中）。
7. **传感器与风扇（SN）**：本次核心层未实现 IOHID/SMC 传感器读取（业务架构列为 v1.0 P1、独立 Adapter 层）；私有 API 风险按评审保留。
8. **未提供 Actions/Shortcuts（QT-03）**、大文件扫描/清理建议（DK-02/03）与诊断报告导出（QT-02）；这些属于后续版本或前端/扩展任务，核心层已提供其所需只读数据（磁盘、进程、接口、DNS、代理、审计）。
9. **Intel / Universal Binary**：Package 未限制架构，`scripts/build_app.sh` 默认本机架构产物；通用二进制可后续以 `--arch arm64 --arch x86_64` 构建，`ProcessSampler` 的 `ps`/libproc 在 Intel 上同样适用（`sysctlbyname` 芯片名按实际值显示，不写死 Apple Silicon）。
10. **审计日志与历史趋势 SQLite**：审计为 JSONL（滚动 500 条）；7 天 SQLite 历史采样（PRD 6.6）未在本次核心层实现，当前吞吐历史仅内存 120 点，符合「运行时数据默认驻留内存」的 MVP 约束。

---

## 14. 追溯矩阵（PRD/业务架构 → 核心层）

| 业务能力 | 核心层承载 | 状态 |
|---|---|---|
| ST-01~04 启动项枚举/状态/用户级增删启停/BTM 状态 | `LaunchItemService`、`LaunchctlOutputParser`、`LaunchdPlistParser`、`ToolboxStore` | 已实现（系统级写为过渡态只读） |
| ST-05 签名核验/plist 预览/日志 | `LaunchItem` 结构化字段 + `verifySignature`；日志末尾与 Finder 定位由 UI 直接读取 | 部分（日志尾读未封装） |
| PR-01/03 进程列表、排序筛选、信号护栏 | `ProcessSampler`、`ProcessFilter`、`ProcessController`、`ProcessGuard` | 已实现 |
| PR-02 每进程网络吞吐 | `NettopParser`、`PerProcessNetworkService` | 已实现（不可用显式降级） |
| PR-04/05 详情/应用组 | 数据字段（父 PID、路径、启动时间）已具备；聚合由前端或后续服务实现 | 部分 |
| PX-01~04 代理读取/写入/方案/快照回滚/外部感知 | `ProxyService`、`ProxyCommandBuilder`、`ProxyRepository`、`ProxyChangeMonitor` | 已实现 |
| PX-05/06 凭据/端口预检 | 无密码字段；端口可达性预检未实现 | 后续 |
| WF-01/02 Wi-Fi 读取/扫描/切换/断开/电源 | `WiFiService` + `WiFiSnapshot` | 已实现（无定位降级） |
| WF-03/04 信道图/趋势 | 数据字段齐备（信道/频宽/频段/RSSI/Noise/SNR/速率）；渲染由前端 | 数据已提供 |
| NW-01~06 接口/吞吐/DNS/路由/连接/诊断 | `InterfaceInfoReader`、`ThroughputTracker`、`NetworkInfoService`、`ConnectivityService` | 已实现 |
| NW-07 公网 IP | `PublicIPService.query()`（仅手动） | 已实现（Traceroute 后续） |
| DK-01 磁盘容量 | `SystemToolsService.diskVolumes()` | 已实现 |
| DK-02/03 大文件扫描/清理建议 | 未实现 | 后续 |
| BT-01/02 电池 | `BatteryReader`、`PMSetBatteryParser` | 已实现（只读） |
| QT-01 白名单快捷动作（8 类子集） | `QuickActionService` + `QuickActionKind` | 已实现 12 项（含 DNS 缓存、重启 Finder/Dock/SystemUIServer、防休眠、隐藏文件、QuickLook、打开目录/hosts/网络设置、内存压力只读） |
| QT-02 诊断报告导出 | 数据字段齐备；报告组装由后续任务实现 | 部分 |
| GL-04 权限中心与审计 | `PermissionService`、`PermissionSnapshot`、`AuditLogger` | 已实现（审计/导出/清除） |
| SN-01/02 传感器 | 未实现 | 后续（独立 Adapter） |

---

## 15. 变更记录

| 日期 | 版本 | 变更 |
|---|---|---|
| 2026-12-19 | v1.0 | 首版：架构分层、并发模型、权限边界、命令安全、代理回滚状态机、各域实现、公开 API、测试（56 用例 0 失败）、限制与追溯 |
