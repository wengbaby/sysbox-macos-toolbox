# SysBox v1.0.0 · G6 网络诊断/修复 UI 设计复核（NR-04 + NR-03 可见面）

- **复核人**：UI Designer（Workbuddy UI Designer，team `sysbox-v100` 任务 t23）
- **时间**：2026-12-21 09:31 (UTC+8)
- **被测构建**：`ba7b58d`（`chore(release): bump 1.0.0 build 9`）· **1.0.0 / Build 9** · 工作区相对 HEAD 只有 docs/scripts 改动，**复核的 6 个 UI 源文件与 `ba7b58d` 一致**
- **判据来源**：[batch3 验收 §4.1 NR-04.1–.12](2026-12-21-sysbox-v100-batch3-acceptance.md) + NR-03.1–.4 可见面 + [PRD ND-01/NR-03/NR-04](2026-12-21-sysbox-v100-network-repair-and-audit-prd.md) + [design-system.md §2/§6/§8.6](design-system.md) + `DesignTokens.swift`
- **约束**：只写本文档、不改代码、不 commit；**严格后台，本复核未启动 UI、未新拍截图**——视觉判定基于 QA t18 的 `docs/qa-v100/final/shots/` + `docs/qa-v100/batch2/shots/` 既有截图、AX dump 复读与源码/令牌核对（证据边界见 §5）
- **一句话结论**：**有条件通过（P0 = 0、P1 = 3、P2 = 7、P3 = 7）**。判据面 NR-04 的 12 条为 **10 PASS / 1 不通过（.3）/ 1 待取证（.10 视觉证据）**，**NR-04.3 部分不通过**（推荐修复映射在 `httpsBlocked` 分支给出无效动作、`fakeIPDNSResidue` 分支动作名与报告建议不一致）；另 2 项 P1 为「可见面细节静默截断」与「960 下推荐修复联动无可见反馈」。3 项 P1 关闭前不签署 G6。

---

## 1. 复核范围与逐项结论

| 编号 | 复核点 | 对应判据 | 本次结论 |
|---|---|---|---|
| **R1** | 6 层体检卡（状态胶囊/层名/细节/层耗时 + 总耗时 + 根因 + 推荐修复） | NR-04.1–.4、ND-01.1–.13 | 通过（附 P1-1、P1-2、P2-4、P2-6、P2-7） |
| **R2** | 4 段（连通性 / Ping / DNS 查询 / 网络修复），无第 5 段 | NR-04.5、C7 | 通过（附 P2-1 首屏密度） |
| **R3** | 6 入口修复卡（L1×2 / L2 / L3×2 / L4）+ 风险徽章 + 命令预览 | NR-03.1/.2/.4、NR-04.6 | 通过（附 P1-3、P2-2、P2-4） |
| **R4** | L4 危险确认（destructive + 确认项 + 副作用清单 + launchd 说明） | NR-03.3、NR-03.4 | 通过（附 P3-1、P3-2） |
| **R5** | 双栏出口（当前通道 / 直连，单按钮） | NR-04.9、C1 | 通过（附 P2-1、P3-6） |
| **R6** | 报告导出（复制 / 预览 + 脱敏） | ND-04 | 通过（附 P2-3） |
| **R7** | 960×700 / 1440×900 响应式 | NR-04.10/.11 | 代码与 1440 通过；960 修复段/双栏**证据不成立**（D-1），另见 P1-3、P2-1 |
| **R8** | DesignTokens / 无硬编码色 / 单主按钮 / 风险徽章 | NR-04.12、design-system §2 | 通过（0 颜色字面量；单主按钮；徽章全取令牌；对比度全 ≥4.5:1） |

**不在本次范围**：AU2-01–05 的行为与测试面（QA 已收口）；ND-02/03 的服务层逻辑（Batch2 已验收）；接口/流量/DNS/路由/连接 5 个子页的既有视觉（无改动）。

---

## 2. 证据基线

### 2.1 截图（QA t18，构建 1.0.0 / build 9 / `ba7b58d`，浅色，`injected=false`）

