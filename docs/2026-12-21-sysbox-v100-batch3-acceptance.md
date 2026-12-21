# SysBox v1.0.0 Batch 3 验收矩阵与发版判据

| 项 | 内容 |
|---|---|
| 文档 | `docs/2026-12-21-sysbox-v100-batch3-acceptance.md` |
| 版本 / 状态 | v1.0 · **范围冻结**：生效后不再新增需求；只允许按 §9 追加裁决、按 §10 记变更 |
| 输入 | `docs/2026-12-21-sysbox-v100-network-repair-and-audit-prd.md`（下称 PRD）；`docs/2026-12-21-sysbox-v100-acceptance.md`（B1-ACC）；`docs/2026-12-21-sysbox-v100-batch2-acceptance.md`（ACC2）；`docs/qa-v100-batch1.md`、`docs/qa-v100-batch2.md`（Batch 1/2 QA，含 Addendum @ `09f9bd6`） |
| 代码基线 | **`eac5f20`**（`feat(tools): v1.0 batch3 split tools tabs and add wifi/repair tests`；Batch 3 实施已提交，**验收尚未做**） |
| 角色 | 产品经理定判据（本文）；实施方改代码；QA 取证；UI 复核可见面；captain 决定发版 |
| 交付版本 | **`v1.0.0`**（Build ≥ 9） |
| 一句话结论 | 本批是**发版关口**：NR-04（整合）、NR-05（测试收口）、AU2-05（拆分 + WiFi 单测）**40 条判据**，外加**全量回归**——Batch 1/2 的 105 条判据面与 380 例测试不得退化。同时必须销账 Batch 2 结转的 3 条 PARTIAL（ND-02.8/03.6/04.6）与 F3（清洁构建 16 warning），并对 **O-1（ND-03 双栏单按钮）** 出正式裁决。真机写操作允许「未取证」，但**不得记 PASS**，须 captain 签字（本文 §9.4 D-4） |

> 本文只定义「怎样才算做完、凭什么证据算」，不写实现方案。

---

## 1. 范围冻结摘要

### 1.1 本批三项 + 全量回归

| 项 | 优先级 | 交付物 | 基线（`eac5f20`） | 判据节 | 判据数 |
|---|---|---|---|---|---|
| NR-04 网络 UI 整合 | P1 | 体检主卡 + 推荐修复联动、第 4 段「网络修复」、快捷工具入口、960/1440 收口 | 已落地：`NetworkDiagnosticsHealthCard.swift`、`SBDiagTab` 4 段、`NetworkPublicIPChannelsCard.swift`、`QuickActionsTab.jumpCard`（`app.openNetworkDiagnostics(repair:)`） | §4.1 | 12 |
| NR-05 诊断/修复测试套件 | P1 | 单一套件 `NetworkDiagnosticsAndRepairTests.swift` | 已落地 **17 例**（白名单 3 + 5 场景 + N1/N2 + 修复批次/快照/审计 7） | §4.2 | 10 |
| AU2-05 `ToolsView` 拆分 + WiFi 单测 | P1 | 4 个视图文件 + `WiFiHardwareProviding` 注入 + 行为测试 | `ToolsView.swift` **71** / `QuickActionsTab` **284** / `DiskToolsTab` **278** / `BatterySensorsTabs` **239**；`WiFiService.swift` **517**（协议在 L352）；`WiFiServiceBehaviorTests` **13 例** | §4.3 | 10 |
| 全量回归与结转销账 | — | 版本/构建/DMG、清洁构建、六入口、O-1 裁决、真机口径、Batch1/2 不退化 | Batch2 收口：350 例 / 61 PASS / 3 PARTIAL（@`09f9bd6`） | §4.4 | 8 |

**合计 40 条。** 编号 `NR-04.1`、`NR-05.7`、`AU2-05.3`、`REG.5`。

### 1.2 明确不做（发版不因缺它们阻塞）

| 项 | 说明 |
|---|---|
| PRD §四 四项延后 | PF 写入、自愈守护进程、`preferences.plist` 重置、`ToolboxStore` 重构 —— v1.0 全期不做 |
| AU2-06 / AU2-07 | PRD 中残余 P1/P2，未排期 |
| 真机真实修复写操作 | 允许「未取证」（§3.4 C4 + §9.4 D-4）；**不得**由 QA/实施方代用户点授权 |
| 新增网络功能 | 本批**零新功能**：任何「顺手加的诊断项/修复动作」都算越界（§9.1 X1） |

---

## 2. 基线核对（先读这节）

核对时点：**`eac5f20`**。本节只钉事实。

