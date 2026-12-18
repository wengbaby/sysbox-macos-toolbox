# SysBox（macOS 系统工具箱）功能验证与验收报告

| 项目 | 内容 |
|---|---|
| 版本 | 0.5.0（Build 1，`CFBundleShortVersionString` / `CFBundleVersion`） |
| 被验对象 | `build/MacToolbox.app`（ad-hoc 签名，`com.sysbox.mactoolbox`） |
| 验证角色 | 功能验证师（Workbuddy QA Engineer / Edward） |
| 验证时间 | 2026-12-19 02:50–03:30（UTC+8） |
| 宿主环境 | Mac14,6 / Apple M2 Max / 12 核 / 96 GB / macOS 26.5.2 (25F84) / arm64 |
| 工具链 | Swift 6.3.3 (swiftlang-6.3.3.1.3)，xcodebuild SDK macOS 26.5 |
| 依据文档 | `docs/2026-12-19-macos-toolbox-prd.md`、`docs/architecture-business.md`、`docs/architecture-technical.md`、`docs/design-system.md`、`docs/motion-spec.md` |
| 结论 | **验收不通过（Release Gate 阻塞）**：1 项阻塞级性能缺陷 + 1 项 P0 功能缺口 + 1 项 P1「未实现但文案声称已实现」 |

---

## 0. 结论摘要

### 0.1 通过率

| 维度 | 总数 | 通过 | 部分通过 | 未通过/未实现 |
|---|---:|---:|---:|---:|
| P0 功能项（PRD §5） | 22 | 16（72.7%） | 6（27.3%） | 0 |
| P1 功能项（PRD §5） | 17 | 8（47.1%） | 5（29.4%） | 4（23.5%） |
| 可验证验收标准 AC-01–AC-12（PRD §7） | 12 | 3 | 7 | 2（AC-10 不通过、AC-05 因能力缺失不适用） |
| 构建/测试门禁 | 4 | 4（100%） | — | 0 |

### 0.2 阻塞缺陷（必须修复后方可交付）

| ID | 严重级 | 摘要 | 证据 |
|---|---|---|---|
| **D-01** | **Blocker** | 前台监测场景 CPU 持续 **29–44%**（PRD 目标 ≤2.5%）、Physical Footprint 增长至 **328 MB**（目标 ≤180 MB），且**未实现** PRD §6.2 要求的「窗口遮挡/最小化/屏幕熄灭自动降频」 | `docs/qa/data/foreground-cpu.txt`、`docs/qa/profiles/sample-foreground-sampling.txt`、`docs/qa/profiles/sample-app-idle.txt` |
| **D-02** | **High（P0 缺口）** | PR-01 要求展示并排序「运行架构 arm64 / x86_64 Rosetta 2」，并支持 CPU 百分比口径切换；实现中**无架构字段/列/排序**，进程页也无口径切换 | `Sources/MacToolboxCore/Models/ProcessModels.swift:63-68`、`docs/qa/shots/live-03-进程.png` |
| **D-03** | **High（P1 + 文案误导）** | PX-05 代理凭据 Keychain 管理**未实现**（全仓无 `SecItem`/`kSecClass`），但代理页文案声称「代理凭据由系统钥匙串管理…不落盘明文密码」 | `docs/qa/shots/shell-proxy.png`、`Sources/MacToolboxCore/Models/ProxyModels.swift:206-220` |

> 其余缺陷见 §8（共 13 项，含 4 项低危、2 项信息级）。

### 0.3 已确认可交付的部分

- **构建与测试门禁全绿**：`swift build` 0 错误；`swift test` **56/56 通过**；`scripts/build_app.sh` 退出 0，产出可用 `.app`（Asset Catalog、`PrivacyInfo.xcprivacy`、`codesign --verify` 通过）。
- **真实启动可用**：冷启动首帧 **0.36–0.43 s**（目标 ≤1.2 s）；进程存活、主窗口 1180×760 存在、窗口尺寸可记忆。
- **八个模块全部可进入**（真实 AX 点击 + 截图双证）：总览 / 进程 / 启动项 / 代理 / Wi-Fi / 网络 / 系统工具 / 权限与审计。
- **真实数据全部落地**：1010–1027 进程、947 启动项（与 `ls` 逐目录精确一致）、30 接口 / 138–141 路由 / 10 个 DNS Resolver、8 个网络服务代理状态、真实 Wi-Fi 指标（定位未授权时 SSID 脱敏但保留 RSSI/信道/速率）。
- **安全基线扎实**：8/8 注入样本被拒且 `/tmp/sysbox_pwn` 未创建；绝对路径工具白名单 + `launchctl`/`kill` 子命令与信号白名单 + POSIX 单引号 + AppleScript 转义；正常路径不经 shell；默认 0 主动外发。

---

## 1. 采集环境与证据方法（重要前提）

本次 QA 会话经历两个阶段，**两类证据必须分开看**：

| 阶段 | 时间 | 会话状态 | 可用证据 |
|---|---|---|---|
| 阶段 A | 02:50–03:17 | **macOS 锁屏**（`CGSessionCopyCurrentDictionary().CGSSessionScreenIsLocked = 1`） | 系统级截图不可用；改用离屏渲染 + AX/命令行取证 |
| 阶段 B | 03:17–03:30 | 会话解锁（`CGSSessionScreenIsLocked = nil`） | **真实窗口截图**（`screencapture -l`）+ **真实 AX 点击走查** + 前台资源实测 |

阶段 A 的三种系统截图路径均失败/无效，如实留痕（`docs/qa/data/capture-limitation.txt`）：

```
screencapture -x             → 退出码 0，但图像全黑（锁屏下无有效帧）
screencapture -l 890 -o -x   → "could not create image from window"（退出码 1）
CGWindowListCreateImage      → macOS 26 SDK 编译期不可用（macOS 15 起 obsoleted，提示改用 ScreenCaptureKit）
```

因此阶段 A 采用**离屏渲染**作为替代可视化证据：用产品真实视图代码（`SidebarView` / 各页面视图 / `SBToastHost` / `CommandPaletteOverlay` / `SBConfirmSheet`）经 `NSHostingView` + `bitmapImageRepForCachingDisplay` 渲染成 PNG；因 `NavigationSplitView` 的侧栏列在离屏窗口中不参与布局（侧栏区为空白），改为「侧栏 + 内容区分别渲染后水平拼接」的整窗 composite 图，文件名以 `shell-` 前缀区分，并在报告与本报告中明确标注。

阶段 B 的 `live-*.png` 是**真实运行窗口的系统级截图**，与 `shell-*.png`（离屏 composite）互为补充：前者证明"真实运行态"，后者证明"其余页面与浮层的渲染内容"。

复跑方法见 §11。

---

## 2. 构建与测试（门禁 1）

