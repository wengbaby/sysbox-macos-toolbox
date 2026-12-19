# QA v0.8 复跑清单（t8）

> 判据文本摘自 [v0.8 验收矩阵](../../2026-12-20-sysbox-v08-acceptance.md)（US-01…US-11 + P2 + G1–G6），
> 方法/证据列由 QA 编写。**实现未落地前不执行**；执行约束与工具见 [README](README.md)。
> 后台不可验证项固定标「未验证」，不折算 PASS（清单见 README「后台不可验证项」）。

## 0. 前置

```bash
git log --oneline -3                       # 记录被测提交
/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist   # 必须 0.8.0
bash docs/qa/v08/harness/selfcheck.sh      # 工具链自检
swiftc -O -o /tmp/sbaxv8 docs/qa/v08/harness/axv8/main.swift
bash scripts/build_app.sh && open -g build/MacToolbox.app
```

## 1. 执行顺序

1. **G1/G2** `gate.sh`（构建/测试/打包/DMG，warning=0）
2. **基底** `dump-pages.sh`（8 页 dump+截图）→ `smoke.sh`（冒烟/崩溃）
3. **逐项** 下表 I→A→B→C→D→E→F→G→H→J→K→P2；数值项每项 3 次取中位
4. **磁盘夹具** `diskfix.sh create` → App 操作 → `diskfix.sh verify` → `diskfix.sh clean`
5. **收口** 证据清单核对 → 报告（仅 captain 放行后写 `docs/qa-v08-report.md`）

## US-01 内存口径（I）

总览内存主值/三项 vs 活动监视器与 vm_stat；同秒采集。

| 判据 | 要求（摘） | 容差 | 复跑方法/命令 | 证据 | 后台 |
| --- | --- | --- | --- | --- | --- |
| **I.1** | 主值 = App + Wired + Compressed，与活动监视器「已使用内存」同秒对比，静置办公与高负载（Docker/编译）两工况各 10 组 | 每组四项（主值 + 3 明细）差值均 ≤ 0.2 GB | `memcheck.sh idle 10` + `memcheck.sh load 10` + `amcmp.py`（同秒四值对照） | `data/memory-am-compare.md` | 可 |
| **I.2** | 副行三项齐全且同屏：App 内存 / 联动内存 / 被压缩，各带 1 位小数与 GB | 960 窗下不折行、不截断 | `shots.sh US01-overview 960 700` + `geom8.py frames --needle 内存` | `shots/US01-overview-960x700-light.png` | 可 |
| **I.3** | 页大小动态取 host_page_size（M2 Max = 16384），内存读取路径无 4096 硬编码 | grep 命中 0 | `grep -rn "4096" Sources/MacToolboxCore/Services/SystemMetricsReader.swift`（应无输出） | `logs/grep-hardcode-4096.txt` | 可 |
| **I.4** | appBytes = max(0, internal − purgeable) × pageSize，构造 internal < purgeable 输入不为巨大值 | 单测通过 | `swift test --filter MemorySnapshot`（下溢防护单测，G2 新增第 1 组） | `logs/test.log` | 可 |
| **I.5** | 内部一致性：usedBytes == app + wired + compressed；UI 主值 = 三项之和；总览/菜单栏/详情共用同一 reader | 误差 0 / 单测 | 单测 + `axv8 dump 16` 主值与三项之和核对 | `logs/test.log`、`data/mem-*-ax.txt` | 可 |
| **I.6** | cachedFilesBytes（external + purgeable）只出现在详情，不进主值；主值不回落为 active 口径 | 代码审查 + 主值 ≤ 总容量 | 代码审查（cachedFiles 只在详情）+ 主值 ≤ 总量断言 | `data/memory-am-compare.md` | 可 |
| **I.7** | 首帧未采样时显示 — / 96.0 GB + 骨架副行，不出现 0.0 GB | 冷启动首帧截图 | 冷启动后立即 `shots.sh`（首帧 `— / 96.0 GB`） | `shots/US01-firstframe-*.png` | 可 |
| **I.8** | 连续 3 次 host_statistics64 失败：保留上一帧 + 副行「采样异常，正在重试」；第 3 次后错误胶囊 + 重试按钮 | 状态机单测 + 文案截图（Debug 注入或桩） | 桩/单测（连续 3 次失败状态机）+ 文案截图 | `logs/test.log`、截图 | 可 |
| **I.9** | 单位按 1024³ 格式化 1 位小数标 GB；总容量与 hw.memsize 一致（验收机 96.0 GB 不变） | 精确 | `memcheck.py` 校 total 与 `hw.memsize/1024³` | `data/mem-*-vmstat.txt` | 可 |

## US-02 进程点击不跳滚（A）

AXPress 等价点按 20 行；`axv8 offset` 读 AXScrollBar 值 + 首行。

