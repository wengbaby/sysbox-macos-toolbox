# SysBox v0.8.1 Batch 1（AU-01~AU-10）QA 回归报告（t5）

> **增量复验（t9，2026-12-20 23:11）**：G2 缺项测试已补齐并全绿，**G2 转 PASS、发布阻断解除**。
> 最新结论与判据状态更新见 **§9 增量复验 addendum**（本文 §1–§8 保留为 t5 时点记录）。

- 时间：2026-12-20 23:00 (UTC+8)
- 被测构建：`9cc1ed1`（`docs(settings): drop removed field names from comment`），实现提交 `f1cce66`
- 版本：`Resources/Info.plist` = **0.8.1 / Build 5**；DMG `dist/SysBox-0.8.1.dmg`（5.3 MB，VALID）
- 机器：MacBook Pro `Mac14,6`（M2 Max / 96 GB / macOS 26.5.2）
- 判据来源：[acceptance v1.0 §4（89 条）](2026-12-20-sysbox-v081-acceptance.md)、门禁 §6–§7
- 约束：全程后台取证（`open -g`、AXPress、AX 属性读取、`screencapture -l`；不激活窗口、不发系统鼠标键盘事件）
- 工具与复跑：[docs/qa-v081/README.md](qa-v081/README.md)、[checklist.md](qa-v081/checklist.md)

## 1. 结论

**不通过（v0.8.1 不发版）**。行为面大体达标：构建 0 warning、216/216 测试全绿、DMG VALID、89 条判据中
**68 条通过、12 条部分、9 条未取证**，无「行为判据不通过」；但 **G2 冻结测试清单缺 5 项**
（acceptance §6.4「缺一项 G2 不通过」），叠加 **G3/G4 的取证缺口（AU05.1/.2/.7/.9、AU07.5/.7/.8、AU10.6）**
与 **AU08.5 口径冲突**，按 acceptance §7「任一 P0 门禁失败即不发版」判定不通过。

| 门禁 | 结果 | 关键实测 |
| --- | --- | --- |
| **G1 构建** | **PASS** | `swift build -c release` 与 `--build-tests` 均 **0 warning / 0 error**；`build_app.sh` 成功；`codesign --verify --deep --strict` OK |
| **G2 测试** | **FAIL（覆盖缺口）** | 216/216 通过（188 基线 + 28 新增 ≥24，数值达标）；但 §6.4 冻结清单缺 **#4、#14、#18、#19、#26** |
| **G3 证据** | **部分** | 静态/单测/截图齐全；9 条未取证（清单见 §6），AU05 进度不可观测，AU08.5 同值不成立 |
| **G4 负例** | **部分** | AU02.4–7、AU01.2、AU09.2、AU10.5 全部真实跑过；**AU05.1 的「后台 <100 ms 停止」未取证** |
| **G5 独立复核** | **FAIL** | QA 本报告不通过；AU05/AU08 可见面 UI 复核尚未有 verdict |

## 2. 证据目录

```
docs/qa-v081/
  logs/20261220-225122/gate-summary.txt   G1–G5 汇总（本报告引用）
  logs/20261220-225122/{build,release-build,test,app-build,codesign,dmg-build,dmg-verify}.log
  logs/static-ready-*.txt                 40 条静态断言（PASS=40 FAIL=0）
  logs/grep-AU*.txt                       代码审查类判据的检索命令与输出（缺输出不计入）
  data/au01-4mb-chinese.jsonl|.txt        >4 MiB 中文语料 + 切口偏移说明（mid-char=true）
  data/au05-cancel.tsv                    取消 UI 时延 + 三次扫描进度采样
  data/au05-completion-poll.txt           扫描完成轮询（含「跳过 1 个无权限目录」）
  data/au05-*.txt AU08-*.txt              AX dump（设置三页、传感器/电池 °F）
  data/au06-du.txt                        软链布局 du 原始输出 + ls -l
  data/au1x-negative.md                   AU-02/AU-09 负例对账（测试名 → 结论）
  shots/AU08-*.png|.txt                   °F 两页、设置页三页（含铭牌）
  shots/AU05-scan-done-skipped-1-*.png|.txt 跳过 1 个无权限目录
```