| # | 命令 | 结果 | 证据 |
|---|---|---|---|
| 1 | `swift build` | **退出 0**；1 条警告（`Sources/MacToolboxApp/README.md` 未被声明为资源，见 D-08） | `docs/qa/build.log` |
| 2 | `swift test` | **退出 0；Executed 56 tests, with 0 failures (0 unexpected) in 2.422 s**；另有 swift-testing 0 用例空跑 | `docs/qa/test.log` |
| 3 | `bash scripts/build_app.sh` | **退出 0**：release 构建 → 组装 `build/MacToolbox.app` → Asset Catalog 编译成功 → 生成 `PrivacyInfo.xcprivacy` → ad-hoc 签名 + `codesign --verify` 通过 | `docs/qa/build_app.log` |
| 4 | 产物结构 | `Contents/MacOS/MacToolboxApp`、`Resources/AppIcon.icns`、`Resources/Assets.car`、`Resources/PrivacyInfo.xcprivacy`、`_CodeSignature/CodeResources`；`Identifier=com.sysbox.mactoolbox`，`Format=app bundle with Mach-O thin (arm64)` | 见 §11 命令 |

测试覆盖抽查（`docs/qa/test.log`）：注入拒绝（`testDiagnosticTargetRejectsInjection`、`testShellQuotingBlocksInjection`）、提权命令校验（`testPrivilegedCommandValidation`）、PAC/端口/主机名校验、进程与吞吐解析、设置与审计持久化、`testLiveReadOnlyRefreshOnThisMac`（实机只读刷新）。

> 备注：`testLiveReadOnlyRefreshOnThisMac` 等用例直接读取真实系统状态，属于"实机集成测试"，本次全部通过。

---

## 3. 真实启动与进程/窗口存活（门禁 2）

```
$ open build/MacToolbox.app
$ pgrep -fl MacToolboxApp
82441 /…/build/MacToolbox.app/Contents/MacOS/MacToolboxApp

CGWindowListCopyWindowInfo →
wid=1082  owner=SysBox  layer=0  bounds=699,595 1180x760  name=SysBox  onscreen=1
```

- 进程存活 ✔；主窗口存在且 `onscreen=1`、尺寸 1180×760（与 `.defaultSize(width: 1180, height: 760)` 一致）。
- 窗口尺寸记忆 ✔：`defaults read com.sysbox.mactoolbox` 中 `"NSWindow Frame main-AppWindow-1" = "598 659 1180 760 …"`、`"NSSplitView Subview Frames …"` 记录侧栏 240 pt。
- 冷启动（3 次，`/tmp/coldstart` 以 20 ms 轮询首帧窗口）：

```
run 1: open 返回 0.070 s；首帧窗口出现 0.428 s
run 2: open 返回 0.072 s；首帧窗口出现 0.361 s
run 3: open 返回 0.072 s；首帧窗口出现 0.360 s
```

→ **中位数 0.36 s，满足 PRD ≤1.2 s**（`docs/qa/data/coldstart.txt`）。注意该口径为"首帧窗口出现"，数据填充完成另计（`refreshAll()` 实测 1.9–2.3 s，见 §5.1）。

---

## 4. UI 走查：八个模块 + 浮层（真实运行态）

### 4.1 真实 AX 导航（阶段 B）

以 `AXUIElementPerformAction(kAXPressAction)` 依次点击侧栏按钮，每次点击后 1.3 s 截图并 dump 无障碍树。九个文件（含初始态）验证结果：

| # | 模块 | AX 选中态 | 页面内容首行（AX 树实证） | 真实截图 |
|---|---|---|---|---|
| 1 | 总览 | `desc="总览" value="已选中"` | CPU 48.0%，12 核，单核基准合计 575.6% | `docs/qa/shots/live-01-overview.png` |
| 2 | 进程 | `desc="进程" value="已选中"` | 1,010 个进程 · 已显示 1,010 · 采样 2.0 s | `docs/qa/shots/live-03-进程.png` |
| 3 | 启动项 | `desc="启动项" value="已选中"` | 947 项 · 失效 14 · 系统锁定 887 | `docs/qa/shots/live-04-启动项.png` |
| 4 | 代理 | `desc="代理" value="已选中"` | 当前生效 / 命名方案 | `docs/qa/shots/live-05-代理.png` |
| 5 | Wi-Fi | `desc="Wi-Fi" value="已选中"` | SSID 已隐藏 · en0 · 5 GHz · 信道 157 | `docs/qa/shots/live-06-Wi-Fi.png` |
| 6 | 网络 | `desc="网络" value="已选中"` | 网络 · en0 / 30 个接口 · 141 条路由 | `docs/qa/shots/live-07-网络.png` |
| 7 | 系统工具 | `desc="系统工具" value="已选中"` | 系统工具 · 快捷工具 / 12 个白名单动作 | `docs/qa/shots/live-08-系统工具.png` |
| 8 | 权限与审计 | `desc="权限与审计" value="已选中"` | 权限中心 / 本地审计日志 | `docs/qa/shots/live-09-权限与审计.png` |

→ **八个模块 100% 可进入**，且切换后 AX 选中态与页面内容同步更新（非截图复用）。

### 4.2 其余界面的可视化证据（阶段 A 离屏 composite）

| 界面 | 证据 | 关键观察 |
|---|---|---|
| 整窗外壳（含侧栏） | `docs/qa/shots/shell-overview.png`、`shell-sidebar-light.png` | Pulse Mark 品牌头 + v0.5.0 + 三组模块（监测/网络/系统）+ 琥珀 Signal Rail 选中态 + 启动项徽章 14 + 采样胶囊 + 设置 ⌘, |
| 八个模块整窗 | `shell-processes/-launch/-proxy/-wifi/-network/-tools/-access.png` | 与真实截图内容一致（同一源码渲染） |
| 深色模式 | `shell-overview-dark.png`、`shell-processes-dark.png`、`shell-sidebar-dark.png` | 阳极氧化石墨底 + 暖白字 + 磷光青轨迹线；无纯黑/纯白、无紫色渐变、无玻璃拟态 |
| Toast 三级堆叠 | `docs/qa/shots/shell-overlay-toast.png`、`overlay-toast-stack.png` | 成功/警告常驻错误三态堆叠，带进度与关闭按钮，未遮挡关键操作 |
| 命令面板 ⌘K | `docs/qa/shots/overlay-command-palette.png` | 毛玻璃浮层 + 搜索框 + 分组结果 |
| 提权预确认 | `docs/qa/shots/sheet-confirm-admin.png` | 四要素齐备：待执行动作 / 受影响对象 / 可逆性 / 权限等级 + 「需要管理员权限」徽章 + 不保存密码说明 + 二次勾选（未勾选时主按钮禁用，行为正确） |
| 设置场景 | `docs/qa/shots/page-settings.png` | 外观/采样/菜单栏/温度单位/演示模式/审计/历史保留/内部接口开关 |
| 菜单栏面板 | `docs/qa/shots/panel-menubar.png` | 四格迷你读数（CPU/内存/网速/电池）+ 快捷动作 + 方案切换 + 打开主窗口 |

