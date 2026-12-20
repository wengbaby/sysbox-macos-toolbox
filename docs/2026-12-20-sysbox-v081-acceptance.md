# SysBox v0.8.1 Batch 1 验收矩阵与范围冻结

| 项 | 内容 |
|---|---|
| 文档 | `docs/2026-12-20-sysbox-v081-acceptance.md` |
| 版本 / 状态 | v1.0 · **范围冻结**：生效后不再新增需求；只允许按 §8 追加裁决记录、按 §9 记变更 |
| 输入 | `docs/2026-12-20-sysbox-v081-prd.md`（下称 PRD，随提交 `855341c` 落地）；代码基线 **`855341c`**（v0.8.0 收口 + PRD）；`docs/2026-12-20-sysbox-v08-acceptance.md`（下称 v08-A，继承其证据规范与门禁纪律） |
| 角色 | 产品经理定判据（本文）；后端/前端实施；QA 取证；UI 复核 AU-05/AU-08 的可见面；captain 决定发版 |
| 一句话结论 | 本批**只做 P0**：AU-01～AU-10 共 10 项、**89 条判据**。AU-11～AU-20（8 项 P1 + 2 项 P2）**明确延后**，不进本批任何提交。PRD 的行号引用在基线上整体偏移（§2 已重钉），3 项需求的缺陷面比 PRD 描述更窄（AU-07 / AU-09 / AU-10），判据已按代码事实收窄，不放宽也不虚增 |

> 本文只定义「怎样才算做完、凭什么证据算」，不写实现方案。实现方式归实施方，取证方式归 QA。

---

## 1. 范围冻结摘要

### 1.1 本批十项（全部 P0，全部 Batch 1）

| 项 | 缺陷类别 | 基线位置（`855341c`） | 判据节 | 判据数 |
|---|---|---|---|---|
| AU-01 审计截断静默清空 | 数据丢失 | `Audit/AuditLogger.swift:160` | §4.1 | 9 |
| AU-02 提权 `mv` 目标过宽 | 提权越权 | `Core/SystemCommand.swift:363` | §4.2 | 10 |
| AU-03 超时跳过回滚 | 配置残留 | `ProxyService.swift:145`、`NetworkInfoService.swift:131` | §4.3 | 9 |
| AU-04 同名 plist 碰撞 | 静默失败 + 线程安全 | `LaunchItemService.swift:392-405` | §4.4 | 9 |
| AU-05 扫描取消失效 | 交互失真 + 统计失真 | `ToolsView.swift:550,561,569` | §4.5 | 9 |
| AU-06 `du` 软链前缀失配 | 数据显示错误 | `DiskCleanupService.swift:471-479` | §4.6 | 8 |
| AU-07 主线程触碰 CoreWLAN/XPC | 主线程阻塞 | `WiFiService.swift:125,145,302,332,349` | §4.7 | 8 |
| AU-08 假设置 + 温度单位不生效 | 假开关 | `SettingsView.swift:304,310,358`；`AppSettings.swift:31-36`；`ToolsView.swift:781-792` | §4.8 | 8 |
| AU-09 多服务代理 N 次弹窗且不回滚 | 提权边界 + 误报 | `ToolboxStore+Actions.swift:435-470` | §4.9 | 9 |
| AU-10 固定 `usleep` + 轮询 | 延迟 + 截断风险 | `SystemCommand.swift:503-522` | §4.10 | 10 |

**合计 89 条。** 判据编号形如 `AU01.1`，与 PRD 的 AU-01 一一对应。

### 1.2 延后项（**本批不做，见 §5**）

AU-11（权限徽章口径）、AU-12（`suspendedPIDs` 清理）、AU-13（`URLSession` 泄漏）、AU-14（`⌘R` 与 `refreshAll` 并发）、AU-15（回滚重复审计 + 快照竞态）、AU-16（审计 600 条平摊压缩）、AU-17（三组补充单测）、AU-18（死代码清理）、AU-19（三大视图拆分）、AU-20（磁盘 4 根目录并发）。

其中 4 项与本批**改同一文件**（AU-15/AU-16 → `AuditLogger` 与 `ToolboxStore+Actions`；AU-17 → 依赖 AU-07 与 AU-13；AU-20 → 依赖 AU-06）。**同文件不是合批理由**：本批改动限定在缺陷点本身，越界即退回（§3.3）。

### 1.3 与本批耦合的两条相邻关系（不是本批范围，但必须写在交付说明里）

| 关系 | 说明 | 处理 |
|---|---|---|
| AU-04 → AU-02 | 生成的废纸篓目标名必须通过 AU-02 的新校验 | 同一批次内交付；AU-02 先落地，AU-04 依赖其校验函数 |
| AU-09 → AU-03 | 批量代理的超时回滚语义与 AU-03 一致 | 同一批次内交付；`AU09.6` 与 `AU03.1` 使用同一回滚口径 |

---

## 2. 基线核对（先读这节，避免按 PRD 行号或过期前提开发）

核对时点：**代码 `855341c`**（v0.8.0 收口 + PRD 提交，`git show 855341c:<path>` 复现全部行号）。本节只钉事实，不评价实现质量。

