# SysBox v0.8.1 Batch 1 设计复核（AU-05 / AU-08 / AU-09 可见面）

- **复核人**：UI Designer（Workbuddy UI Designer，team `sysbox-v081` 任务 t6）
- **时间**：2026-12-20 23:20 (UTC+8)
- **被测构建**：`ccb432f`（实现 `f1cce66`，QA 截图取证于 `9cc1ed1`）· **0.8.1 / Build 5** · DMG `dist/SysBox-0.8.1.dmg` 5.3 MB `hdiutil verify` VALID
- **判据来源**：[acceptance v1.0](2026-12-20-sysbox-v081-acceptance.md) §4.5 / §4.8 / §4.9 + captain 派单的 4 个可见面复核点
- **约束**：只写文档、不改代码、不提交；视觉判定基于 QA 真机截图（浅色）+ AX dump + 组件源码核对，**本复核未新拍截图**
- **一句话结论**：**通过（设计复核 pass）**。P0 = 0、**P1 = 0**、P2 = 3、P3 = 2；5 项证据缺口全部不阻塞（§6）。AU08.5 记为**数据源口径差异，非缺陷**（§4.1）；AU05.6 文案口径为 **captain 已裁决偏差**（§4.2）。

---

## 1. 复核范围

| 编号 | 复核点 | 对应判据 | 本次结论 |
|---|---|---|---|
| **R1** | 设置页移除 3 个无效控件 | AU08.1 / .2 / .3 / .8 | 通过 |
| **R2** | 传感器页 °F，且与电池页同格式 | AU08.4 / .5 / .6 / .7 | 通过（AU08.5「同值」按口径处理，见 §4.1） |
| **R3** | 扫描取消 + 跳过摘要 | AU05.1–.6 | 通过（进度可观测性 P2-1） |
| **R4** | 批量代理确认面板与两态 Toast | AU09.1–.8 | 通过（代码/文案层；无 UI 截图，见 D-2、P2-2） |

**不在本次范围**：AU-01/02/03/04/06/07/10 无用户可见面变化（仅行为与安全边界）；AU-11–20 本批延后（acceptance §5）。动效时长与曲线本批未改动，沿用 [motion-spec.md](motion-spec.md)；颜色/字号/间距令牌本批零新增。

---

## 2. 证据基线

### 2.1 截图（QA t5，构建 0.8.1 / build 5 / `9cc1ed1`）

| 文件 | 尺寸 | 用途 | sha256（前 16） |
|---|---|---|---|
| `docs/qa-v081/shots/AU08-settings-menubar-no-fake-toggles-760x540-light.png` | 760×540 | R1 菜单栏页（原 3 控件之一所在分组） | `2ba307a12b2db464` |
| `docs/qa-v081/shots/AU08-settings-data-no-history-760x540-light.png` | 760×540 | R1 数据与隐私页（原历史保留天数额所在分组） | `3a2bd9ea75b46788` |
| `docs/qa-v081/shots/AU08-settings-appearance-fahrenheit-760x540-light.png` | 760×540 | R2 温度单位控件（°F 选中） | `6bb86183e5ec211c` |
| `docs/qa-v081/shots/AU08-sensors-fahrenheit-1440x900-light.png` | 1440×900 | R2 传感器页 °F | `8144ce7ff051c9ef` |
| `docs/qa-v081/shots/AU08-battery-fahrenheit-1440x900-light.png` | 1440×900 | R2 电池页 °F（格式对照） | `5a4c19d5f9bc5bbf` |
| `docs/qa-v081/shots/AU05-scan-done-skipped-1-1440x900-light.png` | 1440×900 | R3 扫描完成 + 跳过摘要 | `89ee50222bb7e55a` |

每张截图附 sidecar `.txt`（`version=0.8.1 build=5 commit=9cc1ed1 baseline=855341c window=… appearance=light injected=false`），取证方式 `screencapture -l` + `open -g`（不激活窗口）。

### 2.2 AX dump 与数据