| 判据 | 要求（摘） | 容差 | 复跑方法/命令 | 证据 | 后台 |
| --- | --- | --- | --- | --- | --- |
| **A.1** | 50 条/页中部与底部连续点击 20 次不同行（含首次打开、切换检查器、点已选中行），滚动条 AXValue 变化 | = 0（20/20） | `scrollcheck.sh 20`（AXPress 等价点按 + Δy）；`axv8 offset` 前后滚动值 | `data/scrollcheck-*.md`、`data/frames-scroll.csv` | 可 |
| **A.2** | 检查器打开前后，表格主区宽度差 = 0（覆盖式）或列宽与滚动偏移均不变（分栏式） | 0 pt | 检查器开/关前后 `axv8 rects` 主表宽度与列宽对比 | `data/frames-scroll.csv` | 可 |
| **A.3** | 命令面板选中跨页进程（目标在第 3 页）→ 自动切页并滚入可视区 | 10/10 成功 | `axv8 press "命令面板"` → 执行跨页结果 → `offset` 校验翻页与可见 | `data/offset-crosspage.md` | 部分（AXPress 可点，居中滚动需真实选中） |
| **A.4** | 总览 Top 5 点击跳转同 A.3 | 10/10 成功 | 总览 Top5 `axv8 press` → 进程页 `offset` 校验 | `data/offset-top5.md` | 部分 |
| **A.5** | 键盘 ↑↓ 在可视区内移动 10 行，滚动偏移变化 = 0；越出可视区才滚动，且幅度 ≤ 1 行高 | 精确 | 后台键盘不可注入 → 代码审查 + 记未验证 | 代码链接（onKeyPress/scrollTo） | 未验证（键盘注入无效） |
| **A.6** | 翻页 / 搜索 / 筛选 / 改每页条数后，选中态不被滚动；selectedPID 清空与否按现有语义，但不得触发 scrollTo | 代码审查 + 录屏 | 翻页/搜索/筛选后 `axv8 offset` 对比 + 代码审查（无 scrollTo） | `data/scrollcheck-*.md` | 可 |
| **A.7** | 选中进程退出 → 检查器顶部「进程已退出（PID xxxx）」、终止/处置按钮 disabled、保留只读字段、列表不跳 | 文案 + 状态 | 构造进程退出（启动 `sleep` 后终止）→ 检查器文案 dump | `data/ax-exited.txt` | 可 |
| **A.8** | 搜索无匹配 → 空态 + 清除筛选，检查器自动收起 | 可复现 | `axv8 settext` 无匹配串 → dump 空态 + 清除筛选按钮 | `data/ax-empty.txt` | 可 |

## US-03 流量 Tooltip（B）

后台只能尝试定向 hover；失效即记未验证，以代码审查替代。

| 判据 | 要求（摘） | 容差 | 复跑方法/命令 | 证据 | 后台 |
| --- | --- | --- | --- | --- | --- |
| **B.1** | 左/中/右边缘横向往返悬停 10 s，跨 ≥ 5 次 2s 采样刷新，浮层消失次数 | = 0 | `hovercheck.py --duration 10`（注入 mouseMoved；无效则未验证） | `data/hover-b.md` | 未验证（hover 注入） |
| **B.2** | 逐帧检查录屏：不得出现「可见 → 不可见 → 可见」的闪断 | 闪烁帧 = 0 | 同上：present→absent 转换计数 = 0 | `data/hover-b.md` | 未验证 |
| **B.3** | 浮层四边始终在卡片 bounds 内；锚点 x/plotWidth > 0.70 时翻到竖线左侧 | 溢出像素 = 0 | `geom8.py inside --outer <卡片> --inner <浮层文本>` | `data/hover-b.md` | 可 |
| **B.4** | 浮层显示时间/Rx/Tx 与该刻最近采样点一致（与数据源同刻对照，按显示精度） | 一致 | 浮层数值 vs 采样数组（代码审查 + 同刻截图） | `shots/US03-traffic-hover.png` | 未验证 |
| **B.5** | 采样点 < 2：显示「正在采集流量样本…」且不绘制浮层 | 可复现 | 冷启动 < 2 点截图 `正在采集流量样本…` | `shots/US03-traffic-empty.png` | 可 |
| **B.6** | 60 s / 5 min 切换后立即悬停：不越界、不崩、不指向空点（索引钳制/重置） | 各切 5 次 | `axv8 press 60 s`/`5 min` ×5 → hover + dump | `data/hover-window.md` | 可 |
| **B.7** | 鼠标移出图区：浮层与竖线立即消失，无残留 | 录屏 | `hovercheck.py` 结束后 `findtext` = 0（移出图区） | `data/hover-b.md` | 未验证 |
| **B.8** | 悬停期间主线程无 ≥ 16 ms 单次阻塞（与 F 共用 trace） | ≤ 16 ms | `perf4.sh` trace 主线程最长段 | `data/hitch.md` | 部分 |
| **B.9** | 断点区间悬停：浮层标「采集断点」且不画圆点 | 可复现 | 代码审查（断点分支）+ 截图（桩） | 代码链接 | 可 |

## US-04 网络接口分页（C）

12/24/全部、displayAll 解耦、排序、空态/错误态。

