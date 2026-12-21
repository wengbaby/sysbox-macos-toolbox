# SysBox v1.0.0 全量 QA 与发版报告（Batch1 + Batch2 + Batch3）

- 任务：`t18 [v1.0 全量 QA]`（team `sysbox-v100`，attempt `be2b2dbd`）
- 判据来源：
  - Batch1：`docs/2026-12-21-sysbox-v100-acceptance.md`（50 条；QA 面 41 条）
  - Batch2：`docs/2026-12-21-sysbox-v100-batch2-acceptance.md`（64 条）
  - Batch3：`docs/2026-12-21-sysbox-v100-batch3-acceptance.md`（40 条：NR-04 12 / NR-05 10 / AU2-05 10 / REG 8）
- 被测构建：HEAD **`ba7b58d`**（`chore(release): bump 1.0.0 build 9`；代码提交 `78c0bd5`），**v1.0.0 / Build 9**；Batch3 基线 `eac5f20`
- 机器：MacBook Pro（Apple Silicon / macOS 26.5.2）；门禁时 `loadavg ≈ 12.6 / 13.6 / 14.0`
- 纪律：**严格后台**——`open -g` / `open -n -g`、AX 读 + AX 写（窗口尺寸/滚动条）、`screencapture -l`；**未激活窗口、未使用鼠标/键盘、未执行任何真实修复写操作**
- **结论：有条件通过（37 PASS / 2 PARTIAL / 1 例外）。** REG.1–.4、REG.6、REG.8 全绿；NR-05 10/10；AU2-05 10/10；NR-04 10/12（两条异常态 UI 取证缺口）；REG.7 真机写操作按 C4 标「未取证」，需 captain D-4 签字 + release notes 明写。Batch1/2 无新增 FAIL；Batch2 结转 3 条 PARTIAL 已由本批测试关闭。

---

## 1. 门禁（G1–G7）

日志：`docs/qa-v100/final/logs/20261221-092015/`（`logs/` 不入库）。清洁构建在隔离快照 `/tmp/sysbox-final-ba7b58d` 执行（C2）。

| 门禁 | 结果 | 证据 |
|---|---|---|
| **G1 构建** | **PASS**：release / build-tests / app / DMG 四份日志 `warning:` **0/0/0/0**、`error:` 0；app v1.0.0；codesign 通过 | `logs/.../{release-build,build,app-build,codesign}.log` |
| **G2 测试** | **PASS**：**389/389，0 failures**（≥383 门槛）；新增 39 | `logs/.../test.log` |
| **G3 定向** | **PASS**：**75/75**（NR-05 套件 7 类 26 例 + AU2-05 13 例 + Batch2 矩阵/修复/双栏 36 例）。*QA 修正*：原 `gates-final.sh` G3 过滤用文件名 `NetworkDiagnosticsAndRepairTests`（XCTest 类名不含该串，命中 0 例），后改为具体类名；二次复跑又补入 `PublicIPTimeoutBudgetTests`（ND-03.6），终版 75/75 | `logs/.../targeted.log` |
| **G4 静态** | **PASS**：Batch1 回归 **37/37**（FINAL_MODE，跳过 5 条已合法失效的 Batch1 范围红线）、Batch2 **70/70**、Batch3 **46/46** | `logs/.../static-batch{1,2,3}.log` |
| **G5 探针** | **PASS**：NR-01 正反 **45/45**；AU2-01 真机 `::1` **16/16**；AU2-02 计时 `failures=0`（5/5 次 0.50 s、10 并发 0.51 s、无残留） | `final/data/au2-02-timeout.tsv`、`/tmp/final-nr01.log` |
| **G6 独立复核** | QA 侧 **pass**；可见面证据见 §5；UI 复核（ui-designer/captain）另行签收 | `final/shots/` |
| **G7 发版件** | **PASS**：`dist/SysBox-1.0.0.dmg` 5.7 MB **VALID**；挂载后 `SysBox.app` v1.0.0(9) codesign OK、后台启动成功（窗口 1440×900）后退出并 detach | `final/data/reg-release.txt` |
| **REG.2 清洁构建**（C2，隔离快照 `ba7b58d`，`rm -rf .build`） | **PASS**：`swift build -c release` **0 warning / 0 error**；`swift build --build-tests` **0 warning / 0 error**（F3 的 16 条已归零） | `/tmp/final-clean-{release,tests}.log` |