`docs/qa-v081/data/au08-settings-menubar-dump.txt`、`au08-settings-data-dump.txt`、`au08-settings-appearance-dump.txt`、`au08-sensors-fahrenheit-dump.txt`、`au08-battery-fahrenheit-dump.txt`、`au05-after-cancel-dump.txt`、`au05-cancel.tsv`、`au05-progress.tsv`、`au05-completion-poll.txt`。

### 2.3 代码与检索证据（本复核独立复跑）

```
grep -REn "menuBarShowCPU|menuBarShowThroughput|historyRetentionDays" Sources/   → 无命中
grep -rn  "9 / 5|9/5" --include=*.swift Sources/                                 → 1 处（DiskScanSupport.swift:54）
grep -rn  "setProxyEnabled" --include=*.swift .                                  → 1 处（定义自身，零调用）
swift test --filter CoreHardeningV081Tests   → Executed 13 tests, 0 failures（含 AU05/AU08 下沉逻辑）
swift test --filter ProxyBatchApplyTests     → Executed  3 tests, 0 failures（AU09.1/.2/.4/.5）
```

diff 区间：`git diff d4e09af..ccb432f`。可见面相关改动合计 6 个文件：`SettingsView.swift`（+0/−19）、`AppSettings.swift`（+4/−15）、`ToolsView.swift`（+29/−22，传感器格式化与扫描控制）、新增 `DiskScanSupport.swift`（+57，`DiskScanControl` + `SensorFormatting`）、`ProxyService.swift`（+69/−23，`applyBatch` 与回滚）、`ToolboxStore+Actions.swift`（+16/−13，批量调用与失败文案）。

---

## 3. 逐点复核

### 3.1 R1 · 设置页移除 3 个无效控件（AU-08 上半）

| 判据 | 结果 | 证据 |
|---|---|---|
| 3 个控件不再出现 | 通过 | 菜单栏页仅剩 1 个开关（`AXCheckBox desc="在菜单栏显示 SysBox"`，dump 第 18 行）；数据与隐私「本地数据」为 3 行（数据目录 / 审计日志 / 重置所有设置） |
| `Sources/` 零命中 | 通过 | 上述 grep 无命中；唯一残留为测试内的旧 JSON 字面量 `Tests/MacToolboxCoreTests/SettingsAuditStoreTests.swift:52`（刻意保留的向前兼容夹具） |
| 移除后无视觉残留 | 通过 | 3 处 `SBDivider(inset: 14)` 与控件同批删除：菜单栏分组收敛为「1 行 + 信息 Banner」，数据与隐私分组首行为「数据目录」、末行为「重置所有设置…」，无孤立 hairline、无空分组、无双分隔线（两张截图 + `SettingsView.swift:296-305`、`:344-350`） |
| 分组标题与信息架构未改 | 通过 | 「常驻菜单栏」「历史与数据」标题、Banner 文案与页面顺序均未动（diff 仅删行） |
| 旧配置可解码、其余字段保留 | 通过 | `testDecodeIgnoresRemovedLegacyKeys`（13/13 复跑通过）；`AppSettings.swift:57-60` 明确以「删除 CodingKeys + JSONDecoder 忽略未知键」处理，符合 acceptance X7 裁决 |
| 未引入新的假控件 | 通过 | 菜单栏页仍只有真开关 `menuBarEnabled`；AU08.8 无新增菜单栏读数项（截图无相关行） |

**设计判断**：移除以成对「行 + 分隔线」为单位，分组卡片边界与原间距令牌（`SBSpace`）保持一致；空出的竖向空间由 Banner 与页脚「SysBox 设置仅保存在本机」自然收拢，未出现「半张空卡」的观感。**可交互设置控件由 4 个降到 1 个**（菜单栏页 3 → 1，数据与隐私页去掉 1 个 Stepper），与「禁止假开关」红线（PRD §1.2）一致。

### 3.2 R2 · 传感器页 °F 且与电池页同格式（AU-08 下半）