## 3. 门禁执行记录

```text
== G1a release 构建 ==            exit=0 w=0 e=0
== G1b 含测试构建 ==              exit=0 w=0 e=0  -> PASS
== G2 swift test ==               Executed 216 tests, with 0 failures (0 unexpected) in 5.467 s
                                  门槛 188+24=212 -> 数值 PASS；§6.4 清单 -> FAIL
== G3 app ==                      scripts/build_app.sh + codesign -> PASS
== G4 DMG ==                      dist/SysBox-0.8.1.dmg 5.3M, hdiutil verify -> PASS
== G5 静态 ==                     PASS=40 FAIL=0（40 条）-> PASS
```

静态断言覆盖：AU01.2/.3、AU02.4/.5/.6/.9/.10、AU03.1/.2/.5/.6、AU04.1/.4、AU05.4/.6、
AU06.1/.8、AU07.1–.4、AU08.1/.4/.5、AU09.1/.2、AU10.1/.2 —— 命令与输出见 `logs/static-ready-*.txt`。

## 4. 逐条判据（89 条）

图例：**通过 / 部分 / 未取证**（未取证不折算通过）。

### AU-01 审计日志 >4 MiB（9 条）

| 判据 | 结果 | 证据 |
| --- | --- | --- |
| AU01.1 | 通过 | `testTruncatedTailKeepsEntriesWhenCutSplitsAChineseCharacter`：尾部 300 条全读回 |
| AU01.2 | 通过 | 同用例：切口 mid-char，首残行丢弃、无 U+FFFD 混入 |
| AU01.3 | 通过 | `logs/grep-AU01.3.txt`：`load()` 无 `String(data:encoding:.utf8)`，改用 `String(decoding:)` |
| AU01.4 | 通过 | `testNoTruncationRoundTripsAllEntries`：500 条逐字段一致 |
| AU01.5 | **未取证** | 无「全部非法 JSON 行为 4 MiB」用例（§6.4 #4 缺失） |
| AU01.6 | 通过 | `testWindowStartingOnLineBoundary…(a)`：恰 4 MiB、首字节 `{` → 200 条不丢 |
| AU01.7 | 通过 | 同用例 (b)：切口落 `\n` → 无空/重复条目 |
| AU01.8 | 通过 | `logs/grep-AU01.8.txt`：无 600 平摊（唯一 `600` 为 `0o600`），仍 `suffix(maxEntries)` |
| AU01.9 | **未取证** | 同 AU01.5，缺坏行/全坏用例 |

### AU-02 提权 `mv` 边界（10 条）

| 判据 | 结果 | 证据 |
| --- | --- | --- |
| AU02.1–.3 | 通过 | `testTrashRootDestinationAllowed`、`testTemplatedAndSpacedFileNamesAllowed`（含空格旧格式） |
| AU02.4 | 通过 | `testOtherUserTrashRejected` |
| AU02.5 | 通过 | `testSubdirectoryOfTrashRejected` |
| AU02.6 | 通过 | `testSymlinkedParentRejected`（链接指向 /tmp） |
| AU02.7 | 通过 | `testParentTraversalRejected` |
| AU02.8 | 通过 | `testSourceSideRulesUnchanged`（4 类源侧拒绝） |
| AU02.9 | 通过 | `validatePrivileged` 纯函数，单测直接调用（无 osascript） |
| AU02.10 | 部分 | `trashRootPath` 唯一真值（static）；home 自身含软链场景未单测 |

### AU-03 超时回滚（9 条）