---

## 5. 核心功能真实数据核对（门禁 4 / AC-03·04·06·07·08·09）

全部数据来自 **公开 API 直接调用**（`ToolboxStore.shared` → 与 App 同一代码路径），脚本 `docs/qa/harness/probe/main.swift`，输出 `docs/qa/data/core-probe.md`。

### 5.1 全量刷新

`refreshAll() + refreshQuickActionStates()` = **1.89–2.28 s**；`errorMessage=nil`；`isDemoMode=false`。

### 5.2 进程（PR-01 / PR-02）

| 指标 | 实测 |
|---|---|
| 进程总数 | **1010–1027** |
| CPU 为有限数值 | 1012/1012 |
| RSS > 0 | 1011/1012（唯一 0 为内核线程） |
| Physical Footprint / 线程数 | 684/1012 有值（其余为系统/内核进程，`proc_pid_rusage` 无权限或不存在） |
| 受保护进程 | 4 个：`launchd(1)`、`WindowServer(403)`、`loginwindow(406)`、采样进程自身（护栏生效） |
| 每进程网速 | `available`，14 行（nettop 双采样）；未采样时显式 `unavailable(reason:)` |

样例（CPU 排序 Top5）：`WindowServer 57.6%`、`Chrome Helper 40.6%`、`v2rayN 38.9%`、`XprotectService 38.1%`、`python 36.4%`。

> AC-03「内存读数与活动监视器偏差 ±5%」：本环境无法打开活动监视器（锁屏阶段），改用等价口径交叉核对 —— 见 §5.9。

### 5.3 网络吞吐（NW-02）

```
采样 1：rx=979.8 KB/s tx=85.9 KB/s 接口=7 累计 rx=2.0 MB tx=181.0 KB
采样 2（+1.5 s）：rx=884.0 KB/s tx=51.9 KB/s 接口=7 累计 rx=3.4 MB tx=264.0 KB
计数变化：是； 负值：rx<0=false，tx<0=false； 历史点数：3（上限 120）
```

→ 计数器在动、无负值尖峰；32 位回绕/重置/热插拔逻辑另有单元测试覆盖。

### 5.4 系统代理（PX-01）

`proxyLoaded=true`、`lastProxyError=nil`、网络服务 8 个；全部服务 HTTP/HTTPS/SOCKS 均 `127.0.0.1:10808`，例外列表 4 条。与系统命令对照：

| 来源 | 结果 |
|---|---|
| App（`scutil` 结构化解析） | HTTP/HTTPS/SOCKS `127.0.0.1:10808`，例外 4 条 |
| `scutil --proxy` | `HTTPEnable:1 HTTPProxy:127.0.0.1 HTTPPort:10808`，SOCKS/HTTPS 同；`ExceptionsList` 4 条 |
| `networksetup -getwebproxy "Wi-Fi"` | `Enabled: Yes / Server: 127.0.0.1 / Port: 10808` |

→ **读取口径一致**（`docs/qa/data/system-crosscheck-proxy.txt`）。

### 5.5 Wi-Fi（WF-01）

| 项 | App | `system_profiler SPAirPortDataType` |
|---|---|---|
| 接口 / 电源 / 关联 | en0 / true / true | en0 `Status: Connected` |
| 信道 / 频段 / 频宽 | 157 / 5 GHz / 80 MHz | `Channel: 157 (5GHz, 80MHz)` |
| RSSI / Noise / SNR | −74 dBm / −96 dBm / 22 | `Signal / Noise: -72 dBm / -96 dBm`（采样时刻不同，同量级） |
| 安全 / PHY / TxRate | WPA2 Personal / 802.11ac / 520 Mbps | `WPA2 Personal` / `802.11ac` / `585` |
| SSID / BSSID | `nil`（`ssidRedacted=true`）+ 可读降级文案 | `<redacted>` |

→ **定位未授权时的降级完全符合 R-03 与 WF-01**：不崩溃、不误报"未连接"、保留 RSSI/Noise/信道/速率，并给出设置深链。全仓 `grep airport` = 0，未依赖已弃用私有 CLI。

### 5.6 网络接口 / 路由 / DNS（NW-01·03·04）

| 项 | App | 系统命令 |
|---|---|---|
| 接口数 | 30（默认折叠 22，显示全部 30） | `ifconfig -l` 同量级 |
| en0 IPv4 | 192.168.50.66/255.255.255.0 | `inet 192.168.50.66 netmask 0xffffff00` |
| en0 MAC | 1a:73:ae:ba:f8:1b | `ether 1a:73:ae:ba:f8:1b` |
| 默认路由 | 192.168.50.1 via en0 | `default 192.168.50.1 UGScg en0` |
| 路由条目 / VPN 隧道 | 138–141 / 39 | `netstat -rn` 含 `utun*` 同量级 |
| DNS Resolver | 10 个，`#1 nameserver 223.5.5.5` | `scutil --dns` 一致 |
| 按服务 DNS | Wi-Fi → 223.5.5.5 | `networksetup -getdnsservers "Wi-Fi"` 同 |

### 5.7 磁盘 / 电池（DK-01 / BT-01）

| 项 | App | 系统命令 |
|---|---|---|
| 卷 | Macintosh HD 总 1858.19 GB / 已用 1728.82 GB / 可用 129.38 GB / 含可清除 134.40 GB | `df -H /` → 1995G 总量、139G 可用（1995 GB ≈ 1858 GiB、139 GB ≈ 129.4 GiB，单位一致） |
| 电池电量/电源 | 80% / AC Power / 充电中=false | `pmset -g batt`：`80%; AC attached; not charging` ✔ |
| 循环次数 | 97 | `Cycle Count: 97` ✔ |
| 健康度 / 状态 | **77% / 建议维修（健康度低于 80%）** | **`Maximum Capacity: 81%`，`Condition: Normal`** ❌ 见 D-04 |

### 5.8 启动项（ST-01~04）

| 来源 | App 条数 | `ls <dir>/*.plist` |
|---|---:|---:|
| 用户 LaunchAgents | 40 | 40 ✔ |
| 全局 LaunchAgents | 7 | 7 ✔ |
| 全局 LaunchDaemons | 13 | 13 ✔ |
| 系统 LaunchAgents（只读） | 465 | 465 ✔ |
| 系统 LaunchDaemons（只读） | 422 | 422 ✔ |
| **合计** | **947** | **947 ✔（精确一致）** |

状态：运行中 460 / 已加载未运行 425 / 已禁用 34 / **孤儿 14** / 系统锁定（不可编辑）887。逐条状态抽样（`launchctl print`）3/3 一致：

- `ai.hermes.dashboard` → App「运行中 PID 898」＝ 系统 `state = running, pid = 898` ✔
- `com.citrolabs.EgoUpdater.wake` → App「已加载未运行」＝ 系统 `state = not running` ✔
- `com.DigiDNA.iMazing2Mac.Mini` → App「已禁用」＝ `print-disabled` 中 `disabled` ✔

