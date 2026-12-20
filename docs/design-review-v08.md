# SysBox v0.8 设计复核（t7）：内存 / 进程 / 流量 / 接口 / 审计 / 命令面板 / 代理 / 磁盘 / 状态中心 / P2

| 项目 | 内容 |
|---|---|
| 文档 | `docs/design-review-v08.md` |
| 复核对象 | **HEAD `8939ac8`**（`0874153` P0 修复 + `8939ac8` P1 修复），`Resources/Info.plist` = **0.8.0 / Build 4**，`build/MacToolbox.app`（**08:32 构建**） |
| 判据来源 | [2026-12-20-sysbox-v08-acceptance.md](2026-12-20-sysbox-v08-acceptance.md)（`I/A/B/C/D/E/F/G/H/J/K` + `P2-*`，本报告沿用其编号）；[2026-12-20-sysbox-v08-prd.md](2026-12-20-sysbox-v08-prd.md)；[design-system.md](design-system.md)、[motion-spec.md](motion-spec.md) |
| 证据 | `docs/qa/v08/shots/`（QA `R1-*`/`US*`、t4/t5/t13 磁盘与网络、t15/t17 自采 `T15-*`/`T17-*` 960·1180·1440·1920）、`build/screens-t3/`（中间态对照）；源码核查；**自写 SwiftUI 布局探针**（`ImageRenderer` 实测自适应列数、`HStack` 多视图展开、11 pt 文本固有宽度） |
| 方法 | 只读：截图像素/AX 坐标、`grep`、`git diff fa94c75..HEAD`、SwiftUI 离屏渲染探针。**未构建、未改 `Sources/`、未 commit**；未移动光标、未前台激活 |
| 截图可信度 | ✅ v0.8.0 证据：QA `R1-page-*`（08:12）+ `US08-*`/`US01-*`（08:13–08:14）+ t15 自采 `T15-proxy-editor-1180` + **t17 自采 `T17-*` 9 张**（HEAD 8939ac8 / build 08:32，960/1180/1440/1920，均带铭牌）。⚠️ `t3-*`/`t4-*`/`t5-*`/`t13-*` 是 07:24 前后中间态（徽章 v0.7.0），只作补充 |
| **结论** | **不通过（P0 = 1，证据门禁）**：`P0-01`/`P0-02` 于 `0874153` 关闭（§0），`P1-01`（接口列数）于 `8939ac8` 关闭（§0.1）；**`P1-02`（内存副行标签）仍未修好**（`footerLineLimit` 是死参数），并新增 `P1-07`（动作栏在表单顶部、非底部吸底）。仅剩 `P0-03` 120Hz 无改造后 trace。**P1 = 6、P2 = 13**；F 实测出数前维持“不通过（待门禁）”，不软化 |

---

## 0. 增量复核 `0874153`（只验 P0-01 / P0-02，其余结论不变）

| 原缺陷 | 修复内容（`git show 0874153`） | 复核结果 | 证据 |
|---|---|---|---|
| **P0-01** 内存错误态未接线 | `OverviewModel` 快照新增 `memoryHealth`（`:40/152`）；`memCard` 在 `isDegraded` 时：badge = `采样异常 · 点击重试`（warning 色）、副行 = `采样异常，正在重试`、help = `内存采样连续失败，点击重试`、**点击卡片执行 `store.refreshSystemMemory()`**（不再跳进程页） | **关闭** | 代码核查（`OverviewView.swift:160-186`、`OverviewModel.swift:40/152`）；`memorySampleHealth` 经 `store.objectWillChange`（`OverviewModel.swift:98-100`）进入快照；正常态 AX `内存使用` 值与文案不变（`mem-idle-r5-081317-ax.txt`）。**降级态无注入钩子，未取得运行时截图**（见 §4） |
| **P0-02** 代理编辑器 ≥1180 碎列 | `editorForm` 双栏改为 `VStack { editorIdentityColumn }` / `VStack { editorEndpointColumn }` 各包一层并 `frame(maxWidth:.infinity)`（`ProxyView.swift:381-392`），多视图不再被 HStack 展开 | **关闭（1180 / 1440 实测）** | `R1-page-4-代理-1440x900.png`（08:12，`build_time 08:11:10`）与 `US08-proxy-editor-1440x900.png`：左栏名称框满列宽（≈470 pt）、应用到 3 列、协议勾选一行；右栏 HTTP/HTTPS/SOCKS、PAC URL、忽略列表 TextEditor 全部可读，无逐字竖排。960 单栏 `US08-proxy-editor-960x700.png` 正常。**1180 由 t15 复核自采 `T15-proxy-editor-1180x760.png`（fixed build 08:11 独立实例，`open -g -n` + AX + `screencapture -l`）确认两栏干净**：名称框满列宽、应用到 2 列、协议一行、右栏 Host/Port/SOCKS/PAC URL 可读，无逐字竖排；与 1440 一致 |

> 结论：`P0-01`、`P0-02` 关闭（P0-02 已补 1180 自采证据 `T15-proxy-editor-1180x760.png`）；`P0-03`（120Hz 改造后 trace）**保持不变、不软化**，仍是唯一 P0 阻塞。P1/P2 的后续变化见 §0.1 与 §1–§3。

---

## 0.1 增量复核 `8939ac8`（P1 三项）

