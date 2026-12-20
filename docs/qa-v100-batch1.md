# SysBox v1.0.0 Batch 1 QA 报告（AU2-01/02/03 + NR-01）

- 任务：`t4 [qa-v100b1]`（team `sysbox-v100`，attempt `e1548fd2`）
- 判据来源：`docs/2026-12-21-sysbox-v100-acceptance.md`（下称 **ACC**，50 条判据；本报告覆盖 QA 范围的 41 条：AU2-01×9、AU2-02×10、AU2-03×10、NR-01×12）
- 被测构建：HEAD **`25470fe`**（`fix(network): reject scoped IPv6 and finish AU2-04 index hygiene`），**v0.9.1 / Build 8**；基线 commit `054f71a`
- 机器：MacBook Pro（Apple Silicon / macOS 26.5.2）；最终门禁运行时 `loadavg ≈ 11.1 / 11.1 / 12.3`
- 取证时间：2026-12-21 06:15–06:46 (UTC+8)
- **结论：有条件通过。** QA 范围 41 条 = **40 PASS + 1 PARTIAL**；P0（AU2-01/02、NR-01）全部通过。条件：① `AU2-03.7`（DNS 取消）缺运行中截图（代码与 Ping 完全同构，已按 captain 口径标注）；② AU2-04.3（归属 captain）仍有 80 个 `compare-*` 在索引。F1（scoped IPv6）已修复并复验通过。

---

## 1. 门禁结果（ACC §7 G1–G5）

最终门禁日志：`docs/qa-v100/logs/20261221-063822/`（`logs/` 按 ACC §6.2 不入库）；F1 修复前的同口径预跑：`logs/20261221-062749/`（G4b 唯一失败项即 F1）。

| 门禁 | 内容 | 结果 | 证据 |
|---|---|---|---|
| **G1 构建** | `swift build -c release` / `swift build --build-tests` / `scripts/build_app.sh` / `scripts/build_dmg.sh` + `codesign --verify` + `hdiutil verify` | **PASS**：四条日志 `warning:` **0/0/0/0**、`error:` 0；app codesign 通过；DMG `dist/SysBox-0.9.1.dmg`（5.4 MB）**VALID** | `logs/20261221-063822/{release-build,build,app-build,dmg-build,dmg-verify,codesign}.log`、`data/gate-summary-final.txt` |
| **G2 测试** | `swift test` | **PASS**：**289/289，0 failures**（基线 260 + 新增 29，含 F1 的 `ScopedIPv6RejectTests`） | `logs/.../test.log` |
| **G3 证据** | ACC §4 逐条判据 | 41 条：PASS 40、PARTIAL 1（AU2-03.7）；每条的取证方式见 §2 | 本报告 |
| **G4 负例与安全红线** | `NR-01` 正反矩阵、`AU2-01.8`、`AU2-02` 超时/并发、`AU2-01.6` 只读断言 | **全 PASS**：NR-01 探针 **45/45**、AU2-01 探针 **16/16**（含 3 段非法 IPv6 全拒）、超时/并发/语义全达标 | `logs/.../nr01-probe.log`、`logs/.../ping6-stdout.log`、`data/au2-01-invalid-ipv6.txt` |
| **G5 独立复核** | QA 复验 + 可见面 UI 复核 | QA 复验完成；AU2-01.7/.8 由 QA 在 **0.9.1 最终构建**上亲自取证（截图 + AX）；AU2-03.5–.9 采用实施方证据并经 QA 逐份核对（AX 标识 / 状态文案 / sha256 清单） | `shots/`、`docs/qa-v100/au2-03-t3/`、`data/au2-03-ui-evidence-manifest.txt` |

补充门禁：

