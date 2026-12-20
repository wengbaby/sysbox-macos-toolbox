# SysBox v0.9.0 Batch 3（AU-19 / AU-20）QA 回归报告（t16 + t18 addendum）

> **增量复验（t18，2026-12-21 01:18）**：t17 继续拆分后三主文件 **380 / 390 / 386（均 ≤400）**，
> 行数门禁 **PASS**，AU-19.1 **改判 PASS**；本文 §1 的「有条件不通过」以 **§8 addendum 为准**。

- 时间：2026-12-21 01:06 (UTC+8)
- 被测构建：HEAD `2d1ff06`（`refactor(app): v0.9.0 batch3 split large views and parallelize disk scan`），**0.9.0 / Build 7**
- 机器：MacBook Pro `Mac14,6`（M2 Max / 96 GB / macOS 26.5.2）
- 判据来源：PRD AU-19 / AU-20；任务口径：行数门禁 + 8 页 AX/像素 + 关键抽屉/弹窗 + AU-20 并发/结果/超时
- 基线：v0.8.2 / Build 6 / `be8c1bb`（拆分前，`docs/qa-v090/baseline/`，8 页 AX depth 24 + 截图 + sha256）

## 1. 结论

**有条件不通过：AU-19.1 行数门禁未达标（2/3 主文件 > ~400 行）。其余全部通过。**

| 项 | 结果 |
| --- | --- |
| G1 构建 | **PASS**：release + tests 0 warning / 0 error |
| G2 测试 | **PASS**：**260/260**（≥258 基线不回归） |
| G3 app / G4 DMG | **PASS**：codesign OK；`SysBox-0.9.0.dmg` 5,621,731 B，CRC32 VALID |
| AU-19 行为回归 | **PASS**：8/8 页 AX 结构一致；侧栏/顶栏像素差 **0.0**；拆分 93–99% 逐字移动 |
| AU-19 行数 | **FAIL（严格口径）**：Launch **481**、Process **439** > ~400（Proxy 386 达标） |
| AU-20 并发扫描 | **PASS**：4 根并行、墙钟 ≤2.2 s、结果/排序/取消/单根超时全对 |

> 若 captain 接受 PRD「~400 行」的宽口径（481/439 视为拆分完成），则本批可改判 **通过**；
> 若按 ≤400 硬门禁，**AU-19 未完成**，需继续拆 Launch/Process。判定权在 captain，本报告保留严格结论。

## 2. 门禁（`logs/20261221-010200`）

```text
G1 release exit=0 w=0 e=0；tests exit=0 w=0 e=0 -> PASS
G2 Executed 260 tests, with 0 failures (0 unexpected) in 11.433s -> PASS（门槛 ≥258）
G3 build_app.sh + codesign --deep --strict -> PASS
G4 dist/SysBox-0.9.0.dmg 5.4M, hdiutil verify CRC32 VALID -> PASS
G5 static PASS=16 FAIL=0（拆分文件/入口/async let 结构）-> PASS
```

DMG：`sha256 2c747cb113f8510e4d1c590756a72efc7baf365911fdeba308d76b12cfb5349e`。

## 3. AU-19 三个超大视图拆分

### 3.1 行数（严格门禁 `line-counts.sh`）

| 文件 | 拆分前 | 拆分后 | PRD ~400 | 结果 |
| --- | --- | --- | --- | --- |
| `LaunchItems/LaunchItemsView.swift` | 1179 | **481** | ≤400 | **FAIL**（+81） |
| `Processes/ProcessesView.swift` | 1155 | **439** | ≤400 | **FAIL**（+39） |
| `Proxy/ProxyView.swift` | 957 | **386** | ≤400 | **PASS** |

拆分后新增（全部存在且编译通过）：
`LaunchItemDetailDrawer 212`、`LaunchItemSheets 85`、`LaunchItemTable 428`、
`ProcessDetailDrawer 277`、`ProcessActionSheets 61`、`ProcessTable 402`、
`ProxyBatchSheet 331`、`ProxyDiagnosticsSection 258`。
（`LaunchItemTable 428` / `ProcessTable 402` 亦略超 400，但 PRD 门禁对象是三个主文件。）

### 3.2 行为回归：AX 一致（8/8）

拆分前后各采集 8 页 AX（depth 24，含表格行），经 `ax_normalize.py` 归一化（去绝对坐标/尺寸、版本号、
动态 value、desc 中数字）后：

```text
Wi-Fi: AX_IDENTICAL    代理: AX_IDENTICAL    启动项: AX_IDENTICAL   总览: AX_IDENTICAL
权限与审计: AX_IDENTICAL  系统工具: AX_IDENTICAL  网络: AX_IDENTICAL    进程: AX_IDENTICAL
```

证据：`data/au19-compare.txt`、`baseline/ax/*`、`after/ax/*`。

### 3.3 行为回归：静态 chrome 像素差 0.0

8 页截图（0.9.0）与基线（0.8.2）逐页比较侧栏（x<232）与顶栏（y<70）：

