# SysBox 设计复核（t13）：P1 修复确认

| 项目 | 内容 |
|---|---|
| 文档 | `docs/design-review-rerun.md` |
| 日期 | 2026-12-19 05:05–05:12（UTC+8） |
| 作者 | UI Designer（Workbuddy 专家团队 · ui-designer） |
| 复核对象 | t12 提交 `a2e3428`（`fix(ui): resolve design review P1 findings and preserve page state`）及 05:02–05:04 的 6 张真实窗口截图 |
| 上游 | [design-review.md](design-review.md)（P0=0 / P1=5 / P2=16）、t12 修复说明、[qa-rerun-report](qa-rerun-report.md) |
| 证据 | `/tmp/t12-overview-final2.png`、`/tmp/t12-tools-final2.png`、`/tmp/t12-launch-final2.png`、`/tmp/t12-launch-960-final2.png`、`/tmp/t12-settings-final2.png`、`/tmp/t12-process-inspector3.png`；`git show a2e3428` 源码；t12 的 `swift build` 0 warning / `swift test` 71/71 / `build_app.sh` 成功 |
| **结论** | **通过（Pass）**：原 5 项 P1 中 DR-02/03/04/DR-22 全部关闭；DR-05 证据项降级为 P2（当前构建证据已存在，仍需归档索引）；无新增 P1，保留 6 项 P2 打磨项 |

---

## 0. 逐项判定

| 原 P1 | 复核项 | 结果 | 证据 |
|---|---|---|---|
| DR-02 | 总览「系统状态」代理 / 权限关键值不再截断 | **通过** | `t12-overview-final2.png`：代理值两行显示 `HTTP / HTTPS / SOCKS (Thunderbolt Bridge)`，权限行完整显示「定位 未请求 · 完全磁盘访问 未授权」；`OverviewView.swift`（a2e3428）名称 44 pt + 值 2 行 + `layoutPriority(1)` + `.help` |
| DR-03 | 系统工具页主按钮不再过载 | **通过** | `t12-tools-final2.png`：12 张动作卡仅「刷新 DNS…」1 个实心琥珀主按钮，其余 11 个为次级描边；`ToolsView.swift` 的 `primaryKind` 仅 `.flushDNSCache` 返回 `.primary` |
| DR-04 | 启动项来源分段完整可见 | **通过** | `t12-launch-final2.png`（1180）与 `t12-launch-960-final2.png`（960）：来源独占一行、六项均分、短标签「全部 / 用户 Agent / 全局 Agent / 全局 Daemon / 系统 Agent / 系统 Daemon」全部可见，无裁切、无横向滚动 |
| 开关 tint | 开态为琥珀、关态中性灰 | **通过** | `t12-launch-final2.png`：运行中 / 已加载项为琥珀开态，失效项为灰色关态；`t12-settings-final2.png`：审计日志开态为琥珀、演示模式关态为灰；`DesignTokens.swift` 新增固定 sRGB `switchTint = #F2711C`，`SBControls.swift` 使用它 |
| DR-22 | 页内状态保留 / 说明 | **通过（有边界说明）** | `t12-settings-final2.png` 新增「页面状态与性能（设计验收 DR-22）」说明；`AppModel` 新增 `processHighCPUOnly / processSelectedPID / processInspectorShown`、启动项筛选/搜索/选中、Wi-Fi 频段/搜索、权限筛选；各页 `onAppear` 恢复 / `onDisappear` 保存；滚动位置与代理草稿按说明重置 |
| DR-05 | 设计验收证据与当前构建同步 | **降级 P2（不阻塞）** | QA `r2-*` 11 张 + t12 6 张已覆盖当前构建；但 t12 截图仍在 `/tmp`，`docs/qa/README.md` 未索引，见 RR-03 |

**结论：原 P1 的界面项全部关闭；DR-05 证据项降级为 P2 归档项。** 本轮没有发现新增 P1；DR-01（开关）此前已确认为非 key 窗口去色，非缺陷，t12 的固定 tint 进一步消除平台差异。

---

## 1. 逐项看图记录

### 1.1 DR-02 · 总览系统状态行

