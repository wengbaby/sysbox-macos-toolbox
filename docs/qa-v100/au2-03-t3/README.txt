# AU2-03 证据包（senior-developer / t3，2026-12-21）

构建铭牌：release 构建 `swift build -c release` 0 warning；`swift build --build-tests` 0 warning；
`swift test` 288/288 通过（基线 260 + backend-architect 23 + 本项 5）；app 由 `scripts/build_app.sh` 现场组装（版本仍 0.9.0，未 commit）。

## 静态（AU2-03.1/.2/.10）
- 相邻「`refreshNetwork()` → `refreshRoutes()`」调用点 = 0：`NetworkView.swift` 两处（⌘R onChange、右上↻）与 `RootView.swift` `refreshCurrent().network` 分支均已删；
  路由页自有调用 `NetworkRoutesConnections.swift:48,101` 保留（那是路由页唯一数据源）。
- `refreshNetwork()` 内的 `routes()`（netstat v4+v6）保留，未动 `RouteOutputParser` / 未给 `refreshRoutes()` 加缓存。
- 新增诊断路径无 `Task.sleep`/`usleep`（生产代码）。

## Core 测试（Tests/MacToolboxCoreTests/V100NetworkDiagnosticsTests.swift）
| 用例 | 判据 | 实测 |
|---|---|---|
| testRefreshNetworkRunsOneNetstatGroup | AU2-03.1 netstat 次数 = 2 | 2（基线 4） |
| testConnectivityChecksRunConcurrently | AU2-03.3 三项各 800 ms → 墙钟 ≤ 1.8 s 且区间两两重叠；AU2-03.4 顺序与逐项字段不变 | 墙钟 0.811 s；ping∩dig、ping∩https、dig∩https 全部重叠；kind 顺序 gateway→publicDNS→https；message 分别为「网关无响应…」「无解析结果」「HTTPS 返回状态码 418」 |
| testCancelConnectivityChecksResetsStateAndDropsLateResults | AU2-03.9 取消即刻复位 + 迟到结果 0 回填 | isTestingConnectivity 立即 false；connectivityResults 仍为空 |
| testCancelDoesNotTouchOtherNetworkState | AU2-03.10 取消不误伤其它网络状态 | routes / networkLoaded 不变 |
| testTaskCancellationTerminatesChildProcess | AU2-03.5 机制层：真取消子进程 | `/bin/sleep 30` + cancel → 0.21 s 返回 |

## GUI（AX + 截图）
- `f02-conn-running`：连通性测试中，`AXBusyIndicator «测试中…»` + `AXButton «取消» id=diag-cancel-connectivity`
- `f03-conn-cancelled`：取消后仅剩 `AXButton «开始连通性测试»`（无 cancel、无「测试中」）
- `09b-ping-running` / `10b-ping-cancelled`：Ping 运行中 `id=diag-cancel-ping` +「正在执行 ping -c 5 ::1 …（可随时取消，结果不写回）」，
  当时子进程 `/sbin/ping6 -c 5 ::1`；取消→UI 空闲 89 ms，t+200…2000 ms 采样无 ping 子进程，1 s 后结果区仍为空（无迟到回填）
- `12-page-switch-return`：连通性测试中切到总览、2.2 s 后回「网络·诊断」，按钮为「开始连通性测试」，无残留「测试中」
- 连续性：连通性「开始→取消」连跑 3 轮，每轮结束 idle=1 / cancel=0 / 测试中=0

## 未取证 / 交给 QA
- DNS 查询取消的「运行中截图」未取：本机无法把文本注入 SwiftUI TextField（AX setValue 不触发 Binding，合成键盘事件不稳定聚焦）；
  代码路径与 Ping 完全同构（同一 `Task` 句柄 + `Task.isCancelled` 守卫 + 同一执行器协作式取消），建议 QA 人工输入一次补图。
- `09b/10b` 截图取自 rename 前一次构建（仅两个 private 方法改名，行为与最终构建一致）；其余截图与最终构建一致。