| 判据 | 结果 | 证据 |
| --- | --- | --- |
| AU03.1 | 通过 | `testProxyTimeoutRollsBack`：回滚批次 = 1（总批次 2） |
| AU03.2 | 通过 | 同用例断言文案含「超时」+「已自动恢复修改前快照」 |
| AU03.3 | 通过 | 同用例（与既有 `applyFailed(rolledBack:)` 同口径） |
| AU03.4 | 通过 | `testProxyTimeoutReportsRollbackFailure`：回滚失败 →「手动回滚」，不宣称已恢复 |
| AU03.5 | 通过 | `testDNSTimeoutRollsBack` |
| AU03.6 | 通过 | 同用例 + `NetworkServiceError.applyTimedOut` 文案（恢复失败给手动路径） |
| AU03.7 | 部分 | `logs/grep-AU03.7.txt`：失败路径仅 `recordAudit` 一次；**无审计条数断言** |
| AU03.8 | 通过 | `testApplyCancelledLeavesNoSnapshotAndNoStateChange` + `testBatchCancelChangesNothing`（批次为空） |
| AU03.9 | 通过 | 既有 `testVerificationMismatchTriggersRollback` / 输出错误回滚用例 |

### AU-04 同名 plist（9 条）

| 判据 | 结果 | 证据 |
| --- | --- | --- |
| AU04.1 | 通过 | `testSameNamedPlistInOneBatch…`：目标集合 = 2 |
| AU04.2 | 部分 | 目标名形状满足 AU-02 规则（代码审查），但**未把生成名送 `validatePrivileged` 断言**（§6.4 #14） |
| AU04.3 | 通过 | `testTrashDestinationIsUniqueAcrossRepeatsAndThreads`：100 次 100 个 |
| AU04.4 | 通过 | `logs/grep-AU04.4.txt`：无 `DateFormatter` |
| AU04.5 | 通过 | 同用例：1000 次并发集合差 = 0 |
| AU04.6 | 通过 | `testSameNamed…`：`recorder.batches.count == 1` |
| AU04.7 | 通过 | 目标名保留 `com.acme.twin-<epoch>-<8hex>.plist` |
| AU04.8 | 通过 | `logs/grep-AU04.8.txt`：实现按「源文件是否还在」判定（不信任 `mv` 退出码） |
| AU04.9 | 通过 | 同用例：长度/字符集/无 `/`、`..` 断言 |

### AU-05 扫描取消与跳过数（9 条）

| 判据 | 结果 | 证据 |
| --- | --- | --- |
| AU05.1 | **未取证** | 三次扫描 AX 采样「已检查」恒 0，直到完成；取消后 UI **60.1 ms** 回 idle（`data/au05-cancel.tsv`），但后台是否 <100 ms 停止无法观测 |
| AU05.2 | **未取证** | 需 `fs_usage`/Instruments File Activity（需 root/图形会话），本机后台不可采 |
| AU05.3 | 通过 | `data/au05-after-cancel-dump.txt`：取消后为「开始扫描」，无「扫描完成」 |
| AU05.4 | 通过 | `logs/grep-AU05.4.txt`：`withTaskCancellationHandler` + `ScanFlag.isCancelled`；无 detached 内 `Task.isCancelled` 依赖 |
| AU05.5 | 通过 | `~/Downloads/qa-v081-no-read`（chmod 000）扫描完成 →「跳过 1 个无权限目录」（截图+轮询） |
| AU05.6 | 通过 | `ScanFlag.noteSkipped()` 在 `errorHandler` 与 `resourceValues` 两处；文案「跳过 N 个无权限目录」 |
| AU05.7 | **未取证** | 本次结果 20 个 / 扫描 109120 文件；无 `855341c` 对照构建，集合差无法算 |
| AU05.8 | 通过 | 取消 2 轮后再次扫描并完成（轮询至「扫描完成」） |
| AU05.9 | **未取证** | 扫描中切页/关窗未执行（后台不可见窗口几何，且切页会改变当前页证据） |

