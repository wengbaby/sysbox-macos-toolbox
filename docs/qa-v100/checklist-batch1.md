# SysBox v1.0.0 Batch1 QA 用例（预置清单）

- 基线：v0.9.0（commit `2e8ba1c`），HEAD `054f71a`（仅新增 PRD），`Resources/Info.plist` 版本 `0.9.0 (7)`，测试基线 260（19 个测试文件）。
- 范围：AU2-01、AU2-02、AU2-03、NR-01。**AU2-04（仓库瘦身）由 captain 执行，不在本清单。**
- 判定口径：每条用例为 PASS / FAIL / PARTIAL / N/A，全部证据落到 `docs/qa-v100/logs/<stamp>/`，报告 `docs/qa-v100-batch1.md`。
- 门禁（沿用 v0.9.0 gates.sh 口径）：G1 `swift build -c release` 与 `swift build --build-tests` 均 exit 0 且 `warning:` 计数 0；G2 `swift test` exit 0、failures 0、总数 ≥ 260；G3 app 构建 + codesign 校验；G5 本批静态契约。DMG（G4）本批不要求（版本仍 0.9.0，发布切版由 captain 决策）。

## AU2-01 IPv6 Ping 路由与解析（P0）

| ID | 用例 | 判定 | 取证方式 |
|---|---|---|---|
| A1.1 | `SystemTool` 存在 `ping6 = "/sbin/ping6"` | 存在且路径精确 | `grep -n 'ping6' Sources/MacToolboxCore/Core/SystemCommand.swift` |
| A1.2 | `ping6` **不**在 `privilegedAllowed`（只读工具） | 集合不含 `.ping6` | 读 `SystemTool.privilegedAllowed` 定义 |
| A1.3 | `NetworkInfoService.ping` 对 IPv6 字面量路由到 `.ping6`，参数为 `["-c", n, value]`（无 `-W`） | 代码分支存在，参数形状一致 | 读 `ping(_:)` 实现 + 单测断言参数 |
| A1.4 | IPv4 / 域名继续走 `.ping`，保留 `["-c", n, "-W", "1000", value]` | 分支未回归 | 读实现 + 单测 |
| A1.5 | 执行器 `timeout` 兜底 `ping6`（macOS `ping6` 无 `-W` 毫秒参数） | 调用 `run(..., timeout:)` 传参非默认 0 | 读实现 |
| A1.6 | `PingOutputParser` 能解析 `ping6` 统计行（`round-trip min/avg/max/std-dev` + 丢包率） | 样本输出解析出 loss/min/avg/max/stddev 非空且数值正确 | 单测或独立探针脚本 |
| A1.7 | 既有 `PingOutputParser` 用例（IPv4）全绿 | 无回归 | `swift test --filter Ping` |
| A1.8 | 诊断页文案不再声称「不可中途取消」/ 不再硬编码仅 IPv4（与 A1.3、AU2-03 一致） | 文案与实际路由一致 | AX 抓取 / 读 view |

## AU2-02 SafeProcessRunner 超时挂死与排水竞态（P0）

| ID | 用例 | 判定 | 取证方式 |
|---|---|---|---|
| A2.1 | `SIGKILL` 后不再无条件 `waitUntilExit()`：仅 `exited.wait(...) == .success` 时调用；1 秒等待仍超时则跳过并返回 `timedOut = true` | 代码结构满足（无条件调用消失） | 读 `SafeProcessRunner.execute` |
| A2.2 | `readabilityHandler` 追加与 `drainRemaining` 串行化（同一串行队列 / DispatchSourceRead 同队列收尾 / 等价的顺序保证） | 存在明确串行机制，两条写路径不并发 | 读实现，指出具体机制 |
| A2.3 | 超时命令准时返回：`/bin/sleep 30` timeout 1s，实测 ≤ 1.1s 且 `timedOut == true` | 通过 | `swift test --filter Timeout`（连续 5 次） |
| A2.4 | 不响应 `SIGTERM` 的子进程（`/bin/sh -c 'trap "" TERM; sleep 30'`）仍被 SIGKILL 升级并在有界时间内返回 | 有界返回，无挂死 | 独立探针（/tmp SwiftPM 依赖本包，`runForTesting`）或 t2 单测 |
| A2.5 | 大输出（>2 MB）字节逐一匹配，连续 20 次 100% 通过 | 20/20 通过 | 循环执行对应单测 20 次，记录每次结果 |
| A2.6 | 交错流（stdout/stderr 同写）每字节都在，无乱序丢失，连续 20 次 100% 通过 | 20/20 通过 | 同上 |
| A2.7 | 截断可观测（`outputTruncated`）与短命令耗时用例无回归 | 通过 | `swift test --filter QualityHardening` |
| A2.8 | 全量 `swift test` 无回归（≥260） | 通过 | G2 日志 |

## AU2-03 网络刷新去重 / 体检并发 / 可取消（P1）