登录项（SMAppService）：`notFound`，界面显示「未找到应用注册信息」并提供「登记登录项 / 登录项设置」深链 —— **符合 ST-04 边界条件**。

### 5.9 CPU 口径交叉核对（回答领队问题 3）

App 总览卡显示 `48.0 %` + footer `12 核 · 单核基准合计 575.6%`，`help` 与 `accessibilityValue` 均写明「整机归一化（单核基准 ÷ 逻辑核心数）」。同刻系统侧：

```
$ ps -Ao %cpu= | awk '{s+=$1} END {printf "单核基准合计 = %.1f%% ；÷12 核 = %.1f%%\n", s, s/12}'
单核基准合计 = 411.0% ；÷12 核 = 34.2%
$ top -l 1 | grep "CPU usage"
CPU usage: 23.54% user, 18.37% sys, 58.7% idle      # 整机 busy ≈ 41.9%
```

→ **35.3% / 48.0% 是"整机归一化"口径，与 `ps` 单核合计 ÷ 12 的计算一致（34.2% vs 35.3%，间隔数十秒）**，footer 同时给出单核合计值。**判定：合理、非缺陷**；PRD 允许两种口径并存，两种都在界面上有明确标注（`accessibilityValue` 亦然）。

---

## 6. 动效与视觉（门禁 5）

### 6.1 动效代码证据（`docs/qa/data/code-evidence.txt`）

| 类别 | 位置 | 实测/代码证据 |
|---|---|---|
| 令牌化时长/曲线 | `DesignSystem/SBMotion.swift:8-40` | `micro .08 / fast .14 / standard .20 / moderate .28 / slow .36 / deliberate .48 / chart .60`；`standard = timingCurve(0.20,0,0,1, .20)`；弹簧 `press(0.24,0.72) / snappy(0.28,0.74)` |
| 页面切换 | `Shell/RootView.swift:88` | `reduceMotion ? SBMotion.reduceFade : SBMotion.page` + 页面 `offset(y:6)` 入场、`visited` 保活 |
| Signal Rail | `Shell/SidebarView.swift:142` | `matchedGeometry` + `.animation(SBMotion.snappy, value: app.selection)`；截图 `shell-sidebar-light.png` 显示琥珀竖条 |
| 按钮 press | `Components/SBButton.swift:59-65` | `pressScale 0.97 / iconOnly 0.94`，`spring(response:0.24, damping:0.72)` |
| 卡片 hover | `Components/SBCard.swift:128` | `hovering ? SBMotion.hover : SBMotion.hoverOut`（抬升 + `accent.glow`） |
| 数值滚动 | `Components/SBNumericText.swift:23` | `.contentTransition(.numericText())` + `SBMotion.numeric`，`reduceMotion` 时禁用 |
| Toast | `Components/SBToast.swift:183` | `SBMotion.toastStack` 堆叠动画；`TimelineView(.periodic 0.1)` 进度条；3 级堆叠见 `shell-overlay-toast.png` |
| 循环动效收敛 | `Shell/SidebarView.swift:92` | 仅呼吸点 1 处 `PhaseAnimator`，且 `breathes && !reduceMotion && windowActive` 三重门控 |
| 降级 | `SBFeedback.swift:195`、`SBButton/SBCard/SBControls` | hover/press/骨架微光均 `reduceMotion ? nil : …`；骨架 `if !reduceMotion` |
| 图表描边/补间 | `Components/Charts/SBCharts.swift:60,243,366-371,434,539` | `chartDraw` 描边 + `chartLive` 实时补间 |

> 说明：`accessibilityReduceMotion / reduceTransparency / colorSchemeContrast` 是**只读** EnvironmentKey，离屏渲染无法强制覆盖，故这三条降级路径**未做运行时截图验证**，以源码走查为证（如实标注）。

### 6.2 对比度实测（回答领队问题 3：主按钮白字？）

对 `docs/qa/shots/page-tools.png` 的「执行」主按钮做像素级采样与 4× 放大目视：

```
[primary-button] region (576,274)-(648,308)
  主导色: #E98B46×1282   （琥珀底）
  最暗:   #211506        （墨色字）
  主导色 vs 最暗对比度: 7.00:1
```

放大图 `/tmp/crops/btn4x.png` 目视确认：**橙底 + 深墨字**（非白字）。

→ **判定：通过，非缺陷**。设计系统要求 `accent.fill #F2711C` + `text.onAccent #1A1208` = 6.31:1，实现正确；实测 7.00:1 更高（含抗锯齿边缘采样差异）。截图缩略时小字号墨字在白底背景下远看发亮，是本报告上一轮误判的成因。
> 关于填充色偏移（`#F2711C` → 实测 `#E98B46`）：为 `cacheDisplay` 的色彩空间（Display P3 → sRGB）转换所致，**非产品缺陷**（真实截图 `live-08-系统工具.png` 与设计令牌一致）。

### 6.3 Wi-Fi 页右下角橙色矩形（回答领队问题 1）

**结论：是真实的图表绘制缺陷，但不是"渐变背景越界"，而是信道拥塞图的 AP 频宽包络越界。**

- 现象：`page-wifi.png` 右下角出现约 302×52 px 的实心橙块，实测主导色 `#EBA06A`，右边缘被卡片边界截断。
- 定位：`Sources/MacToolboxApp/Components/Charts/SBCharts.swift:493-513`（`SBChannelChart` 的 AP 柱）。当前 AP 信道 157、频宽 80 MHz，在 5 GHz 带宽 200 的映射下，`barWidth = 80/200 × plot.width ≈ 302 px`、`centerX = xPos(157) ≈ 78%`，**右侧越过 plot 右边界后没有被 `clipShape` 裁剪**，直接叠加到卡片内边距/边框上。
- 复现：Wi-Fi 页 → 信道拥塞分布 → 5 GHz（当前连接 AP 频宽 80 MHz 时必现）；页面高度不足时只露出底部一段，看起来像"橙色色块"。
- 佐证：`docs/qa/shots/page-wifi-tall.png`（940×1400 完整高度）可见橙色包络从 −71 dBm 落到 −90 dBm 底部、右缘明显越界；同图可见坐标轴 "dBm" 与 "-30" 刻度**文字重叠**（`dB@30`）。
- 严重级：**Medium**（WF-03 为 P1；图形错误不影响数据真值，但影响可读性与视觉品质）。

### 6.4 其它视觉问题

- 网络页分段控件首项被压缩为「…」：`docs/qa/shots/live-07-网络.png` / `shell-network.png`（940 pt 宽度下 6 个 tab 放不下）—— 低危 D-06。
- 进程页「用户」列截断为 `_windowserv…`（无 tooltip）—— 低危 D-07。

---

## 7. 安全性检查（门禁 6）

脚本：`docs/qa/harness/security/main.swift` → `docs/qa/data/security-probe.md`。

