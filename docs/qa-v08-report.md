# SysBox v0.8 最终回归报告（QA t8）

- 时间：2026-12-20 08:25 (UTC+8)
- 被测构建：`0874153`（`fix(ui): wrap proxy editor columns and surface memory sample failure`），
  `build/MacToolbox.app` 二进制 **08:11**，`Resources/Info.plist` = **0.8.0 / build 4**
- 机器：MacBook Pro `Mac14,6`（M2 Max / 96 GB / macOS 26.5.2 / 内建 ProMotion 120 Hz）
- 约束：**全程后台**（`open -g`、AXPress、AX 属性读写、`screencapture -l`；不激活、不动系统光标）。
  依 captain 裁决：hover / 滚轮 / IME / ↑↓ / 真实拖拽无后台行为证据 → 记「未验证」+ 代码审查替代，**不折算 PASS**。
- 判据来源：[v0.8 验收矩阵](../2026-12-20-sysbox-v08-acceptance.md)、[v0.8 PRD](../2026-12-20-sysbox-v08-prd.md)。
- 工具与复跑手册：[docs/qa/v08/README.md](v08/README.md)、[checklist.md](v08/checklist.md)。

## 1. 结论

**不通过（Release Gate 未解除）**。P0 阻塞 3 组、P1 阻塞 3 组；另有 1 个 P2 证据缺口。

| 级别 | 阻塞项 | 实测 |
| --- | --- | --- |
| **P0** | F.1 四页滚动 HTR/卡死 | 38.9 / 95.4 / 59.3 / 30.1 ms/s（门禁 ≤5）；进程/启动项各 1 次 ≥100 ms（门禁 0） |
| **P0** | F.2 窗口缩放（960↔1440） | HTR 214.8 ms/s、max 491.67 ms、≥100 ms **6 次** |
| **P0** | F.9 footprint | **226.2 MB**（门禁 ≤123 MB = v0.7 111 MB ×1.10） |
| **P1** | C.2 接口 1440 列数 | 实测 **3 列**（验收要求 4 列，见 §4 数学冲突说明） |
| **P1** | G.7 代理编辑器底部操作栏 | 960/1180/1440/1920 下「取消/保存方案」均在窗口可视区外（截图 + AX 坐标） |
| **P1** | G1 构建 warning | build `exit=0` 但 **4 warnings**（`DiskCleanupTimeoutTests.swift` NSLock 在 async 上下文） |
| P2 | K.5 Ponytail 复审 | 无 v0.8 `ponytail-audit` 报告（仅 v0.7 及更早） |
| P2 | K.6/K.7 取证矩阵 | 深色/多档矩阵与全部截图铭牌未齐（P2-6 `--qa-*` 未实现，可降级） |

> 旁证：设计复核 [design-review-v08.md](../design-review-v08.md) 同为 **不通过（P0-03 120Hz 无改造后 trace）**；
> 性能复测 [performance-after.md](../2026-12-20-sysbox-v08-performance-after.md) 独立测得门禁 11–50 倍超标。

## 2. 门禁 G1–G6

| 门禁 | 结果 | 证据 |
| --- | --- | --- |
| G1 构建 | **FAIL**（warning=4） | `logs/gate-summary.txt`、`logs/build.log:94/98/108/112` |
| G2 测试 | **PASS** 187/187（0 失败，11.8 s） | `logs/test.log` |
| G3 证据 | **部分**：核心判据有证据；K.6/K.7 矩阵与部分 P2 缺 | `shots/`、`data/` |
| G4 性能 | **FAIL**：F.1/F.2/F.9 未达标 | `data/hitch.md` |
| G5 负例 | **PASS（磁盘）**：注入根探针 18/18；D.6/E.9/C.10 为桩/代码审查 | `data/disk-negative.md` |
| G6 复核 | **FAIL**：设计复核不通过（P0-03）；QA 本报告不通过 | `docs/design-review-v08.md` |

构建链其余全部通过：`swift build --build-tests` 0 error、`scripts/build_app.sh` 0 warning、
`codesign --verify --deep --strict` OK（ad-hoc）、`dist/SysBox-0.8.0.dmg` **5.3 MB / CRC32 VALID**。

## 3. US-01…US-11 逐项结论

图例：**PASS** / **FAIL** / **部分** / **未验证**（后台不可触发，附替代证据）。

### US-01 内存口径（I）
| 判据 | 结果 | 证据/说明 |
| --- | --- | --- |
| I.1 同秒 ≤0.2 GB | **PASS** | vm_stat 包围采样（9 快照/轮，取四项同时最小）：静置 **10/10**、负载 **10/10**（churn 3 GB + 4×yes）。`data/memcheck-idle.md`、`data/memcheck-load.md`。活动监视器同秒 5 组：3/5 全项 ≤0.2；2/5 仅 wired 漂移 0.7–0.8 GB —— AM 左摘要自身与其三项之和差 1.38 GB，属 AM 刷新/波动，不判为公式错误。`data/memory-am-compare.md` |
| I.2 副行三项同屏 | **PASS** | 960×700 截图：`App 内存 48.9 GB · 联动内存 3.8 GB · 被压缩 2.9 GB` 单行不截断（1180 同）。`shots/US01-overview-960x700.png` |
| I.3 页大小动态 + 无 4096 | **PASS** | `grep -c 4096 SystemMetricsReader.swift = 0`；`page size 16384 B` |
| I.4/I.5/I.8 单测 | **PASS（测试侧）** | 187/187 含内存下溢/一致性用例 |
| I.6 cachedFiles 不进主值 | **PASS（代码审查）** | `SystemMetricsReader.sample` 中 `usedBytes` 为计算属性 |
| I.7 首帧占位 | **未验证** | 冷启动首帧未单独取证 |
| I.9 1024³ / 96.0 GB | **PASS** | 界面总量 96.0 GB = `hw.memsize/1024³` |