| # | 前提 / 断言 | 基线事实 | 结论 |
|---|---|---|---|
| 1 | Batch 3 实施「已提交」 | `eac5f20` 一次提交同时含：4 个 Tools 文件拆分、`WiFiHardwareProviding` + 13 例、`NetworkDiagnosticsAndRepairTests` 17 例。`git ls-tree` 计 **380** 个 `func test`（= Batch2 350 + 17 + 13） | 实施已落地，**验收为 0**：无 Batch3 判据矩阵（本文件即首版）、`docs/qa-v100/final/` 无门禁日志 |
| 2 | NR-04 已实现 | `NetworkDiagnosticsHealthCard.swift`（174 行）：`store.networkHealth` 6 层胶囊 + 逐层细节 + 总耗时 + 根因 + 「开始体检 / 重新体检」+ 异常时「推荐修复：〈动作名〉」；`SBDiagTab` = 连通性 / Ping / DNS 查询 / **网络修复**；`QuickActionsTab.jumpCard` 用 `accessibilityIdentifier("quick-open-network-repair")` → `app.openNetworkDiagnostics(repair: true)` 设 `pendingDiagnosticsTab = .repair` | 落地形态与 PRD 表述有差异，见 §9.1 X1/X2；判据按**意图**验收 |
| 3 | 体检是否自动跑 | 主卡默认「尚未体检 + 开始体检」，**不自动发起**；与诊断页既有 banner「仅在点击时发起网络请求」一致 | 判据要求「零自动请求」（`NR-04.2`），不做自动体检 |
| 4 | O-1（ND-03 双栏按钮形态） | `NetworkPublicIPChannelsCard` 为**单一按钮**「查询两栏出口 / 重新查询」，一次并发查两栏；两栏结果、来源、降级、失败原因独立渲染。Batch2 QA 记为观察项，待 PM 裁决 | 本文裁决 **接受单按钮**（§3.1 C1、`NR-04.9`） |
| 5 | F3（清洁构建 warning） | Batch2 QA @`09f9bd6` 隔离快照实测：`swift build --build-tests` **16 warning**，全在 `V100DiagnosticsTests.swift`（并发闭包捕获 `requests`/`requested`，`#SendableClosureCaptures`）；release 0 warning、增量构建不重现。取证时该文件为 **M（未提交）**，`var requests/requested` 已不在（工作树已修） | **未提交、未复核**：`REG.2` 要求隔离快照清洁构建 0 warning，且必须在**最终提交**上复测 |
| 6 | Batch 2 结转 3 条 PARTIAL | ND-02.8（dig 超时不影响系统解析行 + 总耗时 ≤1.5×，无注入延迟用例）、ND-03.6（超时预算无用例）、ND-04.6（报告生成在 **App target**，CoreTests 无法引用 → 无单测） | 本批**必须关闭**（`NR-05.8`）；F5 的落地方式见 §3.3 C3 |
| 7 | F6（NR-03.5 第 2 个批次） | 入口 5「重置网络服务」失败补偿会追加一个回滚批次（安全行为），与「每动作 1 批」字面不一致 | 裁决：记为**回滚批次**、不计违例；`REG.5` 要求证据里显式标注 |
| 8 | 门禁脚本现状 | `docs/qa-v100/scripts/gates-final.sh` 已存在：`BASELINE_TESTS=350`、`NEW_TEST_MIN=30`、`EXPECT_VERSION=1.0.0`；G1 release/build-tests/app/DMG、G2 全量、G3 定向（含 NR-05/AU2-05 套件）、G4 static batch1+batch2+batch3、G5 关键证据。`--clean` 会在**工作区** `rm -rf .build` | 阈值与本文一致（380 = 350+30，当前恰好压线）；`--clean` 只能在隔离快照跑（§3.2 C2） |
| 9 | `static-checks-batch3.sh` 现状 | **68 行、20+ 条 `ok` 断言**（AU2-05 四文件行数 ≤400、WiFi 用例 ≥5 + 5 类关键词、注入接缝与 `init(hardware:)`、NR-05 ≥10 例 + 复用来源 + 不重写白名单常量、NR-04 推荐/联动/快捷入口/`pendingNetworkTab`/无超大固定宽度、版本 1.0.0、零第三方依赖）。**缺口**：无 F3（并发捕获/`#SendableClosureCaptures`）、无 F5 报告位置、无 O-1 单按钮文案、无六入口计数、无结转三例（ND-02.8/03.6/04.6）映射；且 AU2-05 行数阈值为 **≤400**（宽于本文 ≤120/≤350）；断言版本 1.0.0，当前 `0.9.1` 会 FAIL | 不是空壳，但**覆盖与阈值都要收紧**：`REG.3` 要求补 5 项检查并按本文口径收紧行数阈值（或另附证据说明差异） |
| 10 | 版本号 | `Resources/Info.plist` = **0.9.1 / Build 8**；`dist/` 最新为 `SysBox-0.9.1.dmg` | 发版前必须升到 **1.0.0 / Build ≥ 9**，并产出 `dist/SysBox-1.0.0.dmg`（`REG.1`/`REG.4`） |
| 11 | Batch2 静态脚本对报告路径有硬编码 | `static-checks-batch2.sh:17` `REPORT="$APP/Features/Network/NetworkDiagnosticsReport.swift"`，并断言该文件存在 + 6 节关键词 + 脱敏 + 预览范式 | 关闭 F5 时**默认**只迁纯函数、保留该 App 文件的调用层；若整体搬家，必须同提交改这一行并记录（§3.3 C3） |
| 12 | WiFi 接缝形态 | `Sources/MacToolboxCore/Services/WiFiService.swift:352` `protocol WiFiHardwareProviding: Sendable`（**internal**）；生产实现 + 测试 fake 均实现它 | 判据要求「不得变 public」「不得新增 public API」（`AU2-05.6`） |

