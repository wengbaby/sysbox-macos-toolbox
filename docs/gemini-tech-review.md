# SysBox 核心技术层：Gemini 评审要点与落地对照

- 编写：backend-architect（Workbuddy Backend Architect 角色）
- 日期：2026-12-19
- 来源说明：本轮**未新开 Gemini 会话**（优先交付可编译核心层）；以下要点来自：
  1. `docs/2026-12-19-sysbox-gemini-design-tech-review.md`（2026-12-19 02:22，Gemini 网页版 ask / Helium+思考高，会话 https://gemini.google.com/app/8fcb4e6ae4ec11bd ，领队采用结论）；
  2. 领队转达的 Gemini 核心层 5 条要求（2026-12-19，同一评审）。
- 结论：5 条核心层要求全部落地，并已写入 `docs/architecture-technical.md` §5–§12；对应自动化测试见 `Tests/MacToolboxCoreTests/`。

## 1. 要点与实现对照

| # | Gemini / 领队要点 | 落地实现 | 测试证据 |
|---|---|---|---|
| ① | `SMAppService` 只能管本 App 自身，第三方 LaunchAgent 仅当前用户可写项可 `bootstrap/bootout/enable/disable`，执行后 `launchctl print`（回读）对账；系统级与 `com.apple.*` 只读 | `LaunchItemService`：`SMAppService.mainApp` 仅用于 `register/unregister/status`；用户级 `addUserAgent`（plutil `-lint` → `bootstrap` → `enable` → 合并回读）、`setUserAgentEnabled`（enable+bootstrap/kickstart；disable+bootout；Store 再 `refreshLaunchItems()` 校验 running/loaded 或 disabled）、`removeUserAgent`（bootout → `FileManager.trashItem` → 回读条目消失）。`LaunchItem.canModify == (scope == .userAgent)`；Store 对系统锁定项（`/System/Library`）与 `/Library` 系统级项返回明确失败并审计 `degraded`，不显示假成功。`listItems()` 用 `launchctl list` + `launchctl print system` 的 `services` 区块 + `print-disabled gui/<uid>/system` 合并真实状态 | `LaunchctlOutputParser` 解析/合并纯逻辑；`ProcessAndThroughputTests`、`ProxyAndNetworkTests`、实机只读冒烟 `testLiveReadOnlyRefreshOnThisMac`（启动项非空）；`testFailureDegradationWithThrowingExecutor`（launchctl 失败时不虚报运行中） |
| ② | 代理/DNS 读取用结构化命令输出解析；写操作明确需管理员授权；失败不可乐观返回成功；快照回滚覆盖空值与关闭态 | `NetworksetupOutputParser` 解析 `-getwebproxy/-getsecurewebproxy/-getsocksfirewallproxy/-getautoproxyurl/-getproxyautodiscovery/-getproxybypassdomains/-getdnsservers`；`ProxyCommandBuilder.commands` 对未启用协议显式写 `…state off`、PAC/WPAD 写 `off`、空 bypass 写 `Empty`，回滚快照时同样构造完整目标态；`ProxyService.apply` 预读快照 → 一次 osascript 管理员授权批量写入 → 扫描 `** Error`/退出码 → 回读 `normalizedEquals` → 不一致自动 `tryRestore(pre)` 并抛 `verificationFailed(rolledBack:)`；用户取消（-128）→ 不写快照、不改状态、审计 `cancelled/degradedNotExecuted`。DNS 同构：`NetworkInfoService.setDNSServers`（空列表 = `Empty` 恢复 DHCP）→ 回读 → 自动恢复 | `ProxyParsingTests`、`ProxyServiceTests`（成功/取消/回读不一致自动回滚/回滚快照/清空直连/多服务单次授权）；`ProxyAndNetworkTests` 中 DNS/网络解析 |
| ③ | CoreWLAN 无定位权限时 `ssid/bssid` 为 `nil` → 页面必须有权限/脱敏状态；扫描在后台队列、手动触发 | `WiFiCurrentInfo.ssidRedacted`、`message`（未请求/已拒绝/受限制三类可操作文案）、`locationAuthorization`；无定位仍保留 RSSI/Noise/SNR/信道/频宽/速率；`WiFiService.scan()` 在 `Task.detached` 后台扫描；`ToolboxStore.scanWiFi()` 仅手动触发、`isScanningWiFi` 防重入；定位仅在 `requestLocationAuthorization()` 且用户触发时申请；`Info.plist` 含定位用途文案 | `WiFiNaming`（安全类型/频宽/频段/PHY 映射）纯逻辑；实机冒烟 `testLiveReadOnlyRefreshOnThisMac` 验证无定位授权时 `wifi.isAvailable == true` 且 `current.rssi != nil`（本机当前 `authorizationStatus = notDetermined`） |
| ④ | 系统吞吐用 `getifaddrs` 始终可用；每进程网络吞吐 `nettop` 不可用/失败标 `nil`（显示 `—`），不要报 0 | `InterfaceCounterReader`（AF_LINK `if_data`）+ `ThroughputTracker`（32 位回绕、重置、热插拔；排除 lo/utun/awdl 等）+ `CounterMath`；Store `throughputHistory` 120 点、`latestThroughput` 始终可读。`PerProcessNetworkService.sample()`：nettop `-P -L 2 -s 1 -n -x -J bytes_in,bytes_out` 两采样 CSV → 差分只保留 >0 速率；超时/非零/不足两采样/解析为空 → `PerProcessNetworkState.unavailable(reason:)`；Store `processNetworkRates` 为空，不产生 0 值；不在周期刷新中调用，仅手动触发 | `ThroughputTests`（正常/回绕/重置/热插拔/接口过滤/实机 getifaddrs）、`NettopTests`（CSV 引号/速率/计数器重置为 0 不报负/失败 unavailable/单采样 unavailable/两采样 available）、`testFailureDegradationWithThrowingExecutor`（nettop 不可用 → `.unavailable`）、实机冒烟（吞吐累计 > 0） |
| ⑤ | 进程保护：`kernel_task`/`launchd`/`WindowServer`/root 他用户不可杀；用 PID+启动时间复合键防复用 | `ProcessGuard.protectionReason(pid:name:ownPID:)`：`pid<=0`、`pid==1`、`launchd/kernel_task/WindowServer/loginwindow`、自身进程 → `.blocked`；`ProcessController.sendSignal` 执行前 `ps -p` 重新采样并核对 `startTime`（±5 s）与 `uid`，不匹配 → 失败并中止；自有进程直接 `kill(2)`；其他用户/root → 需管理员授权的 `kill -TERM/-KILL/-STOP/-CONT <pid>`（白名单校验信号与 PID>1）；Store 所有进程动作必须 `confirmed: true`；`terminateProcessWithEscalation` 实现 TERM → 2.5 s → KILL | `testProcessGuard`、`testProtectedProcessSignalIsBlockedWithoutTouchingSystem`（WindowServer 与 PID 1 直接 `.blocked`，不触达系统）、`ProcessFilter` 排序/过滤测试、实机采样含关键进程护栏识别 |