| 页面 | chrome 变化率 | header 变化率 | 内容区变化率（实时数据，不计入） |
| --- | --- | --- | --- |
| 总览 | **0.0** | **0.0** | 1.54%（CPU/内存/吞吐实时值） |
| 进程 | **0.0** | **0.0** | 2.39%（进程列表实时值） |
| 启动项 | **0.0** | **0.0** | 0.003% |
| 代理 | **0.0** | **0.0** | 0.012% |
| Wi-Fi | **0.0** | **0.0** | 0.068% |
| 网络 | **0.0** | **0.0** | 0.114% |
| 系统工具 | **0.0** | **0.0** | 0.003% |
| 权限与审计 | **0.0** | **0.0** | 0.021% |

（内容区含实时采样/时间戳，天然不完全相等；判定只看静态 chrome。截图 1508×968 含窗口阴影。）

### 3.4 拆分是否「纯移动」

`git diff --stat be8c1bb..HEAD`：**+2162 / −2093 行**（净 +69：文件头注释、`import`、`extension` 包装）。

逐文件比对「新文件行是否逐字来自拆分前主文件」：

| 新文件 | 行数 | 逐字移动占比 | 非移动行性质 |
| --- | --- | --- | --- |
| LaunchItemDetailDrawer | 155 | 98.7% | `extension` 包装 |
| LaunchItemSheets | 58 | 93.1% | `private`→internal 的 3 个入口 |
| LaunchItemTable | 319 | 98.1% | `extension` + 5 个内部符号可见性 |
| ProcessDetailDrawer | 209 | 99.0% | `extension` 包装 |
| ProcessActionSheets | 51 | 94.1% | `private`→internal 的 2 个入口 |
| ProcessTable | 288 | 97.9% | `extension` + 5 个内部符号 |
| ProxyBatchSheet | 252 | 93.7% | `extension` + 11 个入口可见性 |
| ProxyDiagnosticsSection | 191 | 93.7% | `extension` + 11 个入口可见性 |

非移动行**全部**是 `extension` 包装、`private` 访问级别调整（跨文件扩展所需）、`import`/文件头注释；
无逻辑、文案、布局改动（`data/au19-move-deltas.txt`）。

### 3.5 关键抽屉/弹窗入口

主视图仍保留调用点（`data/au19-entrypoints.txt`）：
`LaunchItemsView` L158 `drawerBody(item)`、L197/198 `.sheet(...)`、L401 `askDelete([item])`；
`ProcessesView` L176 `inspectorColumn`、L238 `.sheet(...)`；`ProxyView` L56 `summaryCard`、L58 `profilesSection`、L82/83 `.sheet(...)`。

**限制**：后台纪律下无法注入真实鼠标/键盘（`CGEvent.postToPid` 对本应用已实证无效），
抽屉/弹窗无法由 QA 后台点开截图；按 captain 允许，以「纯移动 diff + 入口符号 + AX 结构一致」为证据，
**未取得抽屉展开态截图**（不折算通过，记录为限制）。

## 4. AU-20 磁盘 4 根目录并发扫描

- 实现：`DiskCleanupService` 对 4 个根（Downloads / Trash / DerivedData / Caches）用 `async let` 并发；
  每个根保留自己的预算与硬超时。
- 测试 `DiskCleanupConcurrencyTests` **2/2 通过**（`logs/au20-*.log`，用时 2.053 s）：

| 判据 | 断言 | 结果 |
| --- | --- | --- |
| 并发墙钟 | `elapsed ≤ 2.2 s`（4 根 × mock 2 s；串行需 ~8 s） | PASS |
| 结果一致 | `concurrent == serial`（条目/排序/拒绝/超时/未测标记逐字段） | PASS |
| 真并发 | `maxActive ≥ 4`；4 个 `find` 区间相互重叠 | PASS |
| 单根超时隔离 | `timedOutCategories == [.installers]`，其它根照常出结果 | PASS |
| 每根预算 | 每个窗口 `timeout ≤ rootTimeout + 0.001` | PASS |

全量 `swift test` 260/260 亦包含该套件（G2）。

## 5. 缺陷与限制

| ID | 级别 | 问题 | 建议 |
| --- | --- | --- | --- |
| F-1 | **P1（需裁决）** | AU-19.1 严格门禁未达标：Launch 481 / Process 439 > PRD「~400 行」；Proxy 386 达标 | captain 裁决口径：接受 ~400（记录偏差）或继续拆 Launch/Process 至 ≤400 |
| F-2 | P2 | 抽屉/弹窗展开态无法后台取证（CGEvent 注入对本应用无效） | 接受「纯移动 diff + 入口 + AX」替代；若需截图，由 UI/人工前台补拍 |
| F-3 | P3 | 内容区像素差含实时数据（总览 1.5%、进程 2.4%），非回归 | 仅作说明，判定以 chrome 0.0 + AX 一致为准 |
| F-4 | P2 | `Resources/Info.plist` 的 0.9.0/7 版本号**未提交**（工作树 dirty），DMG 由工作树构建 | 发布前 commit 版本号并重建 DMG 留档 |