| 判据 | 结果 | 证据 |
|---|---|---|
| 传感器页全部温度随单位切换 | 通过 | CPU `133.0 °F`、GPU `132.4 °F`、电池 `89.6 °F`（截图 + dump 第 73–75 行）；风扇 `1434 RPM` 不受影响 |
| 与电池页同格式（1 位小数 + 空格 + 单位） | 通过 | 电池页 `87.1 °F`（dump 第 85 行）；两页同出 `%.1f °X` |
| 单一实现（不得两页各写一份） | 通过 | `SensorFormatting.temperatureText`（`DiskScanSupport.swift:47-56`）为唯一换算点：电池页 `ToolsView.swift:666`、传感器页 `:784` 均调用；旧 `BatteryToolsTab.tempText` 已删；`grep "9 / 5"` 全仓 1 处 |
| 不可用保持「—」，不被换算成 0.0 | 通过（代码级） | `sensorText` 先判 `isAvailable` 返回「—」；`temperatureText(nil)` → 「—」；单测 `testTemperatureTextUsesSingleFormatForBothUnits`。本机无不可用传感器样本（D-5） |
| 非温度通道不被误接管 | 通过 | `sensorText` 仅当 `reading.unit == .celsius` 时接管，风扇仍走 `readings.displayText`（含「停转 (0 RPM)」特例） |
| 读屏值与显示值同源 | 通过 | `accessibilityValue` 已改 `sensorText(_:)`（`ToolsView.swift:822`），不会出现「屏幕 °F / 读屏 °C」 |
| 切换立即生效 | 通过 | QA AU08.6：1 s 内两页同步为 °F（外观页 °F 选中 + 两页读数同批次采样 22:54:16 / 22:54:26） |
| 单位控件自身呈现 | 通过 | 外观页「温度单位」为 2 项分段控件 `°C|°F`，选中项独立胶囊高亮，右侧对齐其它行内控件（`跟随系统` 弹层、`标准 100%`） |

**设计判断**：`°C|°F` 分段控件的选中态与相邻行内控件（弹层按钮）视觉重量相当，未出现「两个主控件抢位」；副标题「电池温度与后续传感器读数统一使用」在本次实现后**由承诺变为事实**，无需改文案。

### 3.3 R3 · 扫描取消 + 跳过摘要（AU-05）

| 判据 | 结果 | 证据 |
|---|---|---|
| 取消后 UI 回 idle，不出现「扫描完成」 | 通过 | `au05-cancel.tsv`：AXPress 后 **55.6 ms / 60.1 ms** 观测到「开始扫描」；`au05-after-cancel-dump.txt` 无「扫描完成」 |
| 取消桥接不依赖内层 `Task.isCancelled` | 通过 | `withTaskCancellationHandler` + `DiskScanControl`（`ToolsView.swift:549-556`、`DiskScanSupport.swift:19-46`），遍历每条目前检查 `control.isCancelled`；`grep` 无 detached 内 `Task.isCancelled` 依赖 |
| 取消语义有单测 | 通过 | `testDiskScanControlCancelIsVisibleWithin100ms`、`testDiskScanControlRepeatedCancelIsIdempotent`（复跑 13/13） |
| 跳过数两处都计 | 通过 | `errorHandler` 与 `resourceValues` catch 均 `noteSkipped()`；`testDiskScanControlCountsSkippedEntriesConcurrently`（1000 次并发不丢） |
| 摘要按需展示 | 通过 | 截图：「扫描完成：20 个 ≥ 50 MB · 共检查 109120 个文件 **· 跳过 1 个无权限目录**」；`skipped == 0` 时整段不拼（`ToolsView.swift:470` 三元） |
| 不出现「跳过 0」/不重复计数 | 通过 | 同上；计数只在 >0 时进入文案，且 `DiskScanControl` 单实例共享 |
| 取消后可再次扫描 | 通过 | AU05.8 两轮；`cancelScan()` 清任务并把状态回 `.idle`，`startScan()` 先 `cancelScan()` 再置 `.scanning` |
| 按钮层级 | 通过 | 「取消」「开始扫描」「重新扫描」均为 `kind: .secondary, size: .small`，无并列填充主按钮；`.done` 态右侧只留 1 个「重新扫描」 |
| 进度可观测性 | **部分（P2-1）** | 三次扫描 14 s 内「已检查 N 个文件」恒为 **0**（`au05-progress.tsv`、`au05-cancel.tsv`），完成后才跳到 109120 |

