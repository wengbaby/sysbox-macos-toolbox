# SysBox v0.6 回归检查清单（t6 · QA Edward）

> 状态：**待执行**。2026-12-19 21:05 与领队确认：t1–t4 实现尚未落地（HEAD `0c37991` 仍为 v0.5 代码），
> 本清单与 `harness/` 已就绪，等「实现已就绪」通知后按 §0 顺序执行。
> 判据来源：`docs/2026-12-19-sysbox-ui-redesign-spec.md`、t6 任务描述、用户反馈四项。
> 证据落盘：`docs/qa/v06/{logs,data,shots}`；报告：`docs/qa-v06-report.md`。

---

## 0. 执行顺序（实现就绪后照此走）

```bash
cd /Users/wpc/code/deepseek-harness/mac工具箱

# ① 门禁（干净构建 / 测试 / .app / 签名 / DMG）→ logs/*
bash docs/qa/v06/harness/gate.sh

# ② 编译 QA 工具
swiftc -O -o /tmp/sbaxv6 docs/qa/v06/harness/axv6/main.swift
swiftc -O -swift-version 5 -I .build/release/Modules -o /tmp/sbv6acc \
  docs/qa/v06/harness/accuracy/main.swift .build/release/MacToolboxCore.build/*.o

# ③ 启动真实构建
open build/MacToolbox.app && sleep 3
PID=$(pgrep -x MacToolboxApp | head -1)

# ④ CPU / 内存 10 点对照（前台，窗口 1180×760）
/tmp/sbv6acc 10 | tee docs/qa/v06/data/accuracy-10pt.md

# ⑤ 顶部栏 + 分页 + 启动项 + 抽屉：截图与 AX
bash docs/qa/v06/harness/shots.sh overview-1180 1180 760
bash docs/qa/v06/harness/shots.sh process-1180 1180 760
bash docs/qa/v06/harness/shots.sh launch-1180 1180 760
bash docs/qa/v06/harness/shots.sh launch-960 960 700
/tmp/sbaxv6 "$PID" dump 16 > docs/qa/v06/data/ax-launch-1180.txt
/tmp/sbaxv6 "$PID" count AXRow > docs/qa/v06/data/ax-rowcount.txt
/usr/bin/python3 docs/qa/v06/harness/headerline.py docs/qa/v06/shots/overview-1180x760.png

# ⑥ 传感器 / 启动项夹具
bash docs/qa/v06/harness/sensors.sh
bash docs/qa/v06/harness/launch-qa-item.sh create orphan   # 记下 label，之后 cleanup
```

---

## 1. 门禁（A）

| ID | 检查 | 方法 | 通过判据 | 证据 |
|---|---|---|---|---|
| A1 | 干净构建 | `gate.sh`（`rm -rf .build && swift build --build-tests`） | exit 0 且 `warning:` 计数 **0** | `logs/build-clean.log` |
| A2 | 单元测试 | `swift test` | exit 0，`Executed N tests, 0 failures`（N 记录，≥ v0.5 的 98） | `logs/test.log` |
| A3 | .app 构建 | `scripts/build_app.sh` | exit 0，`build/MacToolbox.app` 存在 | `logs/build-app.log` |
| A4 | 签名 | `codesign --verify --deep --strict -vv` | exit 0，`valid on disk` + `satisfies its Designated Requirement` | `logs/codesign.log` |
| A5 | DMG | `scripts/build_dmg.sh` + `hdiutil verify` | exit 0、DMG 生成、校验通过 | `logs/dmg.log` |
| A6 | 版本一致性 | `PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist` | 若发布 v0.6 应为 `0.6.0`；仍为 `0.5.0` 时记 P2 并问领队 | `logs/gate-summary.txt` |

## 2. CPU / 内存准确性（B）— 连续 10 点