| # | PRD 断言 | 基线事实 | 结论 |
|---|---|---|---|
| 1 | AU-01 在 `AuditLogger.swift:126-139` | 实际 `load()` 在 **L148-171**，可失败解码在 **L160**；`seek` 到 `size - 4MiB` 在 **L157** | **行号整体后移（126-139 → 148-171）**；缺陷成立且比 PRD 更明确：`guard let text = String(data:encoding:.utf8) else { return }` 之后无任何兜底，`entries` 保持旧值（init 时为空）→ 静默清空 |
| 2 | AU-02 在 `SystemCommand.swift:293-296` | 实际 **L363**：`guard destinationURL.path.hasPrefix("/Users/"), destinationURL.path.contains("/.Trash/")` | 成立。且 `standardizedFileURL` 已消除 `..`，但**不含 `resolvingSymlinksInPath`**，软链父目录仍可逃逸 |
| 3 | AU-03 在 `ProxyService.swift:131,144-145`；`NetworkInfoService.swift:122` | `ProxyService.apply` 的 `throw ProxyServiceError.commandTimedOut` 在 **L145**，随后被 **L159 `catch let error as ProxyServiceError { throw error }`** 原样重抛 → **不经过 `tryRestore`**（紧随其后的 `catch { tryRestore }` 够不到它）。DNS 侧 `setDNSServers`（L103 起）在 **L131** 抛 `NetworkServiceError.timedOut`，catch 链只有 **L136** 的 `catch let error as CommandError` → **无 catch-all，直接逃出** | 成立，且两条路径的「跳过回滚」机制不同（一条被 `catch` 重抛、一条无 catch），修法必须分别覆盖 |
| 4 | AU-04 在 `LaunchItemService.swift:277-285` | 实际 `trashDestination` 在 **L392-396**，共享格式化器在 **L399-405**：`stamp` = `"yyyy-MM-dd HHmmss"`（**秒级**）+ `base + " " + stamp + ".plist"` | 成立。注意目标名**含空格**，AU-02 的文件名规则必须允许空格，否则 AU-04 生成的名字会被自己的校验拒掉 |
| 5 | AU-05 在 `ToolsView.swift:528-555,561-579` | `SBDiskScanner.scan` 在 **L549-553** 用 `Task.detached`；`enumerateSynchronously` 在 **L569/L589** 检查 `Task.isCancelled`；`errorHandler: { _, _ in true }` 在 **L561** | 成立。`Task.detached` 不继承父取消 → 内层 `Task.isCancelled` 恒 false；`skipped` 只在 **L586** 的 `resourceValues` 抛错时 +1，**`errorHandler` 完全不计** |
| 6 | AU-06 在 `DiskCleanupService.swift:364-371` | 实际 `parseDuSizes` 在 **L471-481**：`rootPath = canonicalPath(of: root)`（**解析软链**），L477 用 `path.hasPrefix(rootPath + "/")` 比较 **du 输出的未解析路径**；L461 传给 `du` 的是 `root.standardizedFileURL.path`（**不解析软链**） | 成立，且根因是**两侧口径不一致**（du 收未解析路径、比较用已解析路径），修法二选一即可 |
| 7 | AU-07 在 `WiFiService.swift:118,259,287-291,301`，称 `join`/`disconnect`/`setPower` 在 `@MainActor` **直接调用** `CWWiFiClient` | 提交 `8b529b1` 已把三者的**主体**迁入 `hardware.perform`。**残留 4 处仍在 `@MainActor`**：L145-146 `private var interface` → `CWWiFiClient.shared().interface()`；L302 / L349 `guard interface != nil`；**L332-336 `disconnect` 里 `guard let iface = interface` + `iface.powerOn()`（真·CWInterface 调用）**；L125 `requestLocationAuthorization` 同步读 `locationManager.authorizationStatus` | **PRD 部分过期**：工作量从「M」下调为「S」，但缺陷**仍成立**（`disconnect` 的 `powerOn()` 是硬证据）。判据按「MainActor 方法体内零触碰」写，不按「重写三个方法」写 |
| 8 | AU-08 三字段无读取处；`sensorRow` 忽略单位 | 三字段仅在 `AppSettings.swift` 与 `SettingsView.swift` 出现；`MenuBarExtra` 用固定 `systemImage`（`SysBoxApp.swift:37`），真开关是 `app.menuBarEnabled`。`BatteryToolsTab.tempText`（`ToolsView.swift:624-630`）已按单位转换，`SensorsToolsTab.sensorRow`（L781、L792）直接 `Text(reading.displayText)` | 成立。另注：`AppSettings.init(from:)` 已对**每个键**用 `decodeIfPresent`，删字段的向前兼容是**既有能力**，只需不破坏 |
| 9 | AU-09 在 `ToolboxStore+Actions.swift:334-346`，称循环逐个 `apply` 导致 N 次弹窗 | 实际 **L465-470**。且 **L461-464 已有一条合并路径**：当所有服务的归一化配置**相同**时，合并为一次 `applyProxy`（→ 一次授权） | **PRD 部分过期**：缺陷只在**异构配置**分支（多服务主机/端口不同）。判据聚焦异构，同构路径只作回归 |
| 10 | AU-10 在 `SystemCommand.swift:395-417` | 实际 **L503-522**：`while process.isRunning { … usleep(10_000) }` + `usleep(25_000)`（L520）+ `readabilityHandler` 收尾 | 成立。另发现 PRD 未提的**同源缺陷**：`LockedBuffer`（L539-562）在 4 MiB 上限处**静默截断**，无任何标志位 → 见 `AU10.7` |
| 11 | PRD 未提 | `Package.swift` 只有 `MacToolboxCoreTests` 依赖 `MacToolboxCore`，**executable target 不可 import** | AU-05 与 AU-08 的 UI 侧逻辑**无法单测**，除非把纯逻辑下沉到 Core。见 §3.2 |
| 12 | 基础测试量 | `Tests/MacToolboxCoreTests/` 现有 **188** 个测试方法（与 v08-A §10.3 的 `188/188` 一致） | 本批以 188 为基线，只许增加不许减少 |

**工作树快照（不构成证据，仅防误判）**：本文取证时点（`504197b` 文档 HEAD）之后，实施与 QA 已并行开工：`ProxyService.swift`、`NetworkInfoService.swift`、`WiFiService.swift`、`ToolboxStore+Actions.swift`、`AuditLogger.swift`、`SystemCommand.swift`、`LaunchItemService.swift`、`DiskCleanupService.swift`、`SettingsView.swift`、`ToolsView.swift`、`AppSettings.swift` 及 2 个测试文件处于未提交修改；`docs/qa-v081/` 已建立。**因此「工作树里代码已改成什么样」不能作为任何 `AU-*` 条目的通过证据**——通过必须以最终构建上复现的判据证据为准（纪律 3）。

**由此产生的四条纪律：**

1. **判据不因 PRD 行号或缺陷面变化而放宽。**上表 7/9 收窄的是**实现范围**，不是通过标准。
2. **不许用「PRD 没写」当免责。**第 10 条的静默截断、第 5 条的 `errorHandler` 漏计，都在 `AU10.7` / `AU05.6` 落码。
3. **实现可与本文并行推进，但判据以本文为准。**本文在 `855341c` 上取证；工作树中已存在未提交改动时，不得据「我本地已经改了」主张某条通过——通过以最终构建的判据证据为准。
4. **每张证据必须带铭牌**（版本 / 构建时间 / 基线 commit / 是否注入）。本批 3 项是「静默」类缺陷（无声数据丢失、无声跳过、无声截断），没有铭牌无法排除「看的是旧构建」。

---

## 3. 三条裁决（范围冻结的核心）

### 3.1 A1 — 本批只做 P0，AU-11～AU-20 一律不碰

**裁决**：v0.8.1 的交付物 = AU-01～AU-10 的修复 + 其判据证据。AU-11～AU-20（含 8 项 P1 与 2 项 P2）**不进本批任何提交**，即使改到同一文件、即使只需一行。

**依据**：PRD §三 分批实施计划明确 Batch 1 = `v0.8.1` = AU-01～10；§四 延后项另立 PRD。Batch 1 的性质是**热修**（数据丢失 / 提权越权 / 未回滚 / 主线程阻塞 / 假开关），P1 属「加固」，两者混批会让回归面失控。

**按文件列的越界信号**（出现任一项即退回，不进入验收）：

| 文件 | 本批允许的改动 | 明确禁止（属 AU-11+） |
|---|---|---|
| `AuditLogger.swift` | `load()` 的编码与首行丢弃 | 600 条平摊压缩、`rename` 原子替换、权限窗口（AU-16） |
| `SystemCommand.swift` | `mv` 目标校验（L363 起）、`execute` 的等待与收尾（L503-522） | 放宽 `SystemTool` 公开白名单、新增提权命令类型 |
| `LaunchItemService.swift` | `trashDestination` 与格式化器 | 删除 `deletePrivilegedItem` / `togglePrivilegedItem` 等死代码（AU-18） |
| `ToolboxStore+Actions.swift` | 多服务代理的批量入口与失败/取消分支 | 回滚去重、快照栈并发修正（AU-15）、`refreshAll` 并发（AU-14） |
| `DiskCleanupService.swift` | `parseDuSizes` 的路径口径 | 4 根目录并发扫描（AU-20） |
| `WiFiService.swift` | 4 处 `@MainActor` 触碰迁出 | 新增 WiFi 单测（AU-17） |
| `RootView.swift` | **零改动** | 权限徽章口径（AU-11） |
| `ToolboxStore.swift` | **零改动** | `suspendedPIDs`（AU-12）、`refreshAll`（AU-14） |
| `NetworkInfoService.swift` | `setDNS` 超时回滚 | `URLSession` 复用（AU-13）、`defaultRouteIPv6` 删除（AU-18） |
| 三大视图文件拆分 | **零改动** | AU-19 |

### 3.2 A2 — AU-05 / AU-08 的「可测性」按下沉处理，不接受「在 App target 所以没测试」

