# SysBox v1.0.0 · G6 网络诊断/修复 UI 设计复核（NR-04 + NR-03 可见面）· 终评

- **复核人**：UI Designer（Workbuddy UI Designer，team `sysbox-v100` 任务 t23）
- **轮次**：第 2 轮（P1 关闭复验 + 最终 G6 结论）。第 1 轮的 P1 原始判据与证据保留在 §4.1 的对照表与 §5 的缺口清单中
- **时间**：2026-12-21 10:02 (UTC+8)
- **被测代码**：`1bab10f`（`fix(network): close G6 P1 recommendation, truncation and deep-link issues`，6 文件 +117/−26）· 版本仍 **1.0.0 / Build 9**；第 1 轮基线 `ba7b58d`
- **判据来源**：[batch3 验收 §4.1 NR-04.1–.12](2026-12-21-sysbox-v100-batch3-acceptance.md) + NR-03.1–.4 可见面 + [PRD ND-01/NR-03/NR-04](2026-12-21-sysbox-v100-network-repair-and-audit-prd.md) + [design-system.md §2/§6/§8.6](design-system.md) + `DesignTokens.swift`
- **约束**：只写本文档、不改代码、不 commit；**严格后台，两轮均未启动 UI、未新拍截图**。本轮为**代码 + 单测 + 编译复核**；运行态可见面（滚动落位、细节展开、两按钮推荐、结果卡保留）**未取证**（§5 D-1/D-6）
- **一句话结论**：**G6 设计复核通过（P0 = 0、P1 = 0、P2 = 7、P3 = 8）**，按 batch3 §3.4 / REG.7 口径记 **PASS-with-exception**：3 项 P1 已在 `1bab10f` 代码面关闭并由编译/单测/静态复核确认，**运行态可见面未取证**（不得记作"已取证 PASS"）。P2-2 顺带关闭；新增 1 项 P2（Fake-IP 建议映射使主 CTA 降为 L1，与 Batch2 矩阵 ③ 的 L2 组合不符）与 1 项 P3（页脚与主按钮同名重复）。

---

## 1. 复核范围与逐项结论

| 编号 | 复核点 | 对应判据 | 本轮结论 |
|---|---|---|---|
| **R1** | 6 层体检卡（状态胶囊/层名/细节/层耗时 + 总耗时 + 根因 + 推荐修复） | NR-04.1–.4、ND-01.1–.13 | **通过**（P1-1、P1-2 已关；P2-4/P2-6 残留/P2-7 见 §4.2） |
| **R2** | 4 段（连通性 / Ping / DNS 查询 / 网络修复），无第 5 段 | NR-04.5、C7 | **通过**（P2-1 首屏密度仍开放） |
| **R3** | 6 入口修复卡（L1×2 / L2 / L3×2 / L4）+ 风险徽章 + 命令预览 | NR-03.1/.2/.4、NR-04.6 | **通过**（P1-3、P2-2 已关；P2-4 仍开放） |
| **R4** | L4 危险确认（destructive + 确认项 + 副作用清单 + launchd 说明） | NR-03.3、NR-03.4 | **通过**（P3-1、P3-2 未变） |
| **R5** | 双栏出口（当前通道 / 直连，单按钮） | NR-04.9、C1 | **通过**（P2-1、P3-6 未变） |
| **R6** | 报告导出（复制 / 预览 + 脱敏 + 全量细节） | ND-04 | **通过**（P1-2 报告侧已关；P2-3 未变） |
| **R7** | 960×700 / 1440×900 响应式 | NR-04.10/.11 | **代码面通过**；运行态 960 视觉仍未取证（D-1 未变） |
| **R8** | DesignTokens / 无硬编码色 / 单主按钮 / 风险徽章 | NR-04.12、design-system §2 | **通过**（改动后仍 0 颜色字面量、仅 1 个 `.primary`） |
| **R9** | P1 关闭复验（映射 / 全量细节 / 深链 scrollTo / 结果卡页级保留） | 第 1 轮 P1-1/2/3 + P2-2 | **代码面全部关闭**（§4.1 逐条），运行态待证 |

**不在本次范围**：AU2-01–05 行为与测试面；ND-02/03 服务层逻辑；接口/流量/DNS/路由/连接 5 个既有子页视觉（无改动）。