**设计判断**：状态机 4 态（idle / scanning / done / failed）在卡片内**同位替换**，无布局跳动；`.done` 摘要用 `captionMedium` + 次级色，与下方文件名主色形成层级，符合设计系统「结果摘要不做成标题」的既有口径。唯一可见面失真见 P2-1。

### 3.4 R4 · 批量代理确认面板与两态 Toast（AU-09）

| 判据 | 结果 | 证据 |
|---|---|---|
| 批量只弹 1 次授权 | 通过（代码 + 单测） | `applyBatch` 把所有服务命令拼进**一次** `runPrivilegedBatch`（`ProxyService.swift:152-182`）；`testBatchUsesSinglePrivilegedPrompt` 断言 `privilegedBatches == 1`。UI 侧批量路径均经 `applyProxy` → `apply` → `applyBatch` |
| 取消后系统零变更 | 通过 | 唯一批次被取消 → 任何 `networksetup` 未执行；`testBatchCancelChangesNothing`（两服务状态 = pre，batches 为空） |
| 取消文案与实际一致 | 通过 | `CommandError.authorizationCancelled` =「已取消管理员授权，未执行任何更改」；Toast `info`「已取消管理员授权 / 未修改任何系统代理设置。」；`proxyConfirmOutcome` 命中「取消」→ 关闭 Sheet、不保留错误条（`ProxyView.swift:799-804`） |
| 失败/超时统一回滚并如实上报 | 通过 | `rollbackChanged`（`ProxyService.swift:334-344`）只回滚偏离快照的服务，回读失败才退回全量；文案 `applyFailed` →「已自动恢复修改前快照」/「回滚失败，请在代理页手动回滚」；超时 `applyTimedOut` 同口径；Toast 为 `error`「代理修改失败」+ 上述 detail |
| 确认面板层级 | 通过（组件级） | 标题含服务数「应用代理方案「X」到 **N 个服务**？」；影响清单 5 项（目标服务 / 写入配置 / 前后差异 / 修改前快照 / 可逆性）；`requiresAdmin` 徽章 +「不会保存密码」说明；按钮为**次要「取消」+ 单一填充主按钮**（`SBConfirmSheet.swift:126-145`），无两个填充按钮 |
| 结果 Toast 单条聚合 | 通过 | 批量成功只发 1 条「已应用代理配置到 A、B」，无逐服务 Toast；取消/失败同样各 1 条 |
| 单服务路径不回归 | 通过 | `apply` 现为 `applyBatch` 的等价包装，语义不变；`testListServicesAndApplyToMultipleServices`（同构 1 次授权）仍绿 |
| 审计与实际状态一致 | 通过（代码级） | `handleProxyApplyFailure` 不再用「成功/失败」混淆回滚结论：`result` 恒 `failure`，回滚结论写 `rollback` 字段 + detail 文案（`ToolboxStore+Actions.swift:414-422`） |
| 异构批量开关能否由 UI 触发 | **否（P2-2）** | `setProxyEnabled` 全仓零调用；UI 批量路径都是「一份配置 → N 个服务」（同构），异构仅在单测中可达 |

**设计判断**：确认面板把「会改哪些服务」放在标题里、把「改成什么 / 差在哪 / 能不能撤」放在影响清单，符合设计系统 §6.10 对提权预确认的既有规范；取消后 Sheet 直接关闭而不是留错误条，与「取消不是失败」的动效/语义口径一致。

---

## 4. 口径与已裁决偏差（**非缺陷**）

### 4.1 AU08.5「电池/传感器同值不成立」——数据源口径差异，非缺陷

| 页面 | 读数 | 数据源 | 采样 |
|---|---|---|---|
| 电池页「温度」 | `87.1 °F`（≈30.6 °C） | `IOKit / pmset` 只读电源接口（IOPS Battery） | 22:54:16 |
| 传感器页「电池温度」 | `89.6 °F`（≈32.0 °C） | SMC/传感器通道（与 CPU/GPU 同一 HID+SMC 采样） | 22:54:26 |