**裁决**：`Package.swift` 的测试 target 只依赖 `MacToolboxCore`，`MacToolboxApp` 是 executable target、不可 import。因此：

1. **存在纯逻辑的，必须把纯逻辑下沉到 Core 并被单测覆盖**：AU-05 的取消桥接（原子取消标志 + 遍历前置检查）、AU-08 的温度格式化（`°C`/`°F` 同口径）。下沉方式由实施方定，**但不得为测试而放宽任何安全白名单**（例如为 AU-10 的大输出测试往 `SystemTool` 里加 `cat`——那等于同步放宽 AU-02 的提权面）。
2. **纯 UI 行为，以 UI 证据验收**，不要求单测：AU-05 的取消后 UI 回 idle、skipped 展示；AU-08 的切换后立即刷新与两页一致。
3. **允许的测试接缝**：`SafeProcessRunner.execute` 目前是 `private static`（L450）。为 `AU10.3`/`AU10.4` 提供 `internal`（非 `public`）入口是被允许的，且**这是本批唯一允许为测试新增的接缝**。

### 3.3 A3 — 判据必须「可观察 + 有容差」，不接受「改好了」「应该没问题」

**裁决**：

1. 每条判据必须能在**最终构建**上被第三方（QA/UI）独立复现，或由**已提交的单测**证明。
2. 数值类判据一律写容差（ms / 字节 / 次数 / 条数），不用「明显」「显著」。
3. 「代码审查类」判据（如 `AU07.1`）必须给出可执行的检索命令与期望命中数（`0` / `= 1`），不得只写「审查确认」。
4. 负例与安全红线判据**不可降级**（`AU02.4`～`AU02.7`、`AU05.1`、`AU09.2`、`AU10.5`）。
5. **实施方不得自评。**`AU-*` 的通过结论只能来自 QA 复验或独立复核；PM 只定判据，不参与实现（继承 v08-A §7 G6）。

---

## 4. 验收矩阵 AU-01…AU-10

判据编号 `AU<项>.<序>`。每项给「用户/系统问题 → 判据表（含容差）→ 证据 → 非目标 → 实现约束」。

### 4.1 AU-01 审计日志 >4 MiB 静默清空 · P0

**问题**：日志超过 4 MiB 时从 `size − 4 MiB` 处直接切字节。若切口落在 3 字节中文的第 2 字节，`String(data:encoding:.utf8)` 返回 `nil`，`load()` 直接 `return`——`entries` 停留在空数组，界面上历史记录「凭空消失」，下一次写入还会用空列表重写文件。

| 编号 | 判据 | 容差 |
|---|---|---|
| AU01.1 | 构造 > 4 MiB、含中文文案的 `audit-log.jsonl`，`AuditLogger(fileURL:maxEntries: 500)` 初始化后 `entries` | **> 0**（且 = `min(有效行数, 500)`） |
| AU01.2 | 精确构造 `size − 4 MiB` 落在某个 3 字节中文字符**第 2 字节**（偏移处字节 ∈ `0x80…0xBF`）：首条残行被静默跳过，其余行全部解出 | 条数精确相等；残行 **0 次**进入 `entries`；**不抛错** |
| AU01.3 | `load()` 读路径不再使用可失败解码 | `git show <构建 commit>:Sources/MacToolboxCore/Audit/AuditLogger.swift` 中 `load()` 函数体内的 `String(data: data, encoding: .utf8)` 命中 **= 0** |
| AU01.4 | 无截断（`size ≤ 4 MiB`）时行为不变 | 500 条完整读回；顺序、`timestamp`、`module`、`detail` 与源文件逐字段一致；`entries.count` 与 `LC_ALL=C grep -c ''` 行数一致（±0） |
| AU01.5 | 全部为非法 JSON 行（4 MiB 垃圾）：不崩、不写盘、`entries` 为空，磁盘文件 sha256 前后一致 | 一致 |
| AU01.6 | 边界：文件恰好 4 MiB 且首字节为 `{`（行首）→ **不丢弃任何行** | 条数精确相等 |
| AU01.7 | 边界：文件 4 MiB + 0 字节余量、但 `size − 4 MiB` 正好落在 `\n` 上 → 首字符是换行导致的首空行不得产出空条目 | 无空/重复条目 |
| AU01.8 | 500 条上限与尾部裁剪语义不变（`suffix(maxEntries)`）；**不得**借机引入 600 条平摊策略 | `entries.count ≤ 500`；`grep -c "600"` 于该文件 = 0 |
| AU01.9 | 中间夹杂 1 行坏 JSON：坏行跳过，其余照读（既有行为不回归） | 条数 = 有效行数 |

**证据**：`data/au01-4mb-chinese.jsonl`（> 4 MiB，含说明文件记录切口偏移与落在第几字节）、单测输出（AU01.1/2/4/5/6/7/9）、`AU01.3` 的检索命令与输出、磁盘 sha256 前后对比（AU01.5）、`entries` 条数与行数对照表。

**非目标**：不做 600 条平摊压缩、不做 `rename` 原子替换、不改 500 条上限、不改 JSONL 格式、不引入 SQLite、不改 `O_NOFOLLOW` 与 `0600` 语义。

**实现约束**：`load()` 是 `@MainActor` 的 init 路径，修法必须保持「只读尾部 4 MiB」的内存上限（不得改成整文件读入）；`String(decoding:as: UTF8.self)` 会把残字节变成 U+FFFD，因此**首行丢弃是必需项，不是可选项**。

---

### 4.2 AU-02 提权 `mv` 目标收紧到当前用户 `.Trash` 根 · P0

**问题**：目标只检查 `/Users/` 前缀与 `/.Trash/` 子串。可移动到**其他用户**的废纸篓、`~/.Trash` 的**深层子目录**、以及**经由软链逃出**废纸篓的位置。这是提权批处理里唯一的文件写入原语，边界过宽等于把 `mv` 当成通用提权搬运工。

| 编号 | 判据（目标路径） | 期望 |
|---|---|---|
| AU02.1 | `~/.Trash/com.foo.plist` | **放行** |
| AU02.2 | `~/.Trash/com.foo-1734680000-a1b2c3d4.plist`（AU-04 的真实产物，含连字符） | **放行** |
| AU02.3 | `~/.Trash/com.foo 2026-12-20 123456.plist`（**含空格**，兼容旧格式） | **放行** |
| AU02.4 | `/Users/other/.Trash/a.plist` | **拒绝** |
| AU02.5 | `~/.Trash/sub/a.plist`（深层子目录） | **拒绝** |
| AU02.6 | `~/.Trash/link/a.plist`，其中 `~/.Trash/link → /tmp` | **拒绝** |
| AU02.7 | `~/.Trash/../Desktop/a.plist` | **拒绝** |
| AU02.8 | 源侧规则不回归：非 `/Library/LaunchAgents`\|`LaunchDaemons`、非 `.plist`、含 `..`、含控制字符 → 拒绝；`mv` 只接受 `-n <源> <目标>` 三参数形式 | 全拒 |
| AU02.9 | 校验可被单测直接调用（纯函数），不依赖 `osascript` 或真实提权 | 单测可跑 |
| AU02.10 | 规范路径唯一化：判据以 `resolvingSymlinksInPath().standardizedFileURL` 的废纸篓根为唯一真值；home 本身含软链时（`NSHomeDirectory()` ≠ realpath）结论不翻转 | 两例一致 |

**证据**：新增单测（AU02.1～02.10 共 10 例，含 AU-04 生成名的正向例）、`SystemCommand.swift` 的改动 diff 片段、负例 4 条的失败原因文案截图或断言输出。