| 文件（`docs/qa-v100/final/shots/`） | 窗口 | 用途 | sha256（前 16） |
|---|---|---|---|
| `nr-04-diag-health-card-1440x900-light.png` | 1440×900 | R1 未体检主卡 + R6 报告卡 + R5 双栏空态 + R2 4 段首屏 | `8c238f43d7a81df3` |
| `nr-04-diag-health-result-1440x900-light.png` | 1440×900 | R1 6 层结果 + 根因 + 页脚 | `dee12d498c7caf89` |
| `nr-04-diag-health-result-960x700-light.png` | 960×700 | R1/R7 960 结果 | `e42f5d3175ad34db` |
| `nr-04-repair-six-entries-1440x900-light.png` | 1440×900 | R3 6 入口 + 风险徽章 | `dd8ed9762aaecb7c` |
| `nr-04-repair-six-entries-960x700-light.png` | 960×700 | R3/R7 960 —— **与上一行 960 结果同 sha256**（D-1） | `e42f5d3175ad34db` |
| `nr-04-repair-target-highlight-1440x900-light.png` | 1440×900 | R3 高亮卡 + R5 双栏结果 | `89ce08113df0568d` |
| `nr-04-publicip-dual-1440x900-light.png` | 1440×900 | R5 双栏空态 | `179bc1447fbefa1f` |
| `nr-04-publicip-dual-result-1440x900-light.png` | 1440×900 | R5 双栏结果 + 交叉结论 | `dbb1bddc67fe24ab` |
| `nr-04-quick-entry-1440x900-light.png` | 1440×900 | 快捷工具深链卡（NR-04.7） | `a42802b9bdef0b26` |

补位证据（**0.9.1 / Build 8，非最终构建**：前两张 HEAD `a47a550`、`baseline_commit 867e66d`；第三张为未提交工作区、`baseline_commit 5f136c4`。见 D-3）：

| 文件（`docs/qa-v100/batch2/shots/`） | 窗口 | 用途 | sha256（前 16） |
|---|---|---|---|
| `nr-03-cards-960x700-light.png` | 960×700 | R3 960 修复卡（含 L3×2、L4 截止） | `3170df192ad66a82` |
| `nr-03-l4-confirm-1440x900-light.png` | 1440×900 | R4 L4 确认面板全貌 | `5fd797baa0007c75` |
| `nr-03-preview-l1-960x700-light.png` | 960×700 | R3 命令预览展开态（960） | `536d7e868ee70932` |

### 2.2 AX dump（同一构建，后台读写）

`docs/qa-v100/final/shots/nr-04-diag-960x700.ax`、`nr-04-repair-960x700.ax`、`docs/qa-v100/final/data/nr-04-ax-assertions.txt`。关键坐标（窗口 `[20,60 960x700]`，页面滚动区 `[252,156 728x604]`，内容可视 y ∈ 156–760）：

- 体检卡 y=295 起：L1–L4 在首屏内，L5 标题 y=708（贴折叠线），**L6 根因与页脚（y=874）在折叠以下**
- 报告卡 y=944–1040（≈96 pt）；双栏卡 y=1085–1450（**≈365 pt**）
- `诊断工具` overline + 4 段 y=1445；`repair-card-*` y=1529–2333（6 卡总高 ≈800 pt）

### 2.3 本复核复跑的命令（只读）

```
grep -nE "Color\(red:|#colorLiteral|Color\(hex|NSColor\(|\.(orange|pink|purple|teal|indigo|brown|mint|cyan)\b" \
  NetworkDiagnosticsTab.swift NetworkDiagnosticsHealthCard.swift NetworkRepairSection.swift \
  NetworkDiagnosticsDNSSection.swift NetworkPublicIPChannelsCard.swift NetworkDiagnosticsReport.swift   → 0 命中
grep -n "Font.system" （同上 6 文件）                                    → 1 命中（NetworkRepairSection.swift:194 图标 9 pt）
grep -c "health-layer" docs/qa-v100/final/shots/nr-04-diag-960x700.ax   → 0（P2-6）
grep -o 'id=«[a-z-]*»' nr-04-diag-960x700.ax | sort | uniq -c          → id=«health-card» ×45
grep -l "^sha256=e42f5d31" docs/qa-v100/final/shots/nr-04-*960*        → 2 个文件（D-1）
wc -l 6 文件 → HealthCard 174 / RepairSection 335 / Tab 305 / DNSSection 311 / PublicIP 142 / Report 61
git rev-parse HEAD → ba7b58d1c218e3c5f63c7a3add13068c45c0fdae（与截图铭牌一致）
```