| 项 | 结果 | 证据 |
|---|---|---|
| 静态契约（AU2-01.6 / AU2-02.4/.10 / AU2-03.2/.10 / NR-01.4/.6/.8/.10 + 范围红线） | **43/43 PASS** | `logs/.../static.log`、`logs/.../grep-batch1.txt` |
| AU2-02 稳定性连续 20 轮（每轮 3 用例，用例内再各自重复 20/20/5 次） | **20/20 PASS** | `logs/.../loop-1..20.log` |
| AU2-01 真机 `::1`（回环，无外网） | **PASS**：探针 `received=2/2, loss=0%, avg=0.209 ms`；UI（0.9.1）3/3、0%、`std-dev=0.016 ms` | `logs/.../ping6-stdout.log`、`shots/au2-01-ipv6-ping-0.9.1-1440x900-light.png` |
| AU2-01.8 UI 侧（0.9.1） | **PASS**：`fe80::1%en0` → 红框 + 「目标格式不合法…」+ 「开始」禁用；无 ping 进程 | `shots/au2-01-invalid-scoped-ipv6-1440x900-light.png` |
| AU2-02 计时独立探针（公开 API） | **PASS**：`sleep 30` + timeout 0.5 → 5/5 次 **0.502–0.508 s**、`exitCode=-1`；10 路并发墙钟 **0.510 s**；成功命令 `timedOut=false exitCode=0`；无残留 | `data/au2-02-timeout.tsv` |

---

## 2. 判据矩阵

状态口径：**PASS** = 判据在最终提交上被复现；**PARTIAL** = 主体满足但缺少 ACC 要求的某类证据；**N/A** = 不在本批。

### 2.1 AU2-01 IPv6 Ping（9 条）— 9 PASS

| 判据 | 状态 | 证据 |
|---|---|---|
| AU2-01.1 IPv6 → `.ping6` | PASS | `IPv6PingRoutingTests.testIPv6TargetRoutesToPing6WithoutMillisecondFlag`、`.testLoopbackIPv6RoutesToPing6`；静态命中 `isIPv6 ? .ping6 : .ping` |
| AU2-01.2 参数不含 `-W`，timeout ≤15 s | PASS | 单测断言 `["-c","3","2606:4700:4700::1111"]`；默认 timeout **12 s** |
| AU2-01.3 IPv4 / 域名仍走 `.ping` | PASS | `.testIPv4AndHostnameKeepUsingPing`（2/2） |
| AU2-01.4 `std-dev` 解析 | PASS | `.testPing6SampleOutputParsesLossAndLatency`（0.048/0.073/0.098/0.025 全非 nil）；独立探针 |
| AU2-01.5 解析不回归（4 值 / 3 值 / 回包兜底） | PASS | `CoreLogicTests.testPingOutputParsing` + `.testIPv4ParserRegressionKeepsStddev`；3 值与兜底由 QA 独立探针覆盖（仓库内暂无对应用例，见 F4） |
| AU2-01.6 `.ping6` 不在提权白名单 | PASS | 集合断言 + `grep -Rn 'runPrivileged(.*\.ping6' Sources` = **0** + `.testPing6ReadonlyToolIsNotPrivileged` |
| AU2-01.7 真机 `::1` 不回落「丢包 100%」 | PASS | 0.9.1 UI 截图 3/3、0%、统计齐全；独立探针 `received=2/2` |
| AU2-01.8 三段非法 IPv6 全拒（执行器 0 次） | PASS | Core：`:::1`、`2001:db8::1/64`、`fe80::1%en0`（含 `::1%lo0`）全部 `isValidIPv6=false`（F1 修复，`25470fe`），`ScopedIPv6RejectTests` 覆盖；UI：0.9.1 截图红框 + 禁用 + 无进程。矩阵：`data/au2-01-invalid-ipv6.txt` |
| AU2-01.9 既有 IPv4 解析与 UI 字段零回归 | PASS | 既有用例全绿；`PingResult`/UI 字段未改 |

### 2.2 AU2-02 子进程执行器（10 条）— 10 PASS

