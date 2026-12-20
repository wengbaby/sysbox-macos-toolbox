# v0.8.2 Batch2（AU-11~AU-18）QA 用例与工具包

- 归属：QA t13。判据来源：PRD [AU-11~AU-18](../2026-12-20-sysbox-v081-prd.md) + captain 的 8 条验收口径（无独立 acceptance 文档时以此为准）。
- 状态：**准备阶段**（t10/t11/t12 实现中）。只写 `docs/qa-v082/**` 与 `docs/qa-v082-report.md`，不改产品代码、不 commit。
- 门禁目标：`swift build`（release + tests）**0 warning / 0 error**、`swift test` 全绿（不低于 222 基线）、
  `build_app.sh` + codesign、`dist/SysBox-0.8.2.dmg` **hdiutil verify VALID**、静态契约全 PASS。

## 目录

| 路径 | 用途 |
| --- | --- |
| `checklist.md` | AU-11~AU-18 判据 → 探针 → 阈值 → 证据 |
| `scripts/gates.sh` | G1 构建 / G2 测试 / G3 app / G4 DMG（0.8.2）/ G5 静态 |
| `scripts/static-checks.sh` | 8 组静态断言（实现后应全 PASS；实现前为基线红灯） |
| `scripts/lib/swift_region.py` | Swift 函数体区域提取 |
| `logs/` | 时间戳日志（build/test/static/gate-summary） |
| `data/` | 证据（audit 550/600 记录、URLSession 50 次、refreshAll 计时、快照/审计条数） |
| `shots/` | UI 证据（AU-11 徽章、AU-14 当前页刷新） |

## 复跑（实现就绪后）

```bash
bash docs/qa-v082/scripts/static-checks.sh
bash docs/qa-v082/scripts/gates.sh     # BASELINE_TESTS=222 EXPECT_VERSION=0.8.2
```

## 与实现的接口

| AU | 期望落点 |
| --- | --- |
| 11 | `Shell/RootView.swift`：共享 `requiresAttention`/权限摘要；`accessBadge` 与 `needsAttention` 同源 |
| 12 | `State/ToolboxStore.swift: refreshProcesses()`：`suspendedPIDs` 与新进程集合求交 |
| 13 | `Services/NetworkInfoService.swift`：临时 `URLSession` 全部 `finishTasksAndInvalidate()` 或复用 `static` 会话 |
| 14 | `Shell/SysBoxApp.swift` ⌘R 只增 `refreshToken`；`ToolboxStore.refreshAll()` 并发（`async let`/`TaskGroup`） |
| 15 | `State/ToolboxStore+Actions.swift: rollbackLastProxyChange`：1 条审计；按 `id` 过滤快照 |
| 16 | `Audit/AuditLogger.swift`：600 触发裁剪回 500；临时文件 `0o600` + `rename` |
| 17 | `Tests/MacToolboxCoreTests/`：`QuickActionServiceTests`、`WiFiServiceTests`、`PublicIPServiceTests` |
| 18 | 零引用：`deletePrivilegedItem`、`togglePrivilegedItem`、`deletionNotAvailableInTransitionState`、`setStateCommand`、`defaultRouteIPv6` |