> 本轮对 QA 工具的两处修正（非产品缺陷）：① `gates-final.sh` G3 过滤名失效 → 已修并按类名复跑（72/72）；② `nr01-probe.sh` 对 `dscacheutil` 仍断言旧路径 `/usr/sbin/…`（t6 已修为 `/usr/bin/…`）→ 已改为路径无关断言，45/45。

---

## 2. Batch 3 判据矩阵（40 条）

状态：**PASS** = 最终提交上复现；**PARTIAL** = 行为已实现但 ACC 要求的某类证据缺失；**例外** = 按 C4 允许未取证、需签字。

### 2.1 NR-04 网络 UI 整合（12）— 10 PASS / 2 PARTIAL

| 判据 | 状态 | 证据 |
|---|---|---|
| NR-04.1 首屏体检主卡 + 6 层结果 | PASS | 未体检：「尚未体检」+ `health-run`；结果：`health-layer-1…6`+`health-details-1…6` + 总耗时/根因；真机（旧 id 时点）L1–L6 全显、耗时 **364 ms**；截图 `nr-04-diag-health-card-1440x900`、`nr-04-diag-health-result-1440x900/960x700`（id 契约已更新，见 Addendum A5） |
| NR-04.2 不自动发起（零请求） | PASS | 进入页面 AX 仍「尚未体检」；`testInitIssuesNoRequestsOrCommands`；进入时 pgrep `ping\|dig\|netstat\|dscacheutil` = 0 |
| **NR-04.3 推荐修复两态** | **PARTIAL** | healthy 态：根因「网络正常」，AX **无**「推荐修复」按钮（正确）。abnormal 态：本机无真实故障且禁止写系统制造故障 → 异常态按钮/文案**未取证**；映射逻辑由 5 场景单测覆盖（`recommendedRepair` 逐格断言）。需按下述 E1 处理 |
| **NR-04.4 点推荐 → 修复段 + 目标卡可达** | **PARTIAL** | 推荐按钮本身因无异常态未出现；以同一代码路径的快捷深链取证：`quick-open-network-repair` → 网络页 + 诊断段 + `repair-card-*` 可达。`focusAction` 高亮未被 AX 暴露，截图 `nr-04-repair-target-highlight` 可目视 |
| NR-04.5 4 段、无第 5 段 | PASS | AX：连通性 / Ping / DNS 查询 / 网络修复，4/4；无「体检」段 |
| NR-04.6 六入口卡 | PASS | AX：`repair-card-{clearDeadProxy,flushDNSCache,tunnelExit,renewDHCP,restartNetworkService,restartNetworkStack}` 6/6；截图 `nr-04-repair-six-entries-1440x900/960x700` |
| NR-04.7 快捷入口 | PASS | `AXButton desc=«打开网络修复» id=«quick-open-network-repair»`；点击后标题「网络」、`repair-card-*` 出现；截图 `nr-04-quick-entry-1440x900` |
| NR-04.8 Tools 无第二套修复 UI | PASS | 静态：Tools 目录 `networksetup\|ipconfig\|killall\|route -n\|NetworkRepairService` = 0 |
| NR-04.9 O-1 单按钮两栏 | PASS | AX 唯一 `publicip-query-channels` 按钮；两栏独立：当前通道 `api.ipify.org` vs 直连 `icanhazip.com`（降级），banner「两栏出口不同（地址族不同）」；截图 `nr-04-publicip-dual-*` |
| NR-04.10 960×700 无横向溢出 | PASS | AX 最大右缘 981（窗口 20–980，+1 px 滚动槽）；无水平滚动；截图 960 组 |
| NR-04.11 1440×900 无重叠/裁切 | PASS | 同页 1440 截图；健康卡/修复卡/双栏完整 |
| NR-04.12 仅 DesignTokens | PASS | 静态：三个网络视图文件 `Color(red:\|#colorLiteral\|Color(hex` = 0；原 3 段对照 Batch2 截图无行为差异 |

### 2.2 NR-05 诊断/修复套件（10）— 10 PASS