**非目标**：不新增提权命令类型；不放宽 `SystemTool.privilegedAllowed`；不改源侧白名单；不改 `ShellQuoting`；不为 `mv` 增加 `-f`/`-t` 等其它形态。

**实现约束**：拒绝必须是**抛出校验错误**（在 `privilegedScript` 构建阶段），不能靠运行时 `mv` 失败——否则授权弹窗已经弹出，用户会看到「点了同意但什么都没发生」。

---

### 4.3 AU-03 代理与 DNS 超时后自动回滚 · P0

**问题**：`runPrivilegedBatch` 超时返回 `timedOut = true` 时直接抛错：`ProxyService` 被 `catch let error as ProxyServiceError { throw error }` 原样重抛，`NetworkInfoService.setDNSServers` 干脆没有 catch-all。两条路径都**跳过 `tryRestore` / `restoreDNS`**，而 `osascript` 批次可能已执行了前半段命令 → 系统代理/DNS 处于「只改了一半」的状态，且用户只看到「超时」。

| 编号 | 判据 | 容差 |
|---|---|---|
| AU03.1 | `ProxyService.apply` 遇 `timedOut = true` → 触发 `tryRestore`（`FakeProxyExecutor.privilegedBatches` 中出现回滚批次，且内容对应写前快照） | 回滚批次 **≥ 1** |
| AU03.2 | 抛出的错误文案同时含「超时」与回滚结论（「已回滚/已恢复」或「回滚失败/请手动检查」） | 两项关键词均命中 |
| AU03.3 | 回滚成功时语义与既有 `applyFailed(rolledBack: true)` 一致（文案「已自动恢复修改前快照」）；回滚失败时为「回滚失败，请手动检查」 | 与既有分支同口径 |
| AU03.4 | 回滚本身超时/非零退出 → 不得吞掉；文案必须给出手动路径，且**不得**宣称已恢复 | 精确 |
| AU03.5 | `NetworkInfoService.setDNSServers` 遇 `timedOut` → 触发 `restoreDNS` | 回滚批次 **≥ 1** |
| AU03.6 | DNS 错误文案含回滚结论（同 AU03.2 的关键词集合） | 命中 |
| AU03.7 | 审计：超时+回滚写入**一条**审计记录，`detail` 含回滚结果（成功/失败），`result` 为 failure | 条数 = 1 |
| AU03.8 | 授权取消（`authorizationCancelled`）语义**不变**：零系统变更、**不触发**回滚、文案仍为「未修改任何系统设置」 | 回滚批次 = 0 |
| AU03.9 | 既有回滚路径不回归：回读不一致（`verificationFailed`）→ 仍回滚；`networksetup` 输出错误 → 仍回滚 | 全绿 |

**证据**：`ProxyAndNetworkTests` 新增 4～5 例（AU03.1/3/4/8/9）、DNS 侧 2 例（AU03.5/6）、审计条数断言（AU03.7）、`FakeProxyExecutor` / `FakeDNSServiceExecutor` 的批次记录打印、错误文案原文（`errorDescription` 单测）。

**非目标**：不改 `PrivilegedCommand` 白名单与参数校验；不改 60 s 超时值；不改回读校验的判等规则；不改「预读失败即中止」策略；不引入重试。

**实现约束**：`ProxyServiceError` / `NetworkServiceError` 都是 `Equatable`（既有单测依赖 `==` 比较），扩签名时**必须**让两处调用点与新签名同时改，不得破坏既有比较用例。

---

### 4.4 AU-04 同名 plist 废纸篓碰撞 + 共享 `DateFormatter` · P0

**问题**：`/Library/LaunchAgents/com.foo.plist` 与 `/Library/LaunchDaemons/com.foo.plist` 同秒批量删除时，目标名都是 `~/.Trash/com.foo yyyy-MM-dd HHmmss.plist`——完全相同。第二条 `mv -n` **静默跳过**，随后「源文件是否还在」判定给出模糊结论；同时 `static let trashStampFormatter` 是共享 `DateFormatter`（非线程安全），并发删除下可能产出畸形时间串。

| 编号 | 判据 | 容差 |
|---|---|---|
| AU04.1 | 同一批次传入 `LaunchAgents/com.foo.plist` 与 `LaunchDaemons/com.foo.plist` → 两个 `trashDestination` 字符串 | **互不相同** |
| AU04.2 | 两个目标均通过 AU-02 的校验函数（新格式名 + `AU02.3` 的空格旧格式各一例） | **2/2 通过** |
| AU04.3 | 同一路径连续生成 100 次目标 | **100 个互不相同** |
| AU04.4 | 共享 `DateFormatter` 已移除 | `grep -n "static let trashStampFormatter\|DateFormatter()" Sources/MacToolboxCore/Services/LaunchItemService.swift` 命中 **= 0** |
| AU04.5 | 并发安全：`DispatchQueue.concurrentPerform(iterations: 1_000)` 生成目标，结果集合大小与实际数量之差 | **= 0**（无竞争丢失/畸形） |
| AU04.6 | 仍是**一次**授权：整批 `runPrivilegedBatch` 调用 | **= 1** |
| AU04.7 | 目标名保留可识别性：包含原 `label` 或原文件名主干（用户在废纸篓里能认出是哪个启动项） | 精确 |
| AU04.8 | 删除结果判定仍按「源文件是否还在」，不信任 `mv` 退出码 | 代码审查 + 负例 |
| AU04.9 | 后缀格式稳定：长度与字符集可被 AU-02 校验接受，且不含 `/`、`.`、`..` | 精确 |

**证据**：新增单测 3～4 例（AU04.1/3/5）、AU04.4 检索输出、AU04.2 的交叉校验断言（AU-02 与 AU-04 同一测试文件）、一次批次的授权计数（AU04.6）。

**非目标**：不改批量删除的规划逻辑（`deletionPlan`）；不改 `bootout` 顺序；不改 skipped 原因文案；不引入 `FileManager.trashItem`（系统级项走 `mv` 是既定设计）。

**实现约束**：唯一性**必须**在名字里（不能靠「先 stat 再改名」的 TOCTOU 竞态）；且生成的目标名**不得**包含会破坏 `ShellQuoting` 的字符（本批不要求改 `ShellQuoting`）。

---

### 4.5 AU-05 大文件扫描取消失效 + 跳过数不统计 · P0

**问题**：扫描体跑在 `Task.detached`，**不继承**外层 `scanTask` 的取消信号，函数体内的 `Task.isCancelled` 恒为 `false`——点「取消」后后台仍在全盘遍历（用户看到 idle，磁盘还在响）。另一处：`errorHandler: { _, _ in true }` 直接返回 `true`，无权限/不可读目录**一个都不计**，摘要里的「跳过 N 个」永远不出现，用户以为扫描是全量的。

| 编号 | 判据 | 容差 |
|---|---|---|
| AU05.1 | 扫描启动后 200 ms 点「取消」：进度回调（已检查文件数）停止增长 | **< 100 ms** 内停止 |
| AU05.2 | 取消后 100 ms 窗口内不产生新的目录读取 syscall（`getdirentries`/`getattrlistbulk`） | **= 0** 次 |
| AU05.3 | 取消后 UI 回 `idle`，不显示「扫描完成」 | 精确 |
| AU05.4 | 取消桥接不依赖 `Task.detached` 的内层 `Task.isCancelled`：改用 `withTaskCancellationHandler` + 原子标志，或结构化子任务 | 代码审查（须指出具体机制与检查点位置） |
| AU05.5 | 含 `chmod 000` 子目录的测试目录扫描 → `skipped` | **≥ 1** |
| AU05.6 | `skipped` 口径与命名一致：计的是**目录**则命名与文案都写「目录」，计的是条目则写「条目」；`errorHandler` 与 `resourceValues` 两处都要计入，**不得**只算后者 | 代码审查 + 两例断言 |
| AU05.7 | 正常扫描不回归：同一目录、同一 `minBytes`，结果文件集合与 `855341c` 构建一致 | 集合差 **= 0** |
| AU05.8 | 取消后再次扫描可正常开始（无残留 `isScanning`/进度串扰） | 连续 3 轮 |
| AU05.9 | 扫描中切页/关窗 → 任务被取消，无后台空转（同上 AU05.1/05.2 口径） | 精确 |