### 2.4 令牌与对比度（本复核用 WCAG 2.1 公式实算，§7 全表）

状态胶囊（11 pt 小字，AA 需 ≥4.5:1）：success 4.66 / warning 5.60 / danger 5.58 / info 5.92（浅色），6.25–7.74（深色）；正文次级色 7.25/7.70，三级色 5.43/5.42，三级色叠 `bg.sunken` 4.54/6.19。**全部达标**。

---

## 3. 逐点复核

### 3.1 R1 · 6 层体检卡

**通过**。`SBCard(overline: "一键网络体检 · 6 层全链路 · 只读")` 结构正确：状态块（总评胶囊 + 时间 + 总耗时 + 根因行）→ 6 层列表（`SBStatusBadge` 62 pt 定宽列 + 层名 + 层耗时 + 摘要 + `· ` 细节行 + `SBDivider`）→ 总评摘要 → 页脚「体检全程只读…」。

- 1440 结果截图：6/6 层均为「L1 接口与 IP」…「L6 根因汇总」，字段齐（NR-04.1 满足）；`SBStatusBadge` 文字与 AX 一致。
- 未体检态（1440）：`未体检` 胶囊 + 「开始体检」+ 引导句；healthy 态**无**「推荐修复」按钮（NR-04.3 的 healthy 支满足）。
- 视觉：层耗时用 `monoBadge` 11 pt semibold、细节 `caption` 11 pt，与 overline/caption 层级清楚；信息密度对诊断工具合适。

**问题**：P1-1（推荐动作映射）、P1-2（细节 `prefix(3)` 静默截断）、P2-4（主卡无层级）、P2-6（`health-layer-*` 未进 AX）、P2-7（L6 摘要与总评重复）。

### 3.2 R2 · 4 段（连通性 / Ping / DNS 查询 / 网络修复）

**通过**。`SBDiagTab` 4 case 全部落到 `SBSegmentedTabs`，无「体检」第 5 段（C7 裁决落地）。1440 未体检态下 4 段与「连通性」内容同屏可见；960 AX 显示 4 个 `AXButton` 标题完整不截断（宽 52–81 pt）。

**问题**：P2-1（960 下 4 段 y=1445，需滚 1289 pt ≈ 2.1 屏；报告卡 96 pt + 双栏卡 365 pt 占位为主因）。

### 3.3 R3 · 6 入口修复卡

**通过**。`NetworkRepairAction.allCases` = 6（`clearDeadProxy`、`flushDNSCache`、`tunnelExit`、`renewDHCP`、`restartNetworkService`、`restartNetworkStack`），AX 6 个 `repair-card-*` 唯一 id 与 NR-04.6 一一对应；每卡四段：等级徽章 + 标题 + 风险徽章 + 适用场景 + 副作用清单 + 「展开命令预览」/「预检并修复」。风险徽章原文精确：`无中断` / `极短（<1s）` / `短断网 2–5s` / `全网中断 3–10s`（NR-03.2/.4 满足，L1 卡无「全网中断/SSH」措辞）。命令预览走 `SBWell` + 等宽可选中，960 下 `dscacheutil -flushcache` / `killall -HUP mDNSResponder（允许失败）` 整行不折行、不横向溢出。页脚「不提供「全部修复」一键连招」与 NR-03 非目标一致。

