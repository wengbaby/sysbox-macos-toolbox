# SysBox v0.6 设计增量复核（t9）：P1 关闭确认与最终结论

| 项目 | 内容 |
|---|---|
| 文档 | `docs/design-review-v06-addendum.md`（主报告 [design-review-v06.md](design-review-v06.md) 的追加节） |
| 时间 | 2026-12-19 23:13–23:20（UTC+8） |
| 作者 | UI Designer（Workbuddy 专家团队 · ui-designer） |
| 复核对象 | `HEAD=12544c7`（`fix(ui): make process inspector an overlay and keep app column visible`，23:12）；主报告基线 `0c69e00`、`HEAD=0c37991` 旧构建 |
| 证据 | `docs/screenshots-v06/` 4 张（随 `12544c7` 一同提交）：`process-drawer-1180x760.png`、`process-drawer-960x700.png`、`process-1180x760.png`、`launch-confirm-1180x760.png`；`git show 12544c7 -- Sources/MacToolboxApp/Features/Processes/ProcessesView.swift Sources/MacToolboxApp/Features/LaunchItems/LaunchItemsView.swift`；`Resources/Info.plist` |
| **最终结论** | **设计验收通过（Pass）**：P0 = 0，P1 = 0；主报告 P1-01 关闭，P2-09 / P2-10 关闭，版本徽章 v0.6.0 确认；遗留 8 项 P2 + 2 项新 P2/P3，不阻塞 v0.6 交付 |

---

## 0. 逐项关闭确认

| 项 | 判据 | 结果 | 证据 |
|---|---|---|---|
| **P1-01** 进程抽屉挤压主表 | ① 抽屉是 overlay、不参与宽度分配；②「应用」列保留；③ 960/1180 主表零重排；④ ×/Esc/遮罩三通道关闭 | **关闭** | ① diff 删除 `reserve` 与 `padding(.trailing,)`，改 `ZStack` + 8 pt 内缩悬浮（`ProcessesView.swift:105/463/468`）；② 应用列移到**首列**、去掉 `compactColumns` 条件（diff `headerRow`/`ProcessRow`）；③ 对比无抽屉截图：应用列 x≈268、名称列 x≈410、分页栏左文案 x 不变，PID/CPU/内存仅被覆盖不位移；④ `keyboardShortcut(.cancelAction)`（`:538`）、`×` 按钮、`Color.black.opacity(0.05)` 遮罩点按（`:105`） |
| **P2-09** 跨筛选保留选中 | 切来源/筛选/搜索后清空勾选 | **关闭（代码级）** | `resetPaging()` 现含 `selectedIDs.removeAll()`（`LaunchItemsView.swift:202`），作用域覆盖 `searchText`、`scopeFilter`、四个筛选 Chip（`:143-148`）；注释写明「否则会保留看不见的目标」。截图未演示切换，但逻辑确定 |
| **P2-10** 确认按钮省略号 | 主按钮不带 `…` | **关闭** | `confirmTitle: "移入废纸篓"`（`LaunchItemsView.swift:837`，diff 单行）；`launch-confirm-1180x760.png` 主按钮显示「移入废纸篓」 |
| 版本徽章 | 截图显示 v0.6.0 | **关闭** | 4 张截图侧栏徽章均为 `v0.6.0`；`Resources/Info.plist` = 0.6.0；截图与修复同 commit（`12544c7`） |

---

## 1. 增量观察记录

### 1.1 进程抽屉 · 1180×760（`process-drawer-1180x760.png`）

- 抽屉为右侧悬浮面板：距右/上/下 8 pt，`RoundedRectangle(12)` + 1 pt 描边 + `shadow(0.18, r24, x-6)`；主内容区无重排、无横向滚动条。
- 表头可见「应用 | 名称」两列；应用列在首列且**抽屉打开时仍完整可见**（`WindowServer`、`mDNSResponder`、`抖音` 等），名称列延伸到抽屉下方被覆盖——即 overlay 的预期行为，不是挤压。
- 抽屉内容：`PID 403 · 受保护`、`01 · 身份`（父进程/用户/属主/架构/CPU 口径/线程数/启动时间/常驻内存/Footprint）、底部 `挂起`/`在 Finder 中显示`/`复制 PID`，危险区 `终止 (SIGTERM)`/`强制退出` 对系统进程置灰并给出「WindowServer 受保护，禁止操作」说明。
- 三个关闭通道齐备：`×`、Esc（`.cancelAction`）、点遮罩；遮罩为 5% 黑，仅拦截点击不压暗（与启动项页一致）。

### 1.2 进程抽屉 · 960×700（`process-drawer-960x700.png`）