**工作树快照（不构成证据）**：取证时 HEAD `eac5f20`；`Tests/MacToolboxCoreTests/V100DiagnosticsTests.swift` 为 **M（F3 修复未提交）**；`docs/qa-v100/batch3/checklist-batch3.md`（QA 骨架）、`docs/qa-v100/scripts/{gates-final,static-checks-batch3}.sh`、`docs/qa-v100-batch2.md`、`docs/qa-v100/batch2/*` 为未跟踪；另有 `.build-t19/`。一切通过以**最终提交构建**为准；工作树状态不作证据（纪律 4）。

**由此产生的四条纪律：**

1. **脚本绿灯 ≠ 判据通过。** `static-checks-batch3.sh` 已有 20+ 条断言，但阈值宽于本文（AU2-05 ≤400）且缺 F3/F5/O-1/六入口/结转映射——这种「绿灯」仍是假绿。本批脚本类判据一律要求：声明条数 = 实际 PASS 计数，且补齐 `REG.3` 的 5 项。
2. **清洁构建只在快照里做。** 共享工作区删 `.build` 会打断并行实施与其它门禁（Batch2 QA 已踩过：门禁期间工作区被并发编辑导致编译失败）。
3. **Partials 不带进 v1.0.0。** ND-02.8 / ND-03.6 / ND-04.6 必须在最终提交上有断言；「行为已实现」不等于「判据已满足」。
4. **未取证 ≠ 通过。** 真机写操作、DNS 两态输入类证据，缺就是缺：记 `PARTIAL/未取证`，不得计入 PASS，也不得因此把整批判 FAIL（走 §9.4 D-4 签字）。

---

## 3. 裁决（发版关口的核心）

### 3.1 C1 — O-1 裁决：接受「单按钮并发查询两栏」，不补第二枚按钮

**裁决**：ND-03 的出口对比保持**一个查询动作 + 两栏独立结果**。判据改写为：

- 一次点击给出两栏（当前通道 / 直连）各自结果与来源；
- 两栏**独立**成功/失败/降级，任一失败不影响另一栏；
- 未点击零请求、不自动查询；
- 文案明确「单栏按 api.ipify.org → icanhazip.com → ip.sb 依次降级」。

**理由**：用户要的是「我到底走没走代理」的结论，不是两次等待。两枚按钮会让同一事实被拆成两个动作、两次网络请求，且失败时用户要在两栏间来回重试。单按钮 + 并发已满足 ACC2 `ND-03.4/.5` 的意图；**不要求**补按钮，也**不允许**因此把两栏合并成一行结论（两栏值必须分别可见）。

### 3.2 C2 — F3 复核：清洁构建在隔离快照执行，判据只认快照日志

**裁决**：`REG.2` 的 0 warning 必须在**隔离快照**上取证：

```
git archive eac5f20 | tar -x -C /tmp/sysbox-final-<stamp>
cd /tmp/sysbox-final-<stamp> && rm -rf .build
swift build -c release      # warning = 0
swift build --build-tests   # warning = 0（F3 的 16 条必须归零）
```

工作区只跑增量门禁（`gates-final.sh` **不带** `--clean`）；工作区日志不能替代清洁构建证据。原因：增量构建不重现 F3，且共享工作区的 `.build` 属于并行任务。

### 3.3 C3 — F5 关闭：纯函数下沉 Core，App 侧保留调用层（默认路径）

**裁决**：Markdown 生成为纯函数，**必须**可在 `MacToolboxCore` 单测。默认做法：

1. 在 Core 新增 `NetworkDiagnosticsReportBuilder`（输入 `NetworkHealthReport` + 配置快照 → `String`），把「6 节 + 脱敏 + 确定性」逻辑搬过去；
2. `Sources/MacToolboxApp/Features/Network/NetworkDiagnosticsReport.swift` **保留**为调用层（取数、拼 `SBPreviewPayload`、预览文案），既有 `static-checks-batch2.sh` 的路径与断言**不需要改**；
3. Core 侧补 3 条断言（6 节 / 脱敏 / 两次生成除时间戳逐字一致）。

若实施方选择整文件搬迁，则必须**同一提交**把 `static-checks-batch2.sh:17` 的 `REPORT=` 指到新路径并在 §9.3 记录（只改定位、不改断言）。禁止两份实现并存。

### 3.4 C4 — 真机写操作「未取证」的三层口径

**裁决**（承接 ACC2 §8 G5）：

1. **可未取证的条件**：严格后台纪律（`open -g`、AX 读写、`screencapture -l`，不激活、不加鼠标键盘）下，**不得**代用户点系统授权框。NR-02 一键修复、L3 续租/服务重启、L4 重启服务的**真实写操作**可标「未取证」。
2. **必须替代取证的部分**（不可豁免）：fake 执行器批次断言（单批/顺序/最小化）、取消零变更、失败回滚、审计三态、Demo 拦截、静态契约、六入口可达。
3. **记录方式**：门禁记 `PASS-with-exception`；release notes 明写「本机构建下单批次、回滚、审计已由 fake 执行器覆盖，真机真实写操作未在本机执行」；并由 captain 在 §9.4 D-4 签字。**不得**把该类条目计入 PASS 数。

### 3.5 C5 — NR-05 是「收口」不是「再写一遍」

**裁决**：允许把散落用例**迁移**进 `NetworkDiagnosticsAndRepairTests`，但同一行为只保留一处断言（白名单、5 场景、单批次、审计三态）；迁移后可删除被替代的重复断言，**不得**删除覆盖、不得降低断言强度。`NR-05.3` 用 grep 计数验收（同一函数名的断言不得在 3 处以上重复出现）。