### US-02 进程点击不跳滚（A）
| 判据 | 结果 | 证据/说明 |
| --- | --- | --- |
| A.1 20 次点击 Δy=0 | **PASS** | 20 行逐次 AXPress，`max |Δy| = 0 pt`，检查器打开 20/20。`data/scrollcheck-*.md` |
| A.2 主表宽度不变 | **PASS** | 检查器开/关均为 `1160x681`（覆盖式）。`data/ax-page-2-进程.txt` |
| A.3/A.4 跨页跳转 | **未验证** | 需真实选中/翻页滚动；后台只验证了命令面板可执行（关闭面板） |
| A.5 ↑↓ 不滚动 | **未验证** | keypid 注入无效（截图区域像素差 0） |
| A.6 翻页/筛选不触发 scrollTo | **PASS（代码审查）** | `RevealRequest` 与 `selectedPID` 分离；AXPress 翻页后 `offset` 不变 |
| A.7 进程退出态 | **未验证** | 未构造退出进程 |
| A.8 空态 + 清除筛选 | **未验证** | AXValue 写入 SwiftUI 搜索框不传导到 binding（工具限制） |

### US-03 流量 Tooltip（B）
全部 **未验证（后台不可触发）**：`hoverpid` 定向 `mouseMoved` 不产生 hover（与 t4/t6 实测一致）。
替代证据：代码审查（浮层独立于 Chart、`allowsHitTesting(false)`、X 翻转/Y 钳制、60 Hz 节流），
设计复核走查。`data/hover-*` 未生成。

### US-04 网络接口分页（C）
| 判据 | 结果 | 证据/说明 |
| --- | --- | --- |
| C.1 12 条/页 | **PASS** | 第 1 页 12 卡、共 2 页、`12 条/页` 菜单。`data/ax-interfaces-1440x900.txt` |
| C.2 960/1180/1440 列数 | **FAIL** | 实测 960→2、1180→3、**1440→3**（验收要求 4）。见 §4 数学冲突 |
| C.3 displayAll <16 ms | **未验证** | SBToggle 无 AXPress 效果（行数与页码均不变）；无 signpost |
| C.4 不重调 getifaddrs | **代码审查** | 仅内存切片过滤，无读取调用 |
| C.5 回第 1 页/钳制 | **未验证** | 同上（toggle 未驱动） |
| C.6 无位移动画 | **代码审查** | `.transaction { $0.animation = nil }` |
| C.7 六档稳定排序 | **未验证** | 未做 3 次顺序采样 |
| C.8 IPv6 悬浮/复制 | **未验证** | hover 不可触发；复制未验 |
| C.9/C.10 空态/失败态 | **未验证** | 未构造 |
| C.11 接口总数一致 | **PASS** | 头部「接口（显示 22 / 共 30 个）」= v0.7 同机 30 |

### US-05 授权状态中心（D）
| 判据 | 结果 | 证据/说明 |
| --- | --- | --- |
| D.1 标题/副标 + 焦虑语 0 | **PASS** | 卡片「系统权限与授权模式」/「系统授权对话框模式 · 未部署持久化 Helper」；精确旧短语 0；仅 4 处**注释**含「过渡态」 |
| D.2 自检矩阵 5 项 | **PASS** | 账户角色/定位/完全磁盘/签名形态/受控写入。`data/ax-access.txt` |
| D.3 自检可点 + 时间刷新 | **PASS** | AXPress 后出现「最近检测：…」 |
| D.4 首启后台自检 | **代码审查** | 未观测「检测中」瞬态 |
| D.5 能力分级 4 档 | **部分** | 状态中心有 4 档说明；未逐条截图核对禁止项 4 例 |
| D.6 取消授权负例 | **未验证** | 需前台系统弹窗 |
| D.7 签名形态判定 | **PASS（单测）** | 187/187 |
| D.8/D.9 无焦虑语/无 daemon 入口 | **PASS** | 用户可见文案 0 命中；截图无安装/批准后台项 |

