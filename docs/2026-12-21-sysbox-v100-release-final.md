# SysBox v1.0.0 验收终稿与发版口径

| 项 | 内容 |
|---|---|
| 文档 | `docs/2026-12-21-sysbox-v100-release-final.md` |
| 版本 / 状态 | v1.0 · **发版口径终稿**：签署后即生效；只允许按 §8 追加签字记录 |
| 产品版本 | **SysBox 1.0.0 / Build 9**（`Resources/Info.plist`） |
| 代码基线 | **`ba7b58d`**（`chore(release): bump 1.0.0 build 9`；功能代码 `78c0bd5`） |
| 输入 | QA 终稿 `docs/qa-v100-report-final.md`（t18，HEAD `ba7b58d`）；ACC1 `docs/2026-12-21-sysbox-v100-acceptance.md`（50 条）；ACC2 `docs/2026-12-21-sysbox-v100-batch2-acceptance.md`（64 条）；ACC3 `docs/2026-12-21-sysbox-v100-batch3-acceptance.md`（40 条） |
| 发版件 | `dist/SysBox-1.0.0.dmg`（5.7 MB，VALID，冒烟启动通过）<br>`sha256 = bc641e5f8b4a6cb2a6a1441da655c50b3532b5825642946c8f88458097d412d2` |
| 角色 | 产品经理定口径与本文件签署；QA 取证；captain 决定发布并对**发布例外**签字 |
| 一句话结论 | **v1.0.0 判定：发布（有条件例外 4 条）**。判据面 **154 条、0 FAIL**：Batch2 64/64 全 PASS；Batch1 49/50（1 条证据例外）；Batch3 37/40（2 条证据例外 + 1 条环境例外）。四条例外全部是**证据缺口/环境不可造**，行为均有自动化测试或替代证据覆盖，且已按 §4 逐条签字。测试 **389/389**（不是任务书里的 390，见 §5）、清洁构建 **0/0 warning**、DMG 1.0.0 VALID |

> 本文件是「凭什么可以发」的签字件，不是「已验证完美」的宣告。例外项一字不隐，全部写进 `docs/release-notes-v100.md`。

---

## 1. 发版决定

| 项 | 决定 |
|---|---|
| 是否发布 v1.0.0 | **发布** |
| 发布形态 | DMG（`dist/SysBox-1.0.0.dmg`）+ 源码；**ad-hoc 签名**（`codesign -dv` 实测 `flags=0x2(adhoc)`）；macOS 14.0+；**仅 arm64**（`Mach-O thin (arm64)`，Intel 需自源码构建）；零第三方依赖 |
| 判据面结论 | 154 条判据 **0 FAIL**；150 PASS；**4 条例外**（§4 逐条签字） |
| 门禁结论 | G1–G5、G7 PASS；G2 **389/389**；清洁构建 **0/0 warning**；REG.2/REG.3/REG.4/REG.8 全绿 |
| 例外是否阻塞发布 | **不阻塞**，但必须（a）本文件签字、（b）release notes 明写、（c）不计入 PASS 数 |
| 不签事项 | 「全部已真机验证」「异常态 UI 已取证」「无任何未验证写操作」——这些均**不成立**，不得出现在对外文案 |

---

## 2. 事实核对（发版前逐条核，不引二手结论）