### 3.6 C6 — AU2-05 是「双向门禁」：行数 + 视觉/AX 零回归

**裁决**：拆分的通过条件同时包含

1. **结构**：4 文件、行数上限（`ToolsView` ≤ 120，其余各 ≤ 350）；
2. **行为/视觉**：4 个 tab 的内容与布局与拆分前一致（960/1440 截图 + AX 对照），不得以「行数达标」代替视觉回归。

### 3.7 C7 — NR-04 不做第 5 段：体检是主卡，不占分段

**裁决**：PRD 写「诊断页顶部主卡片 + 分段新增网络修复」，落地为 **顶部体检主卡 + 4 段（连通性 / Ping / DNS 查询 / 网络修复）**。不新增「体检」第 5 段；主卡承担体检入口与推荐修复。判据按此结构验收（`NR-04.1/.5`），并把「未体检时不得自动发起请求」列为硬判据（与既有隐私 banner 一致）。

---

## 4. 验收矩阵

### 4.1 NR-04 网络 UI 整合 · P1（12 条）

| 编号 | 判据 | 容差 |
|---|---|---|
| NR-04.1 | 诊断页首屏可见「一键网络体检」主卡：未体检显示「尚未体检」+「开始体检」；点击后展示 6 层（每层：状态胶囊 / 名称 / 细节 / 耗时）+ 总耗时 + 根因摘要 | 6/6 层；字段齐全 |
| NR-04.2 | 主卡**不自动**发起网络/命令：进入诊断页停留 5 s，注入执行器与 fetcher 调用 = 0；真机后台观察无 ping/dig/netstat 新进程 | = 0（注入）＋ 采样 0 新增 |
| NR-04.3 | 异常时出现「推荐修复：〈动作名〉」按钮，动作名与 `report.recommendedRepair` 对应（如 TUN 残留→一键修复 TUN、死代理→清理失效系统代理）；`overall == .healthy` 时不出现 | 两态各 1 例 |
| NR-04.4 | 点推荐修复 → 切到「网络修复」分段且目标卡片可达（AX：目标卡存在且 onScreen / 高亮），`pendingDiagnosticsTab == .repair` | 精确 |
| NR-04.5 | 4 段齐备可点：连通性 / Ping / DNS 查询 / 网络修复；不出现第 5 段「体检」 | 4/4 |
| NR-04.6 | 「网络修复」段内 **6 个入口**卡片可见（L1 清代理、L1 刷 DNS、L2 一键、L3 续租、L3 服务重启、L4 重启服务） | 6/6 |
| NR-04.7 | 快捷工具「网络诊断与修复…」入口存在（`accessibilityIdentifier = quick-open-network-repair`），点击后 `selection == .network`、`networkTab == .diagnostics`、`pendingDiagnosticsTab == .repair` | 精确 |
| NR-04.8 | 快捷工具**不维护第二套修复 UI**：`Sources/MacToolboxApp/Features/Tools/` 内出现 `networksetup`/`ipconfig`/`killall`/`route -n` 或修复服务调用 | 命中 = 0 |
| NR-04.9 | O-1 落地：出口对比为**单按钮**「查询两栏出口」，两栏结果/来源/降级/失败原因独立；任一栏失败另一栏仍展示 | 截图 + 失败分支断言 |
| NR-04.10 | 960×700：诊断页（含主卡）与网络修复段无横向溢出、分段标题不截断（AX 文本完整、无水平滚动） | 精确 |
| NR-04.11 | 1440×900：同 `NR-04.10`，且卡片无重叠/裁切 | 精确 |
| NR-04.12 | 仅用 DesignTokens：本批新增/改动的三个视图文件内颜色字面量（`Color(red:`、`#colorLiteral`、`Color(hex`）命中 = 0；原 3 段文案与行为无变化（对照 Batch2 截图） | 命中 = 0；差异仅「新增主卡 + 第 4 段」 |

**证据**：`final/shots/` 的 960/1440 两组（诊断页 / 体检结果 / 推荐修复按钮 / 网络修复段 / 快捷工具入口）+ 同名 `.txt` 铭牌；AX 断言输出；注入计数断言；`grep` 输出（.8/.12）。

**非目标**：不做第 5 段体检；不重排原 3 段；不做深色主题专项（沿用既有验收）；不改修复动作本身（NR-03 已验收）；不在 Tools 侧新增任何网络写操作。

**实现约束**：推荐修复只做**导航 + 高亮**，不得在卡片里直接执行修复（执行仍须走 `SBConfirmSheet` 与 NR-03 流程）。

---

### 4.2 NR-05 诊断/修复测试套件 · P1（10 条）