| 判据 | 状态 | 证据 |
|---|---|---|
| AU2-02.1 `sleep 30` timeout 0.5 → ≤1.0 s、无残留 | PASS | 独立探针 5/5（0.502–0.508 s）；`pgrep -f 'sleep 30'` = 0 |
| AU2-02.2 孙进程持写端 ≤1.5 s | PASS | `ProcessRunnerStressTests.testTimeoutWithGrandchildHoldingPipeDoesNotHang`（0.017 s） |
| AU2-02.3 10 路并发全部 ≤2.0 s | PASS | 独立探针：10/10 约 0.50 s，墙钟 0.510 s |
| AU2-02.4 `waitUntilExit()` 仅退出确认后调用 | PASS | 全文件仅 1 处调用（`if !abandoned`），8 行内有 `exited.wait`；SIGKILL 未确认 → `abandoned=true`、`exitCode=-1` |
| AU2-02.5 排水串行化 | PASS | `outQueue/errQueue`（`DispatchQueue(label: "sysbox.runner.stdout|stderr")`）+ 读回调与 `drainRemaining` 同队列 `sync`；代码审查 + 20 轮字节级回归 |
| AU2-02.6 2.5 MiB stdout 逐字节 ×20 | PASS | `testLargeStdoutIsByteExactTwentyTimes`；门禁 20 轮 |
| AU2-02.7 2.5 MiB stderr 逐字节 ×20 | PASS | `testLargeStderrIsNotTruncated`（既有）+ 门禁 20 轮 |
| AU2-02.8 1 MiB + 1 MiB 交错 ×20 | PASS | `testInterleavedStreamsAreByteExactTwentyTimes`；门禁 20 轮 |
| AU2-02.9 语义不回归 | PASS | `timedOut` / `exitCode=-1`（探针）/ `outputTruncated`（既有 AU10.7） |
| AU2-02.10 无新增 public API、接缝 ≤2 | PASS | `SafeProcessRunner` 侧无新增 `public`；`runForTesting` 仍 internal；接缝 **1** 处。本批 public 增量属 NR-01/AU2-03（见 §3） |

### 2.3 AU2-03 刷新去重 / 并发 / 取消（10 条）— 9 PASS / 1 PARTIAL

| 判据 | 状态 | 证据 |
|---|---|---|
| AU2-03.1 单次刷新 `.netstat` = 2 | PASS | `V100NetworkDiagnosticsTests.testRefreshNetworkRunsOneNetstatGroup`（0.056 s） |
| AU2-03.2 全仓相邻重复 = 0 | PASS | `NetworkView.swift` ×2、`RootView.swift` ×1 已删；邻域扫描命中 **0**；`NetworkRoutesConnections.swift` 2 处自有调用保留 |
| AU2-03.3 三项并发 ≤1.8 s + 区间重叠 | PASS | `.testConnectivityChecksRunConcurrently`：墙钟 **0.846 s**，ping∩dig / ping∩https / dig∩https 全部重叠 |
| AU2-03.4 并发不改变结果与顺序 | PASS | 同上：`kind` 顺序 gateway→publicDNS→https，逐项字段断言 |
| AU2-03.5 Ping 取消 ≤200 ms + 无新子进程 | PASS | 实施方 UI 证据 `09b`/`10b`（取消→空闲 **89 ms**，t+200…2000 ms 无 ping 子进程）；机制层 `.testTaskCancellationTerminatesChildProcess`（0.21 s 终止 `/bin/sleep 30`）；QA 核对 AX `id=diag-cancel-ping` |
| AU2-03.6 迟到结果 0 回填 | PASS | `10b` 空闲无结果；`runPing` 的 `guard !Task.isCancelled`；1 s 后再采样仍为空 |
| **AU2-03.7 DNS 取消（同 .5/.6 口径）** | **PARTIAL** | **缺运行中截图**。代码与 Ping 完全同构（`dnsTask` + `guard !Task.isCancelled` + `cancelDNSQuery` 复位 + 同一执行器协作式取消）；按 captain 口径标注「代码同构」，待人工补一张或 §8.3 裁决 |
| AU2-03.8 三轮「开始→取消→再开始」 | PASS | 实施方记录 3 轮均 idle=1 / cancel=0 / 测试中=0（QA 未独立复跑，见 §5） |
| AU2-03.9 切页不残留 `isTestingConnectivity` | PASS | `12-page-switch-return`：测试中切总览、2.2 s 后返回，按钮为「开始连通性测试」；代码 `onDisappear` + 轮次号 `defer` 双保险 |
| AU2-03.10 无 `Task.sleep`/`usleep` 冒充 | PASS | `git diff 054f71a` 新增行扫描命中 **0**（生产代码；测试内允许） |

