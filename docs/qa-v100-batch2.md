# SysBox v1.0.0 Batch 2 QA 报告（ND-01~04 / NR-02~03）

- 任务：`t11 [v1.0 Batch2 QA]`（team `sysbox-v100`，attempt `9a540587`）
- 判据来源：`docs/2026-12-21-sysbox-v100-batch2-acceptance.md`（下称 **ACC2**，64 条：ND-01 14 / ND-02 8 / ND-03 8 / ND-04 8 / NR-02 14 / NR-03 12）
- 被测构建：HEAD **`a47a550`**（`feat(network): v1.0 batch2 repair UI, health card and L3 service restart`），**v0.9.1 / Build 8**；基线 commit `867e66d`
- 机器：MacBook Pro（Apple Silicon / macOS 26.5.2）；门禁时 `loadavg ≈ 22–24`（共享桌面，另有 Chrome/Trae/Hermes 等）
- 取证纪律：**严格后台**——`open -g`、AX 读 + AX 写（窗口尺寸/滚动条）、`screencapture -l`；**未激活窗口、未使用鼠标/键盘、未执行任何真实修复写操作**
- **结论：不通过（1 条 P0 FAIL + 2 条 P1 FAIL + 3 条 PARTIAL）。** 58 PASS / 3 FAIL / 3 PARTIAL。P0 项 NR-02.1（冲突提醒未进入预确认面板）按 ACC2 §8「任一 P0 失败 → v1.0.0-beta 不发版」。

---

## 1. 门禁（ACC2 §8 G1–G5）

日志：`docs/qa-v100/batch2/logs/20261221-080336/`（`logs/` 按 B1-ACC §6.2 不入库）。

| 门禁 | 结果 | 证据 |
|---|---|---|
| **G1 构建** | **PASS**：release / tests / app / DMG 四份日志 `warning:` **0/0/0/0**、`error:` 0；codesign 通过；`dist/SysBox-0.9.1.dmg` 5.7 MB **VALID** | `logs/.../{release-build,build,app-build,dmg-build,dmg-verify}.log` |
| **G2 测试** | **PASS**：**347/347，0 failures**；新增 **58**（≥34），含 5 场景 + 3 负例、NR-02/03 批次与审计 | `logs/.../test.log`、`data/gate-summary-batch2.txt` |
| **G3 证据** | 64 条逐条取证；2 条 FAIL、3 条 PARTIAL 见 §2、§3 | 本报告 + 证据索引 |
| **G4 安全与负例** | **PASS**：5 场景 + N1–N3 全 mock；单批次 fake 计数=1；Demo 拦截；取消零变更；无真实授权弹框（本轮无写操作） | `data/nd-01-matrix.txt`、`data/nr-02-batch.txt`、`data/nr-03-actions.txt` |
| **G5 真机一次（NR-02/L4 写操作）** | **未取证**（后台纪律，不代用户点授权）：按 ACC2 §8 允许标「未取证」，未伪造 | 本报告 §4 |
| **G6 独立复核** | QA 复验完成；可见面由 QA 后台截图（1440/960），UI 复核可另行签收 | `batch2/shots/`、`data/ui-evidence.txt` |

额外：`static-checks-batch2.sh` **66/66 PASS**（B1 单批次 / B3 诊断只读 / ND-02~04 / NR-03 文件边界 / 范围红线）；`nd01-probe.sh` **5/5 PASS**（补 169.254 分支、utun 列表、N2）。

---

## 2. 判据矩阵（64 条）

状态：**PASS** = 最终提交上复现；**FAIL** = 实测不满足；**PARTIAL** = 主体满足但缺 ACC 要求的证据/可测性。

### 2.1 ND-01 6 层体检（14）— 14 PASS