| 编号 | 判据 | 容差 |
|---|---|---|
| NR-05.1 | 单一套件文件 `Tests/MacToolboxCoreTests/NetworkDiagnosticsAndRepairTests.swift` 存在并被门禁覆盖（`gates-final.sh` G3 定向过滤命中） | 精确 |
| NR-05.2 | 覆盖四块：白名单正反（≥12 正 / ≥20 负，沿用 B1 `NR-01` 矩阵）、5 场景 + N1–N3、TUN 修复（单批次/顺序/取消/快照/失败回滚）、L1–L4（批次=1/收敛时钟/审计三态/失败建议） | 四块各有断言 |
| NR-05.3 | **不重写第二套口径**：同一行为只保留一处断言（`validateRouteDeleteArguments` / 5 场景 / `runPrivilegedBatch` 计数），全仓同一断言出现的文件数 ≤ 2（CoreLogic/套件） | grep 计数 |
| NR-05.4 | 5 场景逐格断言与 ACC2 §4.1 表一致（状态 / 逐层 level / `recommendedRepair`），跑一次全绿 | 5/5 |
| NR-05.5 | 单批次断言：修复流程 `runPrivilegedBatch == 1`、`runPrivileged == 0`；入口动作各 1 批（L2 走 NR-02） | 精确 |
| NR-05.6 | 取消零变更：fake 终态 = 修复前、`loadSnapshots()` 数量不变、`result=cancelled` 审计 1 条 | 3 项 |
| NR-05.7 | 失败/超时：L3 与 L4 各 1 例 → 审计 `failure` + 文案含下一步建议 | 2/2 |
| NR-05.8 | **结转三例关闭**：ND-02.8（dig 超时不影响系统解析行 + 总耗时 ≤ 单项×1.5，注入延迟）、ND-03.6（超时预算 ≤6 s/≤18 s，注入时钟）、ND-04.6（Core 纯函数生成报告 + 6 节/脱敏/两次一致 3 断言） | 3/3，缺一即失败 |
| NR-05.9 | 零真实网络 / 零提权：套件运行前后 `pgrep -f 'ping\|dig\|netstat\|dscacheutil'` 差集 = 0、`osascript` 差集 = 0 | 差集 = 0 |
| NR-05.10 | 全量不减：套件加入后 `swift test` 总数 **≥ 383**（与 `REG.8` 同口径）且 0 failures；不得删除既有用例换绿 | ≥ 383 |

**证据**：套件文件与 `swift test --filter NetworkDiagnosticsAndRepairTests` 日志；`grep` 去重计数（.3）；`pgrep` 差集（.9）；`data/nr-05-map.txt`（判据 → 测试方法名对照）。

**非目标**：不新建第二套「Batch3 专用」矩阵；不为了「覆盖好看」写重复断言；不引入第三方测试库；不改产品行为（若需改，属缺陷修复，走 §9.2）。

---

### 4.3 AU2-05 `ToolsView` 拆分 + `WiFiService` 行为测试 · P1（10 条）

| 编号 | 判据 | 容差 |
|---|---|---|
| AU2-05.1 | 4 文件结构：`ToolsView.swift` ≤ **120** 行（壳/顶栏/切段）、`QuickActionsTab.swift`、`DiskToolsTab.swift`、`BatterySensorsTabs.swift` 各 ≤ **350** 行 | 基线 71/284/278/239 |
| AU2-05.2 | `ToolsView.swift` 内不再定义各 tab 的业务视图体（快捷动作卡 / 磁盘清理 / 电池 / 传感器的结构体不在该文件） | grep = 0 |
| AU2-05.3 | 4 tab 功能零回归：快捷工具（动作卡数量、状态徽章、最近审计、sleep 开关）、磁盘（扫描/清理入口与卡片）、电池（读数）、传感器（读数与单位）逐项与基线截图/AX 一致 | 差异 = 0 |
| AU2-05.4 | 4 tab 视觉零回归：960/1440 截图对照，布局/间距/分段无差异；任何差异须记录原因（纯拆分不应有） | 差异 = 0 或附说明 |
| AU2-05.5 | 切段与深链：`app.toolsTab` 持久；`pendingToolsTab` 深链（如从快捷方式跳磁盘）仍生效 | 2/2 |
| AU2-05.6 | 注入接缝形态：`WiFiHardwareProviding` 为 **internal**（不 public），生产实现与 fake 各 1；`WiFiService` 的 public 增量 = 0 | 精确 |
| AU2-05.7 | 5 类行为必须各有 ≥1 例：无接口、电源关闭、定位受限隐藏 SSID、扫描排序（SSID/信号）、加入失败错误码映射 | 5/5 |
| AU2-05.8 | 附加覆盖：连接成功传参一次、无接口单独报错、`setPower`/`disconnect` 错误暴露、全隐藏 SSID 说明文案 | 4/4（基线已有 13 例，抽取对应方法） |
| AU2-05.9 | 无真实硬件依赖：测试内 `CWWiFiClient` / `CWInterface` 命中 = 0；无 Wi-Fi 环境可跑（fake 注入） | 命中 = 0 |
| AU2-05.10 | 主线程零触碰不回潮：`@MainActor` 隔离方法体内 `CWWiFiClient.shared()` / `CWInterface` 命中 = 0（沿用 AU-07 口径） | 命中 = 0 |

**证据**：`wc -l` 四文件；`grep` 输出（.2/.6/.9/.10）；4 tab 的 960/1440 截图对照表（改前 `docs/qa-v100/batch2/shots/au2-05-*` 已有）；`swift test --filter WiFiServiceBehaviorTests` 日志；`data/au2-05-map.txt`（5 类行为 → 测试方法名）。

**非目标**：不改 4 tab 的业务逻辑与文案；不把 `WiFiService` 的 public API 改签名；不为测试引入真实 `CWWiFiClient`；不动 Demo 数据源。

---

### 4.4 全量回归与结转销账 · 发版判据（8 条）