### 2.4 NR-01 提权白名单（12 条）— 12 PASS

独立探针（`/tmp` 独立 SwiftPM 包依赖本包，直调 `validatePrivileged` / `privilegedScript` / `runPrivilegedBatch`；无授权框、不执行系统命令）：**45/45 PASS**。

| 判据 | 状态 | 证据 |
|---|---|---|
| NR-01.1 `.ping6` 存在且只读 | PASS | 集合断言 + 探针 `ping6` 提权路径 → `toolNotAllowed` |
| NR-01.2 `.ipconfig` 提权 + 2 正例 | PASS | 探针 2/2 allowed |
| NR-01.3 ipconfig 5 负例 | PASS | 探针 6/6（`en100`、`Manual`、`en0;id`、`getpacket` 等）→ `invalidArgument` |
| NR-01.4 `.route` 提权 + 4 CIDR×utun + default | PASS | 探针 5/5 allowed；CIDR 为 4 项 `Set` 等值，`enX/utunX` 整串锚定 |
| NR-01.5 route 7 负例 | PASS | 探针 9/9（`en0`、`10.0.0.0/8`、`0.0.0.0/0`、`utun100`、缺 `-interface`、`;` 注入、具体主机 IP、`-host`、`flush`）→ `invalidArgument` |
| NR-01.6 killall 三组放行 | PASS | 探针 3/3 |
| NR-01.7 killall 5 负例 + 既有断言 | PASS | 探针 6/6（`-9`、`-KILL`、`launchd`、`Finder`、多参、大小写）；`CoreLogicTests` 既有断言全绿 |
| NR-01.8 networksetup 2 放行 / 3 拒绝 | PASS | 探针 2 放行（含 `USB 10/100/1000 LAN`）+ 4 拒绝 |
| NR-01.9 拒绝在构建阶段、批次未提交 | PASS | `privilegedScript` 抛 `invalidArgument`；`runPrivilegedBatch` 直接抛错；探针前后 osascript **新增 0** |
| NR-01.10 白名单增量恰 2 项、无任意执行工具 | PASS | 与 `054f71a` 差集 = `{ipconfig, route}`；`SystemTool` 无 `sh/bash/zsh/osascript` |
| NR-01.11 前置校验（`\n`/`\0`/超长） | PASS | 探针 3/3 |
| NR-01.12 测试无需 root / 无授权框 / 无真实网络 | PASS | `swift test` 全程无提示；纯函数断言；osascript 前后差集 = 0（本机另有其它会话的 osascript，故用差集） |

---

## 3. 本批 public API 增量（供 Batch 2 复用的接口面）

- NR-01：`SystemTool.ping6` / `.ipconfig`；`privilegedAllowed` 增 `.ipconfig`/`.route`；`InputValidator.isValidBSDDevice` / `isValidTunnelInterface` / `isRepairRouteCIDR` / `repairRouteCIDRs`；`SafeProcessRunner.allowedKillallArguments`；`isValidIPv6` 新增 scoped 拒绝语义（`%`）。
- AU2-03：`ToolboxStore.cancelConnectivityChecks()`；`ToolboxStore.init(connectivityFetcher:)`（测试接缝）。
- AU2-02：**无**（`CancellationBox`、`installReader`、`onStart` 均 private/internal）。