**证据**：取消前后 progress 计数时间序列（`data/au05-cancel.tsv`，含时间戳/计数）、Instruments File Activity 或 `fs_usage` 截段（AU05.2）、`chmod 000` 用例的 UI 截图（AU05.5）、代码审查段落引用（AU05.4/05.6）、同目录扫描结果对照表（AU05.7）。

**非目标**：不改扫描器的统计口径（`totalFileAllocatedSize` 回退 `fileSize`）；不改 50 MB 阈值与 20 条上限；不改 `skipsHiddenFiles`/`skipsPackageDescendants`；不把扫描搬到 Core 之外的地方重新实现；不加进度百分比 UI。

**实现约束**：取消必须是**协作式**（检查点式），不得用「取消后丢弃结果」冒充停止——`AU05.2` 就是为此设的。

---

### 4.6 AU-06 `du` 软链路径前缀失配 · P0

**问题**：`parseDuSizes` 用**已解析软链**的 `rootPath` 去比对 `du` 输出的**未解析**路径。根目录本身或路径中含有软链（外置盘的 `DerivedData`、软链过去的 `Caches`）时，`hasPrefix` 全部失配 → 子目录体积全部丢失，界面显示 0 或未计算。

| 编号 | 判据 | 容差 |
|---|---|---|
| AU06.1 | `symlinkRoot → realDir` 布局，传入带软链前缀的 `du -d 1 -k` 输出 → 各子目录字节数 | **非 0**，且与真实值一致 |
| AU06.2 | `du` 输出中 root 自身那一行**丢弃**（不进结果） | 精确 |
| AU06.3 | 非软链 root 不回归：同一份 `du` 输出，结果字典与 `855341c` 实现逐键逐值一致 | 差 **= 0** |
| AU06.4 | 单位换算：`KB × 1024` | 精确（含 0 KB 与 > 4 GiB 两类） |
| AU06.5 | 软链**子项**（`du` 报的 `-type l` 行）仍出现在结果里，不因规范化被合并掉 | 出现且键唯一 |
| AU06.6 | 前缀相似不误匹配：root `/a/b` 不得吃掉 `/a/bc` 的行 | **= 0** 误收 |
| AU06.7 | 空输出 / 畸形行（无 `\t`、非数字 KB）/ 相对路径 → 跳过不崩 | 不抛错 |
| AU06.8 | 两侧口径一致：给 `du` 的路径与用于比对的前缀同源（都解析或都不解析），代码中可指出唯一口径点 | 代码审查 + 单测 |

**证据**：新增单测 3～4 例（AU06.1/2/3/6）、软链目录的 `ls -l` 与 `du -d 1 -k` 原始输出（`data/au06-du.txt`）、真实机软链 `~/Library/Caches` 场景的前后对比截图（如环境具备）。

**非目标**：不改 `du` 的参数（`-d 1 -k`）、不改超时、不改「软链不计子项体积」策略（`makeItem` 的既有分支）、不改成递归 `FileManager` 遍历、不做并发扫描（AU-20）。

**实现约束**：修法是**单向**的（统一到「都不解析」或「都解析」），不得同时保留两条比较路径——否则 AU06.6 会更难保。

---

### 4.7 AU-07 `@MainActor` 仍直接触碰 CoreWLAN 与同步 XPC · P0

**问题**（按基线收窄，见 §2 第 7 条）：主体已迁入 `hardware.perform`，但 **4 处仍在 `@MainActor`**：`disconnect` 在 L332-336 用 `guard let iface = interface` 后在主线程直接 `iface.powerOn()`；`join`/`setPower` 在 L302/L349 用 `guard interface != nil`（其内部是 `CWWiFiClient.shared().interface()`）；`requestLocationAuthorization` 在 L125 同步读 `locationManager.authorizationStatus`（实测主线程 ~109 ms 的同步 XPC）。

| 编号 | 判据 | 容差 |
|---|---|---|
| AU07.1 | `@MainActor` 隔离的方法体内不再出现 `CWWiFiClient.shared()` 与 `CWInterface` 类型使用 | 命中 **= 0**（检索命令见证据） |
| AU07.2 | `locationManager.authorizationStatus` 只出现在 `init` 与 `locationManagerDidChangeAuthorization` 中；`requestLocationAuthorization` 改读缓存 | 除这两处外命中 **= 0** |
| AU07.3 | `disconnect` 的 `powerOn()` 判定移入 `hardware.perform`（或等价的后台会话） | 代码审查 + 行为不变 |
| AU07.4 | `join`/`setPower` 的接口存在性判定移入 `hardware.perform`（不再在主线程取 `interface`） | 代码审查 |
| AU07.5 | 真机连续 20 次「开关 → 断开 → 连接」：主线程单次阻塞 | **≤ 50 ms**（Time Profiler 主线程最长调用段） |
| AU07.6 | 无新增并发访问：同一时刻只有一个 `CWInterface` 使用点（串行队列不变） | 代码审查 |
| AU07.7 | 行为不回归：无硬件（`en0` 不存在）、定位被拒、SSID 隐藏 三条分支的文案与返回值与基线一致 | 3/3 |
| AU07.8 | Thread Sanitizer 构建下上述 20 次操作 | **0 告警**（若环境不具备，标注为未取证，不得记为通过） |

**证据**：`grep -n` 检索命令与输出（AU07.1/02）、改动 diff、Time Profiler 主线程调用树截段（AU07.5）、三条降级分支的截图/单测（AU07.7）、TSan 日志或「未取证」声明（AU07.8）。

**非目标**：不改 `CoreWLANSession` 的串行模型；不改扫描节流/缓存；不改定位申请时机与文案；不新增 WiFi 单测套件（AU-17）；不引入 `nonisolated(unsafe)` 绕过检查。

**实现约束**：允许把「接口存在性」判定改为 `hardware.perform` 内的可选返回（例如 `perform` 抛 `CoreWLANError.noInterface`），但**不得**改变对外 `ActionResult` 的失败文案（AU07.7 锁住）。

---

### 4.8 AU-08 三个假设置控件 + 传感器温度单位不生效 · P0

**问题**：`menuBarShowCPU`、`menuBarShowThroughput`、`historyRetentionDays` 在设置页可切换，但全仓无读取处（菜单栏是固定图标，真开关是 `app.menuBarEnabled`）——**假开关**，违反 PRD §1.2 红线。同时 `SensorsToolsTab.sensorRow` 直接打印 `reading.displayText`（恒为 `°C`），与已支持 `°F` 的电池页割裂：同一份设置，两个页签两种结果。

