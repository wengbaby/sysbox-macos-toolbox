# AU-01~AU-10 验收清单（QA t5，对齐 acceptance v1.0 的 89 条判据）

- 判据来源：[v0.8.1 acceptance §4](../2026-12-20-sysbox-v081-acceptance.md)（编号 `AUxx.y` 与本文一一对应）。
- 探针图例：**S** = `scripts/static-checks.sh`；**C** = 代码审查 + `logs/grep-<AU>.txt` 检索输出（无输出不计入）；**T** = `swift test` 单测（§6.4 冻结清单）；**R** = 运行/实机（截图、`fs_usage`、计时表）；**M** = 人工操作（授权弹窗等）；**U** = 当前环境不可取证（须标注，不得记通过）。
- 阈值与容差直接抄 acceptance；缩写不改口径。
- 证据路径：本任务写 `docs/qa-v081/**`（acceptance §6.2 冻结路径为 `docs/qa/v081/**`，交付前由 captain 决定是否镜像；内容与命名保持一致）。

## AU-01 审计日志 >4 MiB 静默清空（9 条）

| 判据 | 内容 | 探针 | 通过阈值 |
| --- | --- | --- | --- |
| AU01.1 | >4 MiB 中文 JSONL，`AuditLogger(fileURL:maxEntries:500)` 初始化后 `entries` | T/R | >0 且 = min(有效行数, 500) |
| AU01.2 | 切口落 3 字节中文字符第 2 字节：首条残行跳过，其余全解出 | T+S | 条数精确；残行 0 进入；不抛错 |
| AU01.3 | `load()` 不再使用可失败解码 | S+C | `String(data:encoding:.utf8)` 命中 = 0；`logs/grep-AU01.3.txt` |
| AU01.4 | 无截断（≤4 MiB）行为不变 | T | 500 条逐字段一致；±0 |
| AU01.5 | 4 MiB 垃圾行：不崩、不写盘、entries 空、sha256 前后一致 | T | 一致 |
| AU01.6 | 恰 4 MiB 且首字节 `{`：不丢行 | T | 条数精确 |
| AU01.7 | 切口正好落在 `\n`：无空/重复条目 | T | 精确 |
| AU01.8 | 500 条上限与尾部裁剪不变；不引入 600 平摊 | S+C | ≤500；文件中无 600 策略 |
| AU01.9 | 中间 1 行坏 JSON：坏行跳过，其余照读 | T | 条数 = 有效行数 |

## AU-02 提权 `mv` 收紧（10 条）

| 判据 | 内容 | 探针 | 通过阈值 |
| --- | --- | --- | --- |
| AU02.1 | `~/.Trash/com.foo.plist` | T | 放行 |
| AU02.2 | `~/.Trash/com.foo-1734680000-a1b2c3d4.plist` | T | 放行 |
| AU02.3 | `~/.Trash/com.foo 2026-12-20 123456.plist`（含空格） | T | 放行 |
| AU02.4 | `/Users/other/.Trash/a.plist` | T+S | 拒绝 |
| AU02.5 | `~/.Trash/sub/a.plist` | T+S | 拒绝 |
| AU02.6 | `~/.Trash/link/a.plist`，link→/tmp | T+S | 拒绝 |
| AU02.7 | `~/.Trash/../Desktop/a.plist` | T | 拒绝 |
| AU02.8 | 源侧规则不回归（目录/后缀/.. /控制字符/三参数） | T | 全拒 |
| AU02.9 | 校验为纯函数可单测，不依赖 osascript | S+T | 单测可跑 |
| AU02.10 | 规范化废纸篓根唯一真值；home 含软链不翻转 | S+T | 两例一致 |

## AU-03 代理 / DNS 超时自动回滚（9 条）

| 判据 | 内容 | 探针 | 通过阈值 |
| --- | --- | --- | --- |
| AU03.1 | `ProxyService.apply` timedOut → 触发 `tryRestore` | T+S | 回滚批次 ≥1 |
| AU03.2 | 错误文案含「超时」+ 回滚结论 | T+S | 两项关键词命中 |
| AU03.3 | 回滚语义与既有 `applyFailed(rolledBack:)` 同口径 | T | 与既有分支一致 |
| AU03.4 | 回滚失败不吞错、不宣称已恢复 | T | 精确 |
| AU03.5 | `setDNSServers` timedOut → `restoreDNS` | T+S | 回滚批次 ≥1 |
| AU03.6 | DNS 文案含回滚结论 | T+S | 命中 |
| AU03.7 | 审计 1 条，detail 含回滚结果，result=failure | T | 条数=1 |
| AU03.8 | `authorizationCancelled` 语义不变：零变更、不回滚 | T+S | 回滚批次=0 |
| AU03.9 | 既有回滚路径不回归（verificationFailed / 输出错误） | T | 全绿 |