- 1180 × 760 下四条状态完整：Wi-Fi「已连接（SSID 已隐藏）+ 需定位权限」、代理两行 `HTTP / HTTPS / SOCKS (Thunderbolt Bridge) + 已启用`、电池「80% · 已接电 · 健康 80% + 循环 97 次」、权限「定位 未请求 · 完全磁盘访问 未授权 + 去授权」。
- 行高由 34 改为最小 36 + 上下 5 pt padding；代理行因两行自然加高，卡片整体仍与右侧快捷动作卡对齐良好，没有挤压 Top 5。
- 值的 `monoM` 12 pt、行距正常；`layoutPriority(1)` 保证权限长文案优先占用宽度，`trailing` 不换行。
- 通过。

### 1.2 DR-03 · 系统工具主按钮

- 12 张卡中仅「刷新 DNS…」为实心琥珀；「重启 Finder / Dock / SystemUIServer、切换隐藏文件、防休眠、QuickLook、打开目录」等 11 个动作全部为次级描边按钮。
- 页面整体琥珀面积从约「12 个橙色按钮」降为 1 个主操作 + 图标/状态点缀，恢复了「唯一信号色」的层级；与总览「快捷动作」卡的 Secondary 风格一致。
- 通过。
- **遗留 P2**：该唯一主按钮的文案是 `刷新 DNS…`（带省略号），视觉上像被截断；建议改为「刷新 DNS」或「刷新 DNS 缓存」并给按钮 `fixedSize(horizontal: true)`，完整说明保留在 `.help`。

### 1.3 DR-04 · 启动项来源分段

- 1180 截图：来源独占一行，六项等宽铺满，选中「全部」为白色 pill；筛选 Chip、搜索、刷新在其下一行，摘要右对齐，层级清楚。
- 960 截图：六个来源仍全部可见；标签缩短为 `用户 Agent / 全局 Agent / 全局 Daemon / 系统 Agent / 系统 Daemon`，没有「…」或末项裁切；自身登录项说明在窄宽下换为两行，按钮未溢出。
- 搜索框 200 pt、刷新按钮 28 pt 与来源行分离，不再互相挤压。
- 通过。

### 1.4 开关琥珀 tint

- 启动项：前 4 行运行中 / 已加载项为**琥珀开态**；失效 / 孤儿项为灰色关态；与左侧绿色「运行中」徽章、失效三角徽章语义一致。
- 设置：审计日志为琥珀开态，演示模式为灰色关态；「页面状态与性能」说明行右侧的 info 图标不干扰主开关。
- 源码：`DesignTokens.swift` 增加固定 sRGB `switchTint`，避免 macOS 26 在非 key 窗口 / 动态色解析下把开态轨道退化为灰；`SBToggle` 使用 `.tint(SBColor.accent.switchTint)`。
- 通过。此前 04:43 设置截图的灰色已确认是**窗口非 key 时系统去色**，不是代码缺陷；本轮 t12 的固定 tint 进一步保证跨窗口状态一致。

### 1.5 DR-22 · 页内状态保留 / 说明

- `AppModel` 保存的上下文：
  - 进程：`processHighCPUOnly`、`processSelectedPID`、`processInspectorShown`；
  - 启动项：来源、搜索、四个筛选 Chip、选中项、检查器；
  - Wi-Fi：频段、搜索；
  - 权限与审计：搜索、模块过滤、结果过滤；
  - 网络 / 工具标签本就由 `AppModel` 保存。
- 各页在 `onAppear` 恢复、`onDisappear` 保存；`t12-process-inspector3.png` 显示进程行选中 + 检查器展开，代码路径与 `ProcessesView.handlePageAppear/savePageState` 一致。
- 明确取舍：设置页新增「页面状态与性能（设计验收 DR-22）」说明——为控制前台 CPU 与内存，切换模块只挂载当前页；进程选中/检查器、启动项搜索与筛选、Wi-Fi 频段/搜索、网络与工具标签保留，**页面滚动位置与代理编辑草稿会重置**。
- 通过（以说明为边界）。这满足了 t13 的「保留 / 说明」判据，也保留了 t9 的性能收益；不再要求所有页面常驻。
- **遗留 P2**：design-system §5.1 仍写「滚动位置、筛选、排序、选中项不丢失」，与本版「滚动位置重置」不一致；建议回写设计文档，把「滚动位置」改为「关键筛选 / 选中 / 检查器状态保留；滚动与草稿重置（性能取舍）」。