| 编号 | 判据 | 容差 |
|---|---|---|
| REG.1 | 版本：`Resources/Info.plist` = **1.0.0**、`CFBundleVersion ≥ 9`；`gates-final.sh` 的 `EXPECT_VERSION=1.0.0` 通过 | 精确 |
| REG.2 | **F3 销账**：隔离快照（`git archive` → /tmp，`rm -rf .build`）`swift build -c release` 与 `swift build --build-tests` 的 `warning:` = **0/0**（须为最终提交） | 0/0 |
| REG.3 | `static-checks-batch3.sh` 在现有 20+ 条基础上**补齐 5 项**：① F3（测试代码无并发捕获告警源，如 `#SendableClosureCaptures` 触发的可变捕获）；② F5（报告生成位置：Core builder 存在且 App 侧仅调用层，或脚本路径已同步）；③ O-1（出口对比为单按钮且文案含「两栏」）；④ 六入口（NR-03 六个动作入口各 1 处定义/触发）；⑤ 结转映射（ND-02.8/03.6/04.6 各对应至少一个测试方法名）。**并把 AU2-05 行数阈值从 ≤400 收紧到本文口径**（`ToolsView ≤120`、其余 `≤350`），或附证据说明为何保留 400。`FAIL = 0` | 5 项全有 + FAIL=0 |
| REG.4 | DMG：`bash scripts/build_dmg.sh` 产出 `dist/SysBox-1.0.0.dmg`，`hdiutil verify` VALID、`codesign --verify --deep --strict` 通过、`CFBundleShortVersionString == 1.0.0`；挂载后冒烟启动 1 次成功 | 4/4 |
| REG.5 | **NR-03 六入口复验**：最终构建上 6 个入口可达（L1×2、L2、L3×2、L4）；批次计数 L1×2 / L3×2 / L4 各 = 1、L2 = 1（走 NR-02）；入口 5 的失败补偿第 2 批在证据中标注为**回滚批次**（F6，不计违例） | 6/6 可达 + 计数精确 |
| REG.6 | O-1 按 §3.1 C1 落地并留证：单按钮文案「查询两栏出口」、两栏独立结果与失败分支；**不出现**「合并为一行结论」 | 精确 |
| REG.7 | **真机未取证口径**：真机写操作（NR-02 / L3 / L4）若未执行，证据标「未取证」、门禁记 `PASS-with-exception`、release notes 明写；不得计入 PASS 数 | 精确（见 §3.4） |
| REG.8 | Batch1/2 不退化：Batch1 的 41 条 QA 面与 Batch2 的 61 PASS 面在本批**不得出现新 FAIL**；全量 `swift test` **≥ 383** 且 0 failures；`gates-final.sh` G1/G2/G3/G4/G5 一次跑通 | 0 新 FAIL；≥383 |

**证据**：`docs/qa-v100/final/logs/<stamp>/`（`release-build.log`、`build.log`、`test.log`、`targeted.log`、`static-batch1/2/3.log`、`dmg-build.log`、`dmg-verify.log`、`codesign.log`、`gate-summary.txt`）；隔离快照的两份清洁构建日志（单独目录，标注 `/tmp` 路径与 commit）；`dist/SysBox-1.0.0.dmg` 的 `hdiutil`/codesign 输出；6 入口截图与批次清单；release notes 草稿。

**非目标**：不在本批做历史重写（D-1 仍归 captain）；不改 CI；不新增发布脚本；不补 Batch1/2 的 P3 文案（F5/F4/F6 之外的旧项）。

---

## 5. 发版裁决（v1.0.0 放行条件）

| 条件 | 判据 |
|---|---|
| 必须全绿 | `REG.1`–`REG.4`、`REG.6`、`REG.8`；`NR-04.*`（12）、`NR-05.*`（10）、`AU2-05.*`（10）中 **P0 面 = 0 FAIL**（本批无标 P0 条目，但 `REG.2/REG.8` 视同 P0：清洁构建或全量回归不通过即不放行） |
| 允许例外（需签字） | `REG.7` 真机写操作未取证（§9.4 D-4）；Batch1 结转 `AU2-03.7`（DNS 取消截图，若仍未补则由 D-3 覆盖） |
| 不允许例外 | `REG.2` 清洁构建 warning、`REG.3` 静态契约缺项或阈值未收紧、`REG.8` 全量回归退化、`NR-05.8` 三条 PARTIAL 未关闭 |
| 不发版 | 任一「不允许例外」失败 → `v1.0.0` 不发；可按项回退修复后复跑，**不整包打回** |

---

## 6. 证据规范

### 6.1 环境

- 功能/AX/截图：本机（Apple Silicon / macOS 14+），严格后台（`open -g`、AX 读写、`screencapture -l`）；不激活窗口、不用鼠标键盘。
- 计时类：单测注入时钟；真机只作辅助。
- 清洁构建：**隔离快照**（`git archive <final-commit> | tar -x -C /tmp/…`），日志单独存放并标注路径。

### 6.2 证据目录（冻结）