| 复核项 | 实现变更 | 结果 | 证据 |
|---|---|---|---|
| **内存副行保留三项标签（1180/1440，2 行允许）+ 四卡等高** | `OverviewView` 给内存卡传 `footerLineLimit: 2`（`:172`），`SBMetricCard` 新增该参数（`:625`）；卡片内容 `maxHeight: .infinity`（`:682`） | **不通过（标签未保留；等高成立）** | ① `T17-overview-1180x760.png`：副行仍是 **`49.2 · 3.9 · 2.9 GB`**（三项标签全丢）；② `T17-overview-1440x900.png`：`App 48.7 · 联动 3.9 · 压缩 2.9 GB`（缩写、单位一次，非「App 内存/联动内存/被压缩」）；③ **`footerLineLimit` 从未被使用**：两处 footer 仍硬编码 `.lineLimit(1)`（`OverviewView.swift:663-675`），`ViewThatFits(in: .horizontal)` 只按单行固有宽度选层，即使加 lineLimit 也不会换行 → 2 行修复是死参数；④ 四卡等高：1180 AX 高度均 180 pt；1440 为 180/180/179/179（极差 1 pt，≤1 pt 容差）→ **等高成立** |
| **接口列数 1440=4 / 1180=3 / 960=2** | `interfaceColumns` 显式按内容宽取整：≥1060→4、≥800→3、≥540→2（`NetworkInterfacesTraffic.swift:104-107`），`.sbMeasureWidth` 实测宽度 | **通过** | `T17-ifaces-1440x900.png`：4 列×3 行（12 条/页满页）；`T17-ifaces-1180x760.png`：3 列；`T17-ifaces-960x700.png`：2 列；分页条 `12 条/页` + 箭头可见 |
| **代理编辑器动作栏首屏可见（960/1180/1440/1920）** | 动作栏从表单底部移到 `editorForm` **顶部**（`ProxyView.swift:380-390`），说明文字移到表单末尾 | **通过（可见）/ 位置偏离 G.7** | `T17-proxy-editor-960x700.png`（窗口内 y≈567，700 高首屏内）、`-1180x760`（y≈584）、`-1440x900`、`-1920x900` 均可见「取消 / 保存方案 / 应用到 N 个服务」；但动作栏在**表单字段之前**，不再是 G.7 的「底部吸底」→ 新增 P1-07 |

> 结论：接口列数关闭；代理动作栏“首屏可见”达成但位置语义需修正；**内存副行未修好**（`footerLineLimit` 死参数 + 无 2 行布局），`P1-02` 保持开启。`P0-03` 不软化。

---

## 1. 逐判据判定

### I 内存口径（P0）

| 判据 | 结果 | 证据 |
|---|---|---|
| I.1 主值 = App+Wired+Compressed，与活动监视器 ≤0.2 GB | **部分通过 / 数据未取** | 公式：`SystemMetricsReader.swift:110-125` 已改 `appPages = max(0, internal−purgeable)`，`usedBytes` 是计算属性（`SystemMetricsModels.swift:81`），模型不可能与三项不一致；单测 `SystemMetricsSensorTests.swift:94-126/163-165`。**活动监视器同秒 10 组数据缺失**（`data/memory-am-compare.md` 未生成） |
| I.2 副行三项齐全、各带 1 位小数与 `GB`、960 不折行 | **部分通过（8939ac8 未修好）** | 960：`App 内存 48.9 GB · 联动内存 3.8 GB · 被压缩 2.9 GB`（全称，`US01-overview-960`）；1440：`App 48.7 · 联动 3.9 · 压缩 2.9 GB`（缩写，`T17-overview-1440`）；**1180：`49.2 · 3.9 · 2.9 GB`（三项标签全丢，`T17-overview-1180`）**。`footerLineLimit: 2` 已传入但未被应用（`OverviewView.swift:625/663-675` 仍 `.lineLimit(1)`），`ViewThatFits` 只测单行宽度 → P1-02 |
| I.3 页大小动态 | **通过（代码 + 单测）** | `host_page_size` 动态；单测 4096 vs 16384 差 4 倍（`:128-135`） |
| I.4 下溢防护 | **通过（单测）** | `internal < purgeable` → App=0、主值不巨大（`:116-126`） |
| I.5 三项之和 = 主值 | **通过（单测）** | `test…`（`:163-165`）；UI 只读 `snap.memUsed`（`OverviewModel.swift:57-64`），不重算 |
| I.6 cachedFiles 不进主值 | **部分通过** | 主值不含 cached（代码）；`cachedFilesBytes` 在 App 层**无任何引用**——PRD「详情显示已缓存文件」未落地（P2-06） |
| I.7 首帧 `— / 96.0 GB` | **通过（代码）** | `OverviewView.swift:162` `hasMemorySample` 决定 `—`；副行 `正在采样内存…`；**无骨架块**（PRD 要求骨架副行，P2-07）。冷启动截图未取 |
| I.8 连续 3 次失败：保留上一帧 + 「采样异常，正在重试」+ 错误胶囊 + 重试 | **通过（0874153）** | 失败保留上一帧（`ToolboxStore.swift:663-678`）；`OverviewModel` 新增 `memoryHealth`（`:40/152`）；卡片 degraded 分支：badge「采样异常 · 点击重试」+ 副行「采样异常，正在重试」+ 点击卡片 `refreshSystemMemory()`（`OverviewView.swift:160-186`）；单测 `SystemMetricsSensorTests.swift:138-149`。降级态无注入钩子 → 运行时未截图，代码路径闭合；a11y hint 仍写「按下查看对应模块」（P2-12） |
| I.9 1024³、1 位小数、96.0 GB | **通过** | 截图 `54.5 / 96.0 GB`；格式化 `String(format:"%.1f", bytes/1_073_741_824)` |

### A 进程点击不跳滚（P0）