---

## 2. 回归与无新增问题

| 项 | 观察 | 结论 |
|---|---|---|
| 品牌一致性 | Pulse Mark、词标、暖纸/石墨、琥珀/青、Signal Rail、通道编号未受改动影响 | 无回归 |
| 颜色 / 对比度 | 未改颜色令牌；琥珀主按钮仍为墨字；开关轨道 `#F2711C` | 无回归 |
| 字体 / 间距 / 圆角 | 状态行行高变化合理；工具卡、启动项卡仍为 12 pt / 16 pt 栅格 | 无回归 |
| 960 pt 最小宽度 | 启动项六来源、筛选 Chip、搜索均可用；未出现横向裁切 | 通过 |
| 工具页主操作唯一性 | 12 卡仅 1 个 Primary | 通过 |
| 页内状态 | 关键上下文通过 `AppModel` 恢复；滚动 / 草稿按说明重置 | 通过（有边界） |
| 构建门禁 | t12 已报 `swift build` 0 warning、`swift test` 71/71、`build_app.sh` 成功 | 采信 t12 结果；本任务不重复构建 |

---

## 3. 剩余 P2（不阻塞设计通过）

| ID | 问题 | 证据 | 建议 |
|---|---|---|---|
| RR-01 | 工具页唯一主按钮文案 `刷新 DNS…` 带省略号，像被截断 | `t12-tools-final2.png`；`ToolsView.buttonTitle` | 改为「刷新 DNS」/「刷新 DNS 缓存」，按钮 `fixedSize(horizontal: true)`，完整说明放 `.help` |
| RR-02 | design-system §5.1 仍承诺「滚动位置」保留，与 DR-22 的取舍说明不一致 | `design-system.md` §5.1；`t12-settings-final2.png` | 回写为「筛选 / 搜索 / 选中 / 检查器保留；滚动位置与代理草稿重置」 |
| RR-03 | t12 的 6 张复核截图仍在 `/tmp`，未入库 | `/tmp/t12-*.png` | 归档到 `docs/qa/rerun/shots/` 或 `docs/qa/shots/` 并在 README 建索引，避免临时文件丢失 |
| RR-04 | 深色模式未随 t12 重截；固定 tint 的深色表现未用截图验证 | 现有深色截图早于 t12 | 补一张深色启动项 / 设置截图，确认开态琥珀与关态灰 |
| RR-05 | 设置页「SysBox设置」标题无空格、内容标题 20 pt（原 P2 未改） | `t12-settings-final2.png` | 改成「SysBox 设置」，标题回到 17 pt |
| RR-06 | `t12-process-inspector3.png` 左侧/右侧被其他窗口压住，截图可读性差 | 截图 | 用干净窗口重截，或在检查器展开时单独截取窗口 |

> 以上均为 P2 打磨 / 证据归档项，不影响本轮设计通过；建议在 v1.0 收尾时顺手处理 RR-01 / RR-02 / RR-03。

---

## 4. 最终结论

**设计复核结论：通过（Pass）。**

原始设计验收的 5 项 P1 中，4 项界面问题已全部关闭，1 项证据问题降级为 P2：

1. **DR-02 状态行截断** → 代理两行、权限完整可读；
2. **DR-03 主按钮过载** → 全页仅 1 个实心琥珀主操作；
3. **DR-04 来源分段溢出** → 1180 / 960 下六项全可见；
4. **开关 tint** → 开态琥珀 / 关态灰，跨设置与启动项一致；
5. **DR-22 页内状态** → 关键上下文保留，滚动 / 草稿重置在设置页明示。
6. **DR-05 证据同步** → `r2-*` + t12 截图已覆盖当前构建，降级为 P2 归档项（RR-03），不阻塞设计通过。

设计验收从上一轮的「有条件通过」改为 **通过**，P0 / P1 均为 0（DR-05 已降级 P2）；剩余 6 项 P2 按迭代处理，不阻塞交付。建议 QA 把 t12 的 6 张截图归档，并在最终发布说明中记录「滚动位置与代理草稿重置」的性能取舍。

**UI Designer** · SysBox 设计复核 v1.0 · 2026-12-19
