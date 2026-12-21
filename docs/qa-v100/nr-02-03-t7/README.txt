# NR-02 / NR-03 证据包（senior-developer / t7，2026-12-21）

范围：`Sources/MacToolboxCore/Services/NetworkRepairService.swift`（新增）+ `ToolboxStore(+Actions).swift` 接线 + `Tests/MacToolboxCoreTests/NetworkRepairTests.swift`（18 例）。
UI（`NetworkRepairSection.swift`、SBDiagTab 第 4 段）属 App 层，不在本任务范围（本批次 owner 规则：Core + Tests）。

## 判据对照（Batch2 验收 §5.5 / §5.6）
| 判据 | 实现 | 测试 |
|---|---|---|
| NR-02.1 前置冲突提醒 | `inspect` 只读 `ps -Ao comm=` 命中 `NetworkDiagnosticsService.proxyCoreProcessNames` → `plan.conflictProcesses` / `conflictWarning` | testTunnelExitRunsOneBatchInFixedOrder、testNoConflictProcessesMeansNoWarning |
| NR-02.2 写前快照持久化 | 检测阶段只读入内存；授权通过后 `ProxyRepository.appendSnapshot`（重建 repository 可读回），含 HTTP/HTTPS/SOCKS/PAC | testSnapshotIsPersistedAndReadableAfterReconstruction |
| NR-02.2/.14 预读失败中止 | `listServices`/`readConfigurations` 抛错 → `blockedReason`，`commands` 为空，execute 零批次 | testProxyReadFailureBlocksWithZeroWrites |
| NR-02.3/.11 单次授权 | 自建 `[PrivilegedCommand]`，只调 1 次 `runPrivilegedBatch`，0 次 `runPrivileged` | testTunnelExitRunsOneBatchInFixedOrder |
| NR-02.4 顺序 | 清代理 → `-setdnsservers Empty` → `route -n delete … utunX`(allowsFailure) → `dscacheutil -flushcache` + `killall -HUP mDNSResponder` | 同上 + nr-02-batch.txt |
| NR-02.5 只含需要步骤 | 无死代理/DNS 正常/无残留路由各自省略 | testTunnelExitOmitsStepsThatAreNotNeeded |
| NR-02.6 取消零变更 | 取消 → `cancelled`、0 命令、`loadSnapshots()` 数量不变、不复测；Store 写 1 条 `result=cancelled` + `degradedNotExecuted` 审计；toast 含「未修改」 | testAuthorizationCancelledLeavesZeroChangeAndNoSnapshot、testCancelledRepairWritesOneCancelledAuditEntry |
| NR-02.7 失败回滚 | 非零/超时 → 追加 1 个回滚批次（代理按快照回写 + DNS 回写修复前值 + 刷缓存），文案含回滚结论；回滚失败明说「请手动检查」 | testFailureRollsBackProxyAndDNS、testFailureWithRollbackFailureAsksForManualCheck |
| NR-02.8 复测 | 可注入 settle：L2 断言 0.8s；同一 Diagnosing 接口重跑；6 层逐层 before/after 对比 + changed；复测失败也展示 | testRecheckUsesInjectedClockAndComparesLayers |
| NR-02.9 审计字段 | Store 写 1 条：等级 + 快照 ID + 命令形状 + 修复前/后结论 + 回滚；privilege L2、authorization systemAuthorizationDialog | testAuditDetailCarriesSnapshotCommandsAndRecheck（detail 构造）+ Store 审计测试 |
| NR-02.10 / NR-03.8 Demo | Store `demoBlocked()`：5 个动作全部拦截、`runPrivilegedBatch` = 0 | testDemoModeBlocksAllRepairActions |
| NR-02.12 范围最小化 | 只命中服务的命令；未命中服务不出现 | testTunnelExitRunsOneBatchInFixedOrder |
| NR-02.13 幂等 | `beginExecution` 闸门：并发第二次返回 busy，只跑 1 批、只 1 个快照 | testConcurrentExecuteIsIgnored |
| NR-03.1 五动作映射 | flushDNSCache / clearDeadProxy / tunnelExit / renewDHCP(`ipconfig set enX DHCP`) / restartNetworkStack | testLadderActionsCommandShapes |
| NR-03.1 第 6 入口（t12） | `restartNetworkService`（L3）：遍历启用服务下发 `networksetup -setnetworkserviceenabled <svc> off` + `on`，成对同一批次；失败自动「重新启用」兜底 | testSixRepairActionsAndLevelMapping、testRestartNetworkServiceBuildsOffOnPairsInOneBatch、testRestartNetworkServiceArgumentsAreWhitelisted、testRestartNetworkServiceFailureReenablesServices |
| NR-03.2/.3/.4 卡片元数据 | `level.riskText`（无中断 / 极短→短断网→全网中断 3–10s）、`action.detail`、`sideEffects`、`confirmCheckTitle`（仅 L4）、`preview` | testRiskWordingDoesNotLeakAcrossLevels |
| NR-03.5 每动作 1 批 | 5/5 = 1 | testLadderActionsCommandShapes、testSettleSecondsPerLevel |
| NR-03.6 收敛时钟 | L1 0.5s / L2 0.8s / L3 2s / L4 3s，全部经注入 clock | testSettleSecondsPerLevel |
| NR-03.7 审计三态 | 成功/失败/取消各 1 条（Store） | testCancelledRepairWritesOneCancelledAuditEntry + auditDetail 用例 |
| NR-03.9 取消口径 | 同 NR-02.6 | 同上 |
| NR-03.10 失败可读 | 「网络未恢复，建议排查物理路由器 / 系统设置，或改用更重的修复等级」 | testFailureMessageCarriesNextStep |
| NR-03.1 白名单 | 5 个动作生成的全部命令逐个过 `SafeProcessRunner.validatePrivileged` | testEveryGeneratedCommandPassesPrivilegedWhitelist |
| L4 约束 | 严格三命令、顺序 configd → mDNSResponder → flushcache；configd `allowsFailure=false`、mDNSResponder `true` | testLadderActionsCommandShapes |
| NR-03.11 动作隔离 | tunnelExit 只含代理/DNS/路由/刷缓存，不调用 L3/L4 动作 | 代码 + testTunnelExitRunsOneBatchInFixedOrder |

## 复测依赖协议（与 ND-01 解耦）
`NetworkRepairDiagnosing.diagnose() -> NetworkHealthReport`；`NetworkDiagnosticsService` 一行扩展即符合。
`inspect(.tunnelExit)` 未传 `before` 时自动补采一次「修复前」体检（保证对比有基线）；其余动作由调用方传入，避免每次开卡片都跑 6 层。

## 构建铭牌
- 新增/修改：`Sources/MacToolboxCore/Services/NetworkRepairService.swift`、`Sources/MacToolboxCore/State/ToolboxStore.swift`（服务接线）、`Sources/MacToolboxCore/State/ToolboxStore+Actions.swift`（inspect/repair + ND-02 两个 Store 包装）、`Tests/MacToolboxCoreTests/NetworkRepairTests.swift`。
- 未 commit。测试：`swift test --filter NetworkRepairTests` = 22/22（含 t12 第 6 入口 4 例）。
- 全量 `swift test` = 347/347；release 与 build-tests 均 0 warning。
