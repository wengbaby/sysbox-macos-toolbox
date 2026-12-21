# Batch 2 QA 执行清单（ND-01~04 / NR-02~03）

- 判据：`docs/2026-12-21-sysbox-v100-batch2-acceptance.md`（64 条：14/8/8/8/14/12）
- 基线：`867e66d`（289 例）；门禁 `gates-batch2.sh`（BASELINE_TESTS=289，新增 ≥34）
- 证据根：`docs/qa-v100/batch2/{shots,data,logs}`
- 纪律：**严格后台取证**——只用 `open -g`、`screencapture -l`、AX 读写（不激活、不点击、不全局键盘）

## 检查手段对照

| 判据组 | 主要手段 | 备注 |
|---|---|---|
| ND-01.1~.13 | `swift test --filter 'NetworkHealthMatrixTests|NetworkDiagnosticsServiceTests|DNSQueryServerTests|PublicIPMultiSourceTests|NetworkHealthStoreWiringTests'` + 读用例断言 + `data/nd-01-matrix.txt` 逐格对照 | 矩阵为 mock，零真实网络 |
| ND-01.14 | 用例内墙钟/取消断言 + 真机一次计时（若取证） | 串行层需说明 |
| ND-02.1~.8 | `V100DiagnosticsTests`（server 正反例）+ 静态 `@server` 形状 + UI 两态截图 | dscacheutil 只读 |
| ND-03.1~.8 | `PublicIPService` 用例 + 静态双会话/多源 + UI 截图 | 零自动请求 |
| ND-04.1~.8 | 报告纯函数单测 + 脱敏样本 `data/nd-04-redaction-sample.md` + UI 预览截图 | 无 NSSavePanel |
| NR-02.1~.14 | `NetworkRepairTests`（fake 执行器）+ 静态单批次/顺序 + UI 预确认截图 + `data/nr-02-batch.txt` | 真机授权一次可标未取证 |
| NR-03.1~.12 | `NetworkRepairTests` 动作层 + 静态文件边界/行数 + UI 卡片/L4 确认截图 + `data/nr-03-actions.txt` | 第 4 段必须存在 |

## 预置门禁（实现就绪后跑）

1. `bash docs/qa-v100/scripts/gates-batch2.sh`（G1 构建/DMG、G2 289+34、G4a 定向、G5 静态）。
2. `bash docs/qa-v100/scripts/static-checks-batch2.sh`（66 条结构契约；当前 58 PASS / 8 FAIL，8 条全部是 t10 未落的 UI：Section 文件、Tab ≤420、第 4 段、L4 四项、命令预览）。
3. 后台 UI：`open -g build/MacToolbox.app` → `/tmp/sbaxv8 <pid> windows|dump`（只读）→ `screencapture -l <cgid>`；窗口改宽用 AX 写 `AXSize`（不激活）。
4. 截图 960×700 与 1440×900 各一组（B7/§7.2）；每张配 `.txt` 铭牌（版本/构建时间/基线 867e66d/injected=false）。

## 已知风险（开工前）

- `NetworkDiagnosticsTab.swift` 当前 **600 行**，NR-03.12 上限 **420**：t10 必须把 ND-02/04/修复 UI 拆出，否则该条直接 FAIL。
- NR-02.3/NR-02.11（单批次）与 ND-01.13（逐格一致）是本批最易失败两条，优先核对。
- `NetworkRepairService` 中 `runPrivilegedBatch` 若有 >2 处调用（一键 + 动作各 1）即说明动作层未共用单批次路径，需人工判。
- 真机 NR-02 / L4 授权各一次属 G5，可用「未取证」但不得伪造；QA 只做后台，不代替用户点授权。