### US-06 审计分页（E）
| 判据 | 结果 | 证据/说明 |
| --- | --- | --- |
| E.1 20/50/100 分页 | **PASS** | 63 条 → 4 页、20 条/页、倒序。`data/ax-access.txt` |
| E.2 500 条首屏 ≤50 ms | **未验证（降级）** | 无 `--qa-seed-audit`；实测 63 条 |
| E.3 翻页/筛选 ≤16 ms | **未验证** | 未取得 PageChange signpost（滚动场景无翻页） |
| E.4 筛选回第 1 页 | **代码审查** | 实现有重置逻辑 |
| E.5 行展开详情 | **未验证** | 行 AXPress 可点但未验展开内容 |
| E.6 异步刷盘 | **代码审查** | 后台队列 |
| E.7 500 条裁剪去重 | **未验证** | 无 500 条数据 |
| E.8 空态两图 | **未验证** | 未构造 |
| E.9 只读 JSONL | **未验证** | 桩 |
| E.10 导出/清除回归 | **未验证** | 未执行（避免破坏用户审计数据） |

### US-07 120Hz 门禁（F）
方法：`xctrace record --instrument 'Hitches'`（9 s，本进程表）+ `axv8 scrollsteps`（AXScrollBar AXValue 步进；
**注入滚动，非真实触控板**）。窗口 1440×900，另有 1–2 个他方实例运行（噪声已注明）。

| 场景 | hitch | P50 | P95 | max | ≥100ms | HTR | 判定 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | --- |
| 进程-滚动 | 12 | 16.67 | 50.00 | 108.33 | 1 | **38.9** | FAIL |
| 启动项-滚动 | 24 | 25.00 | 83.33 | 100.00 | 1 | **95.4** | FAIL |
| 网络-滚动 | 25 | 20.83 | 29.17 | 33.33 | 0 | **59.3** | FAIL |
| 审计-滚动 | 10 | 8.33 | 66.67 | 66.67 | 0 | **30.1** | FAIL |
| 缩放 resize | 18 | 41.67 | 375.00 | 491.67 | 6 | **214.8** | FAIL |
| 空闲 9 s | 5 | 50.00 | 108.33 | 108.33 | 1 | **25.0** | FAIL |

- F.1/F.2：**FAIL**（`data/hitch.md`）。与 [performance-after](../2026-12-20-sysbox-v08-performance-after.md) 的
  同负载 A/B（HTR 44–249、0–8 次卡死）方向一致，量级差异来自注入方式与系统负载。
- F.3 五段脚本：部分（4 页滚动 + 缩放 + 空闲；未录 Time Profiler/SwiftUI 段）。
- F.4 基线存在：**PASS**（t6/after 两轮基线）。
- F.5/F.6/F.7：代码审查（主线程 I/O、图标降采样/负缓存、可见切片去重），未做 trace 级证明。
- F.8 8 非核心页基线：**未验证**（仅 4 页）。
- F.9 footprint：**FAIL** —— `ps -o rss=` 三次均 **226.2 MB**（>123）。
- F.10：UI 复核见 design-review（不通过）。

### US-08 代理响应式（G）
| 判据 | 结果 | 证据/说明 |
| --- | --- | --- |
| G.1 960 → 2 列 ≥320pt | **PASS** | 2 列 ×326；`data/ax-proxy-960x700.txt` |
| G.2 1180 展开 2 列 | **PASS** | 2 列 ×437 |
| G.3 1440 → 3 列 | **PASS** | 3 列 ×373 |
| G.4 1920 → ≤4 列 | **PASS** | 4 列 ×397 |
| G.5 连续拖拉无 5 列 | **未验证** | 无真实拖拽 |
| G.6 编辑器 960 单栏 / ≥1180 双栏 | **PASS** | 960 字段 x∈{1062,1240}；1180/1440/1920 x∈{1062,1492,1670}（双栏）；`0874153` 修复生效 |
| G.7 底部取消/保存吸底可见 | **FAIL** | AX：960 y=1301、1180 y=1297、1440 y=1269、1920 y=1145，均超出窗口底边（965/1025/1165/1165）；截图仅见编辑器上半部 |
| G.8 4 方案卡无缝折行 | **PASS** | 2/2/3/4 列填满；`shots/US08-proxy-profiles-1440x900.png` |
| G.9 校验/回滚 | **未验证** | 未构造非法输入/写失败 |

### US-09 命令面板（H）
| 判据 | 结果 | 证据/说明 |
| --- | --- | --- |
| H.1/H.2 滚轮位移 0 | **未验证** | 正负对照：定向滚轮注入全程 0 位移（无效），不能证明「吞掉」；代码审查 `ScrollWheelBlocker` + 局部 monitor |
| H.3 滚动条隐藏 | **PASS** | 面板内 `no AXScrollBar`（17 结果）；截图无滚动条 |
| H.4 ↑↓ 遍历 | **未验证** | keypid 无效，截图区域像素差 0 |
| H.5 ↵ 执行 / Esc 关闭 | **PASS（部分）** | 执行首结果后面板关闭（命中 10→1） |
| H.6 IME 候选 | **未验证** | 代码审查 `hasMarkedText()` 防误触 |
| H.7 关闭 10 次后恢复 | **未验证** | 未做 10 轮循环 |
| H.8 提示文案 | **代码审查** | `↑↓` + `选择（仅键盘）` 存在；AX 未暴露该提示 |
| H.9 目标退出 Toast | **未验证** | 未构造 |