### AU-06 软链 `du`（8 条）

| 判据 | 结果 | 证据 |
| --- | --- | --- |
| AU06.1 | 通过 | `testParseDuSizesMatchesThroughSymlinkedRootPrefix`：12 KB → 12288 B（非 0） |
| AU06.2 | 通过 | 同用例：root 自身行 `nil`（丢弃） |
| AU06.3 | 部分 | 代码审查：非软链路径仅多一次 canonical（幂等）；**无基线对照测试** |
| AU06.4 | 部分 | 用例覆盖 12 KB→×1024；0 KB 与 >4 GiB 未单测（UInt64 语义无溢出） |
| AU06.5 | 部分 | 代码审查：`du` 行原样遍历，软链子项不合并；无专项用例 |
| AU06.6 | 通过 | 同用例：`/…/caches` 不吃 `/…/cachesc` |
| AU06.7 | 通过 | 同用例：无 `\t`/非数字/空行 → 跳过不崩 |
| AU06.8 | 通过 | `logs/grep-AU06.8.txt`：`du/find` 与 `parseDuSizes` 同用 `canonicalPath`（单一口径） |

### AU-07 WiFi 主线程（8 条）

| 判据 | 结果 | 证据 |
| --- | --- | --- |
| AU07.1 | 通过 | `logs/grep-AU07.1.txt`：`join/disconnect/setPower/readCurrent` 方法体 0 命中 `CWWiFiClient/CWInterface` |
| AU07.2 | 通过 | `logs/grep-AU07.2.txt`：`locationManager.authorizationStatus` 仅在 init 与 delegate 回调；request 读 `cachedAuthorization` |
| AU07.3 | 通过 | `disconnect` 的 `powerOn()` 移入 `hardware.perform`（static + 区域审查） |
| AU07.4 | 通过 | `join/setPower` 存在性判定移入 `hardware.perform`（`CoreWLANError.noInterface`） |
| AU07.5 | **未取证** | 真机 20 次开关/断开/连接 + Time Profiler 需前台交互，后台约束下不可采 |
| AU07.6 | 通过 | `logs/grep-AU07.6.txt`：单条 `com.sysbox.corewlan.serial` 队列 |
| AU07.7 | **未取证** | 无 WiFi 单测（AU-17 延后）；三分支文案仅代码审查（文案未改） |
| AU07.8 | **未取证** | Thread Sanitizer 未运行；按指示记未取证，不折算 |

### AU-08 假设置与温度单位（8 条）

| 判据 | 结果 | 证据 |
| --- | --- | --- |
| AU08.1 | 通过 | `logs/grep-AU08.1.txt` = **0 命中**；设置页「菜单栏」「数据与隐私」截图无对应控件 |
| AU08.2 | 通过 | `testDecodeIgnoresRemovedLegacyKeys`：旧 JSON 含 3 死键可解码且等于默认值 |
| AU08.3 | 部分 | 用例只断言解码，**未断言重编码后 3 键消失** |
| AU08.4 | 通过 | 传感器页 °F：CPU 133.0 / GPU 132.4 / 电池 89.6（1 位小数）；截图 + AX dump |
| AU08.5 | 部分 | 单位/小数一致；但电池页 **87.1 °F** vs 传感器页电池 **89.6 °F**——数据源不同（IOPS Battery `Temperature` vs SMC），「同值」不成立，需 PM 裁决或统一数据源 |
| AU08.6 | 通过 | 切换 °F 后 1 s 内两页均显示 °F（无需重启/切页） |
| AU08.7 | 部分 | `sensorText` 对不可用读数返回「—」（代码审查）；本机无不可用传感器样本 |
| AU08.8 | 通过 | 菜单栏仍为固定图标；设置页无菜单栏读数项（截图 + 代码审查） |

### AU-09 多服务代理（9 条）