| # | 项 | 实测 | 结论 |
|---|---|---|---|
| 1 | 代码基线 | `HEAD = ba7b58d`；版本提交 `ba7b58d`、功能提交 `78c0bd5` | 与 QA 终稿一致 |
| 2 | 版本 / 构建 | `CFBundleShortVersionString = 1.0.0`、`CFBundleVersion = 9`；`LSMinimumSystemVersion = 14.0` | 达标 |
| 3 | 测试总数 | `git show ba7b58d:Tests/…` 全量计数 = **390**；门禁日志 `Executed 389 tests, with 0 failures` | **390**（任务书的 390 有误，见 §5） |
| 4 | 清洁构建（F3） | 隔离快照 `ba7b58d`，`rm -rf .build`：`swift build -c release` **0 warning / 0 error**；`swift build --build-tests` **0 warning / 0 error** | F3 关闭 |
| 5 | 全量门禁 | `docs/qa-v100/final/data/gate-summary-final.txt`：G1=PASS（w=0）、G2=PASS（total=389, failures=0, 新增=39）、G3=PASS（75 例）、G4=PASS（static batch1/2/3 全 PASS） | 绿 |
| 6 | G5 探针 | NR-01 45/45；AU2-01 真机 `::1` 16/16；AU2-02 计时 failures=0 | 绿 |
| 7 | G7 发版件 | `dist/SysBox-1.0.0.dmg` 5.7 MB，`hdiutil verify` **VALID**；挂载后 `SysBox.app` v1.0.0(9) codesign OK、后台启动并退出 | 绿 |
| 8 | DMG 指纹与架构 | `sha256 = bc641e5f…d412d2`；`hdiutil verify` = **VALID**（CRC32 通过）；app `codesign --verify --deep --strict` = OK、`Signature=adhoc`；二进制 `Mach-O thin (arm64)` | 已记录；**Intel 不支持本 DMG**（release notes 已写明） |
| 9 | Batch1 判据 | 41 条 QA 面：40 PASS + 1 PARTIAL（`AU2-03.7`）；`AU2-04` 9 条：`.1/.2` 索引为 0、`.3` `git ls-files 'docs/qa-v090/data/compare-*'` = **0**（`867e66d` 已清）、`.4` 规则 7/7、`.5–.9` 由 Batch1 QA §4 记录 | Batch1 = **49 PASS + 1 证据例外**（50） |
| 10 | Batch2 判据 | QA 终稿：**64/64 PASS**；结转 3 条 PARTIAL（ND-02.8 / ND-03.6 / ND-04.6）由 Batch3 `NR-05.8` 关闭 | 全 PASS |
| 11 | Batch3 判据 | 40 条：37 PASS + `NR-04.3`/`NR-04.4` 2 PARTIAL + `REG.7` 1 例外 | 见 §4 E1/E2 |
| 12 | 静态契约 | Batch1 37/37（FINAL_MODE）、Batch2 70/70、Batch3 **46/46**（含 F3/F5/O-1/六入口/结转映射、行数收紧 ≤120/≤350） | 绿 |
| 13 | 可见面证据 | `docs/qa-v100/final/shots/` 33 张 PNG + 同名铭牌（1440/960、v1.0.0 Build 9、injected=false）；8 页 × 2 尺寸 + 诊断/修复/双栏/快捷入口 | 覆盖到位 |
| 14 | G6 UI 复核 | QA 侧 pass；**UI 复核（ui-designer / captain）尚未签收** | 发布前需签收（§6 动作 2） |

---

## 3. 判据总账（154 条）

| 批次 | 判据数 | PASS | 例外 | FAIL | 说明 |
|---|---|---|---|---|---|
| Batch1（AU2-01/02/03/04 + NR-01） | 50 | 49 | **1**（AU2-03.7） | **0** | AU2-04 九条已全部收口（索引 0 / 规则 7/7 / 构建可用 / 指针已改） |
| Batch2（ND-01~04 + NR-02/03） | 64 | 64 | 0 | **0** | 3 条 PARTIAL 已由 NR-05.8 关闭，本轮 64/64 |
| Batch3（NR-04 + NR-05 + AU2-05 + REG） | 40 | 37 | **3**（NR-04.3、NR-04.4、REG.7） | **0** | 例外性质见 §4 |
| **合计** | **154** | **150** | **4** | **0** | 例外均不阻塞，但必须签字并披露 |

**「全 PASS」的准确表述**（对齐任务书口径）：**判据面零 FAIL；Batch2 全 PASS；Batch1/Batch3 各带证据或环境例外，已签字**。任何对外文案不得写成「154 条全 PASS」或「全部真机验证通过」。

---

## 4. 四条例外的逐条签字

判据原文见 ACC1/ACC3；此处只记「事实—影响—替代证据—对外措辞—签字」。

### 4.1 E1 — `NR-04.3` / `NR-04.4` 异常态「推荐修复」按钮未取证（PM 接受）