- 同结构；抽屉覆盖 PID/CPU/内存列，应用 + 名称仍可见；表格未被压缩，名称列文字 `com.apple.DriverKit-Ap…` 为自身 tail 截断，不是抽屉挤压造成。
- 抽屉底部操作栏与危险区完整可见，无越界、无被窗口右缘裁切。

### 1.3 进程列表 · 1180×760 无抽屉（`process-1180x760.png`）

- 列顺序：应用（156）| 名称（弹性）| PID（56）| CPU % · 单核（96）| 内存（88）；应用列常显（`抖音`、`Pachat`、`WindowServer`），不再受窗口宽度或抽屉状态影响。
- 与 1.1 同一构建对比，列起点一致 → 证明抽屉不再触发列分层/重排（原 `compactColumns` 已删除）。
- 分页栏 `共 1,129 项 · 第 1–50 项 / 共 23 页 / 50 条/页` 完整。

### 1.4 启动项删除确认（`launch-confirm-1180x760.png`）

- 主按钮「移入废纸篓」无省略号，未勾选「我已了解」时为浅红禁用态；取消按钮为描边次级。
- 影响清单较上一轮更完整：`目标数量 50 项（用户级 9 · 系统级 16 · 跳过 25）`、示例 plist（用户 /Library、系统 /System/Library）、**`将跳过 25 项：/System/Library、com.apple.* 或 SIP 保护项（只读）`**、可逆性、`其中 16 项需要管理员授权（合并为一次系统授权框）`。
- 与主报告 D 域判据一致：合并一次授权、移入废纸篓可恢复、勾选后才可执行。

---

## 2. 新发现（不阻塞）

| ID | 问题 | 证据 | 建议 |
|---|---|---|---|
| P2-11 | 进程「应用」列移到首列后仍**没有排序入口**（表头是纯 `Text`，无 `sortHeader`）；规范 §5 期望点击应用列头按应用名排序 | `ProcessesView.swift:332-336`；`process-1180x760.png` 表头「应用」无排序箭头 | 把该 `Text("应用")` 换成 `sortHeader("应用", key: .app)`——核心 `ProcessSortKey.app` 与 `appDisplayName` 比较器已就绪（`ProcessModels.swift:177/240`），改动约 1 行 |
| P3-01 | 抽屉覆盖分页栏右侧（页码总数 / 50 条/页 / 共 N 页），抽屉打开时这些控件的可点区域被遮 | `process-drawer-1180/960` 底部 | overlay 的预期副作用，关闭即恢复；若在意可在抽屉底部让出 40 pt |

---

## 3. 遗留 P2 现状（不阻塞 v0.6）

| ID | 问题 | 状态 |
|---|---|---|
| P2-02 | 应用列无 18×18 真实应用图标 | 未处理（主报告已列，团队任务未含） |
| P2-03 | 抽屉宽度固定 344（1180 规范期望 380） | 未处理；当前与进程/启动项一致，可接受 |
| P2-04 | 启动项 Label 未独立成列（主+副标题） | 保留（t3 任务口径） |
| P2-05 | 分页「上一页/下一页」图标化、每页条数菜单隐藏箭头 | 未处理 |
| P2-06 | 总览 CPU 无双口径副文案、内存无分项 tooltip | 未处理 |
| P2-07 | 960 总览四卡 3+1 留白、工具页 tabs 截断 | 未处理 |
| P2-08 | 证据缺口：仍缺暗色顶栏、滚动后 1 pt 分隔线、第 2 页/搜索重置、传感器不可用 4 类截图 | **部分关闭**：版本徽章已 v0.6.0；其余 4 类仍未补，按 P2 归档（对应逻辑均有代码 + 亮色证据） |
| P2-11 | 应用列无排序入口（本轮新增） | 建议 v0.7 |

---

## 4. 最终结论

**设计验收：通过（Pass）。**

- **P0 = 0**：无随机横线/玻璃胶囊、分页不遮数据、启动项抽屉零挤压、无假传感器数据、CPU/内存口径正确（主报告）。
- **P1 = 0**：唯一 P1-01（进程抽屉挤压主表 + 隐藏应用列）已在 `12544c7` 关闭，1180/960 双尺寸截图为证；Esc/×/遮罩三通道齐备。
- **P2 = 8 项遗留 + 1 项新增**（图标、抽屉宽度、Label 合并列、分页可发现性、CPU/内存透明度、960 布局、证据缺口、应用列排序）+ 1 项 P3（抽屉覆盖分页器）；均不影响 v0.6 的结构与可用性，建议 v0.7 统一处理图标与抽屉宽度、顺手补应用列排序。

**UI Designer** · SysBox v0.6 增量复核 · 2026-12-19 23:20