| 判据 | 结果 | 证据 |
| --- | --- | --- |
| AU09.1 | 通过 | `testBatchUsesSinglePrivilegedPrompt`：异构 2 服务批次 = 1 |
| AU09.2 | 通过 | `testBatchCancelChangesNothing`：`privilegedBatches` 空、两服务状态 = pre |
| AU09.3 | 通过 | 同用例状态断言；`applyProxy` 取消分支文案「已取消管理员授权 / 未修改任何系统代理设置」（代码审查） |
| AU09.4 | 通过 | `testBatchMidFailureRollsBackAllServices`：第 3 条命令失败 → 已改服务回滚 |
| AU09.5 | 通过 | 同用例：回滚批次服务集合 = {Wi-Fi}，未变更的 USB LAN 不重写 |
| AU09.6 | 通过 | 超时走同一 `applyBatch` 回滚路径（`testProxyTimeoutRollsBack`）+ 文案静态检查 |
| AU09.7 | 通过 | 既有 `testListServicesAndApplyToMultipleServices`（同构 1 次授权） |
| AU09.8 | 部分 | `logs/grep-AU09.8.txt`：成功/取消/失败各 1 次 `recordAudit`，target 列全部服务；**无条数断言** |
| AU09.9 | 通过 | `testBatchUsesSinglePrivilegedPrompt` 断言快照入栈 1 条；既有 `testRollbackAndClearAll` 覆盖恢复 |

### AU-10 子进程执行器（10 条）

| 判据 | 结果 | 证据 |
| --- | --- | --- |
| AU10.1 | 通过 | `logs/grep-AU10.1.txt`：`SystemCommand.swift` 0 命中 `usleep` |
| AU10.2 | 通过 | `logs/grep-AU10.2.txt`：`terminationHandler` + `DispatchSemaphore` + `drainRemaining`（先置空 handler 再排空） |
| AU10.3 | 通过 | `testLargeStdoutIsNotTruncated`：2.5 MiB 字节精确 |
| AU10.4 | 通过 | `testLargeStderrIsNotTruncated`：2.5 MiB 精确且不串流 |
| AU10.5 | 通过 | `testTimeoutTerminatesAndReports`：`sleep 30` + timeout 1 s → ≤1.1 s、`timedOut` |
| AU10.6 | 部分 | `testShortCommandLatency` 断言 P50 ≤8 ms / P95 ≤15 ms 通过；**200 次 TSV 与对 `855341c` 的降幅未取证** |
| AU10.7 | 通过 | `testTruncationIsObservable`：上限 1024 B 时 `outputTruncated == true` |
| AU10.8 | 通过 | `testInterleavedStreamsKeepEveryByte`：两路各 1 MiB 精确 |
| AU10.9 | 部分 | 代码审查：`DispatchSemaphore.wait` 在命令执行路径（非 `@MainActor`）；主线程阻塞未测量 |
| AU10.10 | 通过 | 216/216 全绿（含 ps/lsof/networksetup/du/dig 既有解析用例） |

### §6.4 冻结测试清单（27 项）核对

| # | 覆盖对象 | 结果 |
| --- | --- | --- |
| 1–3 | AU01.1/.2/.6 | 有（V081 `testTruncated…`、`testWindowStarting…`） |
| **4** | AU01.5/09 坏行与全坏 | **缺** |
| 5–7 | AU02 正/负/源侧 | 有（`PrivilegedMVBoundaryTests` 8 例） |
| 8–10 | AU03 超时/文案/取消 | 有（`TimeoutRollbackTests` 3 例 + 既有取消） |
| 11 | AU03.5/.6 DNS | 有（`testDNSTimeoutRollsBack`） |
| 12–13 | AU04.1/.3/.5 | 有（2 例） |
| **14** | AU04.2 生成名通过 AU-02 校验 | **缺**（仅形状断言） |
| 15–17 | AU06.1/.2/.4/.6 | 有（2 例，含前缀相似与畸形行） |
| **18–19** | AU05 取消桥接 / 跳过计数 | **缺**（逻辑仍在 App target，无 Core 测试） |
| 20–22 | AU09.1/.2/.4/.5 | 有（`ProxyBatchApplyTests` 3 例） |
| 23–25 | AU10.3/.4/.5/.7 | 有（`SystemCommandExecutorTests` 6 例） |
| **26** | AU08.4/.5 温度格式化 | **缺**（`sbTemperatureText` 在 App target） |
| 27 | AU08.2/.3 旧配置解码 | 有（`testDecodeIgnoresRemovedLegacyKeys`） |