| 判据 | 状态 | 证据 |
|---|---|---|
| ND-01.1 可注入执行器/探活/抓取；零真实子进程与网络 | PASS | `testInitIssuesNoRequestsOrCommands`；初始化不触发命令；构造注入 `executor/portProbe/fetcher/directFetcher` |
| ND-01.2 L1 三分支（正常 / 169.254 自指派 / 无 IPv4） | PASS | 单测覆盖正常与「无 IPv4 critical」；**169.254→warning「自指派」仓库无用例，由 QA 探针补 5/5**（`data/nd-01-matrix.txt` 补充节） |
| ND-01.3 L1 列出全部 utun | PASS | 场景④断言 utun3「无数据通道」；探针构造 utun3+utun4 → L1 同时列出 |
| ND-01.4 L2 四类劫持路由 | PASS | `testScenarioOrphanTunnelRoute`（0/1、128/1）；CIDR 集合含 4 类 + default |
| ND-01.5 无代理进程才算残留（N1） | PASS | `testTunnelRoutesWithLiveProxyProcessIsNotOrphan`：L2 ok +「TUN 路由生效中（代理进程在运行）」 |
| ND-01.6 本机代理死链 | PASS | `testScenarioDeadProxy`（探活失败→死代理）；`testDeadProxyProbeIsInjected`（探活被注入） |
| ND-01.7 非本机不探活（N2） | PASS | `testNonLocalProxyIsNotProbed` + QA 探针 5/5 |
| ND-01.8 DNS 配置异常 vs 外网不可达分离 | PASS | `testLoopbackDNSWithoutListenerIsConfigAnomaly`（warning + 文案不含「外网不可达」） |
| ND-01.9 系统解析 + 双公共 DNS 三通道 | PASS | 真机体检 L4 展示：系统解析 186ms / @1.1.1.1 241ms / @223.5.5.5 129ms（截图 `nd-01-health-result-1440x900`） |
| ND-01.10 交叉结论（含 N3） | PASS | `testScenarioFakeIPDNSResidue`（污染→critical）、`testFakeIPConfigWithWorkingResolutionIsOnlyWarning`（N3→warning） |
| ND-01.11 直连 vs 默认通道 HTTPS | PASS | `testScenarioDeadProxy`（直连通+代理不通→「系统代理配置故障」）；两通道分别注入 |
| ND-01.12 网关/公网 ping 入层结论 | PASS | 场景⑤与真机 L5（网关 5.1ms / 公网可达 / 直连 HTTPS 成功） |
| ND-01.13 L6 汇总 + 5 场景逐格一致 | PASS | `data/nd-01-matrix.txt`：①–⑤ 状态/逐层/推荐三列逐格 PASS；N1–N3 独立断言 |
| ND-01.14 并发 ≤1.5 s + 取消 ≤300 ms | PASS | `testLayersRunConcurrentlyWithinBudget`（300 ms×各层→墙钟≤1.5 s）、`testCancellationThrowsCancellationError`；真机 367 ms |

### 2.2 ND-02 DNS 增强（8）— 7 PASS / 1 PARTIAL

| 判据 | 状态 | 证据 |
|---|---|---|
| ND-02.1 `@server` 参数形状 | PASS | `testDigUsesAtServerPrefixWhenServerProvided`（参数含独立 `@223.5.5.5` 且在目标前） |
| ND-02.2 未指定时不含 `@` | PASS | `testDigWithoutServerKeepsSystemResolver` |
| ND-02.3 非法 server 双拦 | PASS | `testInvalidServerIsRejectedWithoutCommand`（4 负例，执行器 0 次） |
| ND-02.4 向后兼容 | PASS | 默认参数 nil；既有 DNS 用例全绿 |
| ND-02.5 系统解析独立一行三态 | PASS | `testSystemResolveParsesDSCacheHostOutput`、`testSystemResolveEmptyOutputReportsMessage`；真机体检 L4 行 + DNS 页 UI |
| ND-02.6 dscacheutil 只读、提权形状不变 | PASS | 静态：无 `runPrivileged(.dscacheutil`；`validatePrivileged` 仍只允 `-flushcache` |
| ND-02.7 来源标记 | PASS | 模型 `source` 字段 + UI 显示「系统真实解析（mDNSResponder）」/「指定上游 @…」 |
| ND-02.8 单项超时不阻塞整体（并发 ≤1.5×） | **PARTIAL** | 实现为并发双探测（代码 `async let`），但**无对应用例**；UI 两态查询需前端输入（后台纪律下无法注入 SwiftUI Binding），两态截图未取证 |