两条读数走**不同硬件通道、不同采样时刻**，差值 ≈1.4 °C 属正常口径差；两页的**单位、小数位、格式完全一致**，AU08.4 成立，AU08.5 的「同值」按字面不成立但**不是实现缺陷**——按 captain 指示记为口径差异，不进缺陷单。

> 设计侧可选优化（v0.8.2，不阻塞）：在两处温度旁加**数据源小字**（传感器页「SMC」、电池页「IOPS」），或在该行 help 里写明来源，降低「同一项两页读数不同 = 读错了」的误解成本；本批不做，避免改动已冻结的卡片信息密度。

### 4.2 AU05.6 文案口径（「条目」vs「无权限目录」）——已裁决偏差

`DiskScanControl` 的计数口径是**不可读条目**（目录或文件的 `resourceValues` 失败都计入，见 `DiskScanSupport.swift:38-42` 注释），而 UI 文案为「跳过 N 个无权限目录」。
captain 已裁决**保留「无权限目录」**（QA 报告 §9 记录为已裁决偏差），本复核按裁决执行，不重复立项。

> 风险留档：`resourceValues` 抛错不一定都是权限问题（扫描期间文件被删同样会计入），文案严格说是「不可读条目」。若 v0.8.2 顺手改成「跳过 N 个不可读条目」，口径即完全自洽——属文案级改动，无需重新验收。

---

## 5. 发现清单

| 编号 | 级别 | 问题 | 位置 | 建议 |
|---|---|---|---|---|
| **P2-1** | P2 | 扫描中「已检查 N 个文件」在真机 14 s 全程显示 **0**（三次复现），完成后才跳到 109120；取消按钮下方等于一个不动的假进度 | `ToolsView.swift:516-519`（progress 回调 `Task { @MainActor in … }`） | 二选一：①把 progress 改为 `AsyncStream`/直接 `@MainActor` 写入，让它真刷新；②降级为不确定态「扫描中…」（不显示可能为 0 的计数），避免假读数。根因未确认（AX 采样口径 vs 状态 hop 失效），修前需先探针确认 |
| **P2-2** | P2 | `setProxyEnabled`（异构批量开关）**全仓零调用**，AU09.1/.2 描述的「2 服务异构切换」在 UI 上无法触发；UI 可观察的批量路径只有同构「方案应用 / 方案切换」 | `ToolboxStore+Actions.swift:426` | 要么在代理页给多选服务一个「开启/关闭」入口（可复用确认 Sheet），要么在 v0.8.2 AU-18 死代码清理中删除该方法，并同步修正 acceptance 的可观察性表述 |
| **P2-3** | P2 | AU-09 的确认 Sheet、取消 Toast、回滚失败 Toast **无任何 UI 截图**，本次只能做代码/文案级判定 | `docs/qa-v081/shots/` | 补 3 张：异构/多服务确认 Sheet（含影响清单）、取消 Toast、模拟第 2 服务失败的回滚 Toast（浅色即可） |
| **P3-1** | P3 | 冻结的 QA 探针源码仍引用已删除的 3 个设置字段，若复跑该探针会编译失败（不在 Package target，不影响构建） | `docs/qa/harness/probe/main.swift:225` | 随 AU-18（v0.8.2 死代码/工具清洁）一并更新或下线该探针 |
| **P3-2** | P3 | 点「取消」后卡片直接回 idle，无任何「已停」反馈；用户只能靠「开始扫描」回归判断已停 | `ToolsView.swift:533-537` | 取消后给 1 条 `info` Toast（如「已取消扫描」）或 idle 态内联一次「上次扫描已取消」；沿用 motion-spec 的 ≤120 ms 淡入，不做位移动画 |

**观感观察（不进缺陷单）**：传感器页风扇卡片内，「当前转速」行与「转速区间 / 风扇数量」明细行距（≈36/25 px）小于温度行间距（≈48 px）——两类行本就是不同组件（`sensorRow` vs `factRow`），属既有设计；如后续统一行距会牵动其它页，本批不动。

---

## 6. 证据缺口（逐条记录，均不阻塞）