---

## 2. 证据基线

### 2.1 运行态截图（QA t18，构建 **`ba7b58d`**，浅色，`injected=false`）

> **基线声明**：这批截图取证于 P1 修复**之前**。`1bab10f` 在体检卡上新增了「还有 N 条细节…」展开按钮、最多 2 个推荐按钮与 2 条新页脚文案，因此下列截图的**体检卡区域已不代表当前代码**；其余区域（4 段、6 入口修复卡、双栏、报告卡、L4 面板）视觉未改动、仍然有效。

| 文件（`docs/qa-v100/final/shots/`） | 窗口 | 用途 | sha256（前 16） |
|---|---|---|---|
| `nr-04-diag-health-card-1440x900-light.png` | 1440×900 | 未体检主卡 + 报告卡 + 双栏空态 + 4 段首屏 | `8c238f43d7a81df3` |
| `nr-04-diag-health-result-1440x900-light.png` | 1440×900 | 6 层结果 + 根因 + 页脚（**修复前形态**） | `dee12d498c7caf89` |
| `nr-04-diag-health-result-960x700-light.png` | 960×700 | 960 结果（**修复前形态**） | `e42f5d3175ad34db` |
| `nr-04-repair-six-entries-1440x900-light.png` | 1440×900 | 6 入口 + 风险徽章 | `dd8ed9762aaecb7c` |
| `nr-04-repair-six-entries-960x700-light.png` | 960×700 | **与上一行 960 结果同 sha256**（D-1） | `e42f5d3175ad34db` |
| `nr-04-repair-target-highlight-1440x900-light.png` | 1440×900 | 高亮卡 + 双栏结果 | `89ce08113df0568d` |
| `nr-04-publicip-dual-1440x900-light.png` | 1440×900 | 双栏空态 | `179bc1447fbefa1f` |
| `nr-04-publicip-dual-result-1440x900-light.png` | 1440×900 | 双栏结果 + 交叉结论 | `dbb1bddc67fe24ab` |
| `nr-04-quick-entry-1440x900-light.png` | 1440×900 | 快捷工具深链卡（NR-04.7） | `a42802b9bdef0b26` |

补位证据（**0.9.1 / Build 8**：前两张 HEAD `a47a550`、`baseline_commit 867e66d`；第三张未提交工作区、`baseline_commit 5f136c4`）：

| 文件（`docs/qa-v100/batch2/shots/`） | 窗口 | 用途 | sha256（前 16） |
|---|---|---|---|
| `nr-03-cards-960x700-light.png` | 960×700 | 960 修复卡（L3×2、L4 截止） | `3170df192ad66a82` |
| `nr-03-l4-confirm-1440x900-light.png` | 1440×900 | L4 确认面板全貌 | `5fd797baa0007c75` |
| `nr-03-preview-l1-960x700-light.png` | 960×700 | 命令预览展开态（960） | `536d7e868ee70932` |

### 2.2 AX dump（`ba7b58d`，后台读写；`health-card` 锚点已在 `1bab10f` 移除，见 P2-6 残留）

`docs/qa-v100/final/shots/nr-04-diag-960x700.ax`、`nr-04-repair-960x700.ax`、`docs/qa-v100/final/data/nr-04-ax-assertions.txt`。关键坐标（窗口 `[20,60 960x700]`，页面滚动区 `[252,156 728x604]`，可视 y ∈ 156–760）：

- 体检卡 y=295 起：L1–L4 首屏内，L5 标题 y=708（贴折叠线），**L6 与页脚（y=874）在折叠以下**
- 报告卡 y=944–1040（≈96 pt）；双栏卡 y=1085–1450（**≈365 pt**）
- `诊断工具` + 4 段 y=1445；`repair-card-*` y=1529–2333（6 卡总高 ≈800 pt）

### 2.3 本轮复跑的命令（只读；不含 UI 启动）