### 7.1 注入拒绝（AC-07）

| 输入 | 结果 |
|---|---|
| `127.0.0.1; touch /tmp/sysbox_pwn` | 拒绝 |
| `127.0.0.1 && touch /tmp/sysbox_pwn` | 拒绝 |
| ``example.com`touch /tmp/sysbox_pwn` `` | 拒绝 |
| `$(touch /tmp/sysbox_pwn)` | 拒绝 |
| `example.com \| tee /tmp/sysbox_pwn` | 拒绝 |
| `example.com\n touch /tmp/sysbox_pwn` | 拒绝 |
| `-oProxyCommand=touch /tmp/sysbox_pwn` | 拒绝 |
| `example.com' ; touch /tmp/sysbox_pwn ; '` | 拒绝 |

再经真实服务调用（`store.ping`）4 次，全部返回「目标不合法」；**`/tmp/sysbox_pwn` 未被创建**。

### 7.2 代理/端口校验

`host`：`127.0.0.1; rm -rf /tmp/x` / `evil host` / `a'b` 全部 false，`127.0.0.1` true。PAC：`http/https/file` 通过，`javascript:` 与含引号 URL 拒绝。端口：0 ✗、1 ✓、65535 ✓、65536 ✗、−1 ✗。

### 7.3 提权白名单与引用（无 shell 拼接）

| 命令 | 结果 |
|---|---|
| `networksetup -setwebproxystate Wi-Fi on` | 允许 |
| `launchctl bootstrap gui/501 /…/a.plist` | 允许 |
| `launchctl rm -rf /` | **拒绝**（子命令不在白名单） |
| `kill -9 1` | **拒绝**（PID 1 禁止） |
| `kill -KILL 0` | **拒绝** |
| `kill -TERM 999999` | 允许（合法 PID） |
| `pmset sleepnow` | 允许 |
| `defaults write …` / `netstat -rn` | **拒绝**（不在 `privilegedAllowed`） |
| `killall Finder` | 允许（业务侧固定名） |

引用：`a'b` → `'a'\''b'`，`a; rm -rf /` → `'a; rm -rf /'`，`$(id)` → `'$(id)'`；AppleScript 转义 `"` → `\"`、`\` → `\\`。正常路径 `Process(arguments:)` 参数数组 + 精简环境（`PATH` 固定、不继承调用方环境）+ 超时 + 输出上限（`Core/SystemCommand.swift:174-340`）。

### 7.4 提权前预确认（PRD 6.3 §2）

`docs/qa/shots/sheet-confirm-admin.png`：动作 / 受影响对象 / 可逆性 / 权限等级四要素齐备 + 「需要管理员权限」+「不保存密码」+ 二次勾选；**未勾选时主按钮禁用**（截图即禁用态）。启动期不请求密码（本次 4 次冷启动均无授权弹窗；`permissions.adminHelperStatus = 未安装（过渡态：使用系统授权对话框）`）。

### 7.5 默认外发面（AC-11 部分）

`grep URLSession` 仅命中 `NetworkInfoService.swift:227,290`（公网 IP 查询 / HTTPS 延迟探测），均由用户显式点击触发；`store.publicIP` 初始 `.idle`，启动与全模块浏览期间**未触发**。

---

## 8. 缺陷清单

> 严重级定义：Blocker=阻断交付；High=P0 缺失或数据/安全错误；Medium=P1 缺失或明显体验缺陷；Low=轻微；Info=观察项。

| ID | 严重级 | 模块 | 问题 | 复现步骤 | 证据 | 修复建议 |
|---|---|---|---|---|---|---|
| **D-01** | **Blocker** | 性能（6.2 / AC-10） | 前台监测 CPU **29–44%** 持续（目标 ≤2.5%）；Footprint 177 MB → **328 MB**（目标 ≤180 MB）；无遮挡/最小化降频 | 1) `open build/MacToolbox.app`；2) 主窗口前台停在总览，侧栏采样为「采样中·2s」；3) `top -l 13 -s 2 -pid <pid>` | `docs/qa/data/foreground-cpu.txt`（29.0/40.7/41.4/35.1/40.3/43.7/42.7/43.7/19.5/42.5/43.5/43.9，平均 ≈39%）；`/usr/bin/footprint` → `328 MB`；`sample` 全景见 `docs/qa/profiles/sample-foreground-sampling.txt`、`sample-app-idle.txt`（主线程 1800/1800 样本落在 `LayoutEngineBox.sizeThatFits` / `StackLayout.placeChildren`） | ① 按 PRD 6.2 增加 `NSApplication.occlusionState` / `scenePhase` / 屏幕熄灭 / 低电量驱动的采样退避（5–30 s 或暂停）；② 排查每 2 s 全量重发 1010 条 `processes` 引发的整树重新布局，改为差异发布或对进程表用 `NSTableView` 虚拟化；③ 复查 SwiftUI 布局失效源（本次 `sample` 未见业务函数，热点全在 SwiftUICore layout）；④ 加 Xcode Instruments 基线用例 |
| **D-02** | **High** | 进程（PR-01，P0） | 缺少「运行架构 arm64 / x86_64(Rosetta 2)」字段、列与排序；缺 CPU 百分比口径切换 | 进程页 → 观察表头（名称/PID/CPU%/内存/网络/用户），排序菜单仅 5 项 | `Sources/MacToolboxCore/Models/ProcessModels.swift:63-68`（`ProcessSortKey` 仅 5 值，`ProcessSample` 无 arch 字段）；`docs/qa/shots/live-03-进程.png`、`page-processes.png` | 采样时读取 `proc_pidinfo` 的 `proc_archinfo` 或 `sysctl KERN_PROC_*` 的 `p_flag` 位判断翻译进程；增加架构筛选 Chip；在进程工具栏添加「单核基准 / 整机归一化」分段控件 |
| **D-03** | **High** | 代理（PX-05，P1） | 代理凭据 Keychain 管理未实现，但界面文案声称"由系统钥匙串管理、不落盘明文密码" | 代理页 → 读底部说明文案；全仓检索 `SecItem`/`kSecClass` 为 0 命中 | `docs/qa/shots/shell-proxy.png`（文案）；`Sources/MacToolboxCore/Models/ProxyModels.swift:206-220`（`ProxyProfile` 无凭据字段）；`grep -rn "SecItem\|kSecClass\|Keychain" Sources/` 仅 1 条注释 | 二选一：① 实现 `Security.framework` 凭据读写并在方案编辑器中提供用户名/密码输入（导出剔除、UI 明示）；② 在 PX-05 落地前把文案改为「当前版本不支持代理认证凭据，需在系统设置中配置」，避免误导 |
| **D-04** | Medium | 电池（BT-01，P0） | 健康度与状态判定与系统不一致：App `77% / 建议维修`，系统 `Maximum Capacity 81% / Condition: Normal` | 系统工具 → 电池；对照 `system_profiler SPPowerDataType` | `docs/qa/data/core-probe.md` §7；`docs/qa/data/system-crosscheck-net.txt` | 健康度优先采用 `AppleSmartBattery` 的 `MaxCapacity/DesignCapacity` 并说明口径；「建议维修」应直接映射系统 `Condition`，不要在 App 侧用 80% 阈值自造结论 |
| **D-05** | Medium | Wi-Fi（WF-03，P1） | 信道拥塞图 AP 频宽包络越界到卡片外/边框上；`dBm` 与 `-30` 轴标签重叠 | Wi-Fi 页 → 信道拥塞分布 → 5 GHz（当前 AP 80 MHz） | `docs/qa/shots/page-wifi.png`（右下橙块）、`page-wifi-tall.png`（完整越界 + 标签重叠） | 对 plot 区域加 `.clipped()`/`clipShape(Rectangle())`；封顶 `min(centerX + barWidth/2, plot.maxX)` 或按频宽裁切；轴标签避开 `dBm` 位置 |
| D-06 | Low | 网络（GL/UI） | 网络页分段控件首项被压缩成「…」 | 网络页 → 顶部 6 tab 分段控件 | `docs/qa/shots/live-07-网络.png`、`shell-network.png` | 减小 tab 内边距或改用图标+短标题；低于阈值时折叠为菜单 |
| D-07 | Low | 进程（PR-01） | 「用户」列截断且无 tooltip | 进程页 → 观察 `_windowserver` 等长用户名 | `docs/qa/shots/live-03-进程.png` | 加 `.help()` 或列宽自适应/可拖拽 |
| D-08 | Low | 构建 | `Sources/MacToolboxApp/README.md` 未声明为资源，`swift build` 每次告警 | `swift build` | `docs/qa/build.log` | 在 `Package.swift` 该 target 加 `exclude: ["README.md"]` 或移到 `docs/` |
| D-09 | Low | 进程（PR-02） | 进入进程页首屏「网络」列全为「–」，需手动点击才采样 | 进入进程页（不点击） | `docs/qa/shots/live-03-进程.png` 页脚"每进程网速不可用：尚未采样" | 首次进入时自动触发一次 nettop 双采样（带 loading 态），或把提示做成可点击按钮 |
| D-10 | Medium | P1 功能缺口 | 未实现：`PR-05` 应用组聚合、`QT-02` 诊断报告导出、`SN-01` 传感器读数（仅诚实空状态）；部分实现：`DK-02`（仅 ~/Downloads ≥50 MB，无指定目录/树图）、`DK-03`（仅只读提示 + Finder 跳转，未做废纸篓清理/撤销）、`BT-02`（无 2h 趋势） | 逐项对照 PRD §5 | `docs/qa/data/code-evidence2.txt`、`code-evidence3.txt`；`ToolsView.swift:411-434,504-507,666,684-698` | 排期补齐；已实现部分在 UI 明确"当前版本范围"（多数已有文案，SN/DK 做得好，QT-02 建议显式说明未提供） |
| D-11 | Info | 审计（GL-04） | 审计日志无法区分发起进程；本次观察到一条真实删除记录，但两个进程（App / QA 工具）共用同一 JSONL，无法归因 | 读 `~/Library/Application Support/SysBox/audit-log.jsonl` | 该文件仅 1 条：`2026-12-18T18:55:14Z [D1 启动项] 删除用户 LaunchAgent → com.citrolabs.keystone.agent · /Users/wpc/Library/LaunchAgents/com.citrolabs.keystone.agent.plist / success / rollback=rollbackAvailable / L1`；该 plist 已不在 `~/Library/LaunchAgents`（仅剩 `EgoUpdater.wake`、`keystone.xpcservice`）；`~/.Trash` 受 TCC 限制不可读，恢复未验证 | 审计字段增加 `sourcePID`/`bundleID`；CLI/测试工具使用独立 `Application Support` 命名空间，避免污染用户审计 |
| D-12 | Info | 渲染 | 离屏捕获存在 P3→sRGB 色彩偏移（令牌 `#F2711C` 实测 `#E98B46`） | 仅离屏 harness | `docs/qa/data/render-report.md`、§6.2 | 非产品缺陷；截图比对时以真实截图为准 |
| D-13 | Low | 历史（6.2/6.6） | 趋势历史仅内存 120 点，PRD 要求的 SQLite 7 天滚动归档未实现 | 设置 → 历史保留天数说明 | `SettingsView.swift:295`、`Sources/MacToolboxApp/README.md:48` | 已在 UI/README 如实声明，按 P2 排期 |