| 判据 | 要求（摘） | 容差 | 复跑方法/命令 | 证据 | 后台 |
| --- | --- | --- | --- | --- | --- |
| **C.1** | 默认 12 条/页；选项 12 / 24 / 全部；单页卡片数 ≤ pageSize | 精确（AX 计数） | `pagecheck.sh 接口默认 <needle> 12` + `axv8 press` 切 24/全部 | `data/pagination-displayall.md` | 可 |
| **C.2** | 12 条在三种列数下均满页无孤儿：960→2 列×6 行、1180→3 列×4 行、1440→4 列×3 行 | 每档截图 | `shots.sh` 960/1180/1440 + `geom8.py columns --expect 2/3/4` | `shots/C2-interfaces-*.png` | 可 |
| **C.3** | 切换 displayAll 10 次，主线程单次阻塞 | < 16 ms（目标 ≤ 8.33） | `timed.sh displayAll <needle> <expect> 10`（上界）+ signpost | `data/pagination-displayall.md` | 可 |
| **C.4** | 切换 displayAll 不重调 getifaddrs：10 次后调用计数增量 = 0 | = 0 | 代码审查 + 调用计数埋点日志（若有） | `logs/grep-c4.txt` | 可 |
| **C.5** | 切换后回到第 1 页；第 2 页关掉 displayAll 时页码钳制不越界 | 100% | 第 2 页关 displayAll → `pagecheck`/dump 页码 | `data/pagination-displayall.md` | 可 |
| **C.6** | 切换期间无卡片逐个位移/淡入（.transaction 关动画） | 录屏无飞入 | `.transaction` 代码审查 + 切换后 100ms 采样 frames | 代码链接 | 部分（动画采样） |
| **C.7** | 六档稳定排序：默认路由 → 有 IP 已连接 → VPN 有 IP → 其他已连接 → Up · 无 IP → Down；同一快照渲 3 次顺序一致 | 3/3 | dump 排序 3 次比对顺序 | `data/sort-3x.txt` | 可 |
| **C.8** | IPv6 长地址 hover 显示完整值；点击可复制（剪贴板校验） | 可复现 | IPv6 长地址 hover/复制（后台 hover 不可 → 代码审查 + 未验证） | 代码链接 | 未验证（hover） |
| **C.9** | 空态：displayAll = false 且无有 IP 接口 → 未发现活跃有 IP 接口 + 显示全部接口 按钮 | 可复现 | 空态截图（无活跃有 IP 接口） | `shots/C9-empty.png` | 可 |
| **C.10** | getifaddrs 失败：保留上次接口集合 + 副栏警告条 + 重试 | 桩注入 | 桩注入 getifaddrs 失败 + 截图 | `data/ax-ifaddrs-fail.txt` | 可 |
| **C.11** | 接口总数与同日 v0.7 同机快照一致（差 = 0）；默认折叠集合语义不变 | 差 0 | 接口总数与 v0.7 同机快照对比 | `data/interfaces-count.md` | 可 |

## US-05 授权状态中心（D）

权限页 dump + 自检按钮；全仓 grep 焦虑语归零。

| 判据 | 要求（摘） | 容差 | 复跑方法/命令 | 证据 | 后台 |
| --- | --- | --- | --- | --- | --- |
| **D.1** | 卡片标题「系统权限与授权模式」，副标含「系统授权对话框模式 · 未部署持久化 Helper」；全仓 grep「过渡态 · 未安装」「管理员助手（SMAppService）」命中 = 0；设置页同步改名 | 命中 0 | `grep -rn "过渡态 · 未安装\|管理员助手（SMAppService）" Sources` → 0；`axv8 dump` 卡片标题 | `logs/grep-d1.txt`、`shots/US05-*` | 可 |
| **D.2** | 自检矩阵 5 项齐全：当前账户角色 / 定位服务 / 完全磁盘访问 / 签名形态 / 受控写入通道；每项有状态值 | 5/5 | `axv8 dump` 自检矩阵 5 项 | `data/ax-access-matrix.txt` | 可 |
| **D.3** | 运行授权自检 可点，点击后 checkedAt 变化（前后截图时间戳不同），不阻塞 UI | 可复现 | `axv8 press "运行授权自检"` 前后 dump `checkedAt` | `data/ax-access-selfcheck.txt` | 可 |
| **D.4** | 首次启动后台自检一次，期间显示「检测中…」；1 s 内可切页（不阻塞） | 可复现 | 首启 1 s 内 AXPress 切页成功 + `检测中…` 截图 | `shots/US05-detect.png` | 可 |
| **D.5** | 能力分级表 4 档齐全：只读（免授权）/ 用户级写入（应用内预确认）/ 系统级写入（每次系统授权对话框，不缓存凭据）/ 禁止项（PID 0/1、kernel_task、WindowServer、/System） | 4/4 + 禁止项 4 例 | dump 能力分级表 4 档 + 禁止项 4 例 | `data/ax-access-matrix.txt` | 可 |
| **D.6** | 用户取消系统授权：记「已取消」+ 写审计 + 不弹二次报错 + 不静默失败 | 负例 1 次 | 负例：取消系统授权 → 审计含「已取消」（需前台点弹窗，否则记未验证） | 审计导出 | 未验证（系统弹窗交互） |
| **D.7** | 签名形态判定与实际构建一致（ad-hoc → adHocLocal；Developer ID → developerID，用桩证明分支） | 单测 + 实机值 | `swift test --filter SigningProfile`（ad-hoc/Developer ID 桩） | `logs/test.log` | 可 |
| **D.8** | 全应用无「待安装 / 未安装 / 过渡态」焦虑语；说明文字含「为什么不做」与「何时升级（拿到 Developer ID + 公证）」两句 | 文案审查 | 文案审查 grep + dump（含「为什么不做」「何时升级」） | `logs/grep-d8.txt` | 可 |
| **D.9** | 不出现任何 daemon 安装/卸载入口，不出现「批准后台项」引导 | 截图审查 | 截图审查无 daemon 安装/批准后台项入口 | `shots/US05-*` | 可 |

## US-06 审计分页（E）

20/50/100、500 条 seed、展开详情、异步刷盘。

