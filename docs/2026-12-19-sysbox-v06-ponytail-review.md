# SysBox v0.6 Ponytail 增量审计

- 时间：2026-12-19 23:50 (UTC+8)
- 范围：`0c37991..579388f` 的 v0.6 变更（顶栏、分页、启动项批量删除、进程应用列、系统 CPU/内存、传感器），不是全仓重审；全仓审计见 `docs/2026-12-19-sysbox-ponytail-audit.md`。
- 负载假设：单机桌面 App，1 个用户，前台 2s 采样，约 1,100 个进程 / 940 个启动项。

## What this repo does

SysBox 是 macOS 原生系统工具箱：查看进程、启动项、代理、Wi-Fi、网络与传感器，并执行少量白名单系统动作。v0.6 把列表改为分页、启动项改批量表、数据口径改为系统级 CPU/内存和真实传感器。

## Must fix（已在 579388f 修复）

1. **CPU/GPU 温度把“最高”标成“平均”**（`Sources/MacToolboxApp/Features/Tools/ToolsView.swift`）
   - **What this is:** 传感器页每行显示“平均 11 路”。
   - **Problem:** 核心层 `SensorService.reading` 对 CPU/GPU 用 `values.max()`（峰值），UI 却写“平均”；用户会以为 58.4℃ 是 11 路均值，实际是最高一路。
   - **Fix:** UI 改为“最高 11 路 / 最高 3 路”，卡片标题改“按通道聚合”；电池/风扇仍标“平均”。已在 579388f 修复。
   - **If we skip it:** 温度口径错误，和用户最初“传感器没读取/数据不对”的投诉同一类。

## Should fix（不阻塞 v0.6）

2. **进程页底部有三行重复页脚**（`Features/Processes/ProcessesView.swift`）
   - What: 分页栏下还有“共 N 个进程 · 本页 50 行 · 上次更新”和“当前为扁平进程列表”两行。
   - Problem: 垂直空间浪费，信息与分页栏重复；不影响正确性。
   - Fix: 把“上次更新”并进分页栏左侧，删掉重复统计行；扁平列表说明移到帮助 tooltip。
   - If skip: 960 高度下表格少显示约 1 行。

3. **进程/启动项两个 overlay 抽屉各写一份壳**（`ProcessesView.swift` / `LaunchItemsView.swift`）
   - What: 两处都是 344pt + 圆角 + 阴影 + 0.08 遮罩。
   - Problem: 改宽度/遮罩/关闭行为要改两处，容易漂移。
   - Fix: 抽一个 `SBInspectorOverlay` 容器；两边只传 content。
   - If skip: 现在一致，但下次改会漂移。

4. **传感器私有 API 无版本白名单**（`Services/SensorService.swift` / `SMCFanReader.swift`）
   - What: `dlopen` IOHID 私有符号 + AppleSMC ABI。
   - Problem: macOS 大版本若改符号/SMC 结构，可能读到错误值或返回 nil；当前已有 `unavailable/unsupported` 降级和值域检查（0<temp<200）。
   - Fix: 加一条 `shortcut:` 注释记录“私有 API，macOS 大版本需回归”，并把 `readHardware` 的真实值域测试保留。
   - If skip: 升级 macOS 后可能显示不可用（可接受），极端情况可能误读（值域检查已降低风险）。

## Nice to have

5. **总览 CPU 3.08% 略超 3% 目标**：传感器每 5s 采样在总览页也跑；可在非“系统工具·传感器”页暂停/拉长到 15s，预计回到 3% 内。
6. **应用列无 18×18 图标**：纯文本，视觉锚点弱；加 `NSRunningApplication.icon` 即可，但要缓存，避免每次刷新取图标。
7. **分页上一页/下一页只有图标**：可加 tooltip 或 `PageUp/PageDown` 文案，提升可发现性。

## Verdict

健康。v0.6 的核心路径（系统 CPU/内存、传感器、启动项批量删除、分页、overlay 抽屉）都有测试或实机证据；唯一确认的正确性问题（温度峰值标成平均）已修。剩余为 P2/P3。

**Lean:** 可再删约 30–50 行：合并两个抽屉壳、删进程页重复页脚；无新增依赖可删。

**Not checked:** 深色模式逐屏、菜单栏面板、`/Library` 真实管理员删除（QA 只验证到授权面板后取消）、macOS 未来版本私有 API 行为。