---

## 9. PRD §7 验收标准逐项判定

| 验收ID | 判据 | 判定 | 说明与证据 |
|---|---|---|---|
| **AC-01** | 启动项数量/标签/状态与系统一致；禁用后重启保持 | **通过（重启项未验证）** | 947/947 精确一致（§5.8）；状态抽样 3/3 一致；"重启后保持"需重启整机，未执行 |
| **AC-02** | SIP 项不可禁用/删除；孤儿项准确标出 | **通过** | 系统锁定 887 项只读（`scope.isSystemProtected` + 开关禁用，见 `live-04`「系统锁定 887」）；孤儿 14 项带「失效/孤儿 + 目标不存在」徽章 |
| **AC-03** | 内存与活动监视器 ±5%；PID1/WindowServer/自身不可终止；SIGTERM 正常 | **部分通过** | 护栏实测：`launchd/WindowServer/loginwindow/自身` 均 `isProtected=true`；内存口径用 `ps`/`footprint` 交叉核对（App RSS 与 `ps` 同源，活动监视器未打开）；`sleep 300` 的 SIGTERM/SIGSTOP 实机操作未执行（锁屏期无法点击） |
| **AC-04** | 代理修改即时生效；回滚准确；外部变更 ≤2 s 感知 | **部分通过** | 读取与 `scutil`/`networksetup` 完全一致（§5.4）；写入需管理员授权对话框，未实测；`SCDynamicStore` 监听与快照/回滚代码齐备（`ProxyChangeMonitor`、`proxySnapshots`），UI 有「快照与回滚」区 |
| **AC-05** | 代理密码不以明文落盘 | **不适用（能力未实现）** | `ProxyProfile` 无密码字段、无 Keychain 调用 → 不存在明文风险，但功能缺失且文案误导（D-03） |
| **AC-06** | 定位授权后 SSID 等与系统一致；拒绝定位不崩溃并引导；不调 airport | **部分通过** | 拒绝定位路径实测通过（SSID `<redacted>`、保留 RSSI/信道/速率、设置深链、`ssidRedacted=true`）；**授权后** SSID 显示未验证（需用户授权定位）；`grep airport` = 0 ✔ |
| **AC-07** | 接口/路由/DNS/端口与系统一致；注入字符不能执行 | **通过** | §5.6 全部一致；8/8 注入样本拒绝 + `/tmp/sysbox_pwn` 未创建（§7.1）；监听端口 67 条来自 `lsof` |
| **AC-08** | APFS 可用/可清除准确；清理仅入废纸篓且不触发云盘下载 | **部分通过** | 容量与 `df -H` 单位换算后一致，含可清除差值 5.03 GB；**清理功能未实现**（仅只读提示 + Finder 跳转，`FileManager.trashItem` 仅用于启动项删除） |
| **AC-09** | 电池健康/循环/功耗与传感器数值合理无假零值 | **部分通过** | 电量/电源/循环与 `pmset`/`system_profiler` 一致；健康度与 Condition **不一致**（D-04）；传感器未接入但**显示诚实空状态、不填 0**（符合 SN-02 的"不得假数据"要求） |
| **AC-10** | 冷启动、内存、空闲 CPU 达标 | **不通过** | 冷启动 0.36 s ✔；Foreground CPU 29–44%（目标 ≤2.5%）✘；Footprint 328 MB（目标 ≤180 MB）✘；无遮挡退避未实现 ✘（D-01） |
| **AC-11** | 无启动提权；标准账户可用；XPC 拒绝未授权；默认 0 外发 | **部分通过** | 启动无提权、每次提权前预确认（截图）、三面白名单、默认 0 外发 ✔；特权助手为过渡态（osascript + 系统授权框）尚未 NSXPC 化；标准账户与"未签名 CLI 连助手"未验证 |
| **AC-12** | 纯键盘 + VoiceOver 走通核心流程 | **部分通过** | 53 处 `accessibilityLabel` + 31 处 `accessibilityValue/Hint/Traits`；全局快捷键 ⌘1–8 / ⌘K / ⌘F / ⌘R / ⌘, 齐备（命令菜单已实测存在于 AX 树）；**VoiceOver 实走未执行** |