| 判据 | 状态 | 证据 |
|---|---|---|
| NR-05.1 单一套件 + 门禁命中 | PASS | `NetworkDiagnosticsAndRepairTests.swift`（7 个 XCTestCase 类，26 例）；`gates-final.sh` G3 按类名命中（75/75） |
| NR-05.2 四块覆盖 | PASS | 白名单矩阵、5 场景+N1/N2、TUN 修复（单批/顺序/取消/快照/回滚）、L1–L4（批次/时钟/审计）逐块断言；映射 `final/data/nr-05-map.txt` |
| NR-05.3 不重写第二套口径 | PASS | 断言复用 `validatePrivileged`/`NetworkHealthEvaluator`/`NetworkRepairService`；同一断言跨文件 ≤2（grep 计数） |
| NR-05.4 5 场景逐格一致 | PASS | 5/5 场景（状态/逐层/推荐）断言；与 ACC2 §4.1 表一致 |
| NR-05.5 单批次 | PASS | `runPrivilegedBatch == 1`、`runPrivileged == 0`；六入口各 1 批（L2 走 NR-02） |
| NR-05.6 取消零变更 | PASS | fake 终态 = 修复前、快照数不变、`cancelled` 审计 1 条 |
| NR-05.7 失败/超时可读 | PASS | L3/L4 各 1 例：审计 `failure` + 下一步建议 |
| NR-05.8 结转三例关闭 | PASS | ND-02.8（`DNSComparisonConcurrencyTests`）、ND-03.6（`PublicIPTimeoutBudgetTests` 类）、ND-04.6（`NetworkDiagnosticsReportBuilderTests`：6 节/脱敏/两次一致） |
| NR-05.9 零真实网络/零提权 | PASS | 套件运行期间 `pgrep -x 'ping\|ping6\|dig\|netstat\|dscacheutil'` 唯一 PID 集为空；osascript 前后均 [936] |
| NR-05.10 全量不减 | PASS | 389 ≥ 383，0 failures |

### 2.3 AU2-05 拆分 + WiFi 单测（10）— 10 PASS

| 判据 | 状态 | 证据 |
|---|---|---|
| AU2-05.1 4 文件行数 | PASS | ToolsView **71**（≤120）/ QuickActionsTab 284 / DiskToolsTab 278 / BatterySensorsTabs 239（各 ≤350）；静态 46/46 |
| AU2-05.2 ToolsView 无业务视图体 | PASS | 静态 grep：文件内无 tab 业务结构体定义 |
| AU2-05.3 4 tab 功能零回归 | PASS | `eac5f20` 为纯拆分（ToolsView −790 行 → 三文件）；快捷工具新增「网络诊断与修复…」入口（NR-04.7 预期）；AX 控件计数与关键文案见 `final/data/au2-05-ui.txt` |
| AU2-05.4 视觉零回归 | PASS | 4 tab × 960/1440 截图（`au2-05-tools-*-{960x700,1440x900}`）；差异仅版本徽章与新增入口，已记录 |
| AU2-05.5 切段与深链 | PASS | `pendingToolsTab` 静态存在；页面切换截图 |
| AU2-05.6 注入协议 internal、WiFi 侧零新增 public | PASS | `protocol WiFiHardwareProviding` 非 public；`git diff 09f9bd6..HEAD -- WiFiService.swift` public 增量 = 0 |
| AU2-05.7 五类行为单测 | PASS | `WiFiServiceBehaviorTests` 13 例：无接口/电源关/定位受限 SSID 隐藏/关联/扫描排序/加入失败；映射 `final/data/au2-05-map.txt` |
| AU2-05.8 测试不碰真实 CoreWLAN | PASS | 测试文件 `CWWiFiClient\|CWInterface\|CWProfile` = 0 |
| AU2-05.9 生产 CWInterface 串行 | PASS | `WiFiService` 硬件读写经串行队列（静态） |
| AU2-05.10 注入接缝可用 fake | PASS | 13 例均以 `WiFiHardwareProviding` fake 注入，零真实网卡 |

### 2.4 全量回归与发版件（8）— 7 PASS / 1 例外