> 新增用例实测 28 例（≥24 数值达标），但上述 **5 项冻结覆盖缺失** → G2 不通过（acceptance §6.4）。

## 5. 缺陷与缺口

| ID | 级别 | 问题 | 影响判据/门禁 | 修复要求 |
| --- | --- | --- | --- | --- |
| F-01 | **P0** | AU-05 扫描取消/跳过逻辑仍在 App target（`SBDiskScanner`/`ScanFlag`），无 Core 单测；违反 §3.2 A2「不接受在 App target 所以没测试」 | §6.4 #18/#19 → G2 | 把取消令牌与跳过计数下沉 `MacToolboxCore`（或加可测接缝）并补 2 例 |
| F-02 | **P0** | 温度格式化为 App 私有 `sbTemperatureText`，无 Core 单测 | §6.4 #26 → G2 | 下沉 Core 统一格式化 + 1 例 `°C/°F` 同口径断言 |
| F-03 | P1 | AU01.5/.9（4 MiB 全坏行、夹杂坏行）无单测 | §6.4 #4 → G2 | 补 1 例坏行/全坏断言 |
| F-04 | P1 | AU04.2 未把 `trashDestination` 产物送 `validatePrivileged` 交叉校验 | §6.4 #14 → G2 | 在 AU-04 用例中断言生成名可被 AU-02 校验 |
| F-05 | P1 | AU-05 真实 UI 中「已检查 N 个文件」三次扫描均为 0，直到「扫描完成」；取消后 UI 60 ms 回 idle，但后台停止无观测 | AU05.1/.2、G3/G4 | 确认 progress 节流/渲染链路；补 fs_usage 或进程内取消探针取证 |
| F-06 | P2 | AU08.5 电池页 87.1 °F vs 传感器页 89.6 °F，两页数据源不同（IOPS vs SMC） | AU08.5、G3 | PM 裁决「同值」口径，或统一同源采样 |
| F-07 | P2 | AU03.7/AU09.8 审计条数、AU08.3 重编码、AU06.3/.5 回归、AU02.10 home 软链、AU07.7 三分支仅代码审查 | G3 | 各补 1 条断言或用例 |
| F-08 | P2 | AU10.6 无 200 次耗时 TSV 与对 `855341c` 的降幅；AU05.2/.9、AU07.5/.8 无环境证据 | G3/G4 | 提供计时/fs_usage/Time Profiler/TSan，或按 acceptance 记「未取证」并由 captain 裁决 |

## 6. 未取证清单（9 条，不折算通过）

AU01.5、AU01.9；AU05.1、AU05.2、AU05.7、AU05.9；AU07.5、AU07.7、AU07.8（共 9 条）。
另 **12 条「部分」**：AU02.10、AU03.7、AU04.2、AU06.3、AU06.4、AU06.5、AU08.3、AU08.5、AU08.7、AU09.8、AU10.6、AU10.9。

环境类未取证原因：
- AU05.2：`fs_usage`/Instruments File Activity 需 root 或图形会话；后台纪律下不可采。
- AU07.5：真机 20 次 Wi-Fi 操作会改变用户网络状态且需前台交互；Time Profiler 需前台采样。
- AU07.8：Thread Sanitizer 需专用构建与真机操作。
- AU10.6：无 `855341c` 对照构建；单元测试只断言 P50/P95 阈值（已通过）。