| 编号 | 判据 | 容差 |
|---|---|---|
| AU08.1 | 设置页不再出现 3 个控件 | `grep -n "menuBarShowCPU\|menuBarShowThroughput\|historyRetentionDays" Sources/` 命中 **= 0** |
| AU08.2 | `AppSettings` 不再有 3 个字段；旧配置文件（含 3 个键）可正常解码，**其余字段全部保留** | 不抛错；非目标字段逐字段一致 |
| AU08.3 | 旧配置解码后重新编码：3 个键消失，其余键与值不变 | 差 **= 0** |
| AU08.4 | 温度单位切到 `°F`：传感器页所有温度读数以 `°F` 显示，1 位小数 | 全部行（含 CPU/GPU/电池/环境） |
| AU08.5 | 电池页与传感器页同一读数同口径：同值、同单位、同小数位 | 逐项一致 |
| AU08.6 | 切换**立即**生效（无需重启 App 或切页再回） | 5 s 内 |
| AU08.7 | 不可用传感器保持「—」/「不可用」文案，**不**因单位换算变成 `0.0 °F` | 精确 |
| AU08.8 | 菜单栏仍为固定图标，未因此项新增任何「菜单栏读数」能力（不新增假读数） | 截图 + 代码审查 |

**证据**：设置页三处控件消失的截图（改前/改后）、旧 JSON 兼容单测（AU08.2/03）、`°C`/`°F` 两态的工具箱截图（电池页 + 传感器页并排）、不可用传感器的截图（AU08.7）、`grep` 输出（AU08.1）。

**非目标**（对应 PRD §四 延后项）：**不做**菜单栏 CPU/吞吐数值显示；**不做**历史数据按天持久化；不改设置页信息架构与分组标题；不改其它设置项；不新增遥测。

**实现约束**：温度格式化必须**单一实现**（电池页与传感器页共用），否则 AU08.5 无法稳定成立；下沉到 Core 后须有单测（§3.2）。

---

### 4.9 AU-09 多服务代理合并为单次授权 + 统一回滚 · P0

**问题**（按基线收窄，见 §2 第 9 条）：**同构**配置已合并为一次授权；缺陷在**异构**分支（L465-470）：循环逐个 `apply`，每服务一次授权弹窗；用户在第 2 个弹窗点取消时，第 1 个服务已改，却 Toast「未修改任何系统代理设置」——**文案与系统状态相反**，且没有回滚。

| 编号 | 判据 | 容差 |
|---|---|---|
| AU09.1 | 2 个服务、**主机/端口不同**（异构）执行切换：`runPrivilegedBatch` 调用次数（= 授权弹窗次数） | **= 1** |
| AU09.2 | 同上，该唯一授权被取消 → 两个服务配置与写前快照完全一致 | 变更 **= 0** |
| AU09.3 | 取消后的 Toast/审计与实际状态一致（确为「未修改」）；**不得**再出现「已修改却报未修改」 | 文案与 fake 状态对账 |
| AU09.4 | 第 2 个服务的命令失败（非零退出）→ 第 1 个服务回滚至写前快照 | 该服务配置 = pre |
| AU09.5 | 回滚批次只含**已变更**目标（不重写未变更服务） | 精确 |
| AU09.6 | 超时 → 全部已变更服务回滚，文案含「超时」+ 回滚结论（与 `AU03.2` 同口径） | 命中 |
| AU09.7 | 同构配置路径不回归：仍为 **1** 次授权、结果正确 | 精确 |
| AU09.8 | 审计 1 条，`target` 列出全部服务；`result` 与实际一致（成功/取消/失败） | 条数 = 1 |
| AU09.9 | 回滚可用：`applyBatch` 成功后 `rollbackLastProxyChange` 仍能恢复（快照入栈） | 可复现 |

**证据**：`ProxyAndNetworkTests` 新增 4～5 例（AU09.1/02/04/05/07）、`privilegedBatches.count` 断言、取消与失败两态的 Toast 文案与 fake 终态对账表、审计条数断言。

**非目标**：不改单服务 `apply` 的语义；不改快照存储格式；不改预读失败即中止；不做方案预设的批量应用（`applyProxyProfile` 不改）；不改 AU-15 涉及的重复审计与快照竞态。

**实现约束**：新批量接口必须复用 AU-03 的回滚实现（`tryRestore`），不得写第二套回滚；「异构 → 一次批次」意味着命令列表要按服务拼接，**每个服务仍须各自通过 `validateNetworksetupArguments`**。

---

### 4.10 AU-10 移除固定 `usleep` 与 10 ms 轮询 · P0

**问题**：等待进程退出用 10 ms 轮询 + 退出后固定 `usleep(25_000)`。代价是每条命令 +25～35 ms（`ps`/`lsof` 这类高频命令直接体现在界面上），而收益是「等 `readabilityHandler` 收尾」——高负载下这个 sleep 并不保证收尾，**大输出仍可能被截断**。另发现：4 MiB 输出上限处的截断是**静默**的（`LockedBuffer.append` 直接 `prefix(remaining)`，无标志），调用方无法区分「命令只输出了 4 MiB」与「被切掉了」。

| 编号 | 判据 | 容差 |
|---|---|---|
| AU10.1 | 固定 `usleep(25_000)` 与 10 ms 轮询循环已移除 | `grep -n "usleep(25_000)\|usleep(10_000)" Sources/MacToolboxCore/Core/SystemCommand.swift` 命中 **= 0** |
| AU10.2 | 改用 `terminationHandler` + 带超时的信号量，或 `waitUntilExit`；收尾改为「先置空 handler，再排空剩余缓冲」 | 代码审查（须指出排空位置） |
| AU10.3 | 输出 **2.5 MiB** 文本的子进程：读取字节数与源文件**精确相等** | 差 **= 0** |
| AU10.4 | 同上，**stderr** 2.5 MiB 同样精确相等 | 差 **= 0** |
| AU10.5 | 超时命令（`timeout` 参数设为 1 s，跑 `sleep 30`）：在 timeout + 100 ms 内返回 `timedOut = true`，进程已终止（无残留、无僵尸） | ≤ 1.1 s；`ps` 无残留 PID |
| AU10.6 | 短命令端到端耗时：`/bin/echo ok` 200 次 | **P50 ≤ 8 ms**、**P95 ≤ 15 ms**；且相对基线（同机、同构建配置）降幅 **≥ 50%** |
| AU10.7 | 4 MiB 上限处的截断**可观测**（二选一：`CommandResult` 增加截断标志/字节数，或取消上限）：不得静默截断 | 代码审查 + 1 例断言 |
| AU10.8 | stdout/stderr 交错大量输出（各 1 MiB 交替）不丢字节、不串流 | 两路字节数精确相等 |
| AU10.9 | 等待不阻塞调用方执行器线程池中的其它任务（不引入 `DispatchSemaphore.wait` 在 `@MainActor` 上的同步阻塞） | 代码审查 + 主线程阻塞 ≤ 16 ms |
| AU10.10 | 既有调用方全回归：`ps`/`lsof`/`networksetup`/`du`/`dig` 的解析用例 | 全绿（188 基线不减） |

**证据**：`data/au10-timing.tsv`（200 次短命令耗时，含改造前后两组与同机声明）、2.5 MiB 输出测试用例与断言、超时用例的 PID 残留检查、AU10.1 检索输出、AU10.7 的实现决策说明（含理由）、全量测试日志。

**非目标**：不改 `maxOutputBytes` 默认值（4 MiB）本身；不改超时默认值；不引入第三方进程库；不改 `ShellQuoting` 与提权脚本拼接；不放宽 `SystemTool` 公开白名单（测试接缝按 §3.2 用 `internal`）。

**实现约束**：`execute` 是 `private static`——为 AU10.3/04 提供 `internal` 入口是被允许的（§3.2 唯一允许的新接缝），但**不得**变成 `public`，也不得为此往 `SystemTool` 加命令。

---

## 5. 延后项与再入条件（AU-11～AU-20）