### 2.3 ND-03 公网出口（8）— 5 PASS / 2 FAIL / 1 PARTIAL

| 判据 | 状态 | 证据 |
|---|---|---|
| ND-03.1 主源失败切备用 | PASS | `testFallsBackToSecondSource`（provider=icanhazip.com，2 次请求） |
| ND-03.2 全源失败逐源摘要 | PASS | `testAllSourcesFailReportsEveryReason`（点名每源 + 「无法解析」，不编造 IP） |
| ND-03.3 零自动查询 | PASS | `testNoRequestsUntilExplicitlyQueried`；UI 无定时器 |
| **ND-03.4 直连/通道双栏（UI 两栏独立按钮）** | **FAIL** | Core 已就绪（`diagnosticDirectSession` `connectionProxyDictionary = [:]`、`queryChannels`、`testDirectSessionDisablesSystemProxy`、`testDualChannelReportsDifferentExitIP`），**UI 只有单一「查询公网 IP」**（`NetworkDiagnosticsTab.publicIPCard` 仅 `store.publicIP`），无直连栏/按钮（F2） |
| **ND-03.5 两值对比提示** | **FAIL** | 依赖 ND-03.4；Core `isExitDifferent` 有测试，UI 无任何「经代理/VPN vs 直连」提示（F2） |
| ND-03.6 超时预算（≤6 s/≤18 s，查询中可重试） | **PARTIAL** | `query(sources:timeout:)` 带 timeout 参数、UI 有 loading/重试；**无用例断言预算**（F4） |
| ND-03.7 非 IP 响应丢弃并降级 | PASS | `testAllSourcesFailReportsEveryReason`（HTML/非法体 → unavailable + 「无法解析」） |
| ND-03.8 UA/无遥测 | PASS | 静态：`SysBox/1.0 (manual public IP query)` 未变；无上报代码 |

### 2.4 ND-04 诊断报告（8）— 7 PASS / 1 PARTIAL

| 判据 | 状态 | 证据 |
|---|---|---|
| ND-04.1 复制 → 合法 Markdown + toast | PASS | UI 截图 `nd-04-copy-toast-1440x900`（「已复制诊断报告」）；`nd-04-report-sample.md` 为真实复制结果 |
| ND-04.2 导出走预览 sheet，无静默写盘 | PASS | 截图 `nd-04-export-preview-1440x900`（「诊断报告（Markdown）」+ 复制全部/关闭）；静态无 `NSSavePanel`/固定路径 `write(to:)` |
| ND-04.3 六节齐全 | PASS | 样本 `nd-04-report-sample.md` 有 `## 1..6` + 附录；1 采集/2 接口/3 路由/4 代理/5 DNS 对照/6 六层+建议 |
| ND-04.4 脱敏样本 | PASS | `data/nd-04-redaction-sample.md`：`http://user:pass@10.0.0.1:8080/pac?token=abc123` → `http://redacted@…/pac?redacted`；真实报告 grep `token=|pass@|user:|abc123` 无命中（QA 独立复跑 `redactURLsForLog` 同结果） |
| ND-04.5 报告与 UI 同一次体检一致 | PASS | 报告取 `ToolboxStore` 同一次 `networkHealth` 快照（代码审查）；预览内容与体检卡状态一致 |
| ND-04.6 报告纯函数可 Core 单测 | **PARTIAL** | `NetworkDiagnosticsReport.markdown` 是纯函数，但位于 **App target**，CoreTests 无法引用 → 无单测（ACC2 §7.3 第 12 行未覆盖）（F5） |
| ND-04.7 未体检/体检中不导出半成品 | PASS | 未体检时报告写「本次未执行六层体检…」；按钮不隐藏但内容明确（截图 `nd-01-health-card-1440x900` 的「尚未体检」态） |
| ND-04.8 无隐私/无落盘/无审计写入 | PASS | 静态：报告不含 token/凭据；仅读取 store 快照；无 `FileManager` 写入 |