| ID | 用例 | 判定 | 取证方式 |
|---|---|---|---|
| A3.1 | `NetworkPageView` 刷新路径（⌘R `refreshToken` 与右上刷新按钮）不再在 `refreshNetwork()` 之后再调 `refreshRoutes()` | 两处多余调用均移除 | `grep -n 'refreshRoutes' Sources/MacToolboxApp/Features/Network/NetworkView.swift` |
| A3.2 | `refreshNetwork()` 内部仍含 `routes()`（去重的前提未被误删） | 保留 | 读 `ToolboxStore.refreshNetwork` |
| A3.3 | 单次刷新只产生 1 组 `netstat -rn`（v4 一条 + v6 一条） | 桩执行器计数 == 2 次 netstat | 单测（注入 executor 计数）或静态推导 + 运行日志 |
| A3.4 | 连通性三项（网关 / 公网 DNS / HTTPS）并发执行（`async let` 或 `withTaskGroup`） | 代码结构满足 | 读 `runConnectivityChecks` |
| A3.5 | 并发墙钟 ≈ 最慢单项而非三项之和（桩延迟各 300 ms，总耗时 < 600 ms） | 通过 | 单测（mock 延迟）或独立探针 |
| A3.6 | Ping 有「取消」按钮，点击后取消 `Task` 并立即复位空闲态（`pingRunning=false`、按钮可用） | UI 有取消控件且状态复位 | 读 view + AX 抓取取消按钮 + 运行验证 |
| A3.7 | DNS 查询有「取消」按钮，行为同上 | 同上 | 同上 |
| A3.8 | 取消为真取消：`Task.cancel` 后结果不再写回 UI（避免取消后仍弹旧结果） | 代码处理 `Task.isCancelled` / 结果丢弃 | 读实现 |
| A3.9 | 「全链路体检」取消按钮：ND-01 未在 Batch1 实现 | N/A（Batch2 复核） | 报告注明延后 |
| A3.10 | 取消不误伤并发中的其他诊断项与网络页刷新 | 无共享状态竞争（@State 隔离） | 读实现 |

## NR-01 SystemTool 与提权白名单（P0）

| ID | 用例 | 判定 | 取证方式 |
|---|---|---|---|
| N1.1 | `.ipconfig = "/usr/sbin/ipconfig"` 且进 `privilegedAllowed` | 存在且在集合内 | 读定义 |
| N1.2 | `.route` 进 `privilegedAllowed` | 在集合内 | 读定义 |
| N1.3 | 合法：`ipconfig set en0 DHCP` / `set en12 DHCP` 放行 | 不抛错 | 独立探针 / 单测正例 |
| N1.4 | 非法：`ipconfig set utun0 DHCP`、`ipconfig set en0 NONE`、`ipconfig set en123 DHCP`、参数数量不符 → `.invalidArgument` | 全部拦截 | 探针反例矩阵 |
| N1.5 | 合法：`route -n delete -net 0.0.0.0/1 -interface utun3`、`-net 128.0.0.0/1`、`-net 198.18.0.0/15`、`-net 198.18.0.0/16`、`-n delete default -interface utun0` 放行 | 不抛错 | 探针正例 |
| N1.6 | 非法：`route -n delete default -interface en0`、`-net 10.0.0.0/8 -interface utun0`、`-interface utunX`（非数字）、`utun123`（≥3 位）、`-net 0.0.0.0/0`、缺少 `-n`、参数顺序错乱 → `.invalidArgument` | 全部拦截 | 探针反例矩阵 |
| N1.7 | 合法：`killall -HUP mDNSResponder`、`killall -TERM mDNSResponder`、`killall -TERM configd` 放行 | 不抛错 | 探针正例 |
| N1.8 | 非法：`killall -TERM Finder`、`killall -9 configd`、`killall -KILL configd`、`killall -TERM mdnsresponder`（大小写/目标不一致）、多参数 → `.invalidArgument` | 全部拦截 | 探针反例矩阵 |
| N1.9 | 合法：`networksetup -setnetworkserviceenabled "Wi-Fi" on/off` 放行（服务名按 `isValidServiceName`） | 不抛错 | 探针正例 |
| N1.10 | 非法：`-setnetworkserviceenabled "Wi-Fi" yes`、服务名含 `;`、缺少服务名 → `.invalidArgument` | 全部拦截 | 探针反例矩阵 |
| N1.11 | 非白名单工具/未进提权的工具（如 `.ping6`、`.route` 之外只读工具）在提权路径一律 `.toolNotAllowed` | 拦截 | 探针 |
| N1.12 | 新增白名单单测存在且全绿（PRD 要求逐一验证） | 测试存在 + 通过 | `swift test --filter` 对应 suite |

## 跨项回归（Batch1 收口）

| ID | 用例 | 判定 | 取证方式 |
|---|---|---|---|
| R1 | `git ls-files | grep -E '\.(pyc|dmg)$'` 为空、`git status` 干净（AU2-04 由 captain 交付，QA 只做只读核对并在报告注明归属） | 记录现状，不作为本任务判决 | 命令输出 |
| R2 | 应用可启动，网络页 6 个分段可切换，诊断页三子标签可切换 | 冒烟通过 | `swift build` 后直接运行 `.build/debug/MacToolboxApp` + `screen_capture`/AX 抓取 |
| R3 | 0 warning（release + tests 两种构建） | 通过 | G1 日志 |
| R4 | 无新增第三方依赖、无 NSXPC/SQLite、无遥测 | `Package.swift` 无 `dependencies:` | 读 `Package.swift` + `git diff` |
| R5 | 本批未触碰产品代码之外的红线（无任意 shell 拼接路径新增） | 提权脚本仍走 `ShellQuoting` + 白名单 | 读 `privilegedScript` / diff |

## 执行顺序

1. `swift build -c release` + `swift build --build-tests`（G1，抓 warning）。
2. `swift test` 全量（G2）+ 本批新增 suite 定向。
3. `static-checks-batch1.sh`（G5：AU2-01/02/03/NR-01 结构契约）。
4. A2.5/A2.6 的 20 次循环稳定性。
5. NR-01 正反矩阵独立探针（/tmp 独立 SwiftPM 包依赖本包，不写产品代码）。
6. 应用冒烟 + 取消按钮 AX 证据。
7. 写 `docs/qa-v100-batch1.md`（判据矩阵 + 缺陷清单 + 结论）。