| 判据 | 结果 | 证据 |
|---|---|---|
| A.1 20 次点击 Δoffset = 0 | **代码通过 / 运行时待 QA** | `reveal: RevealRequest?` 与 `selectedPID` 彻底分离（`ProcessesView.swift:36`）；点击只 `select()`（`:791-795`，只写 `selectedPID/lastSelectedSnapshot/inspectorShown`）；滚动只由 `.onChange(of: reveal)` 触发（`:345-359`），原 `.onChange(of: selectedPID) → scrollTo(.center)` 已删。**20 组 offset 表未生成**（`data/frames-*.csv` 空） |
| A.2 检查器不挤压主表 | **通过（结构 + 代码）** | 检查器在 `ZStack` 覆盖层（`:162-175`），固定 344 pt，不参与宽度分配；`t3-processes-960x700.png` 表宽未因检查器变化（该图未开检查器，结构已由代码证明） |
| A.3/A.4 命令面板 / 总览 Top 5 跨页定位 | **代码通过** | `handlePendingPID()` → `pendingRevealPID` → `apply()` 先切页再 `reveal`（`:113-122`）；`pager.page` 变化时若 `reveal != nil` 跳过回顶（`:209-212`） |
| A.5 键盘 ↑↓ 仅越界滚动 | **代码通过** | 键盘路径只改 `selectedPID`，无滚动调用 |
| A.6 翻页/搜索/筛选不触发 scrollTo | **通过** | 仅 `scrollTopToken` 回顶与 `reveal` 两条路径；`selectedPID` 不在滚动链路 |
| A.7 进程退出只读提示 | **通过（代码）** | `inspectorSample` 回退 `lastSelectedSnapshot`、`isStaleSelection`、`SBStatusBadge("进程已退出（PID …)")`、动作 `protected = … || exited`（`:557-600/732-740`） |
| A.8 空态 + 清除筛选 | **通过（既有 + 截图）** | 空态与 `清除筛选` 保留 |

### B 流量 Tooltip（P0）

| 判据 | 结果 | 证据 |
|---|---|---|
| B.1/B.2 10 s 扫掠、跨 ≥5 次采样零消失/零闪烁 | **运行时未验证** | 后台无法产生 hover 追踪区事件（与 t6 报告 §2.4-4 一致）。代码：`normalizedX` 持久化、按比例吸附（`SBCharts.swift:270-330`）、hover 层 `.transaction { $0.animation = nil }`、节流写入；结构上消除了旧「按索引 + 整图重绘」的闪烁源 |
| B.3 四边不越界、X>70% 左翻 | **静态帧通过** | `t4-EV-hover-left/mid/right-1180x760.png`：左缘浮层在竖线右侧且不出卡；右缘（锚点 ≈95%）浮层翻到竖线左侧，右边距 ≈70 px；Y 固定钳制段。代码 `cardX/cardY`（`:357-372`） |
| B.4 数值与最近采样点一致 | **部分通过** | 右缘帧：浮层 `06:46:59 · Rx 3.9 MB/s · Tx 201.7 KB/s`，与同帧头部累计/折线末点一致；无数据源同刻表 |
| B.5 <2 点空态文案 | **不通过（文案）** | 代码仍是「等待至少 2 个吞吐采样点…」（`NetworkInterfacesTraffic.swift:307`），验收原文为「正在采集流量样本…」；浮层确实不绘制（`SBLineChartView` 仅 `pointCount>1` 挂 hover 层） |
| B.6 60 s/5 min 切换不越界 | **代码通过 / 未实测** | 比例吸附 + `min/max` 钳制；无切换截图 |
| B.7 移出即消失 | **代码通过 / 未实测** | `.ended → normalizedX = nil`（`:305-306`） |
| B.8 悬停主线程 < 16 ms | **未验证** | 无 hover trace（后台不可测） |
| B.9 断点区间「采集断点」 | **不通过（未实现）** | 全仓 grep「采集断点」= 0；数据层把溢出/热插拔处理为“不产生负尖峰”（`NetworkInterfacesTraffic.swift:337`），没有断点标记模型。若确认不可产生断点，应由 PM 在验收 §8 追加「不适用」裁决，而不是保留判据（P1-03） |

### C 网络接口分页（P1）

| 判据 | 结果 | 证据 |
|---|---|---|
| C.1 12/页、12/24/全部、≤pageSize | **通过** | `pager = SBPager(pageSize: 12, pageSizes: [12, 24, SBPager.all])`；截图 `12 条/页` + `chevron`；`共 22 个接口 · 当前第 1–12`；`pageSizes` 已参数化、`0=全部`（`SBPagination.swift:10-43`） |
| C.2 960→2×6、1180→3×4、1440→4×3 | **通过（8939ac8）** | 显式列数 `pageWidth >= 1060 ? 4 : (>=800 ? 3 : (>=540 ? 2 : 1))`（`NetworkInterfacesTraffic.swift:104-107`）；t17 自采：`T17-ifaces-960x700` 2 列、`T17-ifaces-1180x760` 3 列、`T17-ifaces-1440x900` 4 列×3 行（12 条/页满页，分页箭头可见） |
| C.3 displayAll < 16 ms | **未验证** | 无 signpost 数据；代码只切内存过滤（`:135-139`），不调 `getifaddrs` |
| C.4 不重采 | **通过（代码）** | `setDisplayAll` 只写 settings + `pager.page = 1` |
| C.5 回第 1 页 / 钳制 | **通过** | `onChange(displayAll) → page = 1`；`pager.clamped` |
| C.6 无位移动画 | **通过** | 网格 `.transaction { $0.animation = nil }`（`:64`） |
| C.7 六档排序 | **通过（代码）** | `sortWeight`：默认路由 0 → 有 IP 1/隧道 2 → Up 3/4 → Down 5，同层按名 |
| C.8 IPv6 全文/复制 | **通过（代码）** | `.help(完整值)` + 点击复制 + Toast（`:180-200`）；无交互截图 |
| C.9 空态 | **通过（代码）** | 「未发现活跃有 IP 接口」+ 显示全部按钮（`:126-145`） |
| C.10 getifaddrs 失败 | **未验证** | 保留逻辑沿用；无桩截图 |

### D 管理员助手状态中心（P1，`D.1` 为 P0）