### US-10 磁盘清理（J）
主证据为**注入根探针**（captain 已裁决接受，标注「非 UI 点击，同一生产代码/真实子进程/trashItem」）：
[`harness/diskprobe/main.swift`](v08/harness/diskprobe/main.swift) → `data/disk-negative.md`，**18/18 PASS**。

| 判据 | 结果 | 证据/说明 |
| --- | --- | --- |
| J.1 4 类白名单/一级缓存 | **PASS（代码审查 + 探针）** | 安装包 313、DerivedData 23、用户缓存 348（一级） |
| J.2 引导/扫描/取消 | **PASS** | 真实扫描 ≤20 s 结束；「扫描中」+「取消」出现 |
| J.3 挂载 DMG 跳过 | **PASS** | 探针：`mountedImage` 不可选；强行 trash 仍跳过，镜像未动 |
| J.4 符号链接不跟随 | **PASS** | 文件 + 目录两种 → `symbolicLink`，未跟随 |
| J.5 真实进废纸篓 | **PASS（探针 1 项）** | `trashed` → `~/.Trash/qa-old.dmg`；UI 批量 5 项未跑 |
| J.6 每项审计 | **部分** | 探针返回 `trashedURL`；未导出 UI 审计 JSONL 核对条数 |
| J.7 无 FDA 优雅跳过 | **PASS** | UI：`已跳过：废纸篓…需完全磁盘访问权限`，0 崩溃/0 管理员弹窗 |
| J.8 单项失败不中断 | **代码审查/单测** | 未实测 |
| J.9 二次确认文案 | **未验证** | 未点「全部移入废纸篓…」（避免真实删除） |
| J.10 废纸篓独立动作 | **PASS（探针 + UI）** | trash 类不可勾选；「清空废纸篓…」独立按钮 |
| J.11 运行态提示 | **未验证** | 未构造 Xcode/缓存应用运行 |
| J.12 五例零误删 | **PASS（探针 4 例）** | 挂载/符号链接/TOCTOU/白名单外；外部 sha256 不变；只读目录/父目录替换仅单测 |
| J.13 Deny-List | **PASS** | 单测 187 含全拒；探针运行时 `outsideWhitelist`（存在与不存在路径均正确） |
| J.14 空态 | **未验证** | 未清空白名单 |

真实 UI 扫描：684 项候选 / 可回收 28.7 GB（不含未测类别：用户缓存）；
「部分类别体积未测完（扫描超时）」横幅与「已跳过：废纸篓」横幅均正确显示。`data/ax-disk-result.txt`。
环境事实：`~/Downloads` 卷层 readdir 间歇阻塞（`ls -f` >8 s、`du` >60 s），本轮实测扫描未卡死。

### US-11 清账与取证（K）
| 判据 | 结果 | 说明 |
| --- | --- | --- |
| K.1 960 进程/启动项 | **PASS** | `shots/K1-processes-960x700.png`、`K1-launchitems-960x700.png` |
| K.2 架构闭合 | **PASS** | 共 1,139 行 = arm64 1134 + x86_64 5 + 其他 0 |
| K.3 三处箭头可见 | **PASS** | 三处分页控件 `id=chevron.up.chevron.down`（截图可见） |
| K.4 LRU 注释 0 | **PASS** | `grep LRU SBAppIcon.swift = 0` |
| K.5 Ponytail 复审 P0/P1=0 | **FAIL** | 无 v0.8 Ponytail 报告（仅 v0.7 及更早） |
| K.6 截图矩阵 | **部分** | 1440 8 页 + 960 进程/启动项 + 代理含方案；深色/滚动态缺 |
| K.7 每图铭牌 | **部分** | R1 8 页有铭牌；K1/US01/US08 部分缺铭牌（plate 参数化失败待补） |
| K.8 Release 无 QA 参数 | **PASS** | 二进制 `strings | grep -- "--qa-"` = 0 |

### P2 清账
| 判据 | 结果 | 说明 |
| --- | --- | --- |
| P2-1 960 六来源分段降级 | **PASS** | `AXPopUpButton desc=«来源» value=«全部»`（紧凑下拉） |
| P2-2 语义图标 18×18 | **未验证** | 未做图标像素/负缓存核对 |
| P2-3 底部单条信息栏 | **PASS** | 「共 1,139 行 · arm64 1134 · x86_64 5 · 其他 0 · 更新 08:23」单行 |
| P2-4 分页箭头 | **PASS** | 与 K.3 同一证据（自绘 chevron，三处） |
| P2-5 LRU 注释清零 | **PASS** | 与 K.4 同一证据 |
| P2-6 四个 --qa-* 参数 | **未实现（可降级）** | Release 无残留（K.8 PASS）；E.2/K.6 取证随之降级 |

## 4. 关键发现与需修复项