**问题**：P1-3（推荐修复联动在 960 无可见反馈）、P2-2（结果/预览随分段销毁）、P2-4（双徽章同色 + L4 权重最高）、P3-1/P3-2。

### 3.4 R4 · L4 危险确认

**通过**。`prepare()` 组装 `SBConfirmRequest`：`kind: .danger`（`action.level == .l4`）、`systemImage: bolt.trianglebadge.exclamationmark`、`destructive: action.level.requiresCriticalWarning`、`confirmCheckTitle: "重启网络服务"`、`impacts` 含「等级 L4 服务 · 全网中断 3–10s」「冲突（若在跑代理/VPN）」「影响×3（SSH/下载/会议/VPN、launchd 1–3 s 自动拉起、结束后复测）」「命令 3 条，单批次一次授权」、`footnote` 写明 3.0 s 收敛并写审计（NR-03.3 五项齐）。截图为 `nr-03-l4-confirm-1440x900`：红色 destructive 主按钮在未勾选时禁用，勾选后可用；L4 卡片本身也是 `.destructive` 按钮。

**问题**：P3-1（复选框文案与标题重复）、P3-2（禁用态红色残留）。

### 3.5 R5 · 双栏出口

**通过（O-1 单按钮）**。`NetworkPublicIPChannelsCard` 只有一个按钮 `查询两栏出口` / `重新查询`（AX `publicip-query-channels` 唯一），两栏 `publicip-channel-proxied` / `-direct` 各自渲染 IP / 来源 / 时间 / 失败原因，底部横幅给交叉结论。结果截图显示两栏差异化降级（`api.ipify.org` v4 vs `icanhazip.com` v6）并如实报「两栏出口不同（地址族不同）」，未越权下「确实走代理」结论——文案纪律好。IPv6 全串 39 字符在 1440 下完整可见，未截断。

**问题**：P2-1（空态两栏 `minHeight: 92` 合计 ≈365 pt 卡片把下方内容推远）、P3-6（`未查询` 胶囊 + 栏内「尚未查询」重复）。

### 3.6 R6 · 报告导出

**通过**。`reportCard` 两按钮「复制诊断报告」（写剪贴板 + toast，`mergeKey` 防堆叠）与「导出 Markdown」（`SBTextPreviewSheet` 预览 + 复制全部）。报告六节 + 附录齐全（`NetworkDiagnosticsReportBuilder` L128/L139/L162/L186/L228/L275/L301），URL 查询串与内嵌凭据统一走 `InputValidator.redactURLsForLog`；预览副标题也二次脱敏。快照只读已采集状态（`reportSnapshot()` 不二次采集），与「同一次点击后界面与报告一致」一致。

**问题**：P2-3（按钮写「导出」但只预览，不落盘）。

### 3.7 R7 · 960×700 / 1440×900

**代码面通过**：仅 4 处固定文本宽（84 pt 连通性名称列、62 pt 层徽章列、120 pt 复测层名列、176 pt 上游选择器），无 > 300 pt 的定宽容器；修复卡在 960 内容宽 623 pt 下 6 卡全部整宽、徽章与按钮不换行不溢出（AX `[296,… 623x104…160]`）；4 段标题完整；页面只有垂直滚动条（AXScrollBar 单条，value 0）。

**视觉证据不足**：960「修复段」与「双栏」两张冻结证据不成立（D-1）——`nr-04-repair-six-entries-960x700` 与 `nr-04-diag-health-result-960x700` **同 sha256**，内容实为体检结果页；`nr-04-publicip-dual-960x700-light.png` 在冻结清单里但**未生成**。960 修复卡视觉本次以 v0.9.1 的 `nr-03-cards-960x700` 补位（构建不同，D-3）。

### 3.8 R8 · DesignTokens / 无硬编码色 / 单主按钮 / 风险徽章