## 7. 复跑

```bash
bash docs/qa-v081/scripts/fixtures.sh
bash docs/qa-v081/scripts/static-checks.sh
bash docs/qa-v081/scripts/gates.sh        # 门槛：188 基线 + 24 新增；EXPECT_VERSION=0.8.1
```

## 8. 附：与 acceptance 的两处口径提示

1. **证据路径**：acceptance §6.2 冻结 `docs/qa/v081/**`；本任务按 captain 指示写 `docs/qa-v081/**`，交付前镜像。
2. **AU08.5「同值」**：电池页与传感器页各自采样不同硬件通道，逐项同值在基线上也不成立；若坚持「同值」，
   需先统一数据源（超出本次「只改格式化」范围），建议按「同单位、同小数位、同页内一致」裁决。


---

## 9. 增量复验 addendum（t9，2026-12-20 23:11）

### 9.1 触发与构建

- 新增实现：`ccb432f test(core): add disk scan control and sensor formatting for G2`（`Sources/MacToolboxCore/Services/DiskScanSupport.swift` 新增 `DiskScanControl` / `SensorFormatting`；`ToolsView` 删除本地 `ScanFlag` / `sbTemperatureText` 并接 Core，+12/−32）。
- 版本：`Resources/Info.plist` = **0.8.1 / Build 5**；HEAD `ccb432f`。
- 复验范围：只跑 G1/G2/G3/G4/G5 与 §6.4 缺项相关用例，不重跑真机项（AU05 真机、AU07 Time Profiler/TSan 沿用 §6 未取证结论）。

### 9.2 §6.4 五项缺项：已补齐并通过

| # | 判据 | 测试用例 | 结果 |
| --- | --- | --- | --- |
| 4 | AU01.5/.9 坏行与全坏 | `CoreHardeningV081Tests.testCorruptLinesAreSkippedWithoutLosingValidEntriesOrWritingFile` | **PASS**（坏行只跳过自己；>4 MiB 全坏不崩、文件字节不变） |
| 14 | AU04.2 生成名过 AU-02 校验 | `testGeneratedTrashDestinationPassesPrivilegedMVValidation` | **PASS**（`trashDestination` 产物 + 空格旧名 + 纯名放行；他人废纸篓/子目录/`..` 拒绝） |
| 18 | AU05.1/.4 取消桥接 | `testDiskScanControlCancelIsVisibleWithin100ms`、`testDiskScanControlRepeatedCancelIsIdempotent` | **PASS**（取消可见 <100 ms；重复取消幂等且不清跳过计数） |
| 19 | AU05.5/.6 跳过计数 | `testDiskScanControlCountsSkippedEntriesConcurrently` | **PASS**（1000 并发 `noteSkipped` 不丢更新） |
| 26 | AU08.4/.5 温度格式化 | `testTemperatureTextUsesSingleFormatForBothUnits` | **PASS**（°C/°F 同口径、1 位小数、空格单位、nil→「—」） |

- 受影响套件单独复跑：`swift test --filter CoreHardeningV081Tests` → **13/13 通过**
  （`logs/g2-targeted-20261220-231158.log`；六个关键用例逐个 `passed`）。
- 静态契约同步到 Core 后：`static-checks.sh` **PASS=44 FAIL=0**（新增：Core `noteSkipped`/`skippedCount`、`SensorFormatting`、旧 `ScanFlag`/`sbTemperatureText` 零命中）。

### 9.3 门禁复跑（`logs/20261220-231103`）