| 判据 | 结果 | 证据 |
|---|---|---|
| D.1 改名/副标/两处文案，grep = 0 | **通过** | `t4-REAL-status-center-1180x760.png`：标题「系统权限与授权模式」、副标「系统授权对话框模式 · 未部署持久化 Helper」；`grep -rn "过渡态 · 未安装\|管理员助手（SMAppService）" Sources/` = **0**；设置页已改「系统权限与授权模式 / 对话框授权」（`SettingsView.swift:391-395`）。残留「过渡态」字样仅在核心层注释（非 UI），D.8 按 UI 判定通过 |
| D.2 自检矩阵 5 项 | **通过** | 截图逐行：账户角色 / 定位服务 / 完全磁盘访问 / 签名形态 / 受控写入通道，各带状态值 |
| D.3 运行自检 | **通过** | 按钮存在、「最近检测 12-20 06:51:23」；`runSelfCheck` 异步（`:590-597`） |
| D.4 首次后台自检 + 检测中 | **通过（代码）** | `.task → runSelfCheck`，`isSelfChecking` → 「检测中…」，不阻塞切页 |
| D.5 能力分级 4 档 | **通过** | 截图：只读 L0 / 用户级 L1 / 系统级 L2 / 禁止项 L3（PID 0/1、kernel_task、WindowServer、/System） |
| D.6 取消授权记「已取消」 | **未验证** | 沿用既有授权路径；无负例审计条目 |
| D.7 签名形态判定 | **通过（单测）** | `PrivilegeHealthTests.swift:7-46`（adHocLocal / developerID / codesign 不可用降级） |
| D.8 无焦虑语 + 为什么/何时升级 | **通过（文案）** | 状态中心说明含「CDHash 每次变化 → 反复失效」与「拿到 Developer ID 与公证后再替换后端」；设置页文案同义但**过长**（P2-05） |
| D.9 无 daemon 入口 | **通过** | 截图无安装/卸载/「批准后台项」；裁决 A1 未越界 |

### E 审计分页（P1）

| 判据 | 结果 | 证据 |
|---|---|---|
| E.1 20/页（20/50/100）、倒序、≤pageSize | **通过** | `t4-EV-audit-expanded-1180x760.png`：`共 500 条 · 当前第 1–20 条`、`1 / 共 25 页`、`20 条/页` + 箭头；500 条种子已生效 |
| E.2 500 条首屏 ≤50 ms | **未验证** | `data/audit-500.md` 未生成；页面已按 20 条渲染 |
| E.3 翻页/筛选 ≤16 ms | **未验证** | 无 signpost |
| E.4 筛选/搜索回第 1 页 | **通过（代码）** | `resetPage()` 挂 search/module/result（`:87-90`） |
| E.5 展开详情 4 项 | **通过** | 截图：变更摘要 / 执行耗时 98 ms / 权限等级 L1 / 授权方式 / 复制完整路径；可回滚项给「回滚到该快照」，不可回滚为只读标签（`:437-500`） |
| E.6 JSONL 后台写 | **通过（代码）** | `AuditLogger` 串行队列；写失败横幅「持久化写入受限（仅当前会话保留）」（`:377-380`） |
| E.7 500 条裁剪 + 第 2 页 | **未验证** | 无复现证据 |
| E.8 两种空态 | **通过（代码）** | 「暂无操作审计记录」/「没有符合条件的记录 + 重置筛选」（`:404-420`） |
| E.9 不可写降级 | **未验证（桩）** | UI 已接 `lastWriteError` |
| E.10 导出/清除/筛选回归 | **通过（既有）** | 入口与确认框保留（截图页头 + 清除按钮） |

### F 120Hz（P0，设计只判可见层与证据）

| 判据 | 结果 | 证据 |
|---|---|---|
| F.1/F.2 4 页 + 缩放 P95 ≤10 ms、0 次 ≥100 ms、HTR ≤5 | **不通过（证据缺失）** | 唯一性能文档 [2026-12-20-sysbox-v08-performance.md](2026-12-20-sysbox-v08-performance.md) 是**改造前**基线（v0.7.0 构建）：四页 HTR 103.7/152.8/300.5/125.9 ms/s、最长 458 ms，明确“四页全部不达标”；`docs/qa/v08/data/hitch.md` 不存在 → 改造后是否达标**无从判定** |
| F.10 卡片阴影改 1 pt 边框 | **通过** | `SBCardSurfaceModifier` 仅 `surface + 1 pt hairline`（`DesignTokens.swift:256-266`）；网络卡/审计表/磁盘列表均无 `.shadow`；仅检查器浮层保留投影（合理层级） |
| 可见层改善 | **通过（代码）** | 切页位移过渡删除（`RootView.swift:209-213`）、发布节流（`ToolboxStore` CPU/内存/摘要）、进程行固定 32 pt、回顶去动画、`displayAll` 关动画 —— 但均为“应有改善”，不能替代 F.1 数字 |

### G 代理响应式（P0）

| 判据 | 结果 | 证据 |
|---|---|---|
| G.1 960 = 2 列、单卡 ≥320 | **通过** | `t3-proxy-960x760.png` 像素：卡 x=256–582（326）、594–919（325）→ 2 列 |
| G.2 1180 展开 2 列 / 收起 3 列 | **通过** | 展开：256–692、704–1140（436×2）；收起（`t3-proxy-1180x760-collapsed.png`）：3 列 |
| G.3 1440 = 3 列 | **通过** | 256–629、641–1014、1026–1399（373×3） |
| G.4 1920 = 3–4 列、≤4 | **通过** | 256–653、665–1062、1074–1470、1482–1879（397×4）；`profileColumnCount` 封顶 4（`ProxyView.swift:231-238`） |
| G.5 连续拖拉列数 ∈{2,3,4} | **未验证** | 无录屏；阈值 1040/1400 与 1180 收起 1068 / 1920 1640 一致 |
| G.6 960 单栏、≥1180 双栏、无横向溢出 | **通过（0874153，1440 实测）** | 修复后 `R1-page-4-代理-1440x900.png`（08:12，build 08:11:10）与 `US08-proxy-editor-1440x900.png`：两栏边界清晰、名称框满列宽（≈470 pt）、应用到 3 列、协议勾选一行，右栏 HTTP/HTTPS/SOCKS/PAC URL/忽略列表全部可读，无逐字竖排；960 单栏 `US08-proxy-editor-960x700.png` 正常。修复：`ProxyView.swift:381-392` 每列包一层 `VStack` + `maxWidth: .infinity`。1180 复核自采 `T15-proxy-editor-1180x760.png`（fixed build）同样两栏干净、字段可读 |
| G.7 保存/取消吸底、960 不裁切 | **部分通过（8939ac8）** | 首屏可见：`T17-proxy-editor-960x700/1180x760/1440x900/1920x900` 四档均在首屏看到「取消 / 保存方案 / 应用到 N 个服务」。**但位置在表单顶部、并非「底部吸底」**（`ProxyView.swift:380-390` 把动作栏移到 `editorForm` 首部）→ P1-07；960 高 700 下动作栏 y≈567 可见、未裁切 |
| G.8 4 方案三档折行、右侧空置 ≤48 pt | **判据自相矛盾** | 1440 = 3 列（G.3）× 4 方案 → 第二行 1 张、右侧空 2 列；这是 4 个样本在 3 列网格下的必然结果，不是实现缺陷。建议 PM 改为「卡片右缘与内容右缘对齐 / 无横向溢出」，否则 G.3 与 G.8 无法同时成立（P1-04） |
| G.9 校验行内提示 / 保存禁用 | **通过（代码）** | `liveValidationError` → 行内 Label + `isEnabled`（`:409-440`） |

