# Batch 3 QA 用例预置（待 PM 验收矩阵冻结后补齐）

- 状态：**骨架**。`docs/2026-12-21-sysbox-v100-batch3-acceptance.md` 尚未落地；本文件先按 Batch2 验收 §6 的边界与 Batch2 结转项预置检查面，判据编号待 PM 文档替换。
- 基线：`09f9bd6`（350 例，G1–G5 全绿；Batch2 判 PASS，3 项 PARTIAL 结转）。
- 纪律：严格后台取证（`open -g` / `open -n -g`、AX 读写、`screencapture -l`），不激活、不用鼠标键盘；不执行真实修复写操作。

## 1. 范围（来自 Batch2-ACC §6 与 PRD Batch3）

| 项 | 交付物 | QA 关注点 |
|---|---|---|
| NR-04 网络 UI 整合 | 体检主卡 + 推荐修复联动、快捷工具「网络诊断与修复…」入口、960/1440 响应式、分段视觉重构 | 推荐按钮直达对应 L1–L4 卡并高亮；960/1440 无截断/溢出；入口可达；不改已有 3 段行为 |
| NR-05 诊断/修复测试套件 | 独立 `NetworkDiagnosticsAndRepairTests`（或等价） | **复用**本批 NR-01/ND-01/NR-02/03 断言，不得重写第二套口径；覆盖矩阵与批次 |
| AU2-05 | `WiFiServiceTests`（无接口/电源关/定位受限隐藏 SSID/扫描排序/加入失败错误码）+ `ToolsView` 拆 4 文件（各 ~350 行） | 行为单测齐全；拆分后 4 tab 零回归（AX/截图对比） |
| 结转 | ND-02.8、ND-03.6、ND-04.6（Batch2 PARTIAL）；F3（测试目标清洁构建 16 warning）；O-1（双栏单按钮） | 逐项销账或由 PM §9.3 裁决 |

## 2. 门禁

1. `gates-batch2.sh` 复制为 `gates-batch3.sh`：`BASELINE_TESTS=350`、新增用例门槛按 PM 矩阵；G1 release/app/DMG 0 warning（**清洁构建**复核）、G2 全量、G5 静态。
2. 清洁构建复核（F3）：`rm -rf .build && swift build --build-tests` 的 warning 必须为 0。
3. 回归：Batch1 41 条 + Batch2 64 条不回归（重点 ND-01 矩阵、NR-02 单批次、NR-01 白名单）。

## 3. 后台 UI 取证清单（预排）

- 1440×900 与 960×700：诊断页（体检主卡 + 推荐修复按钮）、网络修复（6 卡）、快捷工具入口。
- AX 断言：推荐修复按钮 → 目标卡片高亮/滚动可见；分段 4 段可达；960 下无横向溢出。
- ToolsView 拆分后 4 tab 逐一 AX/截图对比（对照 Batch2 时点截图）。

## 4. 已知风险

- Batch3 开工时工作区被并行编辑（Batch2 门禁曾因此 `cannot find WiFiHardwareProviding` 编译失败）→ QA 门禁应在**提交后的隔离快照**（`git archive` → /tmp）或确认无并发编辑时运行。
- `WiFiService` 注入接缝刚引入（t16/t17），需确认 Demo/真实两态与定位授权分支。
- `ToolsView` 拆分以行数为门禁，但视觉零回归必须靠截图/AX 对比，不能只看行数。

## 5. 待补

- PM 的 Batch3 验收矩阵（判据编号/容差/证据规范/测试门槛）。
- 届时把本文件替换为正式用例表，并复用 `gates-batch2.sh`、`static-checks-batch2.sh`、`nd01-probe.sh` 的写法。