| 判据 | 状态 | 证据 |
|---|---|---|
| REG.1 版本/构建 | PASS | `1.0.0 / Build 9`（Info.plist + build app） |
| REG.2 清洁构建 0/0 | PASS | 隔离快照：release 0 warning、build-tests 0 warning（F3 关闭） |
| REG.3 static-batch3 补齐 + 收紧 | PASS | 46 条断言（含 F3/F5/O-1/六入口/结转映射），ToolsView ≤120、其余 ≤350；FAIL=0 |
| REG.4 DMG | PASS | `dist/SysBox-1.0.0.dmg` VALID；挂载冒烟启动成功；codesign OK |
| REG.5 六入口 + O-1 | PASS | 6 卡/6 动作/各 1 批（`final/data/reg-6entries.txt`）；O-1 按 C1 单按钮接受 |
| REG.6 Batch1/2 不退化 | PASS | Batch1：40 PASS + 1 PARTIAL（AU2-03.7，D-3 未变）；Batch2：**64/64 PASS**（3 条结转 PARTIAL 由 NR-05.8 关闭）；105 条判据面无新增 FAIL |
| **REG.7 真机写操作** | **例外（未取证）** | NR-02 一键修复、L3 续租/服务重启、L4 重启服务未在本机执行（C4）；fake 批次/回滚/审计已覆盖；需 captain D-4 签字 + release notes |
| REG.8 全量测试 | PASS | 389/389，0 failures |

---

## 3. Batch 1 / Batch 2 回归细节

- **Batch 1（41 条）**：40 PASS + 1 PARTIAL（`AU2-03.7` DNS 取消运行中截图，D-3 仍待裁决，非回归）。本轮复跑：NR-01 探针 45/45、AU2-01 真机 `::1` 16/16、AU2-02 计时 failures=0、静态回归 37/37。
- **Batch 2（64 条）**：**64/64 PASS**。此前 3 条 PARTIAL 全部关闭：
  - ND-02.8 → `DNSComparisonConcurrencyTests`（注入延迟、系统解析行不受影响、总耗时 ≤1.5×）；
  - ND-03.6 → 公网 IP 超时预算测试；
  - ND-04.6 → `NetworkDiagnosticsReportBuilder` 下沉 Core + 3 断言（6 节/脱敏/两次一致），App 侧保留调用层（C3 默认路径）。
- **8 页回归**：总览/进程/启动项/代理/Wi-Fi/网络/系统工具/权限与审计 × 1440×900 与 960×700，共 16 组截图+AX（`final/shots/{1440x900,960x700}-*.png/.ax`）；页面标题、分段与关键控件齐全，无横向溢出。

---

## 4. 例外与待签（发布前必须处理）

| ID | 内容 | 处理 |
|---|---|---|
| **E1** | **NR-04.3 / NR-04.4**：异常态「推荐修复」按钮与点击联动未在 UI 取证——本机网络正常且禁止写系统制造故障；healthy 态已证「不出现」，映射逻辑与深链路径由单测/快捷入口覆盖 | 二选一：① captain/PM 接受为证据例外（与 C4 同口径，release notes 注明）；② 在具备可控故障环境补一张异常态截图 + 点击联动 AX |
| **E2** | **REG.7** 真机写操作未取证（NR-02/L3/L4） | 需 captain 在 ACC3 §9.4 **D-4 签字**；release notes 明写「单批次、回滚、审计由 fake 执行器覆盖，真机未执行」 |
| **E3** | **D-3**（Batch1 `AU2-03.7` DNS 取消运行中截图）仍未补 | 不阻塞本批（既有 PARTIAL 维持）；可补一张或 §9.3 裁决关闭 |

---

## 5. 可见面证据（严格后台）

- 方法：`open -n -g` 启动隔离实例 → AX 读写导航/滚动/体检/查询 → `screencapture -l <cgid>`；**无激活、无鼠标、无键盘**。
- 截图：`final/shots/` **33 张 PNG + 同名 `.txt` 铭牌**（1440×900 / 960×700；v1.0.0 Build 9；injected=false）。
- 覆盖：诊断页体检卡（空/结果/960）、网络修复 6 卡（1440/960）、L4 预确认（Batch2 证据延续）、双栏出口（空/结果）、快捷入口与跳转、Tools 4 tab × 2 尺寸、8 页 × 2 尺寸。