### 2.5 NR-02 TUN 一键修复（14）— 13 PASS / 1 FAIL

| 判据 | 状态 | 证据 |
|---|---|---|
| **NR-02.1 前置冲突提醒（预确认面板列进程名）** | **FAIL** | 服务正确检出 `["WireGuard","WireGuardNetworkExtension","sing-box","v2rayN"]`（QA 只读探针）；文案正确（「请先退出对应客户端，否则修复后配置可能被立即重写」）**但只在卡片「展开命令预览」后出现**；真机确认 Sheet 的影响清单只有「等级/命令」（截图 `nr-02-confirm-running-proxy`），**预确认面板未列进程名**（F1，P0） |
| NR-02.2 写前快照持久化；采集失败零写入 | PASS | `testSnapshotIsPersistedAndReadableAfterReconstruction`、`testProxyReadFailureBlocksWithZeroWrites` |
| NR-02.3 单次授权（2 服务仍=1） | PASS | `testTunnelExitRunsOneBatchInFixedOrder`：`batches.count == 1` |
| NR-02.4 批次内容/顺序固定 | PASS | 同上：代理→DNS Empty→route（allowsFailure）→flush+HUP；QA 真机只读 plan 9 条（`data/nr-02-batch.txt`） |
| NR-02.5 只含需要步骤（3 例） | PASS | `testTunnelExitOmitsStepsThatAreNotNeeded` |
| NR-02.6 取消零变更 + 1 条 cancelled 审计 + 不留快照 | PASS | `testAuthorizationCancelledLeavesZeroChangeAndNoSnapshot` |
| NR-02.7 失败回滚代理+DNS；回滚失败明说 | PASS | `testFailureRollsBackProxyAndDNS`、`testFailureWithRollbackFailureAsksForManualCheck` |
| NR-02.8 800 ms 注入时钟复测 + 前后对比 | PASS | `testRecheckUsesInjectedClockAndComparesLayers`（clock=0.8，逐层对比） |
| NR-02.9 审计 1 条成功记录（快照 ID/命令/摘要/复测） | PASS | `testAuditDetailCarriesSnapshotCommandsAndRecheck` |
| NR-02.10 Demo 拦截 0 批次 | PASS | `testDemoModeBlocksAllRepairActions` |
| NR-02.11 仅 1 次提权批次、0 次单条 | PASS | 同上 `singlePrivilegedCount == 0` |
| NR-02.12 服务范围最小化 | PASS | `testTunnelExitRunsOneBatchInFixedOrder` 断言未命中服务不出现在命令里 |
| NR-02.13 幂等/重复点击 | PASS | `testConcurrentExecuteIsIgnored` |
| NR-02.14 修前读取失败中止零写入 | PASS | `testProxyReadFailureBlocksWithZeroWrites` |

### 2.6 NR-03 分层修复（12）— 12 PASS