| 判据 | 要求（摘） | 容差 | 复跑方法/命令 | 证据 | 后台 |
| --- | --- | --- | --- | --- | --- |
| **E.1** | 默认 20 条/页；选项 20 / 50 / 100；按时间戳倒序；单页行数 ≤ pageSize | 精确（AX 计数） | `pagecheck.sh 审计 <needle> 20`（20/50/100） | `data/audit-500.md` | 可 |
| **E.2** | 灌 500 条 JSONL 后首屏渲染（进入页 → 首帧完成） | ≤ 50 ms（10 次 P95） | `--qa-seed-audit 500` 启动 → `timed.sh` 进页首帧 10 次 P95 | `data/audit-500.md` | 可 |
| **E.3** | 翻页 / 筛选 / 搜索响应 | ≤ 16 ms（各 10 次 P95，目标 ≤ 8.33） | `timed.sh` 翻页/筛选/搜索 各 10 次 + signpost | `data/audit-500.md`、`data/signpost-*.txt` | 可 |
| **E.4** | 筛选或搜索变化 → 回第 1 页；页码越界自动钳制 | 100% | 筛选/搜索后 `offset`/页码 dump；越界钳制 | `data/audit-500.md` | 可 |
| **E.5** | 点击行展开：完整目标路径（可复制）+ 变更前后摘要 + 执行耗时 + 回滚按钮（仅「可回滚且未回滚」enabled，否则为只读标签） | 4/4 | `axv8 press` 行展开 → dump 完整路径/摘要/耗时/回滚按钮 | `data/ax-audit-expand.txt` | 可 |
| **E.6** | JSONL 追加与 500 条滚动裁剪在后台串行队列；主线程无写文件 | 代码审查 + I/O trace | 代码审查（后台串行队列）+ I/O trace 段 | 代码链接 | 可 |
| **E.7** | 500 条裁剪发生时打开第 2 页：按 id 去重，无重复行、页码不越界 | 可复现 | 500 条裁剪时开第 2 页 → 去重/页码 | `data/audit-500.md` | 可 |
| **E.8** | 空态两种：「暂无操作审计记录」/「没有符合条件的记录 + 重置筛选」 | 各 1 张 | 空态两图（无记录/无筛选结果） | `shots/E8-*.png` | 可 |
| **E.9** | JSONL 不可写：内存会话保留 + 栏头「持久化写入受限（仅当前会话保留）」，业务操作不阻塞 | 桩注入 | 桩：JSONL 只读 → 栏头提示 + 业务不阻塞 | `data/ax-audit-readonly.txt` | 可 |
| **E.10** | 导出 JSONL / 清除日志 / 模块与结果筛选全部回归通过 | 全绿 | 导出/清除/模块与结果筛选回归 | `data/audit-500.md` | 可 |

## US-07 120Hz 门禁（F）

xctrace hitches + signpost；滚动/拖拽后台不可触发。

| 判据 | 要求（摘） | 容差 | 复跑方法/命令 | 证据 | 后台 |
| --- | --- | --- | --- | --- | --- |
| **F.1** | 4 页各滚动 5 s：单帧 P95 ≤ 10 ms、无单次主线程卡死 ≥ 100 ms、HTR ≤ 5 ms/s（目标 < 2） | 每页 3 次取中位 | `perf4.sh <页>-滚动 9 <页>`（`axv8 scrollsteps` 驱动，各 3 次取中位） | `data/hitch.md`、`data/hitch-*.xml` | 可（注入滚动，非真实触控板） |
| **F.2** | 主窗口 960×700 → 1440×900 连续拖拉 5 s：同 F.1 三项 | 3 次取中位 | `perf4.sh resize 9`（跳变改窗 + 切页；真实连续拖拉未验证） | `data/hitch.md` | 部分（真实拖拽未验证） |
| **F.3** | PRD §6.2 的五段固定脚本全部录制，同一机器同一构建 | 5/5 | PRD §6.2 五段脚本逐段录制 | `data/hitch.md` + traces | 可 |
| **F.4** | 改造前基线已录制并与改造后同脚本对比；基线数据入 data/ | 存在且可比 | 引用 `docs/2026-12-20-sysbox-v08-performance.md` §3 基线；perf4.sh 同口径复测 | `data/hitch.md`、性能报告 §3 | 可 |
| **F.5** | 主线程无 proc_pidpath / NSWorkspace.icon / 文件写：Time Profiler 主线程调用树可证 | 命中 0 | Time Profiler 主线程调用树（xctrace 导出）+ 代码审查 | trace 段 | 部分（trace 人工） |
| **F.6** | SBAppIcon 按「显示尺寸 × backingScaleFactor」降采样缓存 + 无图标负缓存；同一进程滚 10 次，磁盘读计数增量 = 0 | 增量 0 | 代码审查（降采样/负缓存）+ 滚 10 次磁盘读计数（fs_usage） | `logs/grep-f6.txt` | 可 |
| **F.7** | 停留在审计页时，进程页 body 评估次数 = 0（2s 采样不穿透） | = 0 | body 评估计数埋点（若有）+ 代码审查 | 代码链接 | 可 |
| **F.8** | 8 个非核心页有基线数据（不设通过线） | 8/8 存在 | 8 非核心页基线数据 | `data/hitch.md` | 可 |
| **F.9** | footprint 回归：≤ v0.7 基线 111 MB × 1.10 ≈ 122 MB | ≤ 123 MB | `ps -o rss= -p <pid>` 前后 3 次中位 ≤123 MB | `data/footprint.md` | 可 |
| **F.10** | 卡片阴影改 1pt 边框若实施，视觉复核通过（层级辨识不下降） | UI verdict pass | UI 复核（设计侧给出） | `docs/design-review-v08.md` | 可 |

## US-08 代理响应式（G）

960/1180/1440/1920 列数与编辑器包含性。