- **颜色**：6 个复核文件 `Color(red:` / `#colorLiteral` / `Color(hex` / `NSColor(` / 具名色 → **0 命中**；全部走 `SBColor.*`（NR-04.12 满足）。
- **字体**：仅 1 处原生字号（`NetworkRepairSection.swift:194` 对比箭头 9 pt，P3-3）；其余全 `SBFont`。
- **间距/圆角/描边**：`SBSpace.s2…s5`、`SBRadius.md`、`SBColor.border.hairline`，与全仓一致。
- **单主按钮**：诊断页 `.primary` 只有「推荐修复：〈动作〉」1 个（healthy 时不渲染）；修复段 5 张 `.secondary` + 1 张 `.destructive`（L4），无并列主按钮；报告/双栏/连通性/Ping/DNS 的主操作均为 `.secondary`。符合「一屏一主操作」。
- **风险徽章**：4 档文案与色相（绿/蓝/黄/红）取自 `SBStatusKind`，等级→风险映射与 PRD 表逐字一致；对比度全 ≥4.5:1。
- **无障碍/自动化**：`repair-*`、`diag-*`、`publicip-*`、`health-card` 标识齐；但 6 层行级标识未生效（P2-6）。

---

## 4. 问题清单

### P1（3 项，签署 G6 前必须关闭）

**P1-1 · 推荐修复映射与 6 层结论/报告建议不一致（NR-04.3 部分不通过）**
`NetworkDiagnosticsHealthCard.swift:134-143` 用 `report.rootCauses.first` 在视图内自建映射，绕开了 `report.recommendedRepair`（`NetworkDiagnosticsModels.swift:156`）。两处偏差：

| 根因 | 报告「建议修复」（`recommendations`） | 卡上主按钮 | 判定 |
|---|---|---|---|
| `.httpsBlocked`（`NetworkDiagnosticsService.swift:601` 真实可达：三层可达但直连 HTTPS 失败） | `[]`（同文件 L378 明确不给建议） | **「推荐修复：刷新 DNS 缓存」** | **错**：HTTPS 被拦不是 DNS 缓存问题，刷缓存无效，且用户会被引到无效修复 |
| `.fakeIPDNSResidue` | 「恢复 DHCP 自动 DNS、刷新 DNS 缓存」 | 「推荐修复：TUN 退出后断网一键修复」 | 动作更优但**名称不一致**：同屏页脚「建议修复：…」与主按钮说两件事 |
| `.deadProxy` / `.orphanTunnelRoute` / `.physicalOffline` | 与按钮一致 | 一致 | 通过 |

**修复**：按钮文案与动作都从 `report.recommendedRepair.first` 派生（`NetworkRepairSuggestion` 增加到 `NetworkRepairAction` 的映射：`restoreDHCPDNS/resetActiveInterface → tunnelExit/renewDHCP`），`httpsBlocked` 映射到 `clearDeadProxy` 或不推荐；删掉视图内第二套映射表。

**P1-2 · 可见面细节静默截断：卡 3 条 / 报告 5 条**
`NetworkDiagnosticsHealthCard.swift:105` `layer.details.prefix(3)`、`NetworkDiagnosticsReportBuilder.swift:287` `layer.details.prefix(5)`。服务层 L1 的 `details` 是**全部物理接口 + 自指派告警 + 全部 utun**（`NetworkDiagnosticsService.swift:394` 起），真机实测：摘要写「7 个活跃物理接口」，AX 只落地 `· en0` `· en1` `· en2` 三行（`nr-04-diag-960x700.ax` L43–45），`en3…` 与 **7 个 utun 状态在 UI 和导出报告里都看不到**，且没有任何「还有 N 条」提示。ND-01.3「L1 列出全部 utun* 及其状态」在服务层成立、在可见面失效；用户无法自证结论。

**修复**：至少给出「+N 条」计数与展开（或把限制提到与数据规模匹配并保留「共 N 条」标注）；报告侧同步（报告是排障交付物，不应比屏幕更少信息时还静默）。