| 门禁 | 结果 | 实测 |
| --- | --- | --- |
| G1 | **PASS** | release + tests 构建 **0 warning / 0 error**；app 组装 + `codesign --deep --strict` OK |
| G2 | **PASS** | **222/222**（188 基线 + 34 新增 ≥24；§6.4 27 项全覆盖） |
| G3 | 部分（不变） | 静态/单测/UI 截图齐全；6 条环境类未取证（见 §9.4） |
| G4 | **PASS** | `dist/SysBox-0.8.1.dmg` 5.3 MB，`hdiutil verify` **CRC32 VALID** |
| G5 | QA 侧 **PASS** | `static-checks` 44/44；UI 复核 t6 verdict 仍为 G5 的另一半（不代签） |

> 说明：首次复跑（`logs/20261220-230956`）G4 因上一次 `create-dmg` 残留的中间镜像 `dist/rw.*.SysBox-0.8.1.dmg` 报「文件已经存在」而 FAIL；清理残留后重跑（231103）PASS，属构建环境残留、非产品缺陷。

### 9.4 判据状态更新（89 条）

t5 → t9 变化：**通过 68→72、部分 12→11、未取证 9→6**。

- **转通过**：AU01.5、AU01.9（#4）、AU04.2（#14）、AU08.7（#26 的 nil→「—」断言）。
- **未取证 6 条（不变，均为环境类）**：AU05.2（`fs_usage` 需 root/图形会话）、AU05.7（无 `855341c` 对照构建）、AU05.9（切页/关窗后台不可操作）、AU07.5（Time Profiler 需前台）、AU07.7（无 WiFi 单测，三分支不可造）、AU07.8（TSan 未运行）。
- **部分 11 条**：AU02.10、AU03.7、AU05.1、AU06.3、AU06.4、AU06.5、AU08.3、AU08.5、AU09.8、AU10.6、AU10.9。
  - AU05.1 由「未取证」升「部分」：Core 取消语义已有单测（<100 ms），真机 UI 仍测得取消后 **60 ms** 回 idle；但「已检查 N 个文件」三次扫描恒 0，后台停止仍无观测（F-05 保留）。
  - AU08.5 仍部分：格式化已单测统一，但电池页 87.1 °F（IOPS）与传感器页 89.6 °F（SMC）数据源不同，「同值」需 PM 裁决。
  - AU05.6 口径：Core 注释为「条目」，UI 文案按 captain 裁决保持「无权限目录」；按 acceptance 原文字面仍属不完全一致，记录为已裁决偏差。

### 9.5 缺陷关闭情况

| ID | t5 级别 | 状态 |
| --- | --- | --- |
| F-01 AU05 可测性未下沉 | P0 | **关闭**（`DiskScanControl` 下沉 Core + #18/#19 用例） |
| F-02 温度格式化无 Core 测试 | P0 | **关闭**（`SensorFormatting` + #26 用例） |
| F-03 AU01 坏行无测试 | P1 | **关闭**（#4 用例） |
| F-04 AU04 生成名无交叉校验 | P1 | **关闭**（#14 用例） |
| F-05 AU05 进度恒 0/后台停止无观测 | P1 | **保留**（真机 UI 证据缺口；不阻断 G2） |
| F-06 AU08.5 同值口径 | P2 | **保留**（待 PM/captain 裁决） |
| F-07 审计条数等断言缺口 | P2 | **保留**（AU03.7/AU09.8/AU08.3/AU06.3/.5 仍为代码审查） |
| F-08 环境类证据 | P2 | **保留**（6 条未取证） |

### 9.6 最终结论

**G2 PASS，QA 侧发布阻断解除：v0.8.1 具备发布条件。**

- 构建：0 warning / 0 error；测试：222/222；应用：codesign OK；DMG：5.3 MB CRC32 VALID；静态：44/44。
- 发布说明须带上：6 条环境类未取证（按 acceptance §6.1 标注，不折算通过）、AU08.5 数据源口径、AU05.6 文案口径（captain 已裁「无权限目录」）、F-05 的 AU05 真机进度观测缺口。
- G5 的另一半（AU05/AU08 可见面 UI 复核）由 t6 独立出 verdict；QA 不代签。
