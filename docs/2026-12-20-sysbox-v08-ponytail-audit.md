# SysBox v0.8 Ponytail 审计闭环

- 时间：2026-12-20 09:30 (UTC+8)
- 审计方式：Gemini 网页版（Helium + 思考高）按 `ponytail-audit` 标准只读审计本次源码快照；分 UI 层与 Core/Tests 两批，因单次附件截断。
- 代码基线：Audit 1 `393b054`；UI 修复 `ffd9992`；Core 修复 `f7e6d08` / `8b529b1`。

## 第一轮（UI 层）发现并修复

| 级别 | 问题 | 修复 |
|---|---|---|
| P0 | `goPage` 用 `SBPager(pageSize:page:)` 重建，丢失自定义 `pageSizes` | 改为复制现有 pager 后改 page（`ffd9992`） |
| P0 | DNS 编辑 Sheet 用 `asyncAfter(0.35)` 串确认 Sheet，慢机会吞确认框 | 改 `.sheet(onDismiss:)` + pendingApply（`ffd9992`） |
| P0 | `pendingRevealPID` 被旧 `$processes` 快照提前消费，跨页跳转失败 | 仅匹配到目标 PID 后清空（`ffd9992`） |
| P1 | `SBAppIcon` 无 in-flight 去重；`NSWorkspace` 后台调用 | in-flight 去重 + 主线程取 LaunchServices 图标（`ffd9992`） |
| P1 | Toast 暂停时 10Hz `TimelineView` 空转；无效赋值 | 暂停时不跑 Timeline；删无效赋值（`ffd9992`） |
| P2 | 骨架未使用 `windowActive`、死代码 `showAll`/`savedFiltersIntact`/恒等三元 | 已删/接线（`ffd9992`） |

## 第二轮（Core/Tests）发现并修复

| 级别 | 问题 | 修复 |
|---|---|---|
| P0 | `WiFiService.scan()` 在 `Task.detached` 直接访问 `CWInterface`，与 `CoreWLANSession` 并发的串行队列约定冲突 | scan 整体放入 `hardware.perform`；join 在同队列重新扫描并 associate（`8b529b1`） |
| P0 | `AuditLogger` 先 `isSymbolicLink` 再 `FileHandle`，TOCTOU；`load`/`rewrite` 不防符号链接、无大小上限 | append 用 `open(O_NOFOLLOW)`，load `O_NOFOLLOW` + 尾部 4MB，rewrite 拒绝符号链接（`8b529b1`） |
| P0 | `ProxyConfiguration.differences` HTTPS 新值误用 `http.displayAddress` | 改 `https.displayAddress`，补单测（`f7e6d08`） |
| P1 | LaunchItem 父目录未 realpath 复核 | 补 `resolvingSymlinksInPath` 校验（`f7e6d08`） |
| P1 | `listServices` 超时仍解析半截输出 | 先判 `timedOut` 抛错（`f7e6d08`） |
| P2 | `SCUtilDNSParser` 重复 `search domain` 分支 | 删除（`f7e6d08`） |

## 仍未修（发布说明需披露）

1. **`ProcessController.privilegedSignal`**：管理员授权对话框停留期间 PID 仍可能被复用；已在命令前做 startTime/uid fail-closed 复核，但 `osascript` 提权与 kill 之间非原子。长期应迁移到带 pid+startTime 校验的特权 Helper。
2. **`SystemCommand.execute`**：10ms `usleep` 轮询；超时只 kill 子进程，未清理孙进程组；大输出尾部可能丢。属 P1，未在 v0.8 改。
3. **`ProcessGuard`** 未覆盖 Finder/Dock/SystemUIServer；`suspendProcess` 无二次确认。属 P1，需产品确认。
4. **120Hz 门禁未达标**：v0.8 四页滚动 HTR 30–95ms/s、缩放 214.8ms/s、max 491ms；切页较 v0.7 改善 31–77%，但未达 PRD P95≤10ms / 0 次≥100ms。详见 `docs/2026-12-20-sysbox-v08-performance-after.md`、`docs/qa-v08-report.md`。
5. **footprint 178MB**（磁盘 199MB），高于自定 123MB 门禁；已通过磁盘每类 20 行封顶从 226MB 降下来，但未达目标。

## 结论

两轮审计确认的 **P0 已全部修复并有测试**（188 tests 绿）；剩余为 P1 架构/性能项，需在 v0.9 继续。v0.8 可作为功能候选版，不能宣称「120Hz 已达标」。