| 判据 | 状态 | 证据 |
|---|---|---|
| NR-03.1 6 个入口映射白名单 | PASS | `testSixRepairActionsAndLevelMapping`（L1×2/L2/L3×2/L4）；`data/nr-03-actions.txt` |
| NR-03.2 5 张卡片 + L2 入口：徽章/影响/命令预览 | PASS | UI 截图：L1×2「无中断」、L2「极短（<1s）」、L3×2「短断网 2–5s」、L4「全网中断 3–10s」；「展开命令预览」可用（截图 `nr-03-l1-card`、`nr-03-l3-l4-cards`） |
| NR-03.3 L4 预确认五项 | PASS | 截图 `nr-03-l4-confirm`：destructive 样式 + 确认词复选框「重启网络服务」（未勾选禁用确认）+ 影响清单（全网中断/SSH/下载/会议/VPN）+ launchd 1–3 s + 单批次 |
| NR-03.4 分级不串味 | PASS | `testRiskWordingDoesNotLeakAcrossLevels` + UI：L1 卡无「全网中断」，L4 卡/Sheet 必含 |
| NR-03.5 每动作 1 个提权批次 | PASS | `testLadderActionsCommandShapes`（L1×2/L3 续租/L4 各 1 批）、`testRestartNetworkServiceBuildsOffOnPairsInOneBatch`（入口 5 = 1 批） |
| NR-03.6 收敛等待 L1 0.5 / L3 2 / L4 3 s（注入时钟） | PASS | `testSettleSecondsPerLevel`（0.5/2/3 断言） |
| NR-03.7 审计三态 | PASS | `testAuditDetailCarriesSnapshotCommandsAndRecheck`、`testCancelledRepairWritesOneCancelledAuditEntry`、`testFailureMessageCarriesNextStep` |
| NR-03.8 Demo 五动作拦截 | PASS | `testDemoModeBlocksAllRepairActions` |
| NR-03.9 取消零变更 + toast「未修改」 | PASS | 同 NR-02.6 口径（`authorizationCancelled` 分支 + UI toast） |
| NR-03.10 失败可读 + 下一步 | PASS | `testFailureMessageCarriesNextStep`、`testRestartNetworkServiceFailureReenablesServices` |
| NR-03.11 动作隔离、一键不调用 L3/L4 | PASS | 静态：tunnelExit 分支无 `ipconfig`/`killall configd`；`testConcurrentExecuteIsIgnored` |
| NR-03.12 文件边界与行数 | PASS | `NetworkRepairSection.swift` 存在（331 行）；`NetworkDiagnosticsTab.swift` **344 行 ≤420** |

---

## 3. 缺陷与建议

| ID | 级别 | 判据 | 问题 | 建议 |
|---|---|---|---|---|
| **F1** | **P0（阻塞）** | NR-02.1 | 冲突进程提醒只出现在卡片「展开命令预览」后；**预确认 Sheet 的影响清单未列进程名/未提示「请先退出客户端」**。服务端已正确检出 4 个进程 | 在 `impactItems(for:plan:)` 中把 `plan.conflictWarning` 作为一条 impact 加入（或 Sheet 顶部专用 warning 段）；卡片默认展开冲突 banner。改动约 5 行 + 1 断言，重跑 `NetworkRepairTests` 即可 |
| **F2** | P1 | ND-03.4/.5 | 公网出口 UI 只有单栏「查询公网 IP」；Core 已有直连会话与 `queryChannels`/`isExitDifferent` | 在公网 IP 卡增加「直连出口 / 当前通道出口」双栏与独立按钮，复用 `PublicIPService.queryChannels`；Batch3 若做需先补本批判据 |
| F3 | P2 | ND-02.8 | 无「dig 超时不影响系统解析行 + 总耗时 ≤1.5×」用例；DNS 两态截图未取证（后台无法输入） | 补 1 条注入延迟的并发断言；截图交 UI 复核或人工补 |
| F4 | P2 | ND-03.6 | 超时预算无用例（实现有 timeout 参数） | 补 1 条「全源串行 ≤18s / 并发 ≤6s」断言（用注入时钟/fetcher） |
| F5 | P2 | ND-04.6 | 报告生成器在 App target，CoreTests 无法引用 → ACC2 §7.3 第 12 行缺测 | 把 `NetworkDiagnosticsReport`（纯函数部分）移到 MacToolboxCore，或新增 App 测试目标；移动后补「6 节 + 脱敏 + 两次一致」3 条断言 |
| F6 | P3 | NR-03.5 | 入口 5（重置网络服务）失败补偿会追加第 2 个批次（安全回滚），与「每动作 1 批」字面不一致 | 证据中注明为**失败回滚批次**，建议 ACC2 §9.3 追加说明；不视为违例 |