### H 命令面板（P1）

| 判据 | 结果 | 证据 |
|---|---|---|
| H.1/H.2 滚轮 0 位移、背景 0 穿透 | **代码通过 / 运行时未验证** | `ScrollWheelBlocker` 在面板可见期注册 `.scrollWheel` 局部监听，`event.window === hostView.window` 时返回 `nil`（`CommandPalette.swift:376-414`）；后台无法注入滚轮（QA README 已注明 `postToPid` 对本应用无效） |
| H.3 滚动条不可见 | **通过** | `t3-palette-960x700.png`：右缘无滚动条；代码 `.scrollIndicators(.never)`（`:108`） |
| H.4 ↑↓ 遍历并露出 | **代码通过 / 未实测** | `revealSelection` 只在越出 `firstVisibleIndex…+7` 时滚动（`:259-275`）；无按键注入证据 |
| H.5 ↵ 执行 / Esc 关闭 | **代码通过** | `onSubmit` + `.onKeyPress(.escape)` |
| H.6 IME 候选不误触 | **代码通过** | `imeComposing` 读 `NSTextView.hasMarkedText()`，方向键/回车/esc 在候选态 `.ignored`（`:72-74/280-282`） |
| H.7 关闭后监听无残留 | **代码通过** | `deinit`/`isActive=false` 移除 monitor |
| H.8 提示栏文案 | **通过** | 截图「↑↓ 选择（仅键盘） · ↵ 执行 · esc 关闭」 |
| H.9 进程已退出 Toast | **通过（代码）** | 执行前校验 `store.processes`，提示 + 刷新（`:353-361`） |
| 交互一致性 | **P2** | 行 `.onHover` 仍会改写 `selectedIndex`（`:249`），与「仅键盘」提示语义冲突（P2-08） |

### J 磁盘清理（P1，安全负例为 P0 红线）

| 判据 | 结果 | 证据 |
|---|---|---|
| J.1 白名单 4 类、Caches 一级 | **通过（代码 + 单测）** | `DiskCleanupService` 根集合；`testScanClassifiesWhitelistedItemsOnly` / `testCacheDirectoryInclusion` |
| J.2 默认未勾选、引导态、扫描可取消 | **通过** | `t5-idle`（引导 + 开始扫描）、`t5-scan-stall`（已 10 s + 取消）、`t5-result-all`（全未勾选） |
| J.3 挂载 DMG 跳过/禁用 | **通过** | 截图行 `mounted-image.dmg · 已挂载 · 跳过`，复选框灰；单测 `testMountedImageIsSkippedAndNotSelectable` |
| J.4 符号链接不跟随/不可选 + 四联校验 | **通过** | 截图 `link-outside.dmg → /Users/wpc/Documents · 符号链接 · 跳过 · 0 B`；单测 `testSymbolicLinkIsSkippedWithoutFollowingTarget`、`testTrashSkipsItemDeletedAfterScan`、`testTrashRejectsItemReplacedSinceScan`、`testTrashRejectsPathOutsideWhitelist` |
| J.5 只 trashItem + 可放回 | **部分通过** | 代码只调 `trashItem`（`DiskCleanupService.swift:191-195`）；`t5-after-trash` 显示「成功 3 项，跳过 0 项 · 6.0 MB 已移入废纸篓」。**Finder「放回原处」未取证** |
| J.6 每项审计 + 局部刷新 | **部分通过** | 代码逐项 audit（含 `trashedPath`）；截图列表已刷新；审计条目未抽验 |
| J.7 无 FDA 跳过 + 去设置 + 0 弹窗/0 崩溃 | **通过（视觉）** | `t5-denied-fda-960x700.png`：横幅「部分目录需完全磁盘访问权限 · 已跳过：用户缓存」+ 去设置；无管理员弹窗 |
| J.8 单项失败不中断、汇总 | **通过** | 截图「成功 3 项，跳过 0 项」；代码 summary 逐项结果（`:448-452`） |
| J.9 二次确认 4 要素 + 同卷释放说明 | **通过** | `t5-confirm-trash`：类别/数量 3 项/估算 6.0 MB/释放时机「同卷移入废纸篓需清空废纸篓后释放可用空间」/授权说明；主按钮「移入废纸篓」 |
| J.10 清空废纸篓独立强确认 | **通过** | `t5-confirm-empty-trash`：「永久清空废纸篓？」+ 不可恢复 + 独立确认勾选；不在批量路径 |
| J.11 运行态提示 | **通过（单测）** | `testRunningAppMarksCachesAndDerivedData`；截图未含运行中样例 |
| J.12 五例负例 0 误删 | **测试通过 / 数据未归档** | 单测覆盖符号链接、挂载、只读（skip）、TOCTOU 删除/替换、白名单外；QA `diskprobe` 自检 18 条断言 PASS（README 记录，`data/disk-negative.md` 尚未生成） |
| J.13 Deny-List 19 条全拒 | **通过（单测）** | `testDenyListRejectsAllProtectedPaths`、`testScanNeverEmitsDeniedPath` |
| J.14 空态 | **通过** | `t5-empty` |
| **超时/未测披露（本轮加分项）** | **通过** | `t13-disk-960x1500-cleanup.png`：①「扫描超时，已跳过：安装包 —— 本轮没有检查完，不代表没有可清理的安装包」；②「部分类别体积未测完（扫描超时）—— 标为『未测』或『≥』，可回收合计不含未测类别」；③类别行「扫描超时 · 已跳过 · 0 项 / 未测」；确认框同步披露未测类别。三条横幅堆叠在 960 仍可读，是本轮最可信的“不撒谎”设计 |
| 危险按钮层级 | **P2** | 「全部移入废纸篓…」「清空废纸篓…」同为 `destructiveGhost`，主次靠图标/文案区分（P2-09） |