| ID | 级别 | 问题 | 证据 | 建议 |
| --- | --- | --- | --- | --- |
| QA-01 | **P0** | F.1 四页滚动 HTR 30–95 ms/s、两页各 1 次 ≥100 ms | `data/hitch.md` | 落 R1（去整页重建/过渡）、R2（可见切片发布）、R3（阴影）、R4（惰性网格/文本选择）、R7（固定行高） |
| QA-02 | **P0** | F.2 缩放 HTR 214.8、max 491.67 ms、6 次卡死 | 同上 | 同 QA-01；缩放禁用隐式布局动画 |
| QA-03 | **P0** | F.9 footprint 226.2 MB > 123 MB | `ps` 3 次中位 | 排查常驻缓存/图标/历史数组与视图树；对照 v0.7 111 MB 基线 |
| QA-04 | **P1** | C.2 1440 实测 3 列 vs 验收 4 列 | `data/ax-interfaces-1440x900.txt` | 规格数学冲突：内容宽 1160−48=1112pt，`adaptive(minimum:280)` 下 4 列需 ≥1156pt。要么验收改为「3 列（≥280pt）」，要么实现把 minimum 降到 ≤266 |
| QA-05 | **P1** | G.7 编辑器底部「取消/保存」在 960/1180/1440/1920 均在窗口外 | `shots/US08-proxy-editor-*.png`、AX y 坐标 | 底部操作栏改 `.safeAreaInset(edge: .bottom)` 吸底；表单内部滚动 |
| QA-06 | **P1** | G1 build warning=4（`DiskCleanupTimeoutTests` 的 NSLock 在 async） | `logs/build.log` | 测试改用 `withLock`/actor 或 `@unchecked Sendable` 锁封装；G1 要求 0 warning |
| QA-07 | P2 | K.5 无 v0.8 Ponytail 复审 | `docs/` | 补一轮 `ponytail-audit`（P0/P1=0 才能关闭 K.5） |
| QA-08 | P2 | K.6/K.7 矩阵与铭牌不全；P2-6 参数缺失 | `shots/`、`data/` | 补深色/滚动态与铭牌；P2-6 可降级但需在报告注明取证降级 |
| QA-09 | 说明 | 活动监视器「已使用内存」标签值与其三项之和差 1.38 GB | `data/memory-am-compare.md` | AM 自身刷新/口径问题，不改应用；I.1 以三项之和为对比口径并注明 |
| QA-10 | 说明 | 后台不可触发项：hover/滚轮/IME/↑↓/真实拖拽/AXValue 写搜索框 | 本报告 §3 | 已按 captain 裁决记「未验证」+ 代码审查，不折算 PASS |

## 5. 环境与证据说明

- **本机 `~/Downloads` readdir 间歇阻塞**（`ls -f` >8 s、`du -sh` >60 s、`os.listdir` >60 s）：J.3/J.4/J.12 的 UI 点击路径不可控，
  主证据改用注入根探针（captain 已裁决）；UI 侧只验「超时/跳过/无假数据/可取消」。
- 性能测量期间仍有他方 1–2 个实例/构建运行（后台互不干扰但仍占 CPU）；`performance-after` 的同负载 A/B 已交叉印证结论。
- 后台工具已做三处修正（工具自身问题，不是产品缺陷）：变量展开紧邻多字节字符导致偶发 `unbound variable`（已改 `${VAR}`）、
  命令面板判定 `UNCHANGED` 误命中 `CHANGED`（已修）、hitch 进程过滤未适配私有副本进程名（已按 `comm` 动态取）。

## 6. 证据清单（关键）

| 类别 | 文件 |
| --- | --- |
| 构建/测试/打包 | `logs/build.log`、`logs/test.log`、`logs/build-app.log`、`logs/codesign.log`、`logs/dmg.log`、`logs/gate-summary.txt`、`logs/grep-*.txt` |
| 内存 | `data/memcheck-idle.md`、`data/memcheck-load.md`、`data/memory-am-compare.md`、`data/mem-idle-*`、`data/mem-load-*` |
| 进程不跳滚 | `data/scrollcheck-*.md` |
| 分页/接口 | `data/ax-page-6-网络.txt`、`data/ax-interfaces-1440x900.txt`、`data/ax-page-8-权限与审计.txt` |
| 权限/审计 | `data/ax-access.txt`、`data/ax-page-8-权限与审计.txt` |
| 性能 | `data/hitch.md`、`data/hitch-*.xml`、`data/frames-*.xml`、`data/hitch-toc-*.txt` |
| 代理 | `data/ax-proxy-{960x700,1180x760,1440x900,1920x900}.txt`、`shots/US08-proxy-*.png` |
| 命令面板 | `data/palette-wheel.md`、`data/ax-palette.txt`、`shots/PAL-*.png` |
| 磁盘 | `data/disk-negative.md`、`data/ax-disk-result.txt`、`harness/diskprobe/main.swift` |
| 清账 | `data/ax-process-960.txt`、`data/ax-launch-960.txt`、`shots/K1-*.png` |
| 8 页基底 | `data/ax-page-*.txt`、`shots/R1-page-*.png`（+ 铭牌）、`data/smoke-*.md` |

## 7. 复跑命令（摘要）