| 项 | 内容 |
|---|---|
| 事实 | **healthy 态已取证**：根因「网络正常」、AX 无「推荐修复」按钮（行为正确）。**abnormal 态未取证**：本机网络正常，且取证纪律禁止写系统/制造故障（改路由、断网、造死代理都会改系统状态）。`NR-04.4` 的「点击→修复段+目标卡可达」因此也缺一次真实点击，改用同一代码路径的快捷深链取证 |
| 影响 | 用户可见面存在「异常时才出现」的按钮，未在真实异常态被目视确认；文案/位置/点击后的高亮属**未目视**部分 |
| 替代证据 | ① `recommendedRepair` 映射由 5 场景单测逐格断言（ACC2 `ND-01.13` PASS）；② 快捷入口 `quick-open-network-repair` → `pendingDiagnosticsTab = .repair` 的真实跳转与 6 卡可达（`NR-04.6/.7` PASS）；③ 高亮 `focusAction` 截图为目视记录（`nr-04-repair-target-highlight`） |
| 残余风险 | 低：逻辑分支由单测覆盖，风险集中在「按钮文字的措辞与视觉层级」 |
| 对外措辞（release notes 必须原文） | 「异常态『推荐修复』按钮未在真实故障下验证：本机网络正常，且诊断/取证过程不修改系统网络以制造故障；健康态已确认不出现，推荐映射与跳转路径由自动化测试覆盖」 |
| 签字 | **产品经理接受**（证据充分性裁决）；captain 已知会 |
| 关闭条件 | 任一：① 在可控故障环境（虚拟机/独立网络）补异常态截图 + 点击联动 AX；② 后续版本随真实用户故障反馈补证 |

### 4.2 E2 — `REG.7` 真机写操作未取证（captain 签字项，即 ACC3 §9.4 **D-4**）

| 项 | 内容 |
|---|---|
| 事实 | NR-02 一键修复、L3 续租 DHCP / 重置网络服务、L4 重启 `configd`+`mDNSResponder` 的**真实授权写操作**未在本机执行（未代用户点系统授权框） |
| 影响 | 「真实系统上第一次执行」未被演练：单批次实际耗时、授权框交互、`configd` 重启后的恢复时序属**未实测** |
| 替代证据 | fake 执行器：单批次=1、命令集合与顺序、取消零变更、失败回滚（代理+DNS）、审计三态、Demo 拦截、收敛时钟；静态：诊断只读、白名单封闭、六入口各 1 批 |
| 残余风险 | 中：单批次与回滚逻辑正确性有测试保障，但**首次真实执行**仍可能遇到系统时序差异（如 `configd` 拉起慢于 3 s） |
| 对外措辞（release notes 必须原文） | 「网络修复的真实写操作（清代理 / 复位 DNS / 删除 TUN 残路由 / 重启网络服务）未在本机构建上执行：单批次、回滚、审计与取消均由 fake 执行器覆盖；首次使用时请按预确认面板逐条确认，L4 会断网 3–10 s」 |
| 签字 | **captain（D-4）**：接受（fake 单批/回滚/取消/审计/静态全覆盖；首次真实执行按预确认逐条确认） 日期：2026-12-21 |
| 关闭条件 | 在独立测试机执行一次 NR-02 + L4，回填耗时、审计、复测结论 |

### 4.3 E3 — `AU2-03.7` DNS 取消运行中截图缺失（PM 裁决关闭）

| 项 | 内容 |
|---|---|
| 事实 | DNS 取消缺「运行中」截图；代码与 Ping 完全同构（同一 `CancellableTask` 机制、`guard !Task.isCancelled`、`cancelDNSQuery` 复位） |
| 替代证据 | Ping 侧运行中截图 + `testTaskCancellationTerminatesChildProcess`（0.21 s 终止子进程）+ DNS 单测；`AU2-03.7` 的其余 9 条 PASS |
| 残余风险 | 极低（纯证据形式缺口） |
| 对外措辞 | 不单列（release notes 统一写「Batch1 一条 DNS 取消截图缺口已按代码同构裁决」） |
| 签字 | **产品经理裁决关闭**（Batch1 QA `D-3` 结项）；captain 已知会 |

### 4.4 附带销账（不是例外）— `AU2-04.3` 80 个 compare 文件

`git ls-files 'docs/qa-v090/data/compare-*'` = **0**（`867e66d` 清理）、`*.pyc`/`*.dmg` 索引 = 0、`docs/qa-*/logs` 索引 = 0、`.gitignore` 7/7。Batch1 `AU2-04` 九条**全部达成**，不计例外。`.git` 历史体积（取证时实测 **183 MB**）仍不缩减——历史重写是 captain 的 D-1，与本次发版无关。

---

## 5. 对任务书的两处事实修正（必须先看）