```
git log/show 1bab10f --stat                                   → 6 文件 +117/−26（HealthCard/Tab/RepairSection/FeatureComponents/ReportBuilder/Tests）
swift build --target MacToolboxApp                            → Build of target: 'MacToolboxApp' complete! (0.20s，无待编译项)
swift test --filter testReportKeepsEveryLayerDetail            → Executed 1 test, 0 failures（G6 P1 新增用例）
grep -n "health-card|health-layer|health-details|health-run|health-recommend" HealthCard.swift
                                                              → health-card 0 处；health-layer-N / health-details-N / health-run / health-recommend 在位
grep -n "snappy" Sources/MacToolboxApp/DesignSystem/SBMotion.swift → Animation.spring(response:0.28, damping:0.74)
grep -nE "Color\(red:|#colorLiteral|Color\(hex|NSColor\(" （6 视图文件） → 0 命中
```
390 例全量测试由 captain/QA 提供（本轮未复跑全量，只跑了新增用例）。

### 2.4 令牌与对比度（第 1 轮实算，本轮令牌未变）

状态胶囊（11 pt 小字，AA ≥4.5:1）：success 4.66 / warning 5.60 / danger 5.58 / info 5.92（浅色），6.25–7.74（深色）；正文次级 7.25/7.70、三级 5.43/5.42、三级叠 `bg.sunken` 4.54/6.19。**全部达标**，§7 全表。

---

## 3. P1 关闭复验（本轮核心）

### 3.1 P1-1 · 推荐修复映射 → 已改为 Core 单一来源 ✅

| 复验点 | 结果 |
|---|---|
| 视图内第二套映射表 | **已删除**；改为 `NetworkDiagnosticsHealthCard.action(for: NetworkRepairSuggestion)` 唯一映射（7 个 suggestion 全覆盖，`switch` 穷尽，编译期防漏） |
| 按钮来源 | `report.recommendedRepair`（`NetworkDiagnosticsModels.swift:156`）→ `executableRecommendations`（`compactMap`，最多取前 2 个） |
| 动作名 | 直接取 `suggestion.displayName`，与判据「动作名与 `recommendedRepair` 对应」**由构造保证**，不再可能分叉 |
| `httpsBlocked` 误映射 | **已消除**：该根因 `recommendations == []`（Service L378）→ 无按钮，页脚改为「Core 本次未给出自动修复建议（该故障不适合一键修复），请按上方逐层结论排查。」 |
| 页脚/按钮不一致 | **已消除**：页脚「建议修复：…」与按钮同名同序；无对应动作的建议单列「另有建议（无单独动作…）」 |
| 单主按钮 | 仍成立：仅 `index == 0` 为 `.primary`，第二个为 `.secondary` |

**残留（新 P2-8）**：`restoreDHCPDNS → nil`（注释：「属于 L2 一键修复组合，没有独立动作」）。于是 Fake-IP DNS 残留（矩阵 ③）的建议 `[restoreDHCPDNS, flushDNSCache]` 里**只有 L1 刷缓存可点**，而 Batch2 矩阵 ③ 期望的「复位 DHCP DNS + 刷缓存（L2 组合）」落到了页脚一句「另有建议」。`httpsBlocked` 的正确性提升、Fake-IP 的引导质量下降，两件事同时发生。修法二选一：① `restoreDHCPDNS → .tunnelExit`（L2 批处理本身就含「恢复 DHCP DNS + 刷缓存」，且按检测结果动态裁剪步骤）；② 增一个 L1「恢复 DHCP 自动 DNS」独立动作。

**证据边界**：该映射为 App target 内 `static func`，`MacToolboxCoreTests` 无法导入 → **无单测锚点**；NR-04.3 的最终确认依赖运行态（D-4/D-6）。建议把映射表下沉 Core（或加 App 侧快照），否则下次改动无回归守护。

### 3.2 P1-2 · 细节静默截断 → 已消除 ✅

- **卡片**：默认仍显示前 3 条，但**明示**「还有 N 条细节…」按钮（`health-details-<layer>`，ghost，展开后变「收起细节」+ `chevron.up`）。真机 L1（摘要「7 个活跃物理接口」、details 还含 7 个 utun）原本静默丢掉 en3–en6 与全部 utun；现在改为「还有 N 条细节…」可展开，被丢的条目全部可达。
- **报告**：`NetworkDiagnosticsReportBuilder.swift:287` 由 `prefix(5)` 改为**全量** `for detail in layer.details`，并留注释「G6 P1 判据不允许静默截断」。
- **测试**：新增 `testReportKeepsEveryLayerDetail`（9 条细节 × 6 层全部出现在 Markdown、且不含省略提示）——本轮实跑 **1 test / 0 failures**。