```bash
bash docs/qa/v08/harness/gate.sh
swiftc -O -o /tmp/sbaxv8 docs/qa/v08/harness/axv8/main.swift
open -g build/MacToolbox.app           # 或私有副本（改名可避免多实例互杀）
bash docs/qa/v08/harness/dump-pages.sh 1440 900
bash docs/qa/v08/harness/smoke.sh 1440 900
bash docs/qa/v08/harness/memcheck.sh idle 10
bash docs/qa/v08/harness/memcheck.sh load 10   # 配合 churn
bash docs/qa/v08/harness/scrollcheck.sh 20
python3 docs/qa/v08/harness/amcmp.py --app-ax … --am-ax … --out data/memory-am-compare.md
for p in 进程 启动项 网络 权限与审计; do bash docs/qa/v08/harness/perf4.sh "$p-滚动" 9 "$p"; done
bash docs/qa/v08/harness/perf4.sh resize 9
bash docs/qa/v08/harness/palettetest.sh
swift build -c release --target MacToolboxCore
swiftc -O -swift-version 5 -I .build/release/Modules -o /tmp/sbv08disk \
  docs/qa/v08/harness/diskprobe/main.swift .build/release/MacToolboxCore.build/*.o
/tmp/sbv08disk docs/qa/v08/data/disk-negative.md
```

## 8. 签字

- QA：**不通过**。P0：F.1/F.2/F.9；P1：C.2、G.7、G1 warnings；P2：K.5/K.6/K.7。
- 未验证项已按裁决固定标注，未折算 PASS；后台约束导致的替代证据已在 §3 逐项注明。
- 建议：修复 QA-01…QA-06 后复跑受影响项（F 全量、C.2、G.7、build warnings），其余沿用本轮证据。


---

## Addendum · t16 聚焦复验（2026-12-20 08:40）

- 被测：`8939ac8`（`fix(ui): visible proxy actions, four interface columns, disk row cap and memory labels`），
  `build/MacToolbox.app` 二进制 **08:32→gate 重建 08:35**，`0.8.0 / build 4`。
- 范围：仅 P1 失败项 + footprint；**未重跑 120Hz 全量/hover/滚轮**。全程后台。

| 项 | 复验结果 | 实测与证据 |
| --- | --- | --- |
| G1 warnings | **PASS（关闭）** | clean build **0 warning / 0 error**；`swift test` **187/187**；`scripts/build_app.sh` 0 warning。`logs/grep-build.txt`、`logs/test.log` |
| C.2 接口列数 | **PASS（关闭）** | 960→**2 列**（x 1048/1388）、1180→**3 列**（1048/1348/1647）、1440→**4 列**（1048/1338/1628/1917），每档 12 卡。`data/ax-interfaces-{960x700,1180x760,1440x900}.txt`、`shots/US04-interfaces-1440x900.png` |
| G.7 代理动作栏 | **PASS（关闭）** | 960/1180：取消/保存方案/应用到 8 个服务 y=832–860 ≤ 窗口底 965/1025−8；1440/1920：y=804–832 ≤ 1165−8。截图可见动作栏在编辑器顶部。`shots/US08-proxy-editor-960x700.png`、`…-1440x900.png` |
| F.9 footprint | **FAIL（未关闭）** | 总览静置 5 s：**178.3 MB**（3 次一致）；磁盘扫描完成（684 项、每类默认 20 行）后：**199.1–199.2 MB**。判据 ≤123 MB。`data/ax-disk-rows-capped.txt`（「显示全部 313/23/348 项」证实行数封顶生效） |
| 8 页冒烟/崩溃 | **PASS** | 8/8 页可切换、进程存活、0 新诊断报告、日志 0 异常。`data/smoke-*.md` |
| DMG | **PASS** | `dist/SysBox-0.8.0.dmg` 5.3 MB，CRC32 `66FE98BB`，hdiutil verify **VALID**；ad-hoc codesign verify OK |

**结论更新**：QA-04（C.2）、QA-05（G.7）、QA-06（G1 warnings）**关闭**；**QA-03（F.9 footprint）仍开放**：
行数封顶后较上一轮 226.2 MB 降至 178–199 MB，但仍超 123 MB 门禁。结合未重跑的 F.1/F.2（t8 实测 HTR 30–95 ms/s、
1–6 次 ≥100 ms 卡死）与设计复核 P0-03，**Release Gate 仍未解除**。


---

## Addendum · t23 NSTable + 后台硬门禁聚焦复验（2026-12-20 14:05）

- 被测：`fcf1474`（revert S2）+ gate 重建 `build/MacToolbox.app`（13:49），`0.8.0 / build 4`。
- 范围：clean gate、四页滚动 **commit** 指标、footprint（总览/进程）、进程 NSTableView 功能、8 页冒烟、DMG；
  **未重跑** hover/滚轮/前台 120Hz。全程后台，单实例私有副本（进程名隔离）。