| 判据 | 要求（摘） | 容差 | 复跑方法/命令 | 证据 | 后台 |
| --- | --- | --- | --- | --- | --- |
| **G.1** | 960 展开（内容宽 728 / 卡片区 680）→ 2 列，单卡 ≥ 320pt | 精确 | 960 展开：`geom8.py columns --expect 2`（单卡 ≥320pt） | `shots/US08-proxy-profiles-960x700-light.png` | 可 |
| **G.2** | 1180 展开（900）→ 2 列；1180 侧栏收起（1068）→ 3 列 | 精确 | 1180 展开 2 列 / 收起 3 列：`geom8.py columns --expect 2|3` | `shots/US08-proxy-1180x760-*` | 可 |
| **G.3** | 1440 展开（1160）→ 3 列 | 精确 | 1440 展开 3 列 | `shots/US08-proxy-profiles-1440x900-light.png` | 可 |
| **G.4** | 1920 展开（1640）→ 3–4 列，不得 ≥ 5 列（列数必须封顶 4） | 精确 | 1920：`axv8 frame 1920 900` + columns ≤4（超屏时截窗证据） | `data/frames-proxy.csv` | 部分（1920 超屏） |
| **G.5** | 任意宽度连续拖拉：列数 ∈ {2,3,4}，不出现单列、不出现 5 列、无逐卡闪跳 | 录屏 | 连续拖拉不可后台 → 三档 + 列数单测；记未验证 | `logs/test.log` | 未验证（真实拖拽） |
| **G.6** | 编辑器 960 → 单栏（宽 = 容器宽，无横向滚动条）；≥ 1180 → 双栏（最大 820 / 960） | 精确 | 编辑方案 960 单栏 / 1440 双栏：`geom8.py inside` + dump | `shots/US08-proxy-editor-*` | 可 |
| **G.7** | 底部「取消 / 保存」吸底可见，最小窗 700 高下不裁切；表单内部可滚 | 960 截图 | 960×700 编辑器截图：取消/保存吸底可见 | `shots/US08-proxy-editor-960x700.png` | 可 |
| **G.8** | 注入 4 个种子方案后，三档截图卡片无缝折行，右侧空置 ≤ 48pt | ≤ 48pt | `--qa-seed-profiles 4` → 三档截图；右空置 ≤48pt（frames 计算） | `shots/US08-proxy-seed4-*` | 可 |
| **G.9** | 主机/端口校验失败行内提示 + 保存 disabled；写入系统代理失败回滚快照并显示原因（回归） | 可复现 | 主机/端口校验行内提示 + 保存 disabled；回滚回归截图 | `data/ax-proxy-validate.txt` | 可 |

## US-09 命令面板（H）

滚轮/键盘/IME——后台注入无效，以代码审查 + 像素差旁证。

| 判据 | 要求（摘） | 容差 | 复跑方法/命令 | 证据 | 后台 |
| --- | --- | --- | --- | --- | --- |
| **H.1** | 21+ 结果下滚轮 / 双指滑 10 次：列表位移 | = 0 pt | `palettetest.sh`（滚轮注入无效 → 代码审查替代） | `data/palette-wheel.md` | 未验证（滚轮注入无效） |
| **H.2** | 同时背景页位移 | = 0 pt（穿透 0） | `palettetest.sh`：面板打开时背景 rows 前后对比 | `data/palette-wheel.md` | 未验证 |
| **H.3** | 垂直滚动条不可见 | 截图右侧无滚动条像素 | `axv8 scrollpos` 面板内无 AXScrollBar + 截图右侧无滚动条 | `shots/PAL-open.png` | 可 |
| **H.4** | ↑↓ 从首项到尾项再回到首项，可遍历全部结果；选中行自动露在可视区 | 全遍历 | `palettetest.sh` 截图区域像素差（部分验证） | `shots/PAL-*-down.png` | 部分（截图像素差） |
| **H.5** | ↵ 执行选中项、Esc 关闭 | 可复现 | `axv8 press` 首结果执行 + `findtext 命令面板` 关确认 | `data/palette-wheel.md` | 可 |
| **H.6** | 中文拼音候选态下 ↑↓ / ↵ 交回输入法：面板不移动、不执行 | 误触发 = 0 | IME 候选态需前台 → 代码审查 hasMarkedText + 记未验证 | 代码链接 | 未验证（IME） |
| **H.7** | 面板关闭 10 次后，背景页滚轮恢复正常（监听器无残留） | 10/10 | 开/关 10 次后 `axv8 scrollpos` 背景滚动值恢复（AXPress 路径） | `data/palette-wheel.md` | 可 |
| **H.8** | 键盘提示栏含「↑↓ 选择（仅键盘）」 | 文案存在 | dump 键盘提示栏文案「↑↓ 选择（仅键盘）」 | `data/ax-palette-hint.txt` | 可 |
| **H.9** | 回车瞬间目标进程已退出 → Toast「目标进程已退出」+ 结果自动刷新 | 可复现 | 目标进程退出后回车 → Toast 文案（需构造退出；桩/代码审查） | `shots/H9-toast.png` | 可 |

## US-10 磁盘清理（J）

夹具 create→扫描/删除→verify→clean；五例零误删。

**本机环境异常（必须先读）**：`~/Downloads` 的 readdir/lstat 会无限阻塞（实测 `ls -f` >8 s、`du -sh` >60 s、
`python os.listdir` >60 s），t5/t12 已复现。因此：
- UI 扫描的 `installers` 类别在本机**必然**「扫描超时 · 已跳过」（这本身是 J.2/错误态的合格证据，t12 用例如下）；
- **J.3 / J.4 / J.5 / J.12 的主证据改用注入根探针** `diskprobe/main.swift`：`DiskCleanupService(roots:)`
  指向 `/tmp` 夹具，跑同一份生产代码（真实 `find`/`du`、真实 `hdiutil` 挂载检测、真实 `trashItem`）。
  报告中必须标注「注入根探针，非 UI 点击」；UI 侧只验「超时跳过 / 无假数据 / 可取消」。
