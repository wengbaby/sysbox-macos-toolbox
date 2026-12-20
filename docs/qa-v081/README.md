# SysBox v0.8.1 Batch1（AU-01~AU-10）QA 工具包

- 归属：QA t5（`qa-engineer` / 功能验证师）。只读仓库，仅写 `docs/qa-v081/**` 与 `docs/qa-v081-report.md`。
- 判据来源：**[v0.8.1 acceptance](../2026-12-20-sysbox-v081-acceptance.md) §4（89 条判据）+ §7 门禁**；
  PRD 仅作背景，行号与缺陷面以 acceptance §2 为准（`docs/2026-12-20-sysbox-v081-prd.md`）。
- 状态：**工具与用例已就绪；静态契约已在实现中间态跑通 40/40（非最终结论）、夹具已生成**。
  等待 captain 通知「实现就绪」后再跑 `gates.sh` 与写报告。

## 目录

| 路径 | 用途 |
| --- | --- |
| `README.md` | 复跑手册、证据约定、与 t2/t3/t4 的接口 |
| `checklist.md` | AU-01~AU-10 判据 → 探针 → 通过阈值 → 证据落点 |
| `scripts/gates.sh` | 门禁：build warning / swift test / app 组装 / DMG 校验 / 静态检查 |
| `scripts/static-checks.sh` | 10 组静态断言（修复后应全 PASS；修复前作为基线应全 FAIL） |
| `scripts/fixtures.sh` | 生成 AU-01 / AU-05 / AU-06 的可复现测试夹具 |
| `scripts/lib/swift_region.py` | 按函数体（跳过字符串/注释括号）取 Swift 源码区域 |
| `logs/` | 每次运行的时间戳日志（build/test/static/gate-summary） |
| `logs/grep-AUxx.y.txt` | 代码审查类判据的检索命令 + 输出（AU01.3 / AU04.4 / AU07.1 / AU07.2 / AU08.1 / AU10.1） |
| `fixtures/` | 夹具产物（>4MB 中文审计日志、不可读目录树、软链 du 期望） |

## 复跑顺序（实现就绪后）

```bash
cd /Users/wpc/code/deepseek-harness/mac工具箱

# 1) 夹具（幂等，可重复生成）
bash docs/qa-v081/scripts/fixtures.sh

# 2) 静态契约（快，30s 内）
bash docs/qa-v081/scripts/static-checks.sh

# 3) 完整门禁（release + tests 构建 + 测试 ≥212 例 + app + DMG + 静态，约 3–6 分钟）
bash docs/qa-v081/scripts/gates.sh
```

`gates.sh` 只采集证据，不改代码、不 commit；失败项写入 `gate-summary.txt`。
门槛可用环境变量覆盖：`BASELINE_TESTS=188 NEW_TESTS_MIN=24 EXPECT_VERSION=0.8.1`。

## 证据约定

- 每个 AU 的最终结论必须能指到：`file:line`（静态）、测试用例名 + 通过行（单测）、或 `logs/` + `fixtures/`（运行）。
- 实机 UI 项（AU-08 设置页 / 传感器 °F）另存 AX 树或截图到 `docs/qa-v081/shots/`，文件名为 `AU-08-<状态>.png`。
- 「未验证」不折算 PASS：例如 AU-03/AU-09 的真实授权弹窗与中途失败需注入桩或手动复现，缺证据则记「未验证」并说明替代证据。
- **证据路径差异**：acceptance §6.2 冻结 `docs/qa/v081/{shots,data,logs}/`，本任务合同限定写 `docs/qa-v081/**`。
  两者内容与命名保持一致；是否在交付前镜像到冻结路径，由 captain 决定（脚本只写 `docs/qa-v081/`）。
- 代码审查类判据没有 `logs/grep-*.txt` 输出即不计入（acceptance §6.2）。

## 与实现的接口（t2/t3/t4 交付物）

`static-checks.sh` 假定以下落点存在（若实现改了文件名/函数名，先改本目录脚本，不动产品代码）：

| AU | 期望落点 |
| --- | --- |
| 01 | `Audit/AuditLogger.swift: load()` |
| 02 | `Core/SystemCommand.swift: validatePrivileged()` 的 `mv` 分支 |
| 03 | `Services/ProxyService.swift: apply()`、`Services/NetworkInfoService.swift: setDNSServers()` |
| 04 | `Services/LaunchItemService.swift: trashDestination()` |
| 05 | `Features/Tools/ToolsView.swift: SBDiskScanner.scan` |
| 06 | `Services/DiskCleanupService.swift: parseDuSizes()` |
| 07 | `Services/WiFiService.swift: join/disconnect/setPower/requestLocationAuthorization` |
| 08 | `Features/Tools/ToolsView.swift: sensorRow()`、Sources 全量 `menuBarShow*`/`historyRetentionDays` |
| 09 | `State/ToolboxStore+Actions.swift: applyProxy()`、`ProxyService.applyBatch()` 单批命令 |
| 10 | `Core/SystemCommand.swift: execute()` |

## 已就绪的探针与缺口

- **S 静态**：AU01.3 / AU02 / AU03.1/.5 / AU04.1/.4 / AU05.4/.6 / AU06.1 / AU07.1–.4 / AU08.1/.4/.5 / AU09.1/.2 / AU10.1/.2 —— 见 `scripts/static-checks.sh`。
- **T 单测**：acceptance §6.4 的 27 项由实施方落在 `Tests/MacToolboxCoreTests/`；QA 跑 `swift test` 并对 §6.4 逐项点名。
- **R 运行/实机**：AU05.1–.3/.5/.7–.9（UI + `fs_usage`）、AU07.5（Time Profiler）、AU08.4–.8（截图）、AU10.6（计时）。
- **U 不可取证**：AU07.8（TSan）——若实施方未提供 TSan 日志，记「未取证 / 不通过」，不得记为通过。
- **M 人工**：AU-09 真实授权弹窗次数（可选证据，不替代 fake 断言）。

## 已知边界

- 提权链路的真实授权弹窗（AU-02/03/09）无法在自动化中安全触发；以「单测注入 `timedOut`/失败」+ 静态「回滚先于 throw」为主证据。
- AU-07 的 Thread Sanitizer 行为需真实 Wi-Fi 切换，QA 侧只做代码区域断言；TSan 由实现方在真实 Mac 上跑。
- AU-05 的 <100 ms 取消阈值只能由实现方的时间断言单测证明；QA 复核该测试存在且通过，并独立复算夹具规模。