| 项 | 结果 | 实测与证据 |
| --- | --- | --- |
| G1/G2 | **PASS** | clean build **0 warning / 0 error**；`swift test` **188/188**；build_app 0 warning。`logs/grep-build.txt`、`logs/test.log` |
| 进程-滚动 commit | **PASS** | P95 **8.32 ms**；commit max 99.25（<100）；bad ratio 34.5%；commit HTR 13.41。`data/scroll-commit.md`、`data/commit-进程-*.xml` |
| 启动项-滚动 commit | **FAIL（P1）** | P95 **13.50 ms**（>10）；max 39.49；bad 37.1%；HTR 59.91 |
| 网络-滚动 commit | **P1 单帧** | P95 **6.34 ms** 达标；commit **max 107.94 ms**（1 帧 ≥100）；bad 35.3%；HTR 14.09 |
| 审计-滚动 commit | **PASS** | P95 **6.78 ms**；max 25.56；bad 33.7%；HTR 7.41 |
| 总 hitch（hitches 表） | 记录 | 进程 43 帧/1 次≥100；启动项 67/3；网络 52/1；审计 28/0（进程列嵌套降级为全表计数，attach 仅采目标进程） |
| footprint 总览 | **PASS** | `footprint -p` Phys Footprint **121 MB**（peak 138）≤123 |
| footprint 进程 | **PASS** | Phys Footprint **105 MB**；`ps -o rss` 口径为 239 MB（含共享页/AX 缓存，非 footprint 判据，特此注明） |
| 进程 NSTableView 功能 | **部分（见下）** | 默认「按应用排序·升序」；50 条/页；翻页后第 2 页首行 Antigravity（A→Z）；Top5 AXPress 跳转进程页并打开检查器（「关闭检查器」命中）；960/1440 表头排序按钮相对各列单元格内嵌 **+12 pt** 一致、单元格右缘 ≤ 表右缘；右键菜单代码审查 `NSMenu menu(forRow:)` 已实现 |
| 点击不滚动 / 筛选 / 右键行为 | **未验证（后台）** | NSTableView 行无 AXPress/AXSelectedRows（-25201）、定向 postToPid 点击无效；搜索框 AXValue 不传导 binding。按口径记未验证，不折算 PASS |
| 启动项/审计正常 | **PASS** | 六类来源、操作审计列表与分页均正常；8 页冒烟全绿 |
| 8 页冒烟/崩溃 | **PASS** | 8/8 页切换、进程存活、0 新诊断报告、日志 0 异常 |
| DMG | **PASS** | `SysBox-0.8.0.dmg` 5.3 MB，CRC32 `66FE98BB`，hdiutil verify VALID；ad-hoc codesign OK |

**结论：仍有 P1。** 后台硬门禁的 commit P95 在 **进程/网络/审计 3 页通过**（8.32 / 6.34 / 6.78 ms），
**启动项 13.50 ms 未过**；网络出现 **1 帧 107.94 ms**（≥100），按实测记录不折算。
footprint（Phys Footprint）总览 121 MB / 进程 105 MB **达标**（若按 `ps` RSS 口径则为 239 MB，需门禁持有人明确口径）。
NSTableView 默认排序、分页、检查器跳转、列对齐与右键菜单代码均通过；**行点击不滚动与筛选的行为验证受后台限制，记未验证**。

> 注：本次测试构建为 gate 13:49 产物（对应 `fcf1474`）。13:57 工作树出现未提交的 `OverviewView` 内存副行改动（footerFont/NBSP 两行），**不在本次被测构建内**，需另行复验。


### 口径更正（captain 2026-12-20 14:15）：commit vs render

- 性能判定**只用 commit P95 / commit max**（`hitches-updates`），**不使用总 hitch（hitches 表，渲染侧）**。
- commit P95：进程 **8.32 过** / 启动项 **13.50（QA）· 23.6（perf）未过** / 网络 **6.34（QA）· 23.0–29.4（perf）未过** / 审计 **6.78 过**。
- commit max：perf 6/6 段 **<100 ms**；QA 本轮 `hitches-updates` 在网络段出现 1 帧 107.94 ms，需按同一解析器复核（疑非滚动 commit），**不作为门禁证据**；此前把它与渲染 hitch 混述属口径错误，已按本条更正。
- 结论不变：**仍有 P1**（启动项、网络 commit P95 未过）；启动项已开 t25（AppKit 迁移），网络后续评估，待 t25 完成后复验。


---

## Addendum · t26 启动项/内存最终聚焦复验（2026-12-20 14:58）

- 被测：`fadce6a`（进程/启动项 AppKit 表、两行内存标签、188 tests）+ gate 重建 `build/MacToolbox.app`（14:41），`0.8.0 / build 4`。
- 范围：启动项 commit（引用 perf 3 轮）、footprint、启动项 NSTable 功能、两行内存标签 1180/1440、8 页冒烟、DMG；未重跑前台 120Hz。