- **裁决（captain 2026-12-20）**：注入根探针可作为 G5/J.12 证据（标注「非 UI 点击，同一生产代码/真实子进程/trashItem」）；
  本机 Downloads 卡死属环境事实，UI「扫描超时已跳过」即正确降级；P2-6 `--qa-*` 缺失时降级为代码审查。
- t12 已修「永远扫描中」：总耗时上界 = 4×rootTimeout(2.5 s) + `du` sizingTimeout(6 s) + hdiutil 3 s；
  `timedOutCategories` / `unsizedCategories` 为新增结果字段，UI 显示「扫描超时，已跳过」与「未测」。

**J 复跑步骤**（顺序）
1. `diskfix.sh create`（~/Downloads 夹具仅用于 UI 超时观察；探针用 /tmp 夹具）
2. `diskprobe/main.swift` 编译运行 → `data/disk-negative.md`（J.3/J.4/J.5/J.12/J.13）
3. UI：`axv8 press 开始扫描` → 观察 `扫描中… 已 N s` 与 `取消`；≤ ~22 s 出现「扫描超时，已跳过：安装包」；
   `axv8 findtext "需完全磁盘访问权限"`（无 FDA 时）；`未发现可清理白名单文件` 空态；
4. `diskfix.sh verify` → `diskfix.sh clean`