**合计：通过 3（AC-01、AC-02、AC-07）、部分通过 7、不通过 1（AC-10）、不适用 1（AC-05）。**

---

## 10. PRD §5 P0/P1 功能项判定

### 10.1 P0（22 项）

| 编号 | 判定 | 关键证据 |
|---|---|---|
| GL-01 | 通过 | `NavigationSplitView` + 侧栏 + 工具栏 + 最小 960×640 + 窗口尺寸记忆（`defaults`） |
| GL-02 | 通过 | `MenuBarExtra` + `MenuBarPanel` 四格读数 + 快捷动作；`panel-menubar.png` |
| GL-04 | 通过 | 权限中心三卡 + 审计表（时间/模块/动作/目标/结果/回滚/授权）+ 脱敏说明；`live-09` |
| ST-01 | 通过 | 五类来源 947/947 精确 |
| ST-02 | 通过 | 运行中/已加载/已禁用/孤儿/未加载/未知 + 筛选 Chip；抽样 3/3 |
| ST-03 | 通过 | 用户级 `launchctl` 启停、删除走 `trashItem`（审计已记录一次真实删除，`rollbackAvailable`）；系统级降级文案 |
| ST-04 | 通过 | 仅本 App 登录项 + `notFound` 说明 + 登录项设置深链 |
| PR-01 | **部分通过** | 排序（CPU/内存/名称/PID/用户）+ 搜索 + 筛选 + Footprint ✔；**架构列/排序、CPU 口径切换缺失**（D-02） |
| PR-02 | 通过 | nettop 双采样 14 行；未采样显式 `unavailable(reason:)` |
| PR-03 | 通过 | 关键进程护栏实测 4 项；TERM/KILL/STOP/CONT + Finder/复制 PID/路径 |
| PX-01 | 通过 | 8 服务 + HTTP/HTTPS/SOCKS/PAC/WPAD/Bypass，与 `scutil` 一致 |
| PX-02 | **部分通过** | 校验完备（端口/主机/PAC/服务名）；写入需授权对话框，未实测 |
| PX-03 | **部分通过** | 可新建/保存/切换方案、一键直连；**无预置方案**（直连/本地抓包/公司内网 0 个） |
| PX-04 | 通过 | 修改前快照 + 一键回滚 + `SCDynamicStore` 监听 + 顶部横幅（代码/UI 齐备；实机触发未测） |
| WF-01 | 通过 | CoreWLAN；无 airport；定位缺失降级；指标与系统一致 |
| WF-02 | **部分通过** | 扫描/加入/断开/开关电源代码齐备；扫描与加入需定位授权，未实测 |
| NW-01 | 通过 | 30 接口（默认折叠 22）、IP/掩码/网关/MAC/MTU/IPv6、复制 IP/JSON |
| NW-02 | 通过 | 计数变化 + 无负值 + 历史 120 点 + 回绕/重置单测 |
| NW-03 | **部分通过** | 读取 10 Resolver + 按服务 DNS 一致；DNS 写入/DHCP 恢复未实测 |
| DK-01 | 通过 | 总/已用/可用/含可清除 + 与 `df -H` 换算一致 |
| BT-01 | **部分通过** | 电量/电源/循环/温度/功率齐备；健康度与状态判定错误（D-04） |
| QT-01 | 通过 | 12 个白名单动作卡片（效果/权限/底层操作摘要）+ 成功后 Toast/审计；**无任意命令输入**；执行未实测（需授权/会重启 Finder） |

**P0：通过 16 / 部分 6 / 未通过 0 → 严格通过率 72.7%，覆盖 100%。**

### 10.2 P1（17 项）

| 编号 | 判定 | 说明 |
|---|---|---|
| GL-03 | 通过 | ⌘K 命令面板渲染（`overlay-command-palette.png`）+ 键盘导航代码 |
| ST-05 | 通过 | `codesign --verify` 签名核验 + plist 结构化预览 + 日志末 200 行 + Finder 定位 |
| PR-04 | 通过 | `.inspector` 详情抽屉（父子/argv/环境变量脱敏/端口/60 s 迷你曲线） |
| PR-05 | **未实现** | 无应用组聚合（D-10） |
| PX-05 | **未实现** | 无 Keychain 凭据（D-03） |
| PX-06 | 通过 | `SBPortProbe` 非阻塞端口探测 |
| WF-03 | 部分通过 | 图存在且有悬停提示；包络越界 + 轴标签重叠（D-05） |
| WF-04 | 通过 | RSSI/Noise/TxRate 趋势（内存最近 N 次）+ SNR 质量评级 |
| NW-04 | 通过 | 路由表 138–141 条、默认路由高亮、VPN 隧道徽章 |
| NW-05 | 通过 | 67 条监听端口（lsof）+ PID/进程跳转 |
| NW-06 | 通过 | Ping/DNS 查询/刷新缓存（提权）+ 注入拒绝 |
| DK-02 | 部分通过 | 仅 `~/Downloads ≥ 50 MB` 扫描，无指定目录/树图/前 100 |
| DK-03 | 部分通过 | 只读清理提示 + Finder 跳转，未实现废纸篓清理与撤销 |
| BT-02 | 部分通过 | 实时读数；2 h 趋势未实现 |
| SN-01 | **未实现** | 诚实空状态（不填 0） |
| SN-02 | 部分通过 | 「不填 0/不虚构」满足；指标本身缺失 |
| QT-02 | **未实现** | 无脱敏诊断报告导出 |