## AU-04 同名 plist 碰撞 + DateFormatter（9 条）

| 判据 | 内容 | 探针 | 通过阈值 |
| --- | --- | --- | --- |
| AU04.1 | 同批 Agents/Daemons 同名 → 两目标 | T+S | 互不相同 |
| AU04.2 | 两目标均通过 AU-02 校验（新格式 + 空格旧格式） | T | 2/2 |
| AU04.3 | 同路径连续 100 次 | T | 100 个互不相同 |
| AU04.4 | 共享 DateFormatter 已移除 | S+C | grep = 0；`logs/grep-AU04.4.txt` |
| AU04.5 | concurrentPerform 1000 次并发 | T | 集合差=0 |
| AU04.6 | 整批一次授权 | T | `runPrivilegedBatch` = 1 |
| AU04.7 | 目标名保留可识别主干 | T | 精确 |
| AU04.8 | 删除结果按「源文件是否还在」判定 | C+T | 代码审查 + 负例 |
| AU04.9 | 后缀稳定且不含 `/`、`.`、`..` | T | 精确 |

## AU-05 扫描取消 + 跳过数（9 条）

| 判据 | 内容 | 探针 | 通过阈值 |
| --- | --- | --- | --- |
| AU05.1 | 200 ms 后取消，progress 停止增长 | T/R | <100 ms 内停止 |
| AU05.2 | 取消后 100 ms 窗口无新目录读取 syscall | R | 0 次（`fs_usage`/Instruments 截段） |
| AU05.3 | 取消后 UI 回 idle，不显示「扫描完成」 | R | 精确 |
| AU05.4 | 取消桥接不用 detached 的 `Task.isCancelled` | S+C | 命中 withTaskCancellationHandler 或等价机制 |
| AU05.5 | `chmod 000` 子目录扫描 → skipped | T/R | ≥1 |
| AU05.6 | 口径命名一致；errorHandler 与 resourceValues 两处都计 | S+T | 代码审查 + 两例断言 |
| AU05.7 | 正常扫描结果不回归 | T | 集合差=0（对基线构建） |
| AU05.8 | 取消后再扫可正常开始（连续 3 轮） | R | 精确 |
| AU05.9 | 扫描中切页/关窗 → 任务取消无空转 | R | 同 05.1/05.2 口径 |

## AU-06 软链 du 体积（8 条）

| 判据 | 内容 | 探针 | 通过阈值 |
| --- | --- | --- | --- |
| AU06.1 | 软链 root + 未解析 du 输出 → 各子目录字节 | T+S | 非 0 且与真实一致 |
| AU06.2 | du 中 root 自身行丢弃 | T | 精确 |
| AU06.3 | 非软链 root 不回归 | T | 逐键逐值差=0 |
| AU06.4 | KB × 1024（含 0 与 >4 GiB） | T | 精确 |
| AU06.5 | 软链子项仍出现、键唯一 | T | 精确 |
| AU06.6 | `/a/b` 不误收 `/a/bc` | T | 0 误收 |
| AU06.7 | 空输出/畸形行/相对路径跳过不崩 | T | 不抛错 |
| AU06.8 | 两侧口径同源（都解析或都不解析） | S+C | 代码审查可指唯一口径点 |

## AU-07 WiFi 主线程（8 条）

| 判据 | 内容 | 探针 | 通过阈值 |
| --- | --- | --- | --- |
| AU07.1 | `@MainActor` 方法体内无 `CWWiFiClient.shared()` / `CWInterface` | S+C | 命中=0；`logs/grep-AU07.1.txt` |
| AU07.2 | `authorizationStatus` 只在 init 与回调；request 读缓存 | S+C | 其余命中=0；`logs/grep-AU07.2.txt` |
| AU07.3 | `disconnect` 的 `powerOn()` 移入后台会话 | S | 代码审查 + 行为不变 |
| AU07.4 | `join`/`setPower` 存在性判定移入 `hardware.perform` | S | 代码审查 |
| AU07.5 | 真机 20 次开关/断开/连接主线程阻塞 | R | ≤50 ms（Time Profiler） |
| AU07.6 | 同一时刻一个 CWInterface 使用点 | C | 代码审查 |
| AU07.7 | 无硬件/定位拒绝/SSID 隐藏三分支文案不变 | T/R | 3/3 |
| AU07.8 | TSan 20 次操作 | U | 0 告警；环境不具备须标「未取证」 |