范围红线核对：仓库内**不存在** `NetworkDiagnosticsService.swift` / `NetworkRepairService.swift` / `NetworkRepairSection.swift` / `NetworkDiagnosticsModels.swift`；`dnsQuery` 签名与 `testPublicDNS()` 口径未被提前改（ND-02/ND-01 未越界）；`Package.swift` 无外部 `.package(`。

---

## 4. AU2-04 只读核对（归属 captain，非 QA 判决）

| 判据 | 快照（HEAD `25470fe`） | 说明 |
|---|---|---|
| AU2-04.1 `pyc/dmg` 在索引 = 0 | **0** ✅ | |
| AU2-04.2 QA `logs/` 在索引 = 0 | **0** ✅ | |
| AU2-04.3 `docs/qa-v090/data/compare-*` 在索引 = 0 | **80** ❌ | 仍未 `git rm --cached`；例：`compare-20261221-010358/Wi-Fi.after.norm`（最近触及仍为 `0841a14`） |
| AU2-04.4 `.gitignore` 7 条规则 | **7/7** ✅ | 目录级尾斜杠形式 |
| AU2-04.5 阻断实测 | ✅ | 用 `git check-ignore -v --no-index` 对 ACC 的 6 个探针路径逐一验证（不创建文件）：6/6 命中对应规则 |
| AU2-04.6 移出索引 ≠ 删本地 | ✅（有 1 点需知悉） | 6 个 `.dmg`、`docs/qa-v090/{baseline,after,logs}` 本地均在；4 个 `__pycache__/*.pyc` 本地已不存在（可再生成，非 QA 证据） |
| AU2-04.7 报告指针不破 | ✅ | `docs/qa-v090-report.md:10` 已改为「本地留存于 docs/qa-v090/baseline/，按 AU2-04 不入库」 |
| AU2-04.8 构建不被规则误伤 | ✅ | DMG 构建后 `git status` 无新增（`dist/*.dmg` 已忽略） |
| AU2-04.9 `.git` 体积只记录 | `170 MB` | 不设瘦身目标（ACC A4） |

原始输出：`data/au2-04-index-snapshot.txt`。

---

## 5. 缺陷与建议

| ID | 级别 | 状态 | 说明 |
|---|---|---|---|
| **F1** | ~~P0~~ | **已修复并复验** | `25470fe` 在 `isValidIPv6` 拒绝 `%`，新增 `ScopedIPv6RejectTests`。复验：Core 矩阵 6/6 符合预期、探针 16/16、UI（0.9.1）红框 + 禁用、`gates-batch1` 全绿 |
| **F2** | P1 | 部分关闭 | `.7` 已修；**`.3` 仍有 80 个 `compare-*` 在索引**（captain 执行 `git rm --cached 'docs/qa-v090/data/compare-*'` 即可） |
| **F3** | P1（证据） | 仍开 | `AU2-03.7` DNS 取消缺运行中截图；代码与 Ping 同构，按 captain 口径标 PARTIAL |
| F4 | P3（覆盖） | 仍开 | AU2-01.5 的「3 值行」「无统计行兜底」无仓库内单测（QA 探针已覆盖、行为正确） |
| F5 | P3（文案） | 仍开 | Ping 说明仍写「`/sbin/ping`」未提 IPv6 走 `ping6`（0.9.1 截图可见） |
| F6 | P3（限制） | 仍开 | `CancellationBox.cancel()` 只发 SIGTERM；忽略 SIGTERM 的子进程需等超时（ping/dig 均响应，无实际影响） |

环境提示（不构成产品缺陷）：本机存在其它会话的 `osascript` 进程，`NR-01.9/.12` 的「osascript = 0」按**探针前后差集**判定（新增 0）；AU2-02 计时在 `loadavg 11–18` 下仍全部达标。

---

## 6. 未取证 / 交接