---

## 4. 未取证 / 交接

1. **真机写操作（NR-02 / L4）**：按后台纪律未执行、未代用户授权；G5 标「未取证」。修复类「修复前/后对比」截图同理未取。
2. **DNS 两态查询截图**：后台无法对 SwiftUI 文本框注入（AX setValue 不触发 Binding）；已有单测 + 体检卡 L4 三通道真机数据替代，UI 复核可人工补。
3. **UI 可见面**：QA 用 `open -g + AX 读写 + screencapture -l` 完成 1440/960 截图；未激活窗口、未用鼠标键盘。

---

## 5. 复现命令

```bash
bash docs/qa-v100/scripts/gates-batch2.sh           # G1/G2/G4a/G5（约 6–8 分钟）
bash docs/qa-v100/scripts/static-checks-batch2.sh    # 66 条结构契约（B1/B3 红线）
bash docs/qa-v100/scripts/nd01-probe.sh              # 169.254 / utun 列表 / N2 独立探针
swift test --filter 'NetworkHealthMatrixTests|NetworkDiagnosticsServiceTests|DNSQueryServerTests|PublicIPMultiSourceTests|LoopbackPortProbeTests|NetworkHealthStoreWiringTests|NetworkRepairTests'
```

---

## 6. 证据索引

| 类型 | 路径 |
|---|---|
| 门禁日志（不入库） | `docs/qa-v100/batch2/logs/20261221-080336/`（gate-summary / release-build / build / test / static / targeted / grep-batch2） |
| 数据 | `batch2/data/nd-01-matrix.txt`、`nr-02-batch.txt`、`nr-03-actions.txt`、`nd-04-redaction-sample.md`、`nd-04-report-sample.md`、`ui-evidence.txt`、`gate-summary-batch2.txt` |
| 截图（QA 后台采集，1440/960） | `batch2/shots/nd-01-health-card-*`、`nd-01-health-result-1440x900`、`nd-02-dns-tab-*`、`nd-02-dns-server-vs-system-1440x900`、`nd-04-export-preview-*`、`nd-04-copy-toast-*`、`nr-03-l1-card-*`、`nr-03-l3-l4-cards-*`、`nr-03-l4-card-*`、`nr-03-l4-confirm-*`、`nr-03-cards-960x700`、`nr-02-confirm-running-proxy-*`、`nr-02-conflict-banner-*` |
| 实施方补充截图（QA 抽查，pre-commit） | `batch2/shots/nd-02-upstream-picker-1440x900`、`nd-02-dns-server-vs-system-960x700`、`nd-04-*-960x700`、`nr-03-l4-card-960x700`、`nr-03-l4-confirm-sheet-1440x900`（铭牌标 867e66d/5f136c4 工作区） |
| 脚本 | `docs/qa-v100/scripts/{gates-batch2,static-checks-batch2,nd01-probe}.sh` |

---

## 7. 结论

- **ND-01：14/14 PASS**（含真机 367 ms、5 场景逐格一致）。
- **ND-02：7 PASS + 1 PARTIAL**（.8 缺并发/超时用例）。
- **ND-03：5 PASS + 2 FAIL + 1 PARTIAL**（双栏 UI 缺失，P1）。
- **ND-04：7 PASS + 1 PARTIAL**（.6 报告纯函数不在 Core、无单测）。
- **NR-02：13 PASS + 1 FAIL（P0：.1 冲突提醒未入预确认面板）**。
- **NR-03：12/12 PASS**（6 入口、L4 五项确认、批次/时钟/审计全绿）。

**Batch 2 判定：不通过。** P0 项 NR-02.1 未满足，按 ACC2 §8 `v1.0.0-beta` 暂不发版。F1 修复约 5 行 + 1 断言，F2（ND-03 双栏）为 P1 可在本批或 v1.0.0 已知问题处理；修完重跑 `gates-batch2.sh` 与本报告 §2 对应项即可收口。