### K 清账与取证（P2）

| 判据 | 结果 | 证据 |
|---|---|---|
| K.1 960 进程/启动项截图 | **部分通过** | 有 `t3-processes-960x700.png`、`t3-launchitems-960x700.png`（中间态 v0.7.0 徽章）；v0.8.0 版 960 待补 |
| K.2 架构合计闭合 | **不通过（v0.8.0 实图）** | `R1-page-2-进程-1440x900.png`：`共 1,146 行 · arm64 1139 · x86_64 5 · 其他 0` → 合计 1,144，**差 2**；同屏 chip「全部 1,144」与分页总数 1,146 也不一致（`rows.count` 与 `store.processSummary.totalCount` 两源漂移）→ P1-06 |
| K.3 三处分页箭头 | **通过** | 进程 `50 条/页 ⌄`、接口 `12 条/页 ⌄`、审计 `20 条/页 ⌄` 三张截图均可见；`SBPagination` 自绘 `chevron.up.chevron.down` + 1 pt 边框（`:120-140`） |
| K.4 SBAppIcon LRU 注释 | **通过** | `grep -rn "LRU" Sources/MacToolboxApp/Components/SBAppIcon.swift` = 0；注释改为“降采样 + 负缓存 + 上限淘汰” |
| K.5 v0.8 ponytail-audit | **未完成** | 仓库无 v0.8 审计报告 |
| K.6 截图矩阵 960/1180/1440 × 浅/深 × 滚动态 + 代理方案 + hover | **部分完成** | v0.8.0：8 页 1440 齐 + 铭牌；**缺 960/1180 全套、深色、滚动页头、4 方案代理、hover 录屏**；hover 只有 t4 静态帧 |
| K.7 每图同名 `.txt` 铭牌 | **部分通过** | v0.8.0 的 8 张 `R1-page-*` 有铭牌（版本/构建时间/倍率/sha256）；t3/t4/t5/t13 中间态图无铭牌且徽章 v0.7.0，不得计入（P1-05） |
| K.8 Debug 注入不进 Release | **不适用（未实现）** | 全仓无 `--qa-*` 参数（P2-10）；Release 自然无注入，但 P2-6 的取证基建未交付 |

### P2 清账

| 编号 | 结果 | 证据 |
|---|---|---|
| P2-1 960 启动项 6 来源 | **通过** | `t3-launchitems-960x700.png`：降级为紧凑 `Picker（全部）`，单行、无换行/截断；`pageWidth < 880` 分支（`LaunchItemsView.swift:273-286`） |
| P2-2 语义图标 | **部分通过** | 进程截图可见 `-zsh → terminal`、`<defunct> → exclamationmark.triangle`；`gearshape.2`/`shippingbox` 仅代码（`FeatureComponents.swift:99-115`），无 daemon 行特写 |
| P2-3 单条 40 pt 信息栏 + 占位符 | **通过** | 960 进程截图：一条「共 1,136 行 · arm64 1131 · x86_64 5 · 其他 0 · 更新 06:50」+ 中分页 + 右条数；`搜索名称 / PID / 用户` 完整；旧 `statusBar` 已删（`ProcessesView.swift:358-365/476-488`） |
| P2-4 分页箭头 | **通过** | 同 K.3，3/3 |
| P2-5 LRU 注释 | **通过** | 同 K.4 |
| P2-6 Debug 注入 4 参数 | **未实现（可降级）** | `grep "qa-appearance\|qa-seed-profiles\|qa-mock-mounted-dmg\|qa-seed-audit" Sources/` = 0；深色/500 审计靠外部夹具完成 |

---

## 2. 缺陷清单（按严重级）