## AU-08 假设置 + 温度单位（8 条）

| 判据 | 内容 | 探针 | 通过阈值 |
| --- | --- | --- | --- |
| AU08.1 | 设置页不再出现 3 控件 | S+C | grep=0；`logs/grep-AU08.1.txt`（注意：`AppSettings` 注释提及旧键，需按 acceptance 原文口径裁决） |
| AU08.2 | 旧配置含 3 键可解码，其余字段保留 | T | 不抛错、逐字段一致 |
| AU08.3 | 解码后重编码：3 键消失，其余不变 | T | 差=0 |
| AU08.4 | °F 下传感器页所有温度 1 位小数 | S+R | 全部行 |
| AU08.5 | 电池页与传感器页同值/同单位/同小数 | S+R | 逐项一致 |
| AU08.6 | 切换 5 s 内生效 | R | 精确 |
| AU08.7 | 不可用传感器保持「—」/「不可用」 | T/R | 精确 |
| AU08.8 | 菜单栏仍固定图标，无新增假读数 | R+C | 截图 + 审查 |

## AU-09 多服务代理单批（9 条）

| 判据 | 内容 | 探针 | 通过阈值 |
| --- | --- | --- | --- |
| AU09.1 | 异构 2 服务执行：`runPrivilegedBatch` 次数 | T+S | =1 |
| AU09.2 | 唯一授权被取消 → 两服务配置=快照 | T+S | 变更=0 |
| AU09.3 | 取消后 Toast/审计与状态一致 | T | 文案与 fake 对账 |
| AU09.4 | 第 2 服务命令失败 → 第 1 服务回滚 | T | 配置=pre |
| AU09.5 | 回滚批次只含已变更目标 | T | 精确 |
| AU09.6 | 超时 → 全部已变更回滚 + 文案 | T+S | 与 AU03.2 同口径 |
| AU09.7 | 同构路径不回归 | T | 1 次授权、结果正确 |
| AU09.8 | 审计 1 条，target 列全部服务，result 与实际一致 | T | 条数=1 |
| AU09.9 | 成功后 `rollbackLastProxyChange` 可恢复 | T | 可复现 |

## AU-10 子进程执行器（10 条）

| 判据 | 内容 | 探针 | 通过阈值 |
| --- | --- | --- | --- |
| AU10.1 | `usleep(25_000)` / 10 ms 轮询已移除 | S+C | grep=0；`logs/grep-AU10.1.txt` |
| AU10.2 | terminationHandler + 带超时信号量；先置空 handler 再排空 | S | 代码审查（指出排空位置） |
| AU10.3 | 2.5 MiB stdout 字节精确 | T | 差=0 |
| AU10.4 | 2.5 MiB stderr 字节精确 | T | 差=0 |
| AU10.5 | `sleep 30`（timeout 1 s）在 timeout+100 ms 内返回且无残留 | T | ≤1.1 s；`ps` 无残留 |
| AU10.6 | `/bin/echo ok` 200 次 P50/P95 与降幅 | R | P50≤8 ms、P95≤15 ms、降幅≥50% |
| AU10.7 | 4 MiB 截断可观测（标志/字节数或取消上限） | T+C | 代码审查 + 1 例断言 |
| AU10.8 | stdout/stderr 各 1 MiB 交替不丢不串 | T | 两路精确 |
| AU10.9 | 等待不阻塞执行器线程池；主线程阻塞 ≤16 ms | C+R | 审查 + 测量 |
| AU10.10 | ps/lsof/networksetup/du/dig 解析回归 | T | 全绿、188 基线不减 |

## 门禁与失败处理（acceptance §7）

| 门禁 | 内容 | 通过条件 |
| --- | --- | --- |
| G1 | `swift build -c release` + `build_app.sh`（+ tests 构建） | 0 warning / 0 error（`gates.sh`） |
| G2 | `swift test` | 188 基线全绿 + ≥24 新增；`gates.sh` 门槛 `≥212` |
| G3 | §4 逐条证据 | 每条有 §6.2 规范证据；缺一即不通过 |
| G4 | 负例清单（AU02.4–7、AU05.1、AU09.2、AU10.5、AU01.2） | 真实跑过（fake 执行器/真实 UI） |
| G5 | QA 复验 + UI 复核（AU-05/AU-08 可见面） | 两者 verdict=pass；实施方不自评 |

失败处理：按项回退，不整包打回；任一 P0 失败 → v0.8.1 不发版，无降级路径；越界修 AU-11+ 一律回退。