```
docs/qa-v100/final/
  shots/   nr-04-diag-health-card-1440x900-light.png
           nr-04-diag-health-result-960x700-light.png
           nr-04-repair-target-highlight-1440x900-light.png
           nr-04-quick-entry-1440x900-light.png
           nr-04-publicip-dual-960x700-light.png
           au2-05-tools-quick|disk|battery|sensors-960x700-light.png
           au2-05-tools-quick|disk|battery|sensors-1440x900-light.png
  data/    nr-04-ax-assertions.txt        # 分段/推荐按钮/深链/highlight
           nr-05-map.txt                 # 判据 → 测试方法
           au2-05-map.txt                # 5 类行为 → 测试方法
           reg-6entries.txt              # 6 入口 × 批次计数（含 F6 回滚批次标注）
           gate-summary-final.txt
  logs/    （不入库）gates-final 全量日志 + 隔离快照清洁构建日志
```

- 截图配同名 `.txt` 铭牌（版本 1.0.0 / 构建号 / **最终 commit** / 窗宽 / 外观 / 是否注入）。
- 清洁构建日志必须写明快照路径与 commit，禁止用工作区增量日志替代。

### 6.3 工具

| 用途 | 工具 | 变更 |
|---|---|---|
| 全量门禁 | `docs/qa-v100/scripts/gates-final.sh` | 沿用；`BASELINE_TESTS=350`、`NEW_TEST_MIN=30`、`EXPECT_VERSION=1.0.0`；**工作区运行不带 `--clean`** |
| 清洁构建 | 同上 + 隔离快照 | 新增：快照目录单独一套 `--clean` 运行 |
| 静态契约 | `static-checks-batch1/2/3.sh` | **batch3 在现有 20+ 条上补齐 `REG.3` 的 5 项并收紧行数阈值** |
| 定向 | `swift test --filter 'NetworkDiagnosticsAndRepairTests\|WiFiServiceBehaviorTests\|NetworkHealthMatrixTests\|NetworkRepairTests\|PublicIPChannelsStoreTests'` | 沿用 |

### 6.4 测试门禁（≥ 383 总数；相对 Batch2 的 350 基线新增 ≥ 33）

基线 350（Batch2 收口）；当前 `eac5f20` 已 380（NR-05 17 + AU2-05 13）。本批额外要求：

| 必达 | 条数 |
|---|---|
| NR-05 套件 | ≥ 17（现有）且覆盖 §4.2 四块 |
| WiFi 行为 | ≥ 13（现有）且覆盖 5 类 |
| 结转补测（ND-02.8 / ND-03.6 / ND-04.6） | ≥ 3（新增，不得并入既有断言「顺带覆盖」） |
| **总数** | `swift test` ≥ **383**（≥380 基线 + 3 条结转），0 failures |

> 门禁脚本 `NEW_TEST_MIN=30` 只是下限；`NR-05.8` 的 3 条结转必须有独立可定位的方法名（`data/nr-05-map.txt` 列出）。

---

## 7. 门禁与失败处理

| 门禁 | 内容 | 通过条件 |
|---|---|---|
| **G1 构建** | release / build-tests / app / DMG | 四份日志 `warning:` 各 **0**、`error:` 0；codesign + `hdiutil verify` 通过 |
| **G2 全量测试** | `swift test` | ≥ 383、0 failures（≥350 基线不减 + 结转 3 条） |
| **G3 定向** | NR-05 / AU2-05 / Batch2 矩阵 / 修复 / 公网双栏 | 0 failures |
| **G4 静态契约** | batch1 + batch2 + **batch3（现有 20+ 条 + `REG.3` 5 项）** | 三者 FAIL = 0；batch3 缺项/阈值未收紧 = 失败 |
| **G5 清洁构建（F3）** | 隔离快照 `rm -rf .build` 后两构建 | 0/0 warning |
| **G6 独立复核** | QA 复验 + UI 复核（可见面） | 两者 verdict 均 pass；实施方不得自评 |
| **G7 发版件** | `dist/SysBox-1.0.0.dmg` + 版本号 + 冒烟 | `REG.1/.4` 全过 |

**失败处理**：

- 按项回退，不整包打回。
- **`REG.2`（清洁构建）或 `REG.8`（全量回归）失败 → v1.0.0 不发版**（视同 P0）。
- **`REG.3` 缺项 → G4 判失败**：不接受「脚本已有 20 条就算过」——F3/F5/O-1/六入口/结转映射缺一即不通过。
- 不得为过判据放宽安全面（白名单、诊断只读、无任意命令）；出现即整批退回。
- 新增用例导致既有断言失败 → 视为未完成；若既有断言的是旧行为，须 captain 批准并在 §9.3 记录。

---

## 8. 门禁与本文的关系（给 QA 的一句话）

`gates-final.sh` 已有 G1–G5 骨架，本文补上**判定口径**：G1 的 0 warning 必须来自隔离快照（§3.2）、G2 的下限是 383（§6.4）、G4 的 batch3 需按 `REG.3` 补齐 5 项并把行数阈值收紧到本文口径（现有脚本的 ≤400 与缺项会让 G4 偏绿）、G5 的真机未取证按 §3.4 记 `PASS-with-exception`。**脚本绿灯 ≠ 判据通过**，逐条证据见 §4。

---

## 9. 裁决记录与待决事项

**待决：2 项（D-1 结转、D-4 新增）。**

### 9.1 与 PRD / ACC2 的差异清单（实施方按本文件执行）