**P1-3 · 「推荐修复」联动后目标在视口外，点了看不到任何变化**
体检卡点击「推荐修复」→ `NetworkDiagnosticsTab.swift:59-62` 只是 `diagTab = .repair` + `focusRepairAction`。`SBPageScroll` 是普通 `ScrollView`（`FeatureComponents.swift:9-25`），**无 `ScrollViewReader`/`scrollTo`**；960 下 4 段与修复卡位于 y=1445/1529，而页面可视区 y ∈ 156–760 —— 点击后**当前视口内没有任何变化**（高亮边框也在屏外），用户会认为按钮失效。**1440 同样中招**：未体检态 4 段可见，但体检出 6 层结果后（`nr-04-diag-health-result-1440x900`）主卡占满一屏，4 段与修复段已被推到折叠以下。快捷工具深链 `openNetworkDiagnostics(repair: true)` 落到同一位置，同样看不到目标段。
**修复**：加 `ScrollViewReader` + `scrollTo("repair-section")`（并对 `health-card` 建立 anchor），或点击后把修复段提到报告卡/双栏卡之前；最省成本的是 `scrollTo` + 1 行 `.id()`。

### P2（7 项，建议 v1.0.0 内或紧随补丁修）

**P2-1 · 960 首屏被次级卡占满，主流程（4 段）在 2.1 屏外**：报告卡 96 pt + 双栏卡 365 pt 合计 461 pt（0.76 视口）插在体检卡与 4 段之间（AX y=944–1450）。建议双栏卡空态收成单行（`查询两栏出口` + 一行说明），有结果时再展开两栏；报告卡与双栏卡移到「连通性」段或折叠区。此改动可把 4 段从 y=1445 拉到 ≈990，960 下 0.5 屏可达。
**P2-2 · 修复结果与命令预览随分段切换丢失**：`NetworkRepairSection.swift:17-22` 的 `outcome`/`expanded`/`plans` 是视图 `@State`，而 `NetworkDiagnosticsTab.swift:71-79` 用 `switch` 重建子视图 → 切到 Ping 再回来，「最近一次修复（修复前→修复后逐层对比）」与展开的命令预览**永久消失**（审计里有，页面里没有）。同类对照：Ping 结果在父视图、切段仍保留，行为不一致。修复：把 `outcome` 提升到 `ToolboxStore`/`AppModel`（一行 `lastRepairOutcome`），`expanded` 可留视图内。
**P2-3 · 「导出 Markdown」只预览不落盘**：`NetworkDiagnosticsTab.swift:124-128` 打开 `SBTextPreviewSheet`（无 `primaryTitle`/`primaryAction`，仅「复制全部 / 关闭」）。Batch2 已裁决「导出复用预览」，但**按钮文案承诺落盘**。修复：补一个「保存到文件…」（`NSSavePanel`）或把文案改为「预览 Markdown」。
**P2-4 · 主卡无层级 + 双徽章同色 + 危险动作视觉权重最高**：① 体检主卡与报告/双栏卡同为 `bg.surface` + 1 pt hairline + `s5` padding，没有「主卡」视觉信号（PRD NR-04 称其为「主卡片」）；② 每张修复卡的「等级徽章」（`L1 轻量`/`L2 专项`…）与「风险徽章」（`无中断`/`短断网 2–5s`…）同色同义（`NetworkRepairSection.swift:318-334` 两个函数返回完全相同的映射），等于同屏双份风险信号；③ 由此 L4 的红色是全页最重的控件，而产品引导是「由轻到重」——视线先被最危险的动作吸走。修复：等级徽章改中性/描边（只表 L1–L4 编号），风险徽章独占颜色；L4 用 `destructiveGhost` 或降低填充饱和度；主卡可加 `bg.elevated` 或 accent overline。
**P2-5 · 同名动作两个入口、两套确认面板**：快捷工具「刷新 DNS 缓存」（`QuickActionsTab.swift:29` → `store.flushDNSCache(confirmed:)`）与网络修复段 L1「刷新 DNS 缓存」（`NetworkRepairService` 批处理）能力重复，确认面板文案（「授权并刷新」vs「执行修复」）、审计记录（`module`/`rollback` 字段）与可回滚语义都不同。NR-04.8 的口径（Tools 内不得出现 `networksetup|ipconfig|killall|route -n|NetworkRepairService`）本身合规，但用户面对两个同名入口。修复：快捷工具该卡改为跳转网络修复段并高亮 L1 卡（复用 `focusRepairAction`），或明确共享同一实现与文案。
**P2-6 · 6 层行级 accessibilityIdentifier 未生效**：`NetworkDiagnosticsHealthCard.swift:113` 对 `HStack` 设 `health-layer-\(rawValue)`，但未加 `.accessibilityElement(children: .contain)`；实测 AX 里 **`health-layer` 0 命中**，而 `health-card` 这一个 id 扩散到 **45 个元素**（AX 断言依赖文本而非 id）。后果：行级自动化定位不可用、容器标识语义污染。修复：卡片与层行各加 `.accessibilityElement(children: .contain)`。
**P2-7 · L6 行与「总评摘要」重复**：`NetworkDiagnosticsHealthCard.swift:24-27` 在 6 层之后又输出 `report.summary`，而 L6 层的 `summary` 就是同一句（截图为「未发现异常：接口、路由、代理、DNS 与 HTTPS 均正常」连读两遍）。修复：`summary == layers.last?.summary` 时不再输出，或总评行只留根因。