## 2. 其他 Gemini 评审结论在核心层的体现

- **观察层与执行层分离**：只读数据为 `@Published private(set)` 状态；所有写动作必须由用户显式调用带 `confirmed` 参数的方法（或 Store 的预确认语义），执行后以真实回读结果更新状态并给出 `ActionResult`/Toast/审计记录，绝不乐观翻转。
- **可回滚/可撤销**：代理/DNS 快照与自动回滚；用户级 LaunchAgent 删除进废纸篓；防休眠与 Finder 隐藏文件开关可逆；`AuditRollbackState` 标明 `rollbackAvailable/rolledBack/rollbackFailed`。
- **不开启 App Sandbox**：与 Gemini 一致（`launchctl`/`networksetup`/跨进程采样需要非沙盒的 Developer ID 分发路径）；`scripts/build_app.sh` 支持 `CODESIGN_IDENTITY` 时附加 `--options runtime`（Hardened Runtime）。
- **降级不崩溃、不造假**：所有采集器失败返回空/不可用 + 原因；演示模式用确定性示例数据且禁止真实写操作；`BatteryInfo.noBattery`、`WiFiSnapshot.isAvailable=false` 等空状态语义明确，不填 0。
- **审计脱敏**：`AuditEntry.detail` 经 `sanitizeForLog` 去控制字符/截断；日志不含密码、令牌或环境变量明文。

## 3. 剩余风险与后续

1. 系统级启动项写入与 `SMAppService.daemon` + XPC 强类型白名单特权助手为 v1.0 目标态，本次以「只读 + 系统授权对话框」过渡（见 `docs/architecture-technical.md` §13）。
2. 代理显式凭据（PX-05 Keychain）与本地端口可达性预检（PX-06）未在本次核心层实现；模型当前不含密码字段，不存在明文落盘。
3. `nettop` 输出格式随 macOS 版本可能变化：解析失败即标注不可用，不做猜测性兼容；已保留 `NettopParser` 纯函数便于版本适配补充测试。