**本批不做的判据不出现在交付物里、不写「顺手修了」。**以下为再入版本与前置条件，供下一批 PRD 直接引用。

| 项 | 优先级 | 再入批次 | 再入前置条件 | 与本批的耦合点 |
|---|---|---|---|---|
| AU-11 权限徽章统一 | P1 | v0.8.2 | 无 | 无（`RootView` 本批零改动） |
| AU-12 `suspendedPIDs` 清理 | P1 | v0.8.2 | 无 | 无 |
| AU-13 `URLSession` 泄漏 | P1 | v0.8.2 | 无 | 与 `NetworkInfoService` 同文件，但与 AU-03 无逻辑耦合 |
| AU-14 `⌘R` 仅当前页 + `refreshAll` 并发 | P1 | v0.8.2 | **AU-07、AU-10 已合入**（PRD 原建议） | 代理/DNS 刷新时序受 AU-09 影响，需在 AU-09 稳定后测 |
| AU-15 回滚重复审计 + 快照竞态 | P1 | v0.8.2 | **AU-09 已合入**（批量回滚会改变 `proxySnapshots` 的入栈时机） | 同文件 `ToolboxStore+Actions` |
| AU-16 审计 600 条平摊 + `0600` 窗口 | P1 | v0.8.2 | **AU-01 已合入** | 同文件 `AuditLogger`；本批已明令禁止提前实施 |
| AU-17 三组补充单测 | P1 | v0.8.2 | **AU-07、AU-13 已合入** | AU-07 的改动是 WiFi 测试的前提 |
| AU-18 死代码清理 | P1 | v0.8.2 | AU-08 已合入（同批精简约 100 行） | `LaunchItemService` / `NetworkInfoService` 同文件 |
| AU-19 三大视图拆分 | P1 | v0.9.0 | Batch 1–2 逻辑变更稳定 | `LaunchItemsView`/`ProcessesView`/`ProxyView` 本批尽量零改动 |
| AU-20 磁盘 4 根目录并发扫描 | P2 | v0.9.0 | **AU-06 已合入** | 同文件 `DiskCleanupService`；并发会放大 AU-06 的路径口径问题 |

**延后项≠已知问题**：以上 10 项在本批的 release notes 里只写「按 PRD 计划延后至 v0.8.2 / v0.9.0」，不写「已知缺陷」（除 AU-11 的展示矛盾外，其余均为内部质量项，不影响用户可见的正确性）。

---

## 6. 度量与证据规范

### 6.1 环境（不满足时须在证据里标注）

- **功能与核心类判据**：本机优先（Apple M2 Max / 96 GB / macOS 26.5.2，Mac14,6 / arm64），Debug 或 `-O` 构建均可，但**同一判据的前后对比必须同构建配置**。
- **AU10.6 的耗时对比**：必须同机、同构建配置、200 次、同一 `/bin/echo`，并写明 CPU 负载（`loadavg`）——否则降幅不可比。
- **AU05.2 的 I/O 取证**：需 Instruments File Activity 或 `fs_usage` 采一段，不接受「目测磁盘灯不亮」。

### 6.2 证据目录（冻结）

```
docs/qa/v081/
  shots/   AU05-cancel-idle-1440x900-light.png      # <项>-<页>-<WxH>-<appearance>-<state>
           AU08-settings-menu-960x700-light.png
           AU08-tools-sensors-fahrenheit-960x700-light.png
  data/    au01-4mb-chinese.jsonl                    # >4MiB 语料 + .txt 说明切口偏移
           au01-rows.md                             # 条数/行数/首条残行对照
           au05-cancel.tsv                          # 取消前后 progress 计数时间序列
           au06-du.txt                              # 软链布局的 du 原始输出
           au10-timing.tsv                          # 200 次短命令耗时（改造前/后）
           au1x-negative.md                         # AU-02/AU-09 负例对账表
  logs/    build.log  test.log  gate-summary.txt  grep-*.txt
```

- 每张截图配同名 `.txt` 铭牌（版本 / 构建时间 / **基线 commit `855341c`** / 窗宽 / 外观 / 是否注入）。
- `grep-*.txt` 存放所有「代码审查类」判据的检索命令**与**输出（`AU01.3`、`AU04.4`、`AU07.1/02`、`AU08.1`、`AU10.1`）。**没有 grep 输出的审查类判据不计入。**

### 6.3 工具

| 用途 | 工具 | 变更 |
|---|---|---|
| 构建 / 测试 / 打包门禁 | `docs/qa/v08/gate.sh` | 复制为 `v081/gate.sh`，日志落 `logs/` |
| 计时（短命令 P50/P95） | `docs/qa/v08/harness/timed.sh` | 复用；输出 TSV 供 P50/P95 计算 |
| 主线程阻塞 | `xctrace`（Time Profiler） | 复用 |
| I/O 取证 | Instruments File Activity 或 `fs_usage -w -f filesys` | 新增用例（AU05.2） |
| 检索类判据 | `grep -rn … \| tee logs/grep-<id>.txt` | 新增约定 |

### 6.4 测试门禁清单（188 基线 + 新增 ≥ 24 例）

新增单测按下表冻结（缺一项 G2 不通过）。**测试只能落在 `MacToolboxCore`**；UI 侧逻辑按下沉要求（§3.2）。

| 序号 | 覆盖对象 | 必须覆盖的行为 | 对应判据 |
|---|---|---|---|
| 1 | `AuditLogger.load` | >4 MiB 中文截断不返回空 | AU01.1 |
| 2 | `AuditLogger.load` | 残行丢弃（切口落 3 字节字内） | AU01.2 |
| 3 | `AuditLogger.load` | 恰 4 MiB 且行首对齐 → 不丢行 | AU01.6 |
| 4 | `AuditLogger.load` | 坏行跳过、全坏不为空崩 | AU01.5/09 |
| 5 | `SystemCommand` mv 校验 | 3 正例（含空格名、短 UUID 名） | AU02.1/02/03 |
| 6 | `SystemCommand` mv 校验 | 4 反例（他人废纸篓 / 子目录 / 软链父目录 / `..`） | AU02.4/05/06/07 |
| 7 | `SystemCommand` mv 校验 | 源侧规则回归 | AU02.8 |
| 8 | `ProxyService.apply` | 超时 → 触发回滚 | AU03.1 |
| 9 | `ProxyService.apply` | 超时文案含回滚结论 | AU03.2/03 |
| 10 | `ProxyService.apply` | 取消 → 不回滚 | AU03.8 |
| 11 | `NetworkInfoService.setDNS` | 超时 → 触发 `restoreDNS` | AU03.5/06 |
| 12 | `LaunchItemService.trashDestination` | 同名不同目录 → 目标互不相同 | AU04.1 |
| 13 | `LaunchItemService.trashDestination` | 100 次唯一 / 并发 1000 次唯一 | AU04.3/05 |
| 14 | `LaunchItemService` + mv 校验 | 生成名通过 AU-02 校验 | AU04.2 |
| 15 | `DiskCleanupService.parseDuSizes` | 软链 root → 非 0 | AU06.1 |
| 16 | `DiskCleanupService.parseDuSizes` | root 自身行丢弃 + 单位换算 | AU06.2/04 |
| 17 | `DiskCleanupService.parseDuSizes` | 前缀相似不误收 | AU06.6 |
| 18 | 磁盘扫描取消桥接（下沉 Core） | 取消标志生效、100 ms 内停止 | AU05.1/04 |
| 19 | 跳过计数（下沉 Core） | `errorHandler` 计入 skipped | AU05.5/06 |
| 20 | `ToolboxStore` 批量代理 | 异构 2 服务 → 1 次批次 | AU09.1 |
| 21 | `ToolboxStore` 批量代理 | 取消 → 0 变更 + 文案一致 | AU09.2/03 |
| 22 | `ToolboxStore` 批量代理 | 第 2 服务失败 → 第 1 服务回滚 | AU09.4/05 |
| 23 | `SafeProcessRunner` | 2.5 MiB stdout/stderr 精确 | AU10.3/04 |
| 24 | `SafeProcessRunner` | 超时终止 + `timedOut` | AU10.5 |
| 25 | `SafeProcessRunner` | 截断标志（或明确无上限） | AU10.7 |
| 26 | 温度格式化（下沉 Core） | `°C`/`°F` 同口径、1 位小数 | AU08.4/05 |
| 27 | `AppSettings` 解码 | 旧 JSON 含 3 死键 → 正常解码、其余保留 | AU08.2/03 |