### P3（7 项，可随下个补丁清）

- **P3-1** L4 确认项文案「重启网络服务」与标题重复（`NetworkRepairService.swift:114` `confirmCheckTitle`），语义更像「我已阅读」；建议「我已了解会中断 SSH / 下载 / 视频会议，仍要重启」。
- **P3-2** destructive 禁用态只降透明度（`SBButton.swift:57` `opacity(0.45)`），浅色下仍呈粉红填充，disabled affordance 偏弱；建议禁用态改中性底 + 灰字。
- **P3-3** `NetworkRepairSection.swift:194` 对比箭头 `.font(.system(size: 9))` 是硬编码字号（唯一一处非令牌字体），9 pt 偏小且 `text.tertiary` 叠 `sunken` 对比度 4.54 贴着下限。
- **P3-4** 快捷工具跳转卡破坏该页「卡片网格 + 左下按钮」语言（整行卡 + 右下按钮），且按钮「打开网络修复」与标题「网络诊断与修复…」不同义（落点是修复段）。
- **P3-5** [design-system.md](design-system.md) §8.6 诊断段仍是 v0.x 描述（「Ping / DNS 查询 / 刷新 DNS 缓存」，公网 IP 记 P2），未包含 6 层体检卡、4 段结构、L1–L4 修复卡、双栏出口、报告卡与「主卡承担体检」的裁决。本批不新增令牌，但**页面模式该入规范**，否则下轮无判据。
- **P3-6** 双栏卡空态「未查询」胶囊 + 栏内「尚未查询」重复（`NetworkPublicIPChannelsCard.swift:60`、`:95`）。
- **P3-7**（格式）`NetworkPublicIPChannelsCard.swift` 缩进错位：`body` 与私有成员顶格、结构体在第 142 行才收尾，编译无碍但不利于后续 diff。

---

## 5. 证据缺口（不影响本次结论，但不得记 PASS）

| 编号 | 缺口 | 影响 | 本次处理 |
|---|---|---|---|
| **D-1** | 960 证据两文件同 sha256（`e42f5d31…`），`nr-04-repair-six-entries-960x700` 实为体检结果页；`nr-04-publicip-dual-960x700-light.png`（冻结清单要求）未生成 | NR-04.10 的「修复段」「双栏」两处 960 视觉证据不成立 | 以 v0.9.1 的 `nr-03-cards-960x700` + AX 坐标补位；**建议 QA 复拍**两张 960（修复段、双栏结果） |
| **D-2** | v1.0 全部证据 **0 张深色截图** | 深色下 `bg.sunken`(0x0C0E10) 与 `surface`(0x1A1D20) 的层次、danger 徽章、禁用按钮未取证 | 以令牌对比度实算（深色 6.25–7.74）背书；视觉仍缺 |
| **D-3** | 最终构建上「命令预览展开态」「修复结果卡（复测对比）」「L4 确认面板」无截图 | NR-03.2/.3/.6 的可见面只有 v0.9.1 Build 8 证据 | 本次 R3/R4 结论含 v0.9.1 证据；建议随 P2-2 修复一并复拍 |
| **D-4** | 「推荐修复」异常态按钮两态截图未取证（QA 声明本机无真实故障、不写系统制造故障） | P1-1 由代码 + 服务层映射表确认，非截图 | 建议用注入态（`injected=true`）或单测快照补一张 |
| **D-5** | 本复核严格后台、未启动 UI、未新拍截图；动效（悬停/按压/加载）未实测 | 交互反馈类判定只到代码与 motion-spec 层 | 沿用 [motion-spec.md](motion-spec.md)；如需实测由 QA 补 |