| ID | 级别 | 问题 | 位置 / 证据 | 必须的修复 |
|---|---|---|---|---|
| **P0-01** | blocker → **已关闭（0874153）** | 内存错误态未接线：连续 3 次采样失败无「采样异常，正在重试」、无错误胶囊、无重试；用户只看到“停在旧值” | `OverviewView.swift:159-201` 不读 `store.memorySampleHealth`；状态机与单测在 `ToolboxStore.swift:663-678` / `SystemMetricsModels.swift:98-110` | 卡片读 `store.memorySampleHealth`：`consecutiveFailures > 0` 副行显示「采样异常，正在重试」；`isDegraded` 时右上角错误胶囊 + 重试按钮（复用 `SBStatusBadge`/`SBButton`），保留上一帧数值 |
| **P0-02** | blocker → **已关闭（0874153）** | 代理编辑器 ≥1180 双栏被展开为 7 个窄列：HTTP/HTTPS/SOCKS 逐字竖排、名称框截断、PAC/忽略列表被压成窄条；960 单栏正常 | `ProxyView.swift:379-395`（`HStack { editorIdentityColumn; editorEndpointColumn }`，二者为多视图 `@ViewBuilder`，`:450-540`）；缺陷期截图 `t3-proxy-editor-1440x900.png`；修复后 `R1-page-4-代理-1440x900.png`（08:12）与 `T15-proxy-editor-1180x760.png`（t15 自采）均两栏正常；离屏探针证明 HStack 会展开多视图属性 | 让每列成为**单一子视图**：`editorIdentityColumn`/`editorEndpointColumn` 内部各包一层 `VStack(alignment:.leading, spacing: SBSpace.s3) { … }`（或返回 `Group`→仍会展开，必须用 VStack）；再验 1180/1440/1920 与 960 收起态；顺带修名称框最小宽（≥240）与勾选文案不换行 |
| **P0-03** | blocker（证据，未关闭） | 120Hz 无改造后 trace：唯一性能文档是改造前基线（四页 HTR 96–410 ms/s、最长 458 ms、明确不达标），`data/hitch.md` 缺失 → F.1/F.2 无法判定 | `docs/2026-12-20-sysbox-v08-performance.md:1-20`；`docs/qa/v08/data/` 无 hitch 文件 | t6/QA 在 0.8.0/Build 4 上按验收 §6.4 补 5 段脚本 + 基线对照，写 `data/hitch.md`；未出数前不得以“已优化”替代 |
| P1-01 | high → **已关闭（8939ac8）** | 网络接口 1440 只有 3 列（需 4）：`adaptive(minimum:280)+16` 在 1160 内容宽下 4 列需 1168 pt，差 8 pt | 已改显式列数（`NetworkInterfacesTraffic.swift:104-107`）；t17 自采 960=2 / 1180=3 / 1440=4 三档通过 | 无需再修；保留 1440 截图 |
| P1-02 | high（**未关闭**） | 内存副行 1180 落到第三层 `49.2 · 3.9 · 2.9 GB`（标签全丢）、1440 缩写为 `App 48.7 · 联动 3.9 · 压缩 2.9 GB`；8939ac8 的 `footerLineLimit: 2` 是死参数，footer 仍硬编码 `.lineLimit(1)`，`ViewThatFits` 只测单行宽度 | `T17-overview-1180x760.png`、`T17-overview-1440x900.png`；`OverviewView.swift:172/625/663-675`（grep footerLineLimit 仅 2 处定义，无使用） | 用真正 2 行布局：内存卡跳过 `ViewThatFits`，改为宽度受限的 `Text(全称).lineLimit(2).fixedSize(horizontal:false, vertical:true)`；或提供显式两行 VStack 变体并把第三层（丢标签）删掉；再用 1180/1440 截图验收 |
| P1-03 | high | 流量图验收两项未落地：B.5 文案仍「等待至少 2 个吞吐采样点…」；B.9「采集断点」全仓 0 命中（数据层无断点模型） | `NetworkInterfacesTraffic.swift:307/337`；`grep 采集断点` = 0 | 文案改为验收原文；B.9 若不可能产生断点，走 §8 裁决「不适用」；否则补断点标记与浮层文案 |
| P1-04 | high | G.8 与 G.3 自相矛盾：1440 三列 + 4 个种子方案必留 2 列空位，“右侧空置 ≤48 pt”不可达 | 截图 1440 三列 + 1 张孤卡；验收 `G.8` 原文 | PM 裁决：按“卡片右缘与内容右缘对齐、无溢出”判定；不要为了 G.8 改成 2 列（会违反 G.3） |
| P1-05 | high（证据） | 截图矩阵仍不满足 K.6/K.7：v0.8.0 只有 8 页 1440 浅色；缺 960/1180 全套、深色、滚动页头、4 方案代理、hover 录屏；中间态图（t3/t4/t5/t13）无铭牌 | 目录 + 各图铭牌 | QA 继续按 acceptance §6.2 补：深色/960/1180/滚动态/4 方案/悬停；旧图移入 `intermediate/` 并标注，避免与 0.8.0 证据混用 |
| P1-06 | high | 进程页同一条信息栏自相矛盾：`共 1,146 行` vs `arm64 1139 + x86_64 5 + 其他 0 = 1,144`（v0.8.0 实图）。原因：分页 `total` 取 `rows.count`，架构计数取 `store.processSummary`，两源发布时机不同 | `ProcessesView.swift:358-372/480-488`；`R1-page-2-进程-1440x900.png` | 同源：用 `rows` 自身统计架构（或把 `total` 改成 summary 总数），并加单测「四项相加 = 总数」；重截 1440/960 各一张 |
| P1-07 | high | 代理编辑器动作栏被移到表单字段**之前**：用户在填写前就面对「取消 / 保存方案 / 应用到 N 个服务」，与验收 G.7「底部吸底」不符，也弱化“填完再保存”的流程；1920 下右侧另有大量留白 | `T17-proxy-editor-960/1180/1440/1920` 四张；`ProxyView.swift:380-390` | 若坚持首屏可见：用 `safeAreaInset(edge:.bottom)` 做真正的吸底条（表单内部滚动），或把动作栏做成卡片右上角工具条并弱化“保存”主按钮；若接受顶部方案，需 PM 在验收 §8 明确改判 |
| P2-01 | low | 960 中间态进程筛选 chip 出现 `… 1,1…`、`Roset…` 截断（当前代码 `<800` 隐藏计数，待最终截图确认已消失） | `t3-processes-960x700.png`；`ProcessesView.swift:259-290` | 最终 960 截图确认；若仍截断，改为「全部 / 仅我的 / 高 CPU / Rosetta」无计数 |
| P2-02 | low | 内存主值 34 pt（四卡统一），PRD §8 写 26–28 pt | `DesignTokens.swift:149` | 保持四卡一致（建议追认 PRD 数字），不单改内存卡 |
| P2-03 | low | 磁盘页两个同名「开始扫描」（大文件只读扫描 / 清理扫描器），作用域不同 | `t5-idle` 截图 | 改为「扫描大文件」/「扫描可清理项」，或二级说明区分 |
| P2-04 | low | 磁盘“已挂载/符号链接”行仍显示普通禁用复选框，可发现性一般；“复制 IP”禁用态同样偏淡 | `t5-result-all` | 跳过行的复选框换成 `lock.slash`/对勾禁用的独立样式，不改变功能 |
| P2-05 | low | 设置页权限行塞入 5 行架构说明，设置页过重 | `build/screens-t10/t10-settings-permissions.png` | 设置页留 1 句 + 「查看说明」跳权限页 |
| P2-06 | low | 已缓存文件（`cachedFilesBytes`）未在内存详情展示（PRD P0-1 末句） | `grep cachedFilesBytes Sources/MacToolboxApp` = 0 | 详情面板补一行只读「已缓存文件」 |
| P2-07 | low | 首帧副行是文字「正在采样内存…」，非骨架块 | `OverviewView.swift:169` | 可保留文字；若要贴合 PRD，换 2 条 `SBSkeletonBlock` |
| P2-08 | low | 命令面板行 hover 会改写选中项，与「↑↓ 选择（仅键盘）」语义冲突；hover 跳选后 `firstVisibleIndex` 不更新 | `CommandPalette.swift:249/259-275` | hover 只做视觉高亮、不改 `selectedIndex`；或去掉“仅键盘”字样 |
| P2-09 | low | 「移入废纸篓」与「清空废纸篓」同色同权重，危险层级靠文案区分 | `t5-result-all` 页头按钮 | 清空（不可恢复）用实心/加粗危险样式，移入用 ghost |
| P2-10 | low | P2-6 Debug 注入 4 参数未实现（可降级） | `grep --qa-` 0 命中 | 可进 known issues；否则后续取证仍依赖外部夹具 |
| P2-11 | low | 管理状态中心右上两张徽章在 960 折行（“只读状态中心”落到第二行），层级略乱 | `t4-REAL-status-center-960x700.png` | 960 下只保留签名徽章，或徽章组换到副标下一行 |
| P2-12 | low | 内存降级态的可访问性提示仍是「按下查看对应模块」（`accessibilityHint` 静态），与“点击重试”语义不符；重试入口是整卡而非独立按钮 | `OverviewView.swift:696`（`.accessibilityHint`）；`0874153` diff | degraded 时把 hint 改为「按下重试内存采样」，或把 badge 做成可聚焦按钮 |
| P2-13 | low | 1920 下代理编辑器表单被 `maxWidth: 960` 限制，卡片右侧约 700 pt 留白（验收 G.6 允许最大 960，属设计取舍） | `T17-proxy-editor-1920x900.png`；`ProxyView.swift:394` | 可保持；若追求大屏平衡，右栏可加宽到 1100 或让表单居中 |