---

## 6. 复现命令

```bash
# 全量门禁（工作区增量；G1–G5）
bash docs/qa-v100/scripts/gates-final.sh

# 清洁构建（REG.2；隔离快照，不在共享工作区删 .build）
git archive HEAD | tar -x -C /tmp/sysbox-final-$(date +%H%M%S) && cd $_
rm -rf .build && swift build -c release && swift build --build-tests   # 期望 0 warning

# 静态
FINAL_MODE=1 bash docs/qa-v100/scripts/static-checks-batch1.sh
bash docs/qa-v100/scripts/static-checks-batch2.sh
bash docs/qa-v100/scripts/static-checks-batch3.sh

# 探针
bash docs/qa-v100/scripts/nr01-probe.sh
bash docs/qa-v100/scripts/ping6-probe.sh
bash docs/qa-v100/scripts/process-probe.sh /tmp/au2-02.tsv

# 8 页后台取证
bash docs/qa-v100/scripts/ui-capture-final.sh <pid> docs/qa-v100/final/shots 1440x900
bash docs/qa-v100/scripts/ui-capture-final.sh <pid> docs/qa-v100/final/shots 960x700
```

---

## 7. 证据索引

| 类型 | 路径 |
|---|---|
| 门禁日志（不入库） | `docs/qa-v100/final/logs/20261221-092015/`（gate-summary / release-build / build / test / targeted / static-batch1..3 / grep-final） |
| 数据 | `final/data/{gate-summary-final,nr-04-ax-assertions,nr-05-map,au2-05-map,au2-05-ui,reg-6entries,reg-release,au2-02-timeout}.txt/.tsv` |
| 截图 | `final/shots/`（33 PNG + 33 铭牌 + AX dump） |
| 清洁构建/发版件 | `/tmp/final-clean-{release,tests}.log`；`dist/SysBox-1.0.0.dmg` |
| Batch1/2 报告 | `docs/qa-v100-batch1.md`、`docs/qa-v100-batch2.md`（含 Addendum） |

---

## 8. 最终判定

| 项 | 结论 |
|---|---|
| NR-04 网络 UI 整合 | 10 PASS + 2 PARTIAL（E1 异常态 UI 取证） |
| NR-05 测试套件 | **10/10 PASS**（结转三例关闭） |
| AU2-05 拆分 + WiFi 单测 | **10/10 PASS** |
| 全量回归 | REG.1–.4/.6/.8 **PASS**；REG.7 **例外待签（E2）** |
| 门禁 | G1–G5、G7 PASS；G6 QA 侧 pass（UI 复核待签） |
| Batch1/2 | 无新增 FAIL；Batch2 64/64，Batch1 40 PASS + 1 PARTIAL（D-3） |

**v1.0.0 判定：有条件通过。** 代码、测试（389/389）、清洁构建（0/0 warning）、DMG（VALID + 冒烟）全部达标；发版前需完成两件事：**① captain 对 E2（真机写操作未取证，D-4）签字**；**② E1（NR-04.3/.4 异常态 UI 取证）接受为例外或补证**，并同步 UI 复核结论（G6）。

---

## Addendum（t26 · G6 P1 增量复验，HEAD `1bab10f`）

> 按 captain 指示「只后台、不启动 UI」：本轮不拉起应用，运行态 AX/截图未取证；以代码 + 单测 + 静态契约验收。t18 正文保留为 `ba7b58d` 时点结论。

### A1 四项结果

| 项 | 结论 | 证据 |
|---|---|---|
| **P1-1 推荐修复映射**（NR-04.3） | **关闭**（代码/单测） | 单一映射 `action(for:)`；按钮由 `report.recommendedRepair` 派生（最多 2 个）；`restoreDHCPDNS→nil` 仅页脚提示；healthy / `httpsBlocked`（建议为空）→ 无按钮，错配「刷新 DNS 缓存」消除；页脚与按钮同源。异常态运行截图仍未取证（不造故障/不启动 UI） |
| **P1-2 摘要/报告截断提示** | **关闭** | 卡：默认 3 条 +「还有 N 条细节…」可展开；报告：全量 details（不再 prefix）；新增用例 `testReportKeepsEveryLayerDetail`；`data/g6-p1-reverify.txt` |
| **P1-3 深链滚动可见** | **关闭（代码）**，运行态未取证 | `SBPageScroll(scrollTarget:)` + `ScrollViewReader.scrollTo`（60 ms 等一帧）；Tab 两路径均设 `repair-section` 锚点；静态 `G6-P1-3` PASS |
| **P2-2 结果卡保留** | **关闭（代码）**，运行态未取证 | `repairOutcome` 提升页级 `@State` 并以 Binding 传入修复段，切分段不销毁；真实修复结果卡需写操作，未取证 |