> 表内 27 项中，5 项（18/19/26 为下沉项，24/25 复用既有 `SafeProcessRunner` 测试）可与既有用例合并文件，但**断言必须存在**。最少新增用例数按「一项判据一条断言」计不低于 **24**。

---

## 7. 门禁与失败处理

| 门禁 | 内容 | 通过条件 |
|---|---|---|
| **G1 构建** | `swift build -c release` + `scripts/build_app.sh` | **0 warning / 0 error**（以 `logs/build.log` grep 计） |
| **G2 测试** | `swift test` | 188 基线**全绿不减** + §6.4 新增 ≥ 24 例全绿 |
| **G3 证据** | §4 逐条判据 | 每条都有 §6.2 规范内证据；**缺一条即该条不通过** |
| **G4 负例与安全红线** | `AU02.4`–`AU02.7`、`AU05.1`、`AU09.2`、`AU10.5`、`AU01.2` | 全部真实跑过（`AU-02`/`AU-09` 用 fake 执行器；`AU05.1` 需真实 UI 操作） |
| **G5 独立复核** | QA 复验 + （AU-05/AU-08 可见面）UI 复核 | 两者 verdict 均为 pass；**实施方不得自评**；PM 不参与实现 |

**失败处理**：

- 按项回退到实施方，**不整包打回**。
- **任意一项 P0 失败 → v0.8.1 不发版。**本批无 P1/P2，因此**不存在「降级发布」的路径**——这是与 v0.8 最大的差别（v0.8 允许 P1 进已知问题，本批不允许）。
- **不接受以「顺手修掉 AU-11+」换取某个 P0 的通过**：越界改动一律回退后再判。
- 新增测试导致既有 188 例中任一失败 → 视为该 P0 未完成（不是「既有用例过时」）——除非能证明既有用例断言的是**旧缺陷行为**，此时须由 captain 批准并在 §8 记录，不得实施方自行删改用例。

---

## 8. 裁决记录与待决事项

**待决：0 项。** 三条范围裁决（§3.1 A1 / §3.2 A2 / §3.3 A3）均依据 PRD 正文与代码基线自行拍定，不需要上行确认。

### 8.1 与 PRD 的冲突清单（实施方按本文件执行）

| 编号 | PRD 位置 | 冲突 | 本文裁决 |
|---|---|---|---|
| X1 | 各项「代码位置」行号（AU-01/02/03/04/05/06/07/09/10 全部） | PRD 行号在基线上整体偏移数十行，部分指向已变化的代码（如 AU-01 的 126-139 实为 148-171） | 以本文 §2 的实测行号为准；判据不变 |
| X2 | AU-07 称 `join`/`disconnect`/`setPower` 直接调用 `CWWiFiClient` | 主体已于 `8b529b1` 迁入 `hardware.perform`；残留为 4 处（含 `disconnect` 的 `powerOn()`） | 工作量 M → **S**；判据改为「MainActor 方法体内零触碰」（`AU07.1`/`07.2`），不放宽 |
| X3 | AU-09 称循环逐个 `apply` 导致 N 次弹窗 | 同构配置已有合并路径（L461-464）；缺陷仅在异构分支 | 判据聚焦异构（`AU09.1`），同构只作回归（`AU09.7`） |
| X4 | AU-10 只提「截断风险」 | 4 MiB 上限处的截断是**静默**的（`LockedBuffer` 无标志） | 新增 `AU10.7`：上限可保留，但截断必须可观测 |
| X5 | AU-05 称 `errorHandler` 未累加 `skipped` | 成立，且 `skipped` 只在 `resourceValues` 抛错时 +1（两处口径不一致） | `AU05.6` 要求两处都计并统一命名口径 |
| X6 | AU-04 只要求「唯一化」 | 生成名含**空格**（`com.foo 2026-12-20 123456.plist`） | `AU02.3` 明确空格名放行，避免 AU-02 校验反噬 AU-04 产物 |
| X7 | AU-08 「移除三个设置项」 | `AppSettings.init(from:)` 已逐键 `decodeIfPresent` | 向前兼容是既有能力（`AU08.2`/`03` 只需不破坏），不需新建迁移逻辑 |
| X8 | AU-17 属 P1 却与 AU-07/AU-13 同文件诉求 | AU-07 的 WiFi 测试前置是 AU-07 本身 | WiFi/QuickAction/PublicIP 三套测试**留在 v0.8.2**；本批只为 AU-05/08 的下沉逻辑加测试（§3.2 允许范围） |

### 8.2 实施中若发现新的 P0 级缺陷

按纪律：**不夹带**。记入本文件 §8.3 追加行，由 captain 决定是并入本批（批注 `AU-0x+`）还是进 v0.8.2。判据一经追加即适用同一门禁。

### 8.3 追加裁决（append-only）

| 日期 | 编号 | 内容 | 决定人 |
|---|---|---|---|
| — | — | 暂无 | — |

---

## 9. 变更记录

| 版本 | 日期 | 变更 |
|---|---|---|
| v1.0 | 2026-12-20 | 初稿：范围冻结（**只做 AU-01～AU-10，89 条判据**，AU-11～20 延后）、12 条基线核对（含 3 项缺陷面收窄与 PRD 行号偏移）、三条裁决（A1 只做 P0 / A2 可测性下沉 / A3 判据可观察）、逐项判据与证据、延后项再入条件表、证据规范与 27 项测试门禁清单、G1–G5 门禁、8 条 PRD 冲突裁决（X1–X8） |

> 本轮按团队约定**只写文档、不 `git commit`**：`AGENTS.md` 的「每轮修改必须 commit」由 captain 统一提交，避免与并行实现分支抢写。

---

## 10. PM 签署

| 项 | 内容 |
|---|---|
| 签署人 | 产品经理（product-manager / Workbuddy Alice） |
| 日期 | 2026-12-20 |
| 签署标的 | **范围与判据**（§1、§3、§4、§5、§7），不签署任何「已通过」结论 |
| 冻结结论 | v0.8.1 Batch 1 = **AU-01～AU-10（全部 P0，89 条判据）**；AU-11～AU-20 **整体延后**，同文件也不并入；任意 P0 失败即不发版，无降级路径 |
| 不签署事项 | 「Batch 1 完成」「质量加固完成」「v0.8.1 可发布」——一律需 QA 复验 + 独立复核后由 captain 决定 |
| 效力 | 与 PRD 冲突时以本文 §8.1 为准；PRD 正文的缺陷描述保留为历史依据，行号与缺陷面以 §2 为准 |
| 转交 | 判据实现 → 后端/前端；证据取证 → QA；AU-05/AU-08 可见面 → UI；静默截断（AU10.7）与跳过口径（AU05.6）为**新增要求**，实施方如判断不可做需在 §8.3 提出，不得静默跳过 |
