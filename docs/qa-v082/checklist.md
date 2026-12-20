# AU-11~AU-18 验收清单（QA t13）

图例：**S** 静态（`static-checks.sh`）、**T** 单测（`swift test`）、**R** 运行/实机、**C** 代码审查 + `logs/grep-*.txt`。

## AU-11 权限徽章一致（unknown）

| # | 判据 | 探针 | 阈值 |
| --- | --- | --- | --- |
| 11.1 | 侧边栏 `accessBadge` 与顶部 `needsAttention` 使用同一判定 | S+C | 共享符号（如 `requiresAttention`）≥2 处引用，二者区域内无相反口径 |
| 11.2 | `fullDiskAccess == .unknown` 时两处结论一致 | R | 截图/AX dump：不同时出现「告警数字」与「权限正常」 |
| 11.3 | `.likelyDenied` 仍告警、`.likelyGranted` 不告警（回归） | S+T | 三态映射断言 |

## AU-12 已退出 PID 清理

| # | 判据 | 探针 | 阈值 |
| --- | --- | --- | --- |
| 12.1 | `refreshProcesses()` 后 `suspendedPIDs` 与进程集合求交 | S | `formIntersection`/`intersection(Set(processes` |
| 12.2 | PID 12345 暂停后消失 → 集合自动移除 | T | 单测通过 |
| 12.3 | 仍在运行的暂停进程不被误删 | T | 单测通过 |

## AU-13 URLSession 不泄漏

| # | 判据 | 探针 | 阈值 |
| --- | --- | --- | --- |
| 13.1 | 临时 `URLSession` 均有 `finishTasksAndInvalidate()` 或复用单一 `static` 会话 | S+C | 0 个未释放的 `URLSession(configuration:)` |
| 13.2 | 连续 50 次公网 IP/连通性诊断无会话堆积 | T/R | 单测 mock 断言 50 次 session 全部 invalidate（或复用计数=1） |

## AU-14 ⌘R 仅当前页 + refreshAll 并发

| # | 判据 | 探针 | 阈值 |
| --- | --- | --- | --- |
| 14.1 | ⌘R 只递增 `refreshToken`，不调用 `refreshAll()` | S | SysBoxApp ⌘R 区域无 `refreshAll`，有 `refreshToken` |
| 14.2 | 仅当前页刷新（不动其余 11 域） | R/T | 注入 token 后仅当前页刷新计数 +1 |
| 14.3 | `refreshAll()` 并发执行互不依赖域 | S+C | `async let`/`withTaskGroup`；总耗时 < 串行和 |
| 14.4 | 保留显式「全部刷新」入口 | S/R | 菜单项存在且非 ⌘R |

## AU-15 回滚审计与快照栈

| # | 判据 | 探针 | 阈值 |
| --- | --- | --- | --- |
| 15.1 | 一次回滚仅 1 条审计 | S+T | `rollbackLastProxyChange` 区域 `recordAudit(` 计数=1；测试断言 |
| 15.2 | 快照按 `id` 移除，不用旧数组整表覆盖 | S+C | 出现 `filter { $0.id !=` / `removeAll { $0.id ==`；无 `dropLast()` 覆盖 |
| 15.3 | 并发新增快照不被丢弃 | T | 单测：回滚后新快照仍在栈中 |

## AU-16 审计裁剪与权限

| # | 判据 | 探针 | 阈值 |
| --- | --- | --- | --- |
| 16.1 | 写到 550 条只追加，不触发全量重写 | T | 单测/计数 |
| 16.2 | 第 600 条触发裁剪回 500 | T | `entries.count == 500`，文件 500 行 |
| 16.3 | 任意时刻文件权限 0600 | S+R | 临时文件 `0o600` + `rename`；`stat -f %Lp` = 600 |
| 16.4 | 裁剪不丢最近 500 条顺序 | T | 首尾时间戳断言 |

## AU-17 三组非 Demo 单测

| # | 判据 | 探针 | 阈值 |
| --- | --- | --- | --- |
| 17.1 | `QuickActionServiceTests` 存在且覆盖命令组装/错误/权限失败 | T | 套件通过 |
| 17.2 | `WiFiServiceTests` 覆盖 WiFiNaming/隐藏 SSID/空接口/权限受限 | T | 套件通过 |
| 17.3 | `PublicIPServiceTests` 覆盖 JSON/纯文本/超时/非 200/多源降级 | T | 套件通过 |
| 17.4 | 不依赖真实网络/提权 | S | mock `URLProtocol`/注入 fetcher |

## AU-18 死代码零引用

| # | 判据 | 探针 | 阈值 |
| --- | --- | --- | --- |
| 18.1 | `deletePrivilegedItem` / `togglePrivilegedItem` 零引用 | S+C | Sources 0 命中 |
| 18.2 | `deletionNotAvailableInTransitionState` 零引用 | S+C | 0 命中 |
| 18.3 | `setStateCommand` / `defaultRouteIPv6` 零引用 | S+C | 0 命中 |
| 18.4 | 构建/测试零新增 warning | S | 0 warning |

## 门禁

| 门禁 | 通过阈值 | 命令 |
| --- | --- | --- |
| G1 构建 | release + tests 0 warning / 0 error | `gates.sh` |
| G2 测试 | 全绿且 ≥222（v0.8.1 基线不回归） | `gates.sh` |
| G3 app | `build_app.sh` + `codesign --depth --strict` | `gates.sh` |
| G4 DMG | `dist/SysBox-0.8.2.dmg` hdiutil VALID | `gates.sh` |
| G5 静态 | `static-checks.sh` 全 PASS | `gates.sh` |