## 6. 复跑

```bash
bash docs/qa-v090/scripts/gates.sh                    # G1–G5（0.9.0 / 门槛 258）
bash docs/qa-v090/scripts/line-counts.sh              # 严格 ≤400（当前 2/3 FAIL）
bash docs/qa-v090/scripts/capture-baseline.sh docs/qa-v090/after && \
bash docs/qa-v090/scripts/compare-baseline.sh docs/qa-v090/after
swift test --filter DiskCleanupConcurrencyTests
```

## 7. 证据索引

| 路径 | 内容 |
| --- | --- |
| `logs/20261221-010200/{gate-summary,build,release-build,test,app-build,codesign,dmg-build,dmg-verify}.log` | 门禁原始日志 |
| `logs/au20-*.log` | AU-20 定向测试（2/2） |
| `baseline/{ax,shots}/`、`after/{ax,shots}/`、各 `MANIFEST.txt` | 拆分前后 8 页 AX/截图 + sha256 |
| `data/au19-lines-before.txt` / `au19-lines-after.txt` | 行数前后对照 |
| `data/au19-compare.txt` | AX/像素对比结果 |
| `data/au19-move-ratio.txt` / `au19-move-deltas.txt` | 纯移动证据与差异行性质 |
| `data/au19-entrypoints.txt` | 抽屉/弹窗/分栏入口 grep 输出 |


---

## 8. 增量复验 addendum（t18，2026-12-21 01:18）

### 8.1 触发与构建

- t17 在 `2d1ff06` 基础上继续拆分（工作树未提交）：新增
  `LaunchItems/LaunchItemFilters.swift`（108 行）、`Processes/ProcessToolbar.swift`（55 行）。
- 版本仍 0.9.0 / Build 7；`scripts/build_app.sh` release 构建 **0 warning**；`swift test` **260/260**（10.78 s）。

### 8.2 AU-19.1 行数门禁：PASS

```text
PASS LaunchItems/LaunchItemsView.swift lines=380
PASS Processes/ProcessesView.swift   lines=390
PASS Proxy/ProxyView.swift           lines=386
```

（拆分前 1179 / 1155 / 957；t16 时 481 / 439 / 386 → t17 后 380 / 390 / 386。）

### 8.3 行为抽查：2 页 AX + 全量 8 页复核

- 抽查页：**进程**（37 条结构记录）、**启动项**（50 条）——t17 改动最直接的两页。
  与 t16 的 `after/`（同版本 0.9.0）比较：**AX_IDENTICAL**；
  侧栏/顶栏像素差 **0.0**；内容区差异仅实时数据（进程 1.90%、启动项 0.0%）。
- 同时用修正后的归一化口径复核 t16 的 8 页：**8/8 AX_IDENTICAL**（Wi-Fi/代理/启动项/总览/权限与审计/系统工具/网络/进程）。
- 归一化口径（`ax_normalize.py`）：只比较窗口 + 页面 chrome/头部/工具栏，遇首个 `AXRow/AXCell` 停止；
  丢弃多行属性续行、`，PID` 动态行、采样/加载指示器（`AXBusyIndicator`/`AXProgressIndicator`）与纯动态状态文案；
  归一化坐标、版本号、`value/help`、desc 内数字。动态列表行不参与结构判定（像素与交互另证）。

### 8.4 打包

- 用 t17 工作树重建 DMG：`dist/SysBox-0.9.0.dmg` **5,622,898 B**，
  `hdiutil verify` **CRC32 VALID**，sha256 **`deae82afea466050f5f281bff742d3da63a1315ceac157f1930eff0fc15e0721`**。
- 旧 DMG（`2c747cb1…`）为 t17 前构建，已由本次重建覆盖。

### 8.5 结论（以本节为准）

| 项 | 结果 |
| --- | --- |
| AU-19.1 行数（≤400） | **PASS**（380/390/386） |
| AU-19 拆分结构/纯移动 | PASS（沿用 t16：+2162/−2093、逐字移动 93–99%、入口保留） |
| AU-19 8 页 AX | PASS（8/8 identical；t18 抽查 2/2 identical） |
| AU-19 chrome 像素 | PASS（8 页 0.0） |
| AU-20 并发扫描 | PASS（沿用 t16：260 测试含并发套件；t17 未改 Core 扫描） |
| G1/G2/G3/G4 | PASS（0 warning、260/260、app+codesign、DMG VALID） |

**t16 的失败原因（AU-19.1 行数 481/439）已消除，AU-19.1 改判 PASS；v0.9.0 结论改判「通过」。**

遗留（不阻断）：
- `Resources/Info.plist`（0.9.0/7）与 t17 的两个新文件/两处主文件修改仍在工作树**未提交**；
  请在发布前 commit，再以该 commit 重建 DMG 留档（本次 DMG 来自工作树）。
- t16 任务终态为 failed（不可改），本 addendum 与 t18 即为改判依据，请 captain 在发布记录中引用。