**P1：通过 8 / 部分 5 / 未实现 4 → 有效覆盖 13/17 = 76.5%。**

---

## 11. 产物与复跑方式

### 11.1 产物清单（全部位于 `docs/qa/`）

| 路径 | 内容 |
|---|---|
| `docs/qa/build.log` / `test.log` / `build_app.log` | 三步门禁原始日志 |
| `docs/qa/data/core-probe.md` | 核心层真实数据全量探测（进程/吞吐/代理/WiFi/网络/磁盘/电池/启动项/权限/审计/演示模式/设置） |
| `docs/qa/data/core-probe.err` | 探测 stderr（空） |
| `docs/qa/data/security-probe.md` | 注入拒绝 / 白名单 / 引用 / 外发面 |
| `docs/qa/data/render-report.md` | 离屏渲染清单与单页渲染 CPU |
| `docs/qa/data/coldstart.txt` | 冷启动 3 次测量 |
| `docs/qa/data/idle-resource.txt` | 新实例 60 s 资源采样（App Nap 生效态） |
| `docs/qa/data/foreground-cpu.txt` | **前台 CPU/内存实测（阻塞缺陷证据）** |
| `docs/qa/data/cpu-caliber.txt` | CPU 口径交叉核对（回答领队问题 3） |
| `docs/qa/data/system-crosscheck-*.txt` | 与 `scutil`/`networksetup`/`launchctl`/`ifconfig`/`netstat`/`df`/`pmset`/`system_profiler` 的对照原始输出 |
| `docs/qa/data/code-evidence*.txt` | 功能/动效/安全的源码走查证据 |
| `docs/qa/data/capture-limitation.txt` | 锁屏下三种系统截图路径的失败留痕 |
| `docs/qa/profiles/sample-app-idle.txt` | 主线程布局热点采样（1800/1800 样本） |
| `docs/qa/profiles/sample-foreground-sampling.txt` | 前台采样期热点 |
| `docs/qa/shots/live-*.png` | **真实运行窗口截图（阶段 B，9 张）** |
| `docs/qa/shots/shell-*.png` / `page-*.png` / `overlay-*.png` / `sheet-*.png` / `panel-*.png` | 离屏 composite 与单页渲染（20 张） |
| `docs/qa/shots/probe-fullscreen.png` | 锁屏全屏截图（全黑，限制留痕） |
| `docs/qa/harness/probe/main.swift` | 核心层数据探测脚本 |
| `docs/qa/harness/security/main.swift` | 安全回归脚本 |
| `docs/qa/harness/render/main.swift` | 离屏渲染 harness（含 composite 与提权面板） |

### 11.2 复跑命令

```bash
cd "/Users/wpc/code/deepseek-harness/mac工具箱"

# 门禁
swift build                                             # → docs/qa/build.log
swift test                                              # → docs/qa/test.log（56/56）
bash scripts/build_app.sh                               # → build/MacToolbox.app

# 真实启动 + 进程/窗口
open build/MacToolbox.app && pgrep -fl MacToolboxApp

# 核心层真实数据
swiftc -O -swift-version 5 -I .build/release/Modules -o /tmp/sbprobe \
  docs/qa/harness/probe/main.swift .build/release/MacToolboxCore.build/*.o
/tmp/sbprobe > docs/qa/data/core-probe.md

# 安全回归
swiftc -O -swift-version 5 -I .build/release/Modules -o /tmp/sbsec \
  docs/qa/harness/security/main.swift .build/release/MacToolboxCore.build/*.o
/tmp/sbsec > docs/qa/data/security-probe.md

# 离屏渲染（页面/侧栏/浮层/提权面板）
APP_SRC=$(find Sources/MacToolboxApp -name "*.swift" | grep -v "Shell/SysBoxApp.swift" | sort)
swiftc -O -swift-version 5 -I .build/release/Modules -o /tmp/sbrender \
  $APP_SRC docs/qa/harness/render/main.swift .build/release/MacToolboxCore.build/*.o
/tmp/sbrender > docs/qa/data/render-report.md

# 真实窗口截图（需会话未锁屏）
screencapture -l <窗口ID> -o -x docs/qa/shots/live-xx.png
```

> harness 以 `swiftc` 直接编译产品源码（排除含 `@main` 的 `SysBoxApp.swift`，其余源码零改动），未修改任何产品文件，也未新增 SwiftPM 目标。

---

## 12. 未验证 / 受限项（如实声明）

1. **锁屏期系统截图**：阶段 A 全部系统截图路径不可用，已改用离屏渲染 + composite，并标注（§1、§4.2）。
2. **需要用户交互的写操作**：代理写入/回滚、DNS 写入/DHCP 恢复、启动项启停与删除（GUI 路径）、进程 SIGTERM/SIGSTOP、快捷动作执行（刷新 DNS/重启 Finder/Dock 等）、Wi-Fi 扫描与加入 —— 均需管理员授权或会改变系统状态，**未执行**；仅以代码走查 + 单元测试 + 预确认面板截图取证。
3. **定位授权后的 SSID/BSSID**：需用户授权「定位服务」，未验证。
4. **VoiceOver 实走（AC-12）**、**活动监视器比对（AC-03）**、**重启后启动项状态保持（AC-01）**、**标准账户/未签名 CLI 连特权助手（AC-11）**：环境或安全限制，未执行。
5. **性能门禁（AC-10）**：已取得前台 CPU/内存的真实不达标数据，但"空闲 CPU（仅菜单栏）≤0.5%"因锁屏 App Nap 介入无法代表真实前台，未作为判定依据。

---

## 13. 建议的下一步（按优先级）

1. **D-01**：实现遮挡/最小化/屏幕熄灭/低电量驱动的采样退避 + 定位每 2 s 全量发布导致的布局风暴；修复后按 AC-10 出具 5 次冷启动 + 10 分钟驻留 + 前台 10 分钟 CPU 均值报告。
2. **D-02**：补齐 PR-01 的架构字段/列/排序与 CPU 口径切换（P0 收口）。
3. **D-03**：PX-05 二选一（实现 Keychain 或撤回文案）。
4. **D-04/D-05**：电池状态映射系统 `Condition`；Wi-Fi 图表裁剪与轴标签。
5. **D-10**：按 v1.0 退出门禁补齐或显式降级声明 PR-05 / QT-02 / SN-01 / DK-02 / DK-03 / BT-02。
6. **D-11**：审计日志补 `sourcePID`/`bundleID`，并把 CLI/测试与 App 的审计命名空间隔离。

---

*本报告由功能验证师（qa-engineer）基于真实命令输出、真实系统数据与产品源码渲染/截图产出；所有结论均可按 §11 复跑复核。*