1. **AU2-03.7（DNS 取消）**：缺运行中截图；代码同构已逐行核对。待补一张或 §8.3 裁决。
2. **AU2-03.8（三轮连跑）**：采用 `docs/qa-v100/au2-03-t3/README.txt` 的实施方记录，QA 未独立复跑（共享桌面交互不可控）。
3. **AU2-04.5**：采用 `git check-ignore`（不落盘）验证，等效于「造探针看 `git status`」，且不污染工作区。
4. 可见面证据归属：AU2-01.7/.8 由 QA 在 0.9.1 构建亲自取证；AU2-03.5/.6/.9 为实施方截图 + QA 核对（sha256 清单见 `data/au2-03-ui-evidence-manifest.txt`）。

---

## 7. 复现命令

```bash
# 门禁（G1 构建/0 warning、G2 全量测试、G4 探针、G5 静态、G6 20 轮稳定性）
bash docs/qa-v100/scripts/gates-batch1.sh            # 约 6–8 分钟；--skip-dmg 可跳过 DMG

# 单独复跑
bash docs/qa-v100/scripts/static-checks-batch1.sh     # 43 条静态契约
bash docs/qa-v100/scripts/nr01-probe.sh               # NR-01 45 条正反矩阵（/tmp 独立包）
bash docs/qa-v100/scripts/ping6-probe.sh              # AU2-01 真机 ::1 + 解析回归 + 非法输入
bash docs/qa-v100/scripts/process-probe.sh docs/qa-v100/data/au2-02-timeout.tsv   # AU2-02 计时 TSV

# 关键单测
swift test --filter 'IPv6PingRoutingTests|ScopedIPv6RejectTests|ProcessRunnerStressTests|NetworkRepairWhitelistTests|V100NetworkDiagnosticsTests'
```

---

## 8. 证据索引

| 类型 | 路径 |
|---|---|
| 预置用例 | `docs/qa-v100/checklist-batch1.md` |
| 门禁日志（不入库） | `docs/qa-v100/logs/20261221-063822/`（`gate-summary.txt`、`release-build.log`、`build.log`、`test.log`、`static.log`、`nr01-probe.log`、`ping6-stdout.log`、`grep-batch1.txt`、`loop-1..20.log`）；F1 修复前 `logs/20261221-062749/` |
| 数据 | `data/au2-01-invalid-ipv6.txt`、`data/au2-02-timeout.tsv`、`data/au2-03-core-evidence.txt`、`data/au2-03-ui-evidence-manifest.txt`、`data/au2-04-index-snapshot.txt`、`data/gate-summary-final.txt` |
| 截图（0.9.1，各带 `.txt` 铭牌） | `shots/au2-01-ipv6-ping-0.9.1-1440x900-light.png`、`shots/au2-01-invalid-scoped-ipv6-1440x900-light.png` |
| 实施方 UI 证据（QA 已核对） | `docs/qa-v100/au2-03-t3/`（`09b`/`10b`/`f02`/`f03`/`12` + `.ax` + `README.txt`） |
| QA 脚本 | `docs/qa-v100/scripts/{gates-batch1,static-checks-batch1,nr01-probe,ping6-probe,process-probe}.sh` |

---

## 9. 最终结论

| 项 | 结论 |
|---|---|
| AU2-01 IPv6 Ping | **PASS**（9/9，含 scoped 拒绝；P0 已解除） |
| AU2-02 子进程执行器 | **PASS**（10/10） |
| AU2-03 去重/并发/取消 | **有条件 PASS**（9 PASS + DNS 取消证据缺口） |
| NR-01 白名单 | **PASS**（12/12） |
| AU2-04（captain） | 只读快照：8 项达成，**`.3`（80 个 compare 索引）待清** |
| 门禁 | G1–G5 全绿；289/289；0 warning；DMG VALID |

**Batch 1 判定：有条件通过。** P0 判据全部满足，v0.9.1 具备发版条件；两条条件项（AU2-03.7 截图/裁决、AU2-04.3 索引清理）不涉及代码行为，完成后 Batch 1 五项即可完整收口。