**残留**：展开态是视图内 `@State`（`expandedLayers`），切到 Ping 再回来会收回（可接受，与 P2-2 的结果卡不同：细节可再展开，结果卡不能重现）。展开后 L1 一次会多出约 11 行（真机 7 接口 + 7 utun 减去已显示的 3 条），960 下该层会把后续层推得更远——与 P2-1 同源，见 §4.2。

### 3.3 P1-3 · 推荐/深链后目标在视口外 → 已加 scrollTo ✅（运行态待证）

- `SBPageScroll` 新增可选 `scrollTarget: Binding<String?>`（`FeatureComponents.swift`）：`ScrollViewReader` + `.onChange` → 等 **60 ms**（注释：分段切换后 id 下一帧才上屏）→ `withAnimation(SBMotion.snappy) { proxy.scrollTo(target, anchor: .top) }` → 自动清空请求。`snappy = spring(response:0.28, damping:0.74)` 属既有动效令牌。
- 触发点：① 体检卡「推荐修复」→ `focusRepairAction` + `diagTab = .repair` + `scrollRequest = "repair-section"`；② `pendingDiagnosticsTab == .repair` 的 `.task` 与 `.onChange` 两条深链路径同样置请求；③ 目标 `NetworkRepairSection(...).id("repair-section")`。
- 未传 `scrollTarget` 的其它页面行为不变（`scrollBody` 直出），改动面可控。

**运行态待证（D-6）**：60 ms 是否足够（目标 id 在分段切换后同帧上屏）、滚动落点是否让「网络修复」分段标题被页头遮住、`scrollRequest` 置位后再点同一动作能否重复触发（值 nil→string 再次 onChange，逻辑上成立）。这些只能真机确认，本轮未启动 UI。

### 3.4 P2-2 · 修复结果卡随分段丢失 → 已关闭 ✅

`outcome` 从 `NetworkRepairSection` 的 `@State` 提升为 `@Binding`，由页级 `NetworkDiagnosticsTab.@State repairOutcome` 持有（注释明确「切 Tab 再回来不丢」）。切到 Ping/DNS 再回「网络修复」，「最近一次修复 · 修复前→修复后逐层对比」仍在。`plans`/`expanded`/`running` 仍为视图内状态（可接受：命令预览可重开、`running` 随进程结束复位）。

---

## 4. 问题清单（终评）

### 4.1 P1（3 项）— **全部关闭（代码面）**

| ID | 原问题 | 关闭依据 | 状态 |
|---|---|---|---|
| P1-1 | 推荐映射绕开 `recommendedRepair`；`httpsBlocked → 刷新 DNS 缓存` 误导 | §3.1（单一映射表 + 构造保证 + 空建议态文案） | **关闭**（运行态 D-4/D-6；残留 P2-8） |
| P1-2 | 卡 `prefix(3)` / 报告 `prefix(5)` 静默截断 | §3.2（+N 展开 + 报告全量 + 新增单测实跑） | **关闭** |
| P1-3 | 推荐/深链后目标在 2 屏外且无 scrollTo | §3.3（`SBPageScroll.scrollTarget` + 三条触发路径） | **关闭**（运行态 D-6 未取证） |

### 4.2 P2（7 项开放，1 项已关）

**已关**：~~P2-2 修复结果/预览随分段销毁~~（§3.4）。

**P2-8（新）· Fake-IP 场景主 CTA 降级为 L1**：见 §3.1 残留。判据面不违反（NR-04.3 只要求与 `recommendedRepair` 对应），但与 Batch2 矩阵 ③ 的期望动作「L2 组合」不符，且这是 PRD 首推的痛点场景。建议 `restoreDHCPDNS → .tunnelExit`。

**P2-6（残留）· `health-card` 容器锚点被移除**：修复把标识下沉到层名 `Text`（`health-layer-N` 现在真实存在，AX 行级定位可用 ✅），但同时删掉了卡片根的 `health-card`，未补 `.accessibilityElement(children: .contain)`。后果：① 第 1 轮记录的 45 个元素共享同一 id 的污染消失；② **QA 现有 AX 断言与 `nr-04-ax-assertions.txt` 里的 `id=«health-card»` 锚点失效**，需改锚到 `health-layer-1…6` / `health-details-N` / `health-run` / `health-recommend`，或按 `.contain` 语义补回容器 id。修复成本 1 行，但会让"体检卡存在"的自动化证据在新构建上不再成立。

