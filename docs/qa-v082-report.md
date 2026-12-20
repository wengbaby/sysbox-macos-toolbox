# SysBox v0.8.2 Batch 2（AU-11~AU-18）QA 回归报告（t13）

- 时间：2026-12-21 00:15 (UTC+8)
- 被测构建：HEAD `409da33`（`fix(app): v0.8.2 batch2 permission badge, refresh, pid cache and audit hardening`）
  + 未提交的 `Resources/Info.plist` 版本号（0.8.1/5 → **0.8.2/6**）
- 机器：MacBook Pro `Mac14,6`（M2 Max / 96 GB / macOS 26.5.2）
- 判据来源：PRD AU-11~AU-18 + t13 任务口径（AU-11 真值表、AU-13 50 次 session 唯一、AU-14 区间重叠/墙钟、AU-16 550/600/0600）
- 约束：只跑构建/测试/静态与定向套件；不重跑真机 UI（AU-11 的 `.unknown` UI 状态不在本机可造，按 captain 指示以真值表为证据）

## 1. 结论

**通过（v0.8.2 Batch2 可发布）**。G1–G5 全 PASS：**258/258 测试**、**0 warning / 0 error**、
app + codesign OK、`dist/SysBox-0.8.2.dmg` **5.3 MB / CRC32 VALID**、静态契约 **30/30**。
AU-11~AU-18 中 6 项通过、2 项部分（AU-14 的 ⌘R 行为仅代码审查；AU-17 的 WiFi 套件覆盖面窄于 PRD），
无 P0/P1 阻塞。

| 门禁 | 结果 | 实测 |
| --- | --- | --- |
| G1 构建 | **PASS** | release 与 tests 构建均 **0 warning / 0 error** |
| G2 测试 | **PASS** | **258/258**（≥222 基线不回归）；定向 6 套件 **36/36**（33 + WiFi 分支 3） |
| G3 app | **PASS** | `build_app.sh` + `codesign --verify --deep --strict` |
| G4 DMG | **PASS** | `SysBox-0.8.2.dmg` 5,604,928 B；sha256 `7861e482…8054b`；hdiutil verify VALID |
| G5 静态 | **PASS** | `static-checks.sh` PASS=30 FAIL=0 |

## 2. 逐项判据

### AU-11 权限徽章与 `.unknown` 一致 —— 通过（真值表证据）

- 单一判定：`PermissionSummary.requiresAttention`（`Sources/MacToolboxApp/Shell/PermissionSummary.swift`），
  `RootView.accessBadge`（L179）与 `RootView.needsAttention`（L313）同源；页头另用 `hasUnconfirmed` 给中性「待确认」（L325）。
- 口径：`.unknown` 不是问题；仅定位 `notDetermined/restricted/denied` 与完全磁盘访问 `likelyDenied` 告警。
- 真值表（15 组）见 [`data/au11-truth-table.md`](qa-v082/data/au11-truth-table.md)：
  - `unknown × unknown / unknown × likelyGranted / authorized × unknown` → 徽章 **0** + 页头「待确认」，不再自相矛盾；
  - `denied/notDetermined/restricted` 或 `likelyDenied` → 徽章 **1** + 页头「需授权」；
  - 其余 → 徽章 0 + 「权限正常」。
- `PermissionSummary.selfCheck()` 覆盖 7 组关键组合，`RootView` 启动 `assert(selfCheck())`（debug 求值；release 随 assert 编译掉）。
- 限制：App target 无测试宿主，未纳入 `swift test`；`.unknown` 实机 UI 状态不可造 → **以真值表 + 静态同源为证据**（captain 指定口径）。

### AU-12 已退出 PID 清理 —— 通过

- 实现：`refreshProcesses()` → `pruneSuspendedPIDs(keeping:)`，仅保留仍在运行的 PID；集合未变时不发布。
- 测试 `V082CoreTests.testRefreshProcessesPrunesSuspendedPIDsOfExitedProcesses`：
  PID 12345 消失后自动移除、777 仍在则保留、全部在时集合不变（避免多余 `@Published`）。

### AU-13 URLSession 不泄漏 —— 通过