---

## 6. 关闭条件与建议动作

1. **P1-1**：改由 `report.recommendedRepair` 派生按钮（含 `httpsBlocked` 分支）；同屏页脚与按钮不再说两件事 → NR-04.3 可转 PASS。
2. **P1-2**：层细节给出「+N 条 / 共 N 条」或按数据规模放开；报告侧同步。
3. **P1-3**：`ScrollViewReader` + `scrollTo` 到修复段（深链同路径）。
4. 建议同批带上 **P2-2**（结果卡提升到 Store）与 **D-1** 两张 960 复拍——它们和 P1-3 是同一个「点了看不到结果」的体验缺口。
5. 剩余 P2/P3 记入 v1.0.1 清单；**P3-5（design-system §8.6 补章）**建议与本批文档一起提交。

**给 captain 的一句话**：NR-04 的 12 条判据 10 PASS / 1 不通过（NR-04.3）/ 1 待取证（NR-04.10 的 960 视觉证据），3 项 P1 都是小改（映射 1 处、截断 2 处、滚动锚 1 处），修完可直接复验关闭 G6；不建议以「有条件」放行到发版后再修——P1-1 会把用户引到无效修复。

---

## 7. 附：复核用令牌与对比度实测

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

（浅色 `text.tertiary` 叠 `bg.sunken` 4.54:1 与 `SBFont.monoS/badge` 11 pt 叠加时最紧，仍在 AA 线以上；P3-3 的 9 pt 箭头是该边界上唯一偏小的可见元素。）

---

## 8. Not checked

- 未实测悬停/按压/加载动效与 120 Hz 手感（未启动 UI，D-5）。
- 未验证 VoiceOver 逐行朗读顺序（仅核对 AX 树结构与标识，P2-6）。
- 未核 ND-02 DNS 段与 ND-03 单栏失败分支的**深色**与**960** 视觉（无证据，D-2/D-1）。
- 未复核 `NetworkInterfacesTraffic.swift` / `SBNetworkInterfacesView.swift` 等 5 个既有子页（本批无改动；其中 2 处 `Font.system` 硬编码属 v0.9 遗留，不在本批复核范围）。


---

## Addendum · G6 P1 关闭（2026-12-21，HEAD 1bab10f）

- P1-1 推荐修复映射：改为单一 `action(for:)`，按钮由 `report.recommendedRepair` 派生；healthy/httpsBlocked 不再出现错配按钮。
- P1-2 截断：可见卡默认 3 条 +「还有 N 条细节」展开；导出报告全量 details。
- P1-3 深链滚动：`SBPageScroll(scrollTarget:)` + `ScrollViewReader.scrollTo`，推荐/快捷入口落到 `repair-section`。
- P2-2 结果卡：`repairOutcome` 提升页级 `@State`，切分段不丢。
- QA t26（1bab10f）：390/390、静态 batch3 50/50、清洁构建 0 warning；四项均代码/测试关闭。
- 证据例外：异常态按钮、滚动前后视口、真实修复结果卡运行态截图未取证（不启动 UI/不造故障）；按 E1 例外接受。
- **G6 结论：有条件通过，captain 已于 2026-12-21 签收。**