**其余 6 项未变**（本轮 diff 未触及，逐条保留第 1 轮结论）：
- **P2-1** 960 首屏密度：报告卡 96 pt + 双栏卡 365 pt 仍插在体检卡与 4 段之间（4 段 y=1445）。修复新增的「还有 N 条细节…」按钮会让 L1 多 28 pt，密度问题略增。
- **P2-3** 「导出 Markdown」只预览不落盘（`SBTextPreviewSheet` 无 `primaryTitle`）。
- **P2-4** 主卡无层级 + 等级/风险双徽章同色 + L4 红色权重最高（`levelKind`/`riskKind` 仍是同一映射）。
- **P2-5** 快捷工具「刷新 DNS 缓存」与 L1 卡同名双入口、两套确认面板。
- **P2-7** L6 行 summary 与「总评摘要」句重复（`report.summary` 仍无条件输出）。
- （P2-6 见上，按残留计。）

### 4.3 P3（8 项开放）

- **P3-1** L4 确认项「重启网络服务」与标题重复（`NetworkRepairService.swift:114`）。
- **P3-2** destructive 禁用态仅 45% 透明度（`SBButton.swift:57`），浅色下仍偏红。
- **P3-3** 对比箭头 `.font(.system(size: 9))`（`NetworkRepairSection.swift:195`）唯一硬编码字号。
- **P3-4** 快捷工具跳转卡破坏该页卡片网格语言；按钮「打开网络修复」与标题「网络诊断与修复…」不同义。
- **P3-5** [design-system.md](design-system.md) §8.6 诊断段仍是 v0.x 描述（未覆盖 6 层卡/4 段/L1–L4 卡/双栏/报告卡），本批新增的「细节展开 + 最多 2 个推荐」也未入规范。
- **P3-6** 双栏空态「未查询」胶囊 + 栏内「尚未查询」重复。
- **P3-7**（格式）`NetworkPublicIPChannelsCard.swift` 缩进错位（body 顶格、结构体 142 行收尾）。
- **P3-8（新）** 页脚「建议修复：X」与紧邻主按钮「推荐修复：X」同名重复（修复后两者一致，但同屏重复一次）；另有每层一个 ghost 展开按钮（最多 6 个）叠加在卡片内，安静度略降。

---

## 5. 证据缺口（本轮未关闭；不得记 PASS）

| 编号 | 缺口 | 影响 | 处理 |
|---|---|---|---|
| **D-1** | 960 证据两文件同 sha256（`e42f5d31…`），`nr-04-repair-six-entries-960x700` 实为体检结果页；`nr-04-publicip-dual-960x700-light.png` 未生成 | NR-04.10 的「修复段」「双栏」960 视觉证据不成立 | 仍未闭合；建议 QA 复拍（现在还要连带 `1bab10f` 的新形态） |
| **D-2** | v1.0 全部证据 **0 张深色截图** | 深色下卡片层次、danger 徽章、禁用按钮未取证 | 令牌对比度实算背书（6.25–7.74），视觉仍缺 |
| **D-3** | 最终构建上「命令预览展开态」「修复结果卡（复测对比）」「L4 确认面板」无截图 | NR-03.2/.3/.6 可见面只有 0.9.1 证据 | 未变；建议随 P2-2 复验一并复拍（结果卡现在跨分段保留，更值得拍） |
| **D-4** | 推荐按钮两态（有/无建议、含 `httpsBlocked` 空建议态）未取证 | P1-1 的正确性只有代码+构造保证，无运行态/快照 | 建议注入态（`injected=true`）拍 3 态：healthy / deadProxy / httpsBlocked |
| **D-5** | 两轮均未启动 UI；动效（滚动 spring、悬停、按压、加载）未实测 | 交互手感只到代码+motion-spec 层 | 沿用 [motion-spec.md](motion-spec.md)；实测由 QA 补 |
| **D-6（新）** | P1-3 的 scrollTo 运行态落位未验证（60 ms 等待是否够、落点是否被页头遮挡、重复触发） | 「点推荐修复 → 看到修复卡」这一体验只在代码层成立 | 建议 960 与 1440 各录 1 次「点推荐 → 滚动到修复段」的 AX/截图序列 |