- 实现：`DiagnosticHTTP.session` 单一 `static let` ephemeral 会话；`defaultFetcher` 只引用它，诊断不再每次新建。
- 测试 `PublicIPServiceTests.testRepeatedQueriesReuseOneSharedSession`：连续 50 次查询后 `session === DiagnosticHTTP.session`；
  另有 per-request `timeoutInterval` 用例，证明共享会话不丢超时语义。
- 静态：`AU13.1` 通过（无未释放的 `URLSession(configuration:)`）。

### AU-14 ⌘R 仅当前页 + refreshAll 并发 —— 部分

- ⌘R：`SysBoxApp` 「刷新当前页」只 `app.refreshToken &+= 1`；「全部刷新」移到 **⇧⌘R** 并显式 `refreshAll()`（静态 `AU14.1/AU14.4` 通过）。
- 并发：`refreshAll()` 用 `async let` 并行 9 个互不依赖域（permissions/processes/throughput/launchItems/proxy/wifi/system/ports/sensors），`refreshNetwork` 因读代理产出排在其后，
  带 `isRefreshing` 防「全量×全量」重入。
- 证据 `RefreshAllConcurrencyTests`（3 例）：
  - `testRefreshAllRunsIndependentDomainsConcurrently`：`ps` 与 `lsof` 执行区间**重叠**、`maxActive ≥ 2`、
    墙钟 < 串行下限（命令数 × 0.35 s）的 **75%**；
  - `testTwoDependentFreeDomainsWallClock`：两个域并发耗时 < 单域延迟 × 1.6；
  - `testRefreshAllKeepsDemoModeShortCircuit`。
- 部分原因：**⌘R 的行为（仅当前页刷新、不动其余 11 域）无自动化测试**，仅有静态/代码审查；
  后台无法注入键盘事件，未做真机按键取证。

### AU-15 回滚单条审计与快照栈 —— 通过

- 实现：审计只在 `rollbackToSnapshot` 成功路径写 1 条；`rollbackLastProxyChange` 不再重复审计；
  出栈改为 `proxySnapshots.filter { $0.id != last.id }`（按 id，不用旧数组 `dropLast` 覆盖）。
- 测试 `V082CoreTests.testRollbackLastProxyChangeAuditsOnceAndKeepsConcurrentSnapshot`：
  回滚期间注入「并发新增」快照 → 回滚后栈为 `["较早快照", "并发新增"]`；`action.contains("回滚")` 审计 **= 1**。
- 静态 `AU15.1/.2` 通过（成功路径 1 条审计、按 id 过滤、无 `dropLast`）。

### AU-16 审计 550/600 与 0600 —— 通过

- 实现：`trimThreshold = 600`（500 上限）；550 条只追加；第 600 条触发 `compact()`：
  0600 临时文件（`O_EXCL|O_NOFOLLOW`）→ `fsync` → `rename` 原子替换；写前 `fchmod(0o600)` 收紧旧 0644。
- 测试 `testAuditLogAppendsUntilSixHundredThenCompactsToFiveHundred`：
  550 条时文件 550 行（未全量重写）、第 600 条后 **500 行**、权限 **0600**、inode 变化（证明 rename）、无 `.tmp-` 残留、
  保留「第 600 条」且裁掉「第 100 条」。
- 测试 `testAuditLogTightensWideExistingPermissionsBeforeFirstWrite`：旧 0644 文件首次写入后即 0600。

### AU-17 三组非 Demo 单测 —— 部分

- 实际套件与用例数：`QuickActionServiceTests` **13**、`WiFiNamingTests` **4** + `WiFiServiceFailureBranchTests` **3**（同文件）、`PublicIPServiceTests` **9**（6 个类、36 例定向全绿）。
- 覆盖：
  - QuickAction：隐藏文件状态解析、重启进程成功/失败/未运行、Finder 重启、缓存清理、DNS 提权批次与取消、防休眠只读提示；
  - PublicIP：JSON 成功、非 200、不可解析、传输失败、per-request timeout、共享会话；HTTPS 成功/非 2xx/传输失败；
  - WiFi：security/PHY/channelWidth/band 映射（4 例）+ 授权状态映射、CoreWLAN 错误文案与未知错误回退（3 例）。