| ID | 检查 | 方法 | 通过判据 | 证据 |
|---|---|---|---|---|
| B1 | 整机 CPU 与 `top` 对照 | `/tmp/sbv6acc 10`（每点 2s，同时取 top `%Cpu usage` 与 host tick 增量） | 10 点 \|Δ\| ≤ 5 个百分点或相对误差 ≤ 20%；无单点漂移到 2 倍以上 | `data/accuracy-10pt.md` |
| B2 | 内存 used 与 `vm_stat` 对照 | 同上（`active+wired+compressor` × pageSize） | 10 点相对误差 ≤ 3% | `data/accuracy-10pt.md` |
| B3 | UI 与核心层一致 | AX dump 总览/菜单栏读数 vs 探针同刻数值 | 文本值一致（±0.1）；标注「系统采样 · 2s · 上次更新 HH:mm:ss」 | `data/ax-overview.txt`、截图 |
| B4 | 进程页 CPU 不受影响 | 进程页排序 + 单进程 CPU 仍有值 | per-process CPU 保留，Top CPU 排序正确 | `data/ax-processes.txt` |
| B5 | 内存总量 | `ProcessInfo.physicalMemory` | 96 GB（本机） | `data/accuracy-10pt.md` |
| B6 | 旧口径对照 | 探针同时打印 per-process 求和口径 | 记录新旧差距（t1 收益量化） | `data/accuracy-10pt.md` |

## 3. 传感器（C）

| ID | 检查 | 方法 | 通过判据 | 证据 |
|---|---|---|---|---|
| C1 | 有值则真实 | UI 读数 vs `sensors.sh` 可读面 | 数值来源可解释；单位符合设置（℃/℉） | `data/sensors.txt`、截图 |
| C2 | 不可用则明确 | UI 文案 + 原因 | 显示「不可用」+ 具体原因，**不显示 0、不伪造** | 截图、`data/sensors.txt` |
| C3 | 采样成本 | 传感器开启时前台 CPU（与 B 同轮 top 采样） | 前台 mean ≤ 3%（沿用 v0.5 门槛） | `data/perf-overview.txt` |

## 4. 进程应用名（D）

| ID | 检查 | 方法 | 通过判据 | 证据 |
|---|---|---|---|---|
| D1 | 「应用」列 | 进程页截图 + AX | GUI 进程显示 `.app` 名（如 Safari/Finder） | `shots/process-*.png` |
| D2 | fallback | 非 .app 进程行 | 显示可执行名，无空白、无「unknown」 | 同上 |
| D3 | 搜索匹配应用名 | 搜索框输入 `Safari` | 过滤出对应进程 | AX 截图 |
| D4 | tooltip | 悬停（AX help/描述） | 含可执行名或路径 | `data/ax-processes.txt` |

## 5. 启动项（E）

| ID | 检查 | 方法 | 通过判据 | 证据 |
|---|---|---|---|---|
| E1 | 表格化 | 截图 + AX 结构 | 多列表格（勾选/友好名+Label/来源/状态/PID/开关/更多），行高 44–48 | `shots/launch-*.png` |
| E2 | 友好名 | 行文本 | 主标题 `.app`/程序名，副标题 Label；无 `com.apple.xxx` 裸 Label 当标题 | 截图 |
| E3 | 受保护项 | `/System`、`com.apple.*`、SIP 行 | 显示锁/只读，勾选框不可选，删除按钮禁用 | 截图、AX |
| E4 | 批量栏 | 勾选 1 项 | 出现「已选 N 项 / 删除选中」；全选=当前页 | 截图 |
| E5 | 失效项识别 | `launch-qa-item.sh create orphan` → 刷新 | 该 QA 项标记失效（badge/状态列），可被选中 | 截图、`data/ax-launch*.txt` |
| E6 | 批量删除（用户级） | 只勾选 QA 夹具 → 删除选中 | 确认后从列表消失，`~/.Trash` 出现该 plist | `data/delete-user.md` |
| E7 | 带锁项授权 | 勾选系统级项 → 删除 | 弹管理员授权确认（目标/数量/不可逆/权限），**取消后不执行** | 截图 |
| E8 | 删除全部失效项 | 仅查看按钮与确认面板后取消 | 面板数量与已知失效项一致；**不实际执行**（避免删用户真实失效项），记为受控验证 | 截图 |
| E9 | 删除后状态 | 删除后 | 列表刷新、筛选条件保留、无残留选中 | 截图 |
| E10 | 抽屉 | 点击行「更多/详情」 | overlay 右侧抽屉 344pt、圆角/阴影/关闭；主表不被挤压；960 与 1180 均验证 | `shots/launch-960x700.png`、`shots/launch-1180x760.png`、AX frame |

## 6. 分页（F）