---

## 6. 最终 G6 结论与建议

**结论：通过（P0 = 0、P1 = 0、P2 = 7、P3 = 8），运行态按 batch3 §3.4 / REG.7 记 PASS-with-exception。**

- 3 项 P1 均在 `1bab10f` **代码面关闭**，并已用编译（`swift build --target MacToolboxApp` 通过）、新增单测（实跑 0 failures）与静态检索（0 颜色字面量、`health-layer-*` 已落地）复核。
- **例外**：P1-3 的滚动落位、P1-1 的两/三态按钮、P1-2 的展开态、结果卡跨分段保留，均**只有代码证据、没有运行态截图**（D-4/D-6）；另 `ba7b58d` 的既有截图在体检卡区域已过期（§2.1 基线声明）。
- **放行建议**：不阻塞 G6 判定；建议 QA 在 `1bab10f` 上补 4 张运行态（960 修复段落位、1440 推荐按钮三态、细节展开、结果卡回来仍在）+ 两句 AX 断言（`health-layer-6` 存在、滚动后 `repair-card-clearDeadProxy` 进入视口），并顺手补 D-1 的两张 960，即可把 exception 清成完整 PASS。
- **v1.0.1 backlog（按优先级）**：P2-8（`restoreDHCPDNS → .tunnelExit`）→ P2-6 残留（容器锚点/QA 断言改锚）→ P2-1（双栏空态压缩 + 报告卡下沉）→ P2-4（等级徽章中性化）→ P2-5、P2-3、P2-7 → P3-1…P3-8，其中 **P3-5（design-system §8.6 补章）建议随 v1.0.1 文档一起落**。

---

## 7. 附：令牌与对比度实测（第 1 轮实算，本轮未变）

| 令牌对 | 浅色 | 深色 | 值（light / dark） |
|---|---|---|---|
| `status.success.text` / `.bg` | 4.66:1 | 7.50:1 | `#1B7A4B`/`#E4F3EA` · `#5BD68F`/`#123326` |
| `status.warning.text` / `.bg` | 5.60:1 | 7.74:1 | `#8A5300`/`#FCF0D7` · `#F3B94C`/`#3A2B0E` |
| `status.danger.text` / `.bg` | 5.58:1 | 6.25:1 | `#B3261E`/`#FBE9E7` · `#FF7B70`/`#3D1714` |
| `status.info.text` / `.bg` | 5.92:1 | 6.99:1 | `#1C5D99`/`#E6F0FA` · `#72B5F2`/`#10273B` |
| `text.secondary` / `bg.surface` | 7.25:1 | 7.70:1 | — |
| `text.tertiary` / `bg.surface` | 5.43:1 | 5.42:1 | — |
| `text.tertiary` / `bg.sunken` | 4.54:1 | 6.19:1 | — |
| `accent.text` / `bg.surface` | 5.20:1 | 9.04:1 | — |

（浅色 `text.tertiary` 叠 `bg.sunken` 4.54:1 是最紧的一档，仍在 AA 线以上；P3-3 的 9 pt 箭头是该边界上唯一偏小的可见元素。）

---

## 8. Not checked

- 未启动 UI：滚动落位、展开动画、推荐按钮三态、结果卡跨分段、悬停/按压/加载均未实测（D-4/D-5/D-6）。
- 未复跑 390 例全量（只跑新增 `testReportKeepsEveryLayerDetail`）；全量结果采信 captain/QA。
- 未验证 VoiceOver 逐行朗读顺序（只看 AX 树与标识）。
- 未核 ND-02 DNS 段与 ND-03 单栏失败分支的深色与 960 视觉（无证据）。
- 未复核 `NetworkInterfacesTraffic.swift` / `SBNetworkInterfacesView.swift` 等 5 个既有子页（本批无改动）。

### P2-8 裁决（captain，2026-12-21）

`restoreDHCPDNS` 保持不映射到 `tunnelExit`：Fake-IP DNS 残留只应复位 DNS，映射到 L2 会同时清代理/删 utun 路由，属过度修复。页脚保留「另有建议：恢复 DHCP 自动 DNS」，由用户在修复段手动选择；不改 Core/UI。