| 编号 | 来源 | 差异 | 本文裁决 |
|---|---|---|---|
| X1 | PRD NR-04「分段：体检 / 网络修复 / Ping / DNS 查询」 | 落地为「顶部体检主卡 + 4 段：连通性 / Ping / DNS / 网络修复」 | 裁决 C7：**不做第 5 段**；主卡承担体检入口；判据按此验收 |
| X2 | PRD NR-04「快捷工具分组中增加跳转入口」 | 落地为快捷工具页内独立 `jumpCard` | 接受卡片形态；硬要求是**不重复维护修复 UI**（`NR-04.8`） |
| X3 | PRD AU2-05「各文件 ~350 行」 | `ToolsView` 只需 71 行（壳），其余 239–284 | 判据分档：`ToolsView ≤120`、其余 `≤350`；不以总行数为唯一门禁（§3.6 C6） |
| X4 | ACC2 `ND-03.4`「两栏各自独立按钮」 | 落地为单按钮并发两栏（Batch2 QA O-1） | 裁决 C1：接受单按钮，判据改写为「一次查询两栏独立结果」；不补按钮 |
| X5 | ACC2 §7.3 三条 PARTIAL | 行为已实现、证据缺口（ND-02.8/03.6/04.6） | 本批**必须关闭**（`NR-05.8`），不带进 v1.0.0 |
| X6 | Batch2 QA F3 | 清洁构建 16 warning，位于测试文件并发捕获 | 隔离快照复核 0 warning（`REG.2`）；工作区删 `.build` 禁止（C2） |
| X7 | Batch2 QA F6 | 入口 5 失败补偿追加第 2 个批次 | 记为**回滚批次**，不计 NR-03.5 违例；`REG.5` 要求证据标注 |
| X8 | 门禁脚本 | `static-checks-batch3.sh` 已有 20+ 条断言，但缺 F3/F5/O-1/六入口/结转映射，且 AU2-05 阈值 ≤400 宽于本文 | `REG.3`：补 5 项 + 收紧阈值（或附证据）；`FAIL=0` 才算 G4 通过 |
| X9 | 版本 | `Info.plist` 仍 0.9.1 / Build 8，`dist/` 无 1.0.0 | `REG.1/.4`：升 1.0.0 / Build ≥9 + `SysBox-1.0.0.dmg` |

### 9.2 实施中若发现新的 P0/P1 缺陷

**不夹带**：记入 §9.3，由 captain 决定是否在 v1.0.0 前修。判据一经追加即适用同一门禁。**本批不接受新功能**（X1），只接受缺陷修复与证据补强。

### 9.3 追加裁决（append-only）

| 日期 | 编号 | 内容 | 决定人 |
|---|---|---|---|
| — | — | 暂无 | — |

### 9.4 待决事项

| 编号 | 内容 | 影响 | 需谁决定 |
|---|---|---|---|
| D-1（结转） | Git 历史重写（`.git` 168→170 MB，摘除历史 `.dmg`/截图） | v1.0.0 **不因此阻塞**；重写会变更所有 commit hash、破坏克隆 | captain |
| D-4（新增） | 是否接受「真机写操作未取证」作为 v1.0.0 发版例外（§3.4 / `REG.7`） | 决定 v1.0.0 能否在无真机授权写操作的情况下发布；需签字并在 release notes 明写 | captain |

---

## 10. 变更记录

| 版本 | 日期 | 变更 |
|---|---|---|
| v1.0 | 2026-12-21 | 初稿：范围冻结（NR-04 12 + NR-05 10 + AU2-05 10 + 全量回归 8 = **40 条**）、12 条基线核对（含 eac5f20 已 380 例、F3 未提交、static-batch3 已 20+ 条但缺 5 项且阈值偏宽、版本仍 0.9.1）、7 条裁决（C1 O-1 单按钮 / C2 快照清洁构建 / C3 F5 下沉 / C4 未取证三层口径 / C5 NR-05 收口 / C6 AU2-05 双向门禁 / C7 不做第 5 段）、逐项判据、发版放行条件、证据规范与 383 测试门槛、G1–G7、9 条差异裁决（X1–X9）、待决 D-1/D-4 |

> 本轮按团队约定**只写文档、不 `git commit`**。

---

## 11. PM 签署

| 项 | 内容 |
|---|---|
| 签署人 | 产品经理（product-manager / Workbuddy Alice） |
| 日期 | 2026-12-21 |
| 签署标的 | **范围与判据**（§1、§3、§4、§5、§7），不签署任何「已通过」结论 |
| 冻结结论 | v1.0.0 Batch 3 = **NR-04 + NR-05 + AU2-05 + 全量回归（40 条判据）**；Batch2 三条 PARTIAL 与本批三条 PARTIAL 必须关闭；清洁构建与全量回归视同 P0；O-1 按单按钮接受；真机写操作按「未取证」处理并需 captain 签字（D-4） |
| 不签署事项 | 「Batch 3 完成」「v1.0.0 可发布」——需 QA 复验 + UI 复核 + G1–G7 全绿后由 captain 决定 |
| 效力 | 与 PRD/ACC2 冲突时以本文 §9.1 为准；证据与门禁口径继承 B1-ACC §6 与 ACC2 §7 |
| 转交 | 判据实现 → 后端/前端；G1–G4 与清洁构建 → QA；可见面（主卡/推荐修复/4 tab）→ UI；**最易假绿的两处**：`static-checks-batch3.sh` 阈值偏宽且缺 5 项（`REG.3`）、清洁构建用增量日志冒充（`REG.2`）——发现即判失败，不接受解释 |