---

## 3. 通过 / 有条件 / 不通过的裁决

- **不通过（待门禁）**。`P0-01`/`P0-02` 已在 `0874153` 关闭（§0）；当前唯一 P0 是 `P0-03`（F 无改造后 trace，属证据门禁而非代码缺陷）。F 实测达标前维持该结论，不软化；出数后按验收 §7 转「通过 / 有条件」。
- `P0-02` 修复复核：1440 与 1180（自采）两栏干净、字段可读；原“逐字竖排”缺陷关闭。建议补 1920 与 960 收起态截图完成回归。
- `P0-01` 修复复核：degraded 分支已接（badge「采样异常 · 点击重试」/副行/点击刷新），正常态 AX 不变；降级态运行时截图受“无失败注入钩子”限制，代码路径闭合。
- `P0-03` 属于取证门禁，不是代码缺陷：t6/QA 补 trace 即可解除；在此之前不能声明 120Hz 达标。
- **P1（6 项）**：内存副行标签（`footerLineLimit` 死参数，1180 丢标签）、B.5/B.9、G.8 判据冲突、截图矩阵与铭牌、进程统计两源漂移、动作栏位置（顶部非底部吸底）。P1 可在 P0 解除后按“有条件通过”处理并写入 release notes。
- **P2（13 项）**：不影响结论，列遗留；其中 P2-06/P2-08/P2-12 建议顺手修。

---

## 4. 证据缺口（不伪装成通过）

| 判据 | 缺什么 | 替代证据已有什么 |
|---|---|---|
| I.1 | 活动监视器同秒 10 组表 | 公式、单测、96.0 GB 总容量；QA 已开始产出 `mem-*-ax/vmstat` 原始文件，汇总表待生成 |
| I.8 | 降级态截图（无失败注入钩子） | 核心状态机 + 单测 + degraded 分支代码（badge/副行/重试动作）；正常态 AX 值不变 |
| A.1/A.5 | 20 次点击 offset 表、键盘录屏 | 两条独立滚动路径的代码证据；QA `scrollcheck.sh`/`axv8 offset` 已就绪 |
| B.1/B.2/B.7/B.8 | 真实 hover 扫掠（后台不可产生追踪区事件） | 三张边缘静态帧 + hover 层隔离/吸附/钳制代码 |
| C.3/C.4 | displayAll signpost 与调用计数 | 代码只切内存过滤、`.transaction` 关动画；`data/pagination-displayall.md` 未生成 |
| D.6 | 取消授权负例审计条目 | 既有授权路径 + 文案 |
| E.2/E.3/E.7/E.9 | 500 条首屏/翻页时延、裁剪去重、写失败桩 | 500 条分页截图、后台串行队列代码 |
| F.1/F.2 | 改造后 4 页 + 缩放 trace | 改造前基线（不达标）+ 可见层优化代码 |
| G.5 | 拖拉窗口录屏 | 960/1180/1440 接口三档（t17 自采）+ 1920 代理编辑器 + 显式列数函数 |
| G.7 | 960 编辑器底部动作栏截图 | 代码结构（滚动区 + 区外动作栏） |
| H.1/H.2/H.4 | 滚轮/按键注入录屏 | `ScrollWheelBlocker`/IME/越界滚动代码；后台注入已证无效 |
| J.5/J.12 | Finder「放回原处」录屏、五例负例归档 | 单测 5 例 + QA diskprobe 18 条断言（README） |

---

## 5. 本轮不做

- 不改 `Sources/**`、不构建、不 commit、不碰 `.agent-teams/`。
- 不评核心层并发/磁盘安全实现细节（归 backend/senior），不重复 t6 的性能数值结论（只核验证据是否存在）。
- 不把 v0.7.0 徽章的中间态截图当发版证据；不在本报告里替 QA 生成数据文件。