| 项 | 结果 | 实测与证据 |
| --- | --- | --- |
| 启动项滚动 commit | **PASS（引用 perf 3 轮）** | P95 **8.54 / 8.97 / 9.13 ms**（≤10），0 次 ≥100；`docs/2026-12-20-sysbox-v08-performance-batch2.md` |
| 进程/审计 commit | **PASS** | 进程 **8.32**、审计 **6.78**（t23/本 QA 实测，`data/scroll-commit.md`） |
| 网络 commit | **FAIL（唯一 P1）** | P95 23.0–29.4 ms（perf）>10；本 QA 测量 6.34 但门禁以 perf 3 轮为准，仍列 P1 |
| footprint | **PASS** | `footprint -p` **总览 84 MB / 进程 92 MB** ≤123（`ps -o rss` 192/202 MB，口径不同已注明） |
| 0 warning | **FAIL** | `swift build --build-tests` **8 warnings**、`build_app` **2 warnings**，均为 `SBLaunchTableView.swift:581` unused `onAction`（`guard let item, let onAction` 遮蔽属性）；`logs/build.log`、`logs/build-app.log` |
| 188 tests / DMG | **PASS** | 188/188；`SysBox-0.8.0.dmg` 5.3 MB CRC32 `66FE98BB` VALID；ad-hoc codesign OK |
| 启动项 NSTable 功能 | **代码证据 + 部分行为** | 行 checkbox `AXPress` 可用（result=0）；跨页复选由全局 `selectedIDs: Set<String>` + `store.launchItems` 过滤实现（翻页不清空、`toggleSelectPage` 只增删当前页）；开关前 `SBConfirmRequest` 确认（`toggle(_:enabled:)`）；「更多动作」`NSMenu` 含 查看详情/Finder/复制/导出/启停/移入废纸篓；抽屉为 overlay、无 `scrollTo`（选中不改滚动）。行为限制：行无 AXPress、菜单 `AXPress` 返回 -25204、`offset` 遍历启动项大表超时 → 交互行为记未验证，按 captain 口径用代码证据 |
| 两行内存标签 | **PASS** | 1180/1440 截图：`App 内存 55.6 GB` / `联动内存 4.8 GB · 被压缩 3.8 GB` 两行、NBSP 绑住数值+GB、不折行不截断。`shots/US01-mem-2line-{1180x760,1440x900}.png` |
| 8 页冒烟/崩溃 | **PASS** | 8/8 页切换、进程存活、0 新诊断报告、日志 0 异常（fadce6a 构建） |

**结论：核心表格性能硬门禁通过（进程/启动项/审计 commit P95 ≤10，网络 P1 未过）；但 G1「0 warning」未通过**：
`SBLaunchTableView.swift:581` 的 `guard let item, let onAction` 产生 8+2 warnings（删除未使用的局部绑定即可）。发布门禁仍被该 P1 级代码质量项阻塞。


---

## Addendum · t30 A3 拆页最终 QA 门禁（2026-12-20 16:15）

- 被测：`375b451`（A3：权限/审计拆子页、审计 AppKit 表、默认 10 行/页）+ gate 重建 `build/MacToolbox.app`（16:0x），`0.8.0 / build 4`。全程后台。

| 项 | 结果 | 实测与证据 |
| --- | --- | --- |
| Clean build / tests / DMG | **PASS** | `swift build --build-tests` **0 warning / 0 error**；`swift test` **188/188**；`build_app` 0 warning；`SysBox-0.8.0.dmg` 5.3 MB CRC32 `66FE98BB` **VALID**；ad-hoc codesign OK |
| 权限/审计 Segmented 切换 | **PASS（行为）** | 「权限」↔「审计」AXPress 均生效：审计页显示「操作审计日志」表，权限页显示「权限中心 / 系统权限与授权模式」 |
| 审计默认 10 行/页 | **PASS（行为）** | 63 条 → 7 页；`10 条/页`、每页 10 行；菜单项 10/20/50 |
| 审计详情（点行表下） | **代码证据** | `SBAuditTableView` onSelect → `expandedEntryID` → 表格下方 `auditDetail`（完整路径可「复制完整路径」、摘要、耗时、回滚）；行无 AXPress/AXSelectedRows，点击行为后台不可触发，记「未验证（交互）」 |
| 审计 50 行/页 | **可切换但未测 commit** | 通过页大小菜单成功切到 50 行（AXRow=50，表高 1600pt、分页栏 y≈2151 在窗口外需滚动）；**50 行/页的 commit 指标未测** |
| 四页 commit（引用 perf） | **PASS（默认配置）** | 进程 **9.6** / 启动项 **9.3** / 网络 **6.66**（5 轮中位；首屏 1 次 130 ms 已记录） / 审计 **5.6–6.28**（10 行、无滚动 N/A）。按 captain 口径引用 perf，不重跑前台 120 |
| footprint（最新构建复测） | **PASS** | `footprint -p`：总览 **70 MB** / 进程 **76 MB** / 审计（10 行）**79 MB**，均 ≤123 |
| NSTable islands 功能 | **代码证据** | 进程：分页/检查器/复制 PID·路径；启动项：分页/复选（全局 selectedIDs 跨页）/开关确认 `SBConfirmRequest`/更多菜单（复制、导出、启停、废纸篓）/overlay 抽屉；网络：分页 + 复制 IP/JSON/IPv6。后台不可点的行点击/右键按代码证据记录 |
| 8 页冒烟/崩溃 | **PASS** | 8/8 页切换、进程存活、0 新诊断报告、日志 0 异常 |

**结论：后台 commit 硬门禁默认配置通过；前台 120Hz 未验证；审计 50 行/页未测。**
网络首屏曾出现 1 次 130 ms（perf 记录），作为观察项保留；默认 10 行审计页不涉及滚动场景（N/A）。