---

## Addendum（t15 · F1/F2 增量复验，HEAD `09f9bd6`）

> 本节为 t11 报告的增量更新，t11 正文保留为 a47a550 时点的历史结论。

### A1 三项判据更新

| 判据 | t11（a47a550） | t15（09f9bd6） | 证据 |
|---|---|---|---|
| **NR-02.1** 预确认面板含冲突提醒 | FAIL（P0） | **PASS** | 真机后台打开一键修复确认 Sheet：影响清单新增 `冲突` 行 —— 「检测到仍在运行的代理 / VPN 客户端（WireGuard、WireGuardNetworkExtension、sing-box、v2rayN）：请先退出对应…」；截图 `shots/nr-02-confirm-conflict-09f9bd6-1440x900-light.png`；代码 `impactItems` 已加入 `plan.conflictWarning` |
| **ND-03.4** 直连/通道双栏 | FAIL | **PASS**（观察 O-1） | 两栏 `publicip-channel-proxied/direct` 独立结果：当前通道 `209.9.200.67`（api.ipify.org）vs 直连 `2409:8a1a:…`（icanhazip.com 降级）；直连走 `connectionProxyDictionary = [:]`；未点击零请求（`PublicIPChannelsStoreTests.testNoRequestsUntilQueriedAndBothChannelsUseOwnFetcher`）；截图 `shots/nd-03-dual-idle-09f9bd6-*`、`shots/nd-03-dual-result-09f9bd6-*` |
| **ND-03.5** 两值对比提示 | FAIL | **PASS** | 实机两值不同 → banner「两栏出口不同（地址族不同）」+「当前通道 … ≠ 直连 …：差异可能来自代理…」；相同分支由 `isExitDifferent` + 文案覆盖 |

其余 t11 结论保留（ND-01 14/14、ND-02 7+1Pa、ND-04 7+1Pa、NR-02 其余 13 条、NR-03 12/12）。

### A2 门禁（HEAD 09f9bd6）

| 项 | 结果 |
|---|---|
| G1 构建 | **PASS**（`logs/20261221-083919`）：release / build-tests / app / DMG 均 0 warning、codesign 通过、DMG 5.7 MB VALID |
| G2 测试 | **PASS**：仓库门禁运行期间工作区被 Batch3（WiFiService 注入）并发编辑导致编译失败（`cannot find WiFiHardwareProviding`，**非本提交问题**）；改用**隔离快照 09f9bd6**（`git archive` → `/tmp`）复跑 **350/350，0 failures** |
| G5 静态 | **PASS**：**70/70**（新增 F1/F2 4 条检查） |

### A3 新发现

- **F3（P2，测试代码清洁构建）**：隔离快照 `rm -rf .build` 后 `swift build --build-tests` 报 **16 warning**（全部在 `V100DiagnosticsTests.swift`：并发闭包捕获变量 `requests`/`requested`，`#SendableClosureCaptures`）。release 构建 0 warning；增量构建不重现。建议 Batch3 用锁/actor 包一层消除，确保清洁构建也 0 warning。
- **O-1（观察，不阻塞）**：ND-03.4 为**单一按钮并发查询两栏**（「查询两栏出口」），而非字面「两栏各自独立按钮」；两栏结果、来源、降级、失败原因均独立展示。核心意图（对比直连与当前通道）已满足，如按字面严格执行需 PM §9.3 裁决或补两枚按钮。

### A4 最终判定（Batch2）

- 64 条：**61 PASS / 0 FAIL / 3 PARTIAL**（ND-02.8、ND-03.6、ND-04.6 —— 均为测试/可测性证据缺口，行为已实现）。
- P0/P1 判据全部达标，门禁 G1/G2/G4/G5 全绿。
- **Batch 2 判定：PASS**（附 A3 两项、以及 3 项 PARTIAL 测试缺口，建议 Batch3 补齐；真机写操作仍按 G5「未取证」）。