### A2 门禁（1bab10f）

- G1 PASS：四构建 0 warning、DMG 5.7 MB **VALID**、app v1.0.0
- G2 PASS：**390/390**（新增 40）
- G3 PASS：**76/76**
- G4 PASS：batch1 37/37（FINAL_MODE）、batch2 70/70、batch3 **50/50**（新增 G6 四项静态断言）
- REG.2 清洁快照 `1bab10f`：release **0 warning**、build-tests **0 warning**
- 日志：`docs/qa-v100/final/logs/20261221-095404/`

### A3 结论更新

- G6 的 3 项 P1（映射 / 截断 / 深链滚动）与 P2-2（结果卡保留）**代码与测试面已关闭**。
- 仍待 captain/UI 的处理项收窄为：
  - **E1**：NR-04.3 异常态按钮、NR-04.4 点击联动、P1-3/P2-2 的**运行态 UI 截图**——本轮按「不启动 UI」未取；可接受为例外或在允许时补一次后台 AX 截图。
  - **E2**：REG.7 真机写操作未取证（D-4 签字）。
- **v1.0.0 判定维持：有条件通过。** 代码/测试/清洁构建/DMG 均达标；发版前仅剩上述两项签字/补证，无代码遗留问题。

---

## Addendum（t27 · G6 AX id 同步与 P2-8 裁决，HEAD `b24a8e2`）

### A5.1 体检卡 AX id 迁移（静态同步；运行态未重新取证）

UI 移除根节点 `health-card`（避免子元素同名），改为叶子 id：

| 用途 | 旧 | 新 |
|---|---|---|
| 开始/重新体检 | `health-card`（根） | `health-run` |
| 体检中取消 | — | `health-cancel` |
| 推荐修复（第 1/2 个） | — | `health-recommend` / `health-recommend-2` |
| 单层容器 | — | `health-layer-1…6` |
| 单层明细展开/收起 | — | `health-details-1…6` |

- `docs/qa-v100/final/data/nr-04-ax-assertions.txt` 已按新 id 改写，并注明**截图与 AX dump 为旧时点（ba7b58d 之前）**。
- `static-checks-batch3.sh` 新增 4 条 id 契约断言（根 id 已移除 / run-cancel-recommend / layer-details / 断言文档无旧 id），现 **54/54 PASS**。
- **运行态未重新取证**：本轮按 captain 指示不启动 UI、不前台，未重拍 AX 截图；既有截图仅证明布局与内容，id 契约以静态断言为准。
- 旧 id 的其余出现处均为历史证据（`batch2/data/ui-evidence.txt`、`final/shots/*.ax` 旧 dump），保留原样不代表当前契约。

### A5.2 P2-8 裁决（captain）

- 设计复核 P2-8 建议 `restoreDHCPDNS → .tunnelExit` 或新增 L1 独立动作。
- **裁决：不映射到 `tunnelExit`，保持页脚「另有建议（无单独动作，需在修复段按层级选择）」提示。**
- 理由：Fake-IP DNS 残留本质是 DNS 配置/缓存问题；映射到 L2 一键修复会连带清理 TUN 路由与代理配置，属**过度修复**，可能把仅 DNS 异常扩大为代理/路由变更。保持页脚提示，由用户按层级自行选择 L2（其批次本身含「恢复 DHCP DNS + 刷缓存」）。
- 影响：NR-04.3 判据面不违反（推荐按钮与 `recommendedRepair` 一致；无独立动作的建议已在页脚明示）。P2-8 记为 **已裁决（不修）**，如后续新增 L1「恢复 DHCP 自动 DNS」独立动作，再议映射。