| ID | 检查 | 方法 | 通过判据 | 证据 |
|---|---|---|---|---|
| F1 | 每页 50 | AX 行数计数 | 默认 50 行/页；可选 25/50/100 | `data/ax-rowcount.txt` |
| F2 | 分页栏 | 截图 | 底部粘性：总数、当前范围、上一页/页码/下一页、每页条数 | `shots/process-*.png` |
| F3 | 只渲染当前页 | AX 行数 = 页大小 | 行数不随总数增长 | `data/ax-rowcount.txt` |
| F4 | 翻页 | `axv6 press "下一页"` | 范围变化正确；首页禁用「上一页」，末页禁用「下一页」 | `data/paging.md` |
| F5 | 搜索重置 | 第 2 页输入搜索 | 回到第 1 页并滚回顶部 | `data/paging.md`、截图 |
| F6 | 键盘 | `axv6 key 124 option` / `123 option` | ⌥→ 下一页、⌥← 上一页 | `data/paging.md` |
| F7 | 两页均具备 | 进程页 + 启动项页 | 两页都有分页栏 | 截图 |

## 7. 顶部栏（G）

| ID | 检查 | 方法 | 通过判据 | 证据 |
|---|---|---|---|---|
| G1 | 无系统 toolbar | `/tmp/sbaxv6 "$PID" count AXToolbar` + 源码 `grep -n "\.toolbar"` | 计数 0 / 无 `.toolbar` | `data/ax-toolbar.txt` |
| G2 | 无随机横线 | `headerline.py` + 截图目视 | 脚本 PASS（无整行对比线）；截图无随机分隔线 | `data/headerline.txt` |
| G3 | 无玻璃胶囊 | 截图目视（1180/960） | header 无半透明胶囊/高亮块，按钮为规范 hover/press | 截图 |
| G4 | 自定义 Header | 截图 + AX frame | 高 52pt；左标题、右搜索/刷新/权限；侧栏顶部让出 traffic lights（≥28pt） | 截图、AX |
| G5 | 滚动分隔线 | 滚动内容后截图 | 仅滚动时出现 1pt 分隔线，静止无 | 截图 |
| G6 | 960/1180 | 两宽度截图 | 无挤压、无裁切 | 截图 |

## 8. 不破坏既有功能（H）

| ID | 检查 | 方法 | 通过判据 | 证据 |
|---|---|---|---|---|
| H1 | 8 页可进入 | 侧栏逐页点按 + 截图 | 无崩溃、无空白页 | `shots/page-*.png` |
| H2 | 性能 | `top -l 21 -s 3 -pid <pid>`（前台，20 点） | 总览 mean ≤ 3%、进程页 ≤ 8%、遮挡 ≤ 0.5%、footprint ≤ 180MB | `data/perf-*.txt` |
| H3 | 崩溃 | `ls ~/Library/Logs/DiagnosticReports/*MacToolbox*` | 本轮无新 crash | `data/crash-check.txt` |
| H4 | 安全抽查 | 复用 `docs/qa/harness/security/main.swift` | 注入拒绝/提权白名单/不写系统路径 全部通过 | `data/security.txt` |
| H5 | 冒烟 | 代理页回读、DNS 刷新、Wi-Fi 页、菜单栏面板 | 行为与 v0.5 一致（不回归） | 截图 |

---

## 9. 现状快照（HEAD `0c37991`，实现前基线，2026-12-19 21:10）

只读走查结论（用于报告「修复前」对照，不是最终判定）：

| 项 | 现状 | 证据 |
|---|---|---|
| 分页 | 无 `pageSize/pageIndex` 分页实现 | `grep -rn "pageSize\|Pagination" Sources/MacToolboxApp` 无 UI 侧命中 |
| 顶部栏 | 仍用系统 `.toolbar { toolbarContent }` | `Sources/MacToolboxApp/Shell/RootView.swift:146,167` |
| CPU 口径 | `processSummary.totalCPUPercent / logicalCPUCount`（进程求和） | `MenuBarPanel.swift:16-19`、`OverviewModel.swift:44-45` |
| 内存口径 | `processSummary.totalMemoryBytes`（RSS 求和） | `OverviewModel.swift:48` |
| 传感器 | 明确「不可用」空态，未接入采样 | `ToolsView.swift:729-745` |
| 启动项 | 单列卡片 + `.inspector`，无批量删除 API | `LaunchItemsView.swift`、`ToolboxStore+Actions.swift:201` |
| 版本 | `Resources/Info.plist` = 0.5.0 / Build 1 | `gate.sh` A6 |

> 该快照仅说明「实现尚未进入工作区」，不复用为失败判定；实现落地后整份清单重跑。