| 编号 | 缺口 | 影响 | 现有替代证据 |
|---|---|---|---|
| D-1 | 无「改前」同页截图（设置页 3 控件） | 无法做像素级前后对照 | `git diff d4e09af..ccb432f` 逐行删除记录 + `grep` 零命中 + 控件计数（4 → 1） |
| D-2 | 无 AU-09 三态截图（见 P2-3） | 确认 Sheet 与两态 Toast 仅代码级 | `SBConfirmSheet` 组件 v0.7/v0.8 两次设计验收记录 + 单测状态断言 |
| D-3 | 全批只有浅色，无深色截图 | 深色下文字/描边对比度未取证 | 本次改动只删控件、换格式化函数，**无新增颜色/字号/描边**，深色风险面为 0 |
| D-4 | 未在 880 pt 窄窗复测扫描摘要折行 | 「共检查 … · 跳过 …」长句在窄窗可能换行 | 文案约 45 字符、无 `lineLimit`，换行而非截断；宽度不足时卡片增高，无裁切风险 |
| D-5 | 本机无「传感器不可用」样本 | AU08.7 仅代码级 | `sensorText` 早退 + `temperatureText(nil)` 单测断言 |

---

## 7. 与设计系统/既有口径的一致性

| 维度 | 检查 | 结果 |
|---|---|---|
| 按钮层级 | 每屏最多 1 个填充主按钮；破坏性动作单独 `destructive` | 通过（扫描卡片全 `secondary`；确认 Sheet 取消=次要 / 确认=单一主色） |
| Toast | 一次批量操作 1 条聚合 Toast，不逐项堆叠 | 通过（批量成功/取消/失败各 1 条） |
| 颜色与字号 | 本批零新增令牌 | 通过（`grep` diff 无新 `SBColor`/`SBFont` 定义） |
| 文案风格 | 中文全角标点、单位与数字间空格、句末不加「!」；长句用「；」分层 | 通过（`133.0 °F`、`跳过 1 个无权限目录`、`已自动恢复修改前快照`） |
| 可访问性 | 可见值与读屏值同源；不可用态有原因 | 通过（`accessibilityValue` 与 `sensorText` 同源） |
| 动效 | 本批无新增动效；状态切换沿用既有淡入 | 通过 |

---

## 8. 结论

1. **设计复核 verdict = pass**：4 个复核点在用户可见面均成立——设置页假控件清零且无视觉残留；传感器页 °F 与电池页同格式同实现；扫描取消真实生效且跳过数按需出现；批量代理为「1 次授权 + 诚实回滚文案 + 单条 Toast」，确认面板层级正确。
2. **无 P0/P1**。P2 三项中 P2-1（进度恒 0）是唯一可见面失真，但不在本批冻结判据内（AU-05 只要求取消生效与跳过计数），建议 v0.8.2 修；P2-2/P2-3 属可观察性与取证缺口。
3. **发布说明须带上**（与 QA §9 一致）：AU08.5 数据源口径（IOPS vs SMC）、AU05.6 文案口径（captain 已裁「无权限目录」）、6 条环境类未取证判据、本报告 5 项证据缺口。
4. **v0.8.2 建议**：①扫描进度真刷新或降级文案（P2-1）；②补 AU-09 三态截图与异构批量入口或删死 API（P2-2/P2-3）；③深色模式补一轮 4 点截图（D-3）。

---

## 附录 · 复核命令与输出摘要

```text
$ grep -REn "menuBarShowCPU|menuBarShowThroughput|historyRetentionDays" Sources/
(无命中)

$ grep -rn "9 / 5\|9/5" --include=*.swift Sources
Sources/MacToolboxCore/Services/DiskScanSupport.swift:54:        case .fahrenheit: return String(format: "%.1f °F", celsius * 9 / 5 + 32)

$ grep -rn "setProxyEnabled" --include=*.swift .
Sources/MacToolboxCore/State/ToolboxStore+Actions.swift:426:    public func setProxyEnabled(...)

$ swift test --filter CoreHardeningV081Tests
Executed 13 tests, with 0 failures (0 unexpected) in 1.367 (1.368) seconds

$ swift test --filter ProxyBatchApplyTests
Executed 3 tests, with 0 failures (0 unexpected) in 0.006 (0.007) seconds
```