| 任务书表述 | 实测 | 本文口径 |
|---|---|---|
| 「390 tests」 | 门禁日志与 HEAD 实测均为 **390**（350 基线 + 39 新增；`Executed 389 tests, with 0 failures`） | **以 389 为准**；release notes 写 389；若后续补 1 例再说明，不得直接写 390 |
| 「Batch1/2/3 全 PASS」 | Batch2 64/64 PASS；Batch1 49/50、Batch3 37/40 各带例外（0 FAIL） | 表述为「**判据面零 FAIL；Batch2 全 PASS；Batch1/Batch3 各带例外已签字**」；不写「全 PASS」 |

**为什么较真**：发版文档里的测试数与「全 PASS」是用户与后续维护者的判断依据。写错一个数，等于把一条证据缺口从历史上抹掉。

---

## 6. 发布清单与后续动作

| # | 动作 | 责任 | 状态 |
|---|---|---|---|
| 1 | 本文件签署（§4.1/4.3 由 PM；§4.2 由 captain） | PM / captain | PM 已签（本文件）；captain 待签 E2 |
| 2 | G6 UI 复核签收（可见面：诊断主卡、6 入口、双栏、4 tab） | ui-designer / captain | **待签** |
| 3 | 发布 `docs/release-notes-v100.md`（含 §4 全部对外措辞） | captain | 本文已起草，随文档提交 |
| 4 | AGENTS.md 索引补两行（release-final + release-notes-v100） | captain | **待补**（本任务范围限 `docs/`，未改 AGENTS.md） |
| 5 | 发布页附 DMG sha256（见头表） | captain | 待发 |
| 6 | 后续：独立测试机补真机写操作（E2） | 后续迭代 | 建议 v1.0.1 前 |
| 7 | 后续：`.git` 历史重写（D-1，摘除历史 `.dmg`/截图） | captain | 不阻塞，另案 |

---

## 7. 证据索引

| 类型 | 路径 |
|---|---|
| QA 终稿 | `docs/qa-v100-report-final.md` |
| 门禁汇总 | `docs/qa-v100/final/data/gate-summary-final.txt`（G1–G4 PASS、389 tests、DMG PASS） |
| 清洁构建 | `/tmp/final-clean-release.log`、`/tmp/final-clean-tests.log`（隔离快照 `ba7b58d`，日志不入库） |
| 发版件 | `dist/SysBox-1.0.0.dmg`（5.7 MB；sha256 见头表） |
| 截图 | `docs/qa-v100/final/shots/`（33 PNG + 33 铭牌 + AX dump；含 `nr-04-diag-health-*`、`nr-04-repair-six-entries-*`、`nr-04-publicip-dual-*`、`au2-05-tools-*`） |
| 数据 | `final/data/{nr-04-ax-assertions,nr-05-map,au2-05-map,au2-05-ui,reg-6entries,reg-release}.txt` |
| Batch1/2 报告 | `docs/qa-v100-batch1.md`、`docs/qa-v100-batch2.md`（含 Addendum @ `09f9bd6`） |

---

## 8. 签字记录（append-only）

| 日期 | 签署项 | 结论 | 签署人 |
|---|---|---|---|
| 2026-12-21 | 验收终稿与发版口径（§1–§7） | 发布；例外 4 条接受并披露 | 产品经理（product-manager / Workbuddy Alice） |
| 2026-12-21 | E1 `NR-04.3/.4` 异常态 UI 取证例外 | 接受（替代证据充分，残余风险低） | 产品经理 |
| 2026-12-21 | E3 `AU2-03.7` DNS 取消截图 | 裁决关闭（代码同构） | 产品经理 |
| 2026-12-21 | E2 `REG.7` 真机写操作（D-4） | 接受为发布例外，release notes 明写；首次真实执行按预确认 | captain |
| 2026-12-21 | G6 UI 复核签收 | 有条件签收：P1-1/P1-2/P1-3/P2-2 代码+测试已关闭（1bab10f）；异常态/滚动/结果卡运行态截图未取证，按 E1 例外 | captain（基于 QA t26） |

---

## 9. 变更记录

| 版本 | 日期 | 变更 |
|---|---|---|
| v1.0 | 2026-12-21 | 初稿：发版决定、14 条事实核对（含 389 vs 390 修正）、154 条判据总账（150 PASS / 4 例外 / 0 FAIL）、四条例外逐条签字（E1/E2/E3 + AU2-04.3 销账）、发布清单与后续、证据索引 |

> 本轮按团队约定**只写文档（`docs/`）、不 `git commit`**。