- 部分原因（与 PRD 文字的差距）：
  1. 名为 `WiFiNamingTests`，**未覆盖** PRD 要求的「隐藏 SSID / 空接口 / 权限受限分支」（这些在 `WiFiService` App/Core 方法内，未下沉）；
  2. `PublicIPServiceTests` 未覆盖「纯文本解析 / 多源降级」（当前服务实现为单源 JSON）。
- 判定：三组套件存在且全绿（任务口径满足），PRD 细分覆盖记为已知缺口（F-2）。

### AU-18 死代码零引用 —— 通过

- `AU18` 静态 5 项全 0 命中：`deletePrivilegedItem(`、`togglePrivilegedItem(`、
  `deletionNotAvailableInTransitionState`、`setStateCommand`、`defaultRouteIPv6`
  （注意：私有 `deletePrivilegedItems`（复数、仍被调用）保留，符合预期）。
- 构建 0 新增 warning、258 测试全绿（无回归）。

## 3. 门禁证据

```text
== G1 == release exit=0 w=0 e=0；tests exit=0 w=0 e=0 -> PASS
== G2 == Executed 258 tests, with 0 failures (0 unexpected) in 8.756s -> PASS（门槛 ≥222）
== G3 == build_app.sh + codesign --deep --strict -> PASS
== G4 == dist/SysBox-0.8.2.dmg 5.3M, hdiutil verify CRC32 VALID -> PASS
== G5 == static PASS=30 FAIL=0 -> PASS
```

证据目录：`docs/qa-v082/logs/`：

| 文件 | 内容 |
| --- | --- |
| `logs/20261221-001308/{release-build,build,test,app-build,codesign,dmg-build,dmg-verify}.log` | G1–G4 原始日志 |
| `logs/20261221-001308/gate-summary.txt` | 门禁汇总（全 PASS） |
| `logs/targeted-20261221-001411.log`、`logs/targeted-wifi-branches-*.log` | 定向 6 套件 36/36（33 + 3） |
| `logs/static-*.txt` + `logs/grep-AU*.txt` | 30 条静态断言与 8 组 grep 证据 |
| `data/au11-truth-table.md` | AU-11 15 组真值表 |

## 4. 缺陷与缺口

| ID | 级别 | 问题 | 影响 | 建议 |
| --- | --- | --- | --- | --- |
| F-1 | P2 | AU-11 无 Core 单测（`PermissionSummary` 在 App target），release 构建不执行 `selfCheck` | 仅真值表 + 启动 assert 护栏 | 若后续再改权限口径，把 `PermissionSummary` 下沉 Core 并加 3 态断言 |
| F-2 | P2 | AU-17 WiFi 套件为 `WiFiNamingTests`，未覆盖隐藏 SSID/空接口/权限受限；PublicIP 无纯文本/多源降级用例 | PRD 覆盖面窄 | v0.8.3 或单独任务补 3～5 例（需先把分支下沉可测） |
| F-3 | P2 | AU-14 「⌘R 仅当前页」无行为测试 | 仅静态 + 代码审查 | 可给 `refreshToken` 增加「各页 onChange 只刷自身」的 Store 级测试接缝 |
| F-4 | P2 | `Resources/Info.plist` 版本号改动**未提交**（工作树 dirty），DMG 由工作树构建 | 发布可复现性 | 发布前 commit 0.8.2/6 的版本号，再重建 DMG 留档 |

## 5. 限制与未取证

- AU-11 `.unknown` 实机状态：不可在正常机器稳定制造 → 用 15 组真值表 + `selfCheck` 覆盖 7 组（captain 指定口径）。
- AU-14 ⌘R 真机按键：后台纪律下不注入系统键盘事件 → 以代码审查 + 静态证据为准。
- 真机 UI 截图：Batch2 无视觉改动（徽章文案/快捷键），未重跑 8 页截图；UI 复核不在本任务范围。

## 6. 复跑

```bash
bash docs/qa-v082/scripts/static-checks.sh
BASELINE_TESTS=222 EXPECT_VERSION=0.8.2 bash docs/qa-v082/scripts/gates.sh
swift test --filter 'V082CoreTests|RefreshAllConcurrencyTests|PublicIPServiceTests|QuickActionServiceTests|WiFiNamingTests'
swift test --filter WiFiServiceFailureBranchTests
```