| 判据 | 要求（摘） | 容差 | 复跑方法/命令 | 证据 | 后台 |
| --- | --- | --- | --- | --- | --- |
| **J.1** | 白名单精确 4 类（见裁决 A2）；~/Library/Caches 只枚举一级子目录、不递归；DerivedData 只 DerivedData/* | 精确 | 代码审查白名单 4 类 + Deny-List 19 条单测 | `logs/test.log` | 可 |
| **J.2** | 默认全部未勾选；未扫描前为引导态 + 开始扫描；扫描中可取消 | 可复现 | `axv8 press 开始扫描` → findtext `扫描中`/`取消`；≤22 s 结束；截图 | `shots/US10-disk-scanning.png`、`data/ax-disk-scan.txt` | 可 |
| **J.3** | 挂载的 .dmg/.iso 扫描命中 →「已挂载 · 跳过」+ 复选框 disabled | 1 例真实挂载 | `/tmp/sbv08disk`（注入根：真 DMG 挂载）+ UI 观察 installers 超时 | `data/disk-negative.md`、`shots/US10-disk-timeout.png` | 可 |
| **J.4** | 符号链接：不跟随、不计子项体积、不可勾选；删除前四联校验（canonical 前缀 / 非符号链接 / fileResourceIdentifier 未变 / 不在最新挂载集） | 四联均落码 + 负例 | `/tmp/sbv08disk`：link-file.dmg / link-dir.dmg → `symbolicLink` 且不可选 | `data/disk-negative.md` | 可 |
| **J.5** | 批量路径只调 trashItem；抽 5 项实测废纸篓可见且 Finder「放回原处」可用 | 5/5 | 探针真 `trashItem`（1 夹具）验证废纸篓路径；UI 批量受 Downloads 阻塞，记部分 | `data/disk-negative.md` | 部分（Finder 放回原处人工） |
| **J.6** | 每项一条审计（原路径 + 废纸篓路径 + 结果 + 耗时）；执行后列表与磁盘摘要局部刷新 | 条目数 = 项数 | 审计导出含 sourcePath/trashedURLPath/结果/耗时；条目数 = 项数 | 审计 JSONL | 可 |
| **J.7** | 无 FDA 访问 ~/.Trash：优雅跳过 + 行内「需完全磁盘访问权限」+ 去设置；全流程 0 管理员授权弹窗、0 崩溃 | 0/0 | UI 无 FDA：`findtext 需完全磁盘访问权限` + `去设置`；0 崩溃/0 管理员弹窗 | `shots/US10-disk-fda.png` | 可 |
| **J.8** | 单项失败不中断：汇总「成功 N 项，跳过 M 项」 | 可复现 | 单测/桩（单项失败汇总）+ UI 文案 | `logs/test.log` | 可 |
| **J.9** | 二次确认框含类别 / 数量 / 估算大小 + 「同卷移入废纸篓需清空废纸篓后释放可用空间」 | 文案存在 | 二次确认 SBImpactItem：类别/数量/估算/释放时机 | `shots/US10-disk-confirm.png` | 可 |
| **J.10** | 「清空废纸篓…」为独立按钮、独立强确认（明示不可恢复）、独立审计；不出现在批量路径 | 精确 | `清空废纸篓…` 独立按钮 + 强确认；探针断言 trash 类不可勾选 | `shots/US10-trash-empty.png`、`data/disk-negative.md` | 可 |
| **J.11** | 运行态提示：Xcode 在跑 → DerivedData 行提示；缓存子目录对应 bundle 在跑 → 标「应用运行中」 | 2 例 | 代码审查 runningBundleIDs + 2 例 UI 截图（Xcode 运行 / 缓存 bundle 运行） | `shots/US10-disk-running.png` | 可 |
| **J.12** | 五例负例零误删：符号链接指向外部目录 / 挂载 DMG / 只读目录 / 已被他人删除（TOCTOU）/ 父目录被替换 → 目标目录文件数不变 | 0 误删 | 探针：mount/symlink/TOCTOU/外部 hash 不变；只读目录/父目录替换见单测 | `data/disk-negative.md` | 可 |
| **J.13** | Deny-List 硬校验：/System、/usr、/bin、/Applications、~/Documents、~/Desktop、~/Pictures、~/Movies、~/Library/Keychains、Mail、Messag… | 单测全拒 | `swift test --filter DenyList` + 探针运行时 `outsideWhitelist` | `logs/test.log`、`data/disk-negative.md` | 可 |
| **J.14** | 空态「未发现可清理白名单文件」 | 截图 | 空态截图（注入根全空） | `shots/US10-disk-empty.png` | 可 |

## US-11 清账与取证（K）

截图矩阵/铭牌/grep/架构闭合/Ponytail。

| 判据 | 要求（摘） | 容差 | 复跑方法/命令 | 证据 | 后台 |
| --- | --- | --- | --- | --- | --- |
| **K.1** | 960×700 下进程页与启动项页截图齐全（v0.7 缺失项） | 各 1 张起 | `shots.sh US11-processes|launchitems 960 700` | `shots/K1-*.png` | 可 |
| **K.2** | 架构合计闭合：arm64 + x86_64 + 未知 = 总数，差额 | = 0 | dump 架构统计 + `swift test --filter Architecture` | `data/frames-arch.csv` | 可 |
| **K.3** | 三处分页条数菜单箭头可见（进程 25/50/100、接口 12/24/全部、审计 20/50/100） | 3/3 截图 | 三处分页箭头特写截图 | `shots/K3-pagination-*.png` | 可 |
| **K.4** | SBAppIcon 内旧 LRU 注释检索命中 | = 0 | `grep -rn "LRU" Sources/MacToolboxApp/Components/SBAppIcon.swift` → 0 | `logs/grep-lru.txt` | 可 |
| **K.5** | ponytail-audit 无未决 P0/P1 | 报告存在且 P0/P1 = 0 | Ponytail 复审报告 P0/P1 = 0 | `docs/2026-12-20-*ponytail*.md` | 可 |
| **K.6** | 截图矩阵：960/1180/1440 × 浅/深 × 滚动态，加有方案代理页、流量悬停中态 | 覆盖矩阵 | 960/1180/1440 × 浅/深 × 滚动态 + 有方案代理 + 悬停中态 | `shots/` 矩阵 | 可 |
| **K.7** | 每张截图配同名 .txt 铭牌（版本 / 构建时间 / 窗宽 / 侧栏态 / 是否 Debug 注入） | 100% | 每张截图 `plate.sh` 铭牌 100% | `shots/*.txt` | 可 |
| **K.8** | Debug 注入不进入 Release：Release 包内检索注入参数命中 = 0 | = 0 | Release 二进制 grep `--qa-` → 0 | `logs/grep-release-qa.txt` | 可 |

## P2 清账（P2-1…P2-6）

分段降级、语义图标、单条信息栏、箭头、注释、Debug 注入。
**档位**：P2-3/P2-4/P2-5 为必修；P2-1/P2-2/P2-6 可降级（acceptance §5）。

| 判据 | 要求（摘） | 容差 | 复跑方法/命令 | 证据 | 后台 |
| --- | --- | --- | --- | --- | --- |
| **P2-1** | 960 最小窗启动项 6 来源分段：降级为横向可滚胶囊（带渐隐边缘）或紧凑 Picker；6 个来源单行可读，禁止标签折两行 | 无换行像素；6 项全可达 | `shots.sh P21-launchitems 960 700` + `axv8 dump` 六来源单行 | `shots/P21-launchitems-960x700-light.png` | 可 |
| **P2-2** | 语义图标映射：-zsh → terminal；<defunct> → exclamationmark.triangle；系统 daemon/agent → gearshape.2；XPC/Helper → shippingbox；统一 1… | 18×18 ±0.5 | `icons.py`（v0.7 复用）+ `axv8 dump` 行图标 + 代码审查负缓存 | `data/frames-icons.csv`、`shots/P22-processes-1440x900.png` | 可 |
| **P2-3** | 进程页底部合并为一条 40pt 信息栏：左（总数 + 架构闭合 + 上次更新）/ 中（分页）/ 右（每页条数）；重复统计行 = 0；搜索框占位符改「搜索名称 / PID / 用户」，960 下不截断 | 行数 = 1；高度 ≤ 40pt | `axv8 dump` 底部信息栏 + `geom8.py frames --needle 共` | `data/ax-process-footer.txt` | 可 |
| **P2-4** | SBPaginationBar 的每页条数选择器显式渲染 chevron.up.chevron.down 边界样式 | 3 处均可见 | 三处分页控件 `axv8 dump` + 特写截图 | `shots/K3-pagination-*.png` | 可 |
| **P2-5** | SBAppIcon 删除已撤销 LRU 判据注释，改为「按像素尺寸降采样 + 负缓存 + 上限容量淘汰」 | grep LRU = 0 | `grep -rn "LRU" Sources/MacToolboxApp/Components/SBAppIcon.swift` → 0 | `logs/grep-lru.txt` | 可 |
| **P2-6** | #if DEBUG 下 4 个启动参数：--qa-appearance dark/light、--qa-seed-profiles N、--qa-mock-mounted-dmg <path>、--qa-seed-audit N；Rele… | 4/4 可用；Release 命中 0（**可降级**） | 代码审查 `ProcessInfo.arguments` 注入；当前未实现 → 记「未实现（可降级）」并说明 K.6/K.8 取证降级 | `logs/grep-release-qa.txt` | 可降级 |

## 2. 门禁 G1–G6

| 门禁 | 内容 | 通过条件 | 复跑 |
| --- | --- | --- | --- |
| G1 | 构建 `swift build -c release` + `scripts/build_app.sh` | 0 warning（`logs/grep-*.txt` 计数） | `bash harness/gate.sh` |
| G2 | `swift test` | 144 项基线全绿 + acceptance §6.5 十组新增全绿 | `bash harness/gate.sh` |
| G3 | 证据 | §4/§5 每条判据有 §6.2 规范内证据（截图配铭牌） | 本清单逐行 |
| G4 | 性能 | F.1–F.9、C.3、E.2、E.3、B.8 有完整方法与原始值 | `perf4.sh`+`signpost.py`+`hitch.py` |
| G5 | 负例 | J.3/J.4/J.7/J.12/J.13、D.6、E.9、C.10 真跑（D.6/E.9/C.10 可桩） | `diskfix.sh`+桩 |
| G6 | 复核 | UI 设计复核 + QA 复验 verdict 均 pass | `docs/design-review-v08.md` + 本报告 |

## 3. 证据清单核对（acceptance §6.2）

- `data/memory-am-compare.md`（I.1 十组 × 两工况）
- `data/hitch.md`（F P50/P95/P99/HTR/卡死表）
- `data/pagination-displayall.md`（C.3/C.4/C.5）
- `data/audit-500.md`（E.2/E.3）
- `data/disk-negative.md`（J.12 五例）
- `data/frames-*.csv`（AX 坐标/偏移）
- `logs/{build,test,build-app}.log`、`gate-summary.txt`、`grep-*.txt`
- `shots/`：US01/US03/US05/US08/US10/P21/K1/K3 命名 + 同名 `.txt` 铭牌

## 4. 判定与失败处理

- **已裁决口径（captain 2026-12-20）**：hover / 滚轮 / IME / ↑↓ / 滚动 hitch / 真实拖拽若无后台行为证据，
  记「未验证（后台不可触发）」+ 替代证据；不折算 PASS，也不前台取证。其余判据照常实测。

- 任一 P0/P1 判据 FAIL → 任务 failed（下游不得据此发布）；P2 可降级项按 acceptance §5 记录。
- 后台不可验证项单独成节列出（不抵扣 FAIL/PASS），并在报告标注替代证据。
- 数值项必须写清「方法 / 原始值 / 采样次数 / 中位数口径」；两种方法不得混用比较。

## 5. 已知坑（复跑前读）

- 进程页每 2 s 按 CPU 重排：A.1 必须先 `axv8 press 按PID排序` 冻结行序（scrollcheck.sh 已内置）。
- 活动监视器需 `open -g -a "Activity Monitor"` 并停在「内存」标签；AX 文案随语言变化（amcmp 兼容中英）。
- `xctrace` hitch 表 schema 随版本变化：perf4.sh 候选 xpath 失败即记未验证，不猜数。
- 1920 宽窗可能超过屏幕：`screencapture -l` 仍可截整窗，但 `shotcheck` 可能因缩放判异常，需备注。
- 磁盘夹具会在 `~/Downloads`/`~/.Trash` 留 `qa-v08-*`；**每次必须 clean**。
- 本机 `~/Downloads` readdir 阻塞（`ls -f` >8 s）：UI installers 必然超时；J.3/J.4/J.5/J.12 以注入根探针为主证据（见 US-10 节）。
- 探针会挂载一个 8 MB DMG 并在结束时卸载、删除 `/tmp/sbqa-v08-disk`；中断后需手动 `hdiutil detach`（探针会打印挂载点）。
- `timed.sh` 是上界（含 AX 整树轮询）；内环以 `signpost.py` 为准。

## 6. 文案校准（实现中快照，2026-12-20 06:25；复跑前以实际构建 `axv8 dump` 为准）

- 内存卡：AX value 形如 `已使用 28.0 GB，共 96.0 GB，App 内存 20.0 GB，联动内存 5.0 GB，被压缩 3.0 GB，…`；
  副行全称 `App 内存 20.0 GB · 联动内存 5.0 GB · 被压缩 3.0 GB`（**无冒号**），窄卡降级为 `App 20.0 · 联动 5.0 · 压缩 3.0 GB`。
  `memcheck.py` / `amcmp.py` 已兼容两套文案（`harness/fixtures/` 有夹具）。
- 分页：条数控件文案 `<N> 条/页`，`全部` 为 0；接口 12/24/全部、审计 20/50/100、进程 25/50/100；
  下拉箭头为自绘 chevron（AX 无独立文本，需截图判 K.3）。
- 命令面板：触发按钮 `desc=«命令面板»`；提示栏拆成 `↑↓` 与 `选择（仅键盘）`；结果行 `desc=«<类型>：<标题>»`。
- 接口页开关：`显示全部接口`。
- 权限状态中心：`系统权限与授权模式`、`系统授权对话框模式 · 未部署持久化 Helper`、`运行授权自检`、`检测中…`、`最近检测：…`。
- 磁盘清理（截至上述时刻 `ToolsView` 仍是 v0.7 只读文案，**t5 未落地**）：复跑前重新 dump 取 `开始扫描 / 移入废纸篓 /
  清空废纸篓 / 已挂载 · 跳过 / 需完全磁盘访问权限` 等实际文案，再确定 `pagecheck` 的 needle。
