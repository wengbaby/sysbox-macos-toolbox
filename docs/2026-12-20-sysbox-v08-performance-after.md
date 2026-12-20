# SysBox v0.8 120Hz 复测：优化前后对照

- 时间：2026-12-20 08:07 (UTC+8)
- 被测构建：`ef20c5a`（v0.8 最终提交），`build/MacToolbox.app` 二进制 2026-12-20 07:44，release `-O`，`sha256 c6543bca9e1d954d66cf9ebad7adf650f2caed027a829f416d229876a8f736f0`
- 基线：`docs/2026-12-20-sysbox-v08-performance.md`（t6，构建 `sha256 2046551…` / HEAD `fa94c75`）
- 结论一句话：**门禁仍未达标（HTR 44.4–249.1 ms/s、每场景 0–8 次 ≥100 ms、帧 P95 25.0–53.8 ms）**，但**切页是决定性改善**（同负载 A/B：hitch −77%、HTR −31%；全矩阵 HTR −36%～−46%），**滚动基本持平**（A/B 中位数 +12%，噪声内），空闲/缩放小幅改善；剩余瓶颈集中在 **页切换整页重建**、**进程数组每 tick 全量发布**、**审计页体积增长**。

---

## 1. 门禁判定（PRD §5 F / US-07）

| 门禁 | 目标 | 实测（四页最差值） | 判定 |
|---|---|---|---|
| HTR（滚动） | ≤5 ms/s | **241.7**（网络）/ 155.6（进程）/ 136.1（启动项）/ 54.6（审计） | ✗ 11–48 倍 |
| HTR（切页） | ≤5 ms/s | **249.1** / 248.2 / 200.5 / 175.0 | ✗ 35–50 倍 |
| 单次卡死 ≥100 ms | 0 次 | 每场景 0–8 次，最大 **425.0 ms**（启动项切页） | ✗ |
| 帧 P95（滚动/切页） | ≤10 ms | 25.0–53.8 ms（网络滚动最差 53.8） | ✗ |
| 帧 P99 | ≤16.67 ms | 34.8–130.7 ms | ✗ |
| 切 Tab 同步阻塞 | 50–100 ms | 268.2 / 332.5 / 185.1 / 210.1 ms（P50） | ✗ |

**未达标**。但相对 t6 有实质进步：切页 HTR −36%～−46%、切页 hitch 数 −57%～−70%、进程页空闲 hitch 128→12、进程/审计滚动 **≥100 ms 卡死归零**。

---

## 2. 方法（与 t6 同口径 + 同负载 A/B 控制）

### 2.1 同口径部分

- 后台注入：`AXPress`（切页 / 翻页 / displayAll）、`AXScrollBar` 位置步进（400 步 × 5 ms ≈ 200 次/秒，等效 120 Hz 连续滚动）、`AXUIElementSetAttributeValue(kAXSize)` 缩放；全程 `active=false`。
- Instruments：`xcrun xctrace record --instrument 'Hitches' --attach <pid> --time-limit 9s`（Blank 模板 + 单仪器，~16 MB/场景），导出 `hitches`（**本进程**卡顿）与 `hitches-frame-lifetimes`（显示器级帧寿命）。
- HTR = 场景窗口内本进程 hitch 时长之和 ÷ 9 s；卡死 = 单次 hitch ≥100 ms。
- 显示器：内建 XDR **2992×1870 @ 120.00 Hz**；窗口 1440×900；进程 1,140 / 启动项 913 / 接口 30（显示 22，分页 12）/ 审计 63 条（分页 20）。

### 2.2 为什么加"同负载 A/B 控制"

首轮 after 矩阵的**遮挡率（31.5%）与 t6（48%）不同**，且测量期间系统负载显著变化（抖音渲染 136% CPU、WindowServer 42%、Virtualization VM 37%）。跨轮绝对 HTR 因此不能直接比。为此追加两组控制：

1. **同负载控制**：从 `dist/SysBox-0.7.0.dmg` 取出 v0.7.0 应用（`sha256 2046551…`，与 t6 基线**同一二进制**），在当前环境复测关键场景 → 老/新在同一时段、同一负载下对比。
2. **单实例 + 同位置 A/B（决定性）**：关闭多实例干扰（曾误留 2 个实例导致 100% 自遮挡），两构建均置于窗口 `(0,0) 1440×900`、**遮挡率均为 0.0%**、交替重复 `proc-scroll` n=3 与新/老各自 `idle`、`switch`。
   - 期间发现并修复测量侧问题：`pgrep -f` 会匹配到启动脚本自身的命令行 → 改用 `ps -Ao pid,comm` 精确取 pid。

---

## 3. 全矩阵前后对照（t6 → v0.8，每场景 9 s）

| 场景 | HTR before | HTR after | ΔHTR | hitch 数 before→after | max before→after | ≥100ms before→after |
|---|---|---|---|---|---|---|
| 进程-空闲 | 214.8 | **60.2** | −72% | 128 → **12** | 133.3 → 125.0 | 2 → 2 |
| 进程-滚动 | 103.7 | 155.6 | +50%¹ | 54 → 126 | 116.7 → **91.7** | 2 → **0** |
| 进程-切页 | 388.9 | **249.1** | −36% | 104 → **32** | 425.0 → 391.7 | 7 → 6 |
| 进程-缩放 | 102.8 | 80.6 | −22% | 41 → 15 | 116.7 → 116.7 | 1 → 1 |
| 启动项-滚动 | 152.8 | 136.1 | −11% | 44 → 40 | 141.7 → 183.3 | 4 → 4 |
| 启动项-切页 | 409.7 | **248.2** | −39% | 84 → **31** | 433.3 → 425.0 | 9 → 8 |
| 启动项-缩放 | 106.5 | 129.6 | +22% | 17 → 21 | 133.3 → 183.3 | 2 → 6 |
| 网络-滚动 | 300.5 | 241.7 | −20% | 208 → **114** | 179.2 → 116.7 | 2 → 2 |
| 网络-切页 | 368.5 | **200.5** | −46% | 74 → **48** | 325.0 → 225.0 | 8 → 6 |
| 网络-displayAll | 63.9 | 52.8 | −17% | 10 → 15 | 116.7 → 116.7 | 2 → 2 |
| 网络-缩放 | 113.4 | 108.8 | −4% | 25 → 48 | 125.0 → 183.3 | 2 → 1 |
| 审计-滚动 | 125.9 | **54.6** | −57% | 66 → **38** | 116.7 → **50.0** | 2 → **0** |
| 审计-切页 | 285.6 | 175.0 | −39% | 84 → **45** | 241.7 → 291.7 | 7 → 5 |
| 审计-缩放 | 96.3 | 102.8 | +7% | 16 → 21 | 116.7 → 116.7 | 2 → 3 |
| 进程-空闲（启动项/网络/审计空闲，after 新增） | — | 156.5 / 44.4 / 75.0 | — | 93 / 14 / 15 | 125.0 / 108.3 / 116.7 | 2 / 1 / 2 |

¹ 该行受遮挡率差异影响最大（t6 48% vs after 31.5%），见 §4 单实例 A/B：滚动实际**持平**。

> 注：after 的 `launch-idle` 93 次 hitch 与 t6 无对照；同负载控制里老构建 `old-launch-idle` 为 22 次 / HTR 90.3，说明启动项页每 tick 仍有空转重绘（见 §7-P1）。

---

## 4. 单实例同位置 A/B（决定性对照，遮挡 0.0%，交替执行）

| 指标 | 老 v0.7.0（同一二进制） | 新 v0.8 | Δ |
|---|---|---|---|
| 进程-空闲 HTR | 67.6 | 81.5 | **+21%（略差）** |
| 进程-空闲 hitch | 18 | 18 | 0% |
| 进程-滚动 hitch（n=3 中位数） | 43（43/40/60） | 48（54/43/48） | +12%（噪声内） |
| 进程-滚动 HTR（n=3 中位数） | 89.8 | 114.8 | +28%（偏退） |
| 进程-切页 hitch | **140** | **32** | **−77% ✅** |
| 进程-切页 HTR | 360.2 | 249.1 | **−31% ✅** |

**读法**：v0.8 的收益集中在**页切换**（−77% hitch），与 R1（去页过渡动画）一致；**滚动/空闲没有变好也没有明显变坏**——说明 t3/t9 里"卡片/分段去 shadow、网络 LazyVGrid、回顶去动画"对这两页的滚动是中性（网络页滚动确有 −20%～−45%，见 §3），而**2 s tick 的全量发布**仍是空闲与滚动抖动的底噪（见 §7-P1）。

同负载控制（老构建、当前环境、遮挡 0%）：`proc-idle` HTR 113.9 / 28 hitch、`proc-scroll` 104.2 / 43、`proc-switch` **360.2 / 140** —— 与 A/B 一致。

---

## 5. 切 Tab 同步阻塞（AXPress 阻塞，n=12/页）

| 切到 | before P50 | after P50 | Δ | after P95 |
|---|---|---|---|---|
| 进程 | 303.9 | 268.2 | −12% | 272.0 |
| 启动项 | 357.6 | 332.5 | −7% | 338.1 |
| 网络 | 280.9 | **185.1** | **−34%** | 185.4 |
| 权限与审计 | 164.7 | 210.1 | **+28%（变慢）** | 212.0 |

审计页变慢与 v0.8 该页体量增长一致（`AccessAuditView.swift` +373 行：管理员助手状态中心、权限卡、健康检测、审计筛选/分页）。网络页因接口卡改为惰性分页（12/页）明显变快。

---

## 6. t3/t9 补丁逐项验证（代码 + 实测）

| 补丁 | 代码现状（`ef20c5a`） | 实测 |
|---|---|---|
| R1 页过渡去动画 | `RootView.swift:212` 保留 `.id(app.selection)`（注释注明"去掉位移过渡"）；页面 `.transition` **已移除**（现存 `:223` 的 transition 属于命令面板）；`:230` 只保留 `commandPaletteVisible` 的动画 | ✅ 切页 hitch −77%（A/B）、−57%～−70%（矩阵） |
| R3 卡片/分段去 shadow | `SBControls.swift:125-130` 选中态 shadow **已删**（改 `border.control` 描边）；`SBCard.swift:123-124` 双 shadow **仍在**，但 `.sbInteractiveCard` 仅 `ToolsView` 使用，四页不受影响 | ✅ 分段控件生效；卡片项对本任务四页无影响 |
| R2 2 s tick 去重 | `ToolboxStore.swift:321-329` `applyProcessSummary` 按"可见切片"容差去重；`:353-375` 吞吐/CPU/内存同样按 0.05–1 MB / 0.1 pp 容差；`:378-382` `finishPeriodicTick` 无可见变化不写 `lastRefreshAt`。**但 `:481-484` 仍在每个 tick 无条件 `processes = samples`** | ⚠️ 部分生效：矩阵空闲 214.8→60.2（−72%），但 A/B 空闲 18=18 → tick 底噪仍在（见 §7-P1） |
| R4 网络 LazyVGrid | `NetworkInterfacesTraffic.swift:45-62`：注释明写"惰性网格必须是 ScrollView 的直接子视图（R4）"，改 `ScrollView { LazyVGrid }` + `.transaction { $0.animation = nil }`；接口 12/页 | ✅ 网络滚动 208→114 hitch、HTR −20%；网络切页 HTR −46%、阻塞 −34% |
| R9 回顶去动画 | `ProcessesView.swift:342`、`LaunchItemsView.swift:534` 均为无动画 `proxy.scrollTo(…, anchor: .top)` | ✅ 切页/翻页的位移动画成本消失（进程页切页 HTR −36%） |
| R7 行高固定 | `ProcessesView.swift:1050` `.frame(height: 32)` | ✅ 已具备（本任务未单列指标） |
| R8 图标解码 | `SBAppIcon.swift:55-58` `Task.detached` 返回 `NSImage`（解码离开主线程）；`:47` 仍是线性 LRU（512 项） | ⚠️ 主要项已做，LRU 查找留 P3 |

---

## 7. 剩余瓶颈与最小改法

### P1-a `processes` 数组仍每 tick 全量发布（A/B 空闲/滚动不退的主因）

- **证据**：A/B 空闲 18=18（HTR 81.5 vs 67.6）；启动项 idle 93 hitch（无 tick 去重的页面更差）；矩阵空闲仍有 12–93 次。
- **位置**：`Sources/MacToolboxCore/State/ToolboxStore.swift:482-485`
  ```swift
  if isProcessListPublishingEnabled {
      processes = samples            // ← 每 2 s 无条件发布整数组
      didPublishDuringTick = true
  }
  ```
- **最小改法**：复用同文件已有的容差基础设施（`ProcessSummary.isVisiblyUnchanged` / `PublishTolerance`），对**可见页切片**做摘要比对后再发布：
  ```swift
  if isProcessListPublishingEnabled, !Self.visibleSliceUnchanged(samples, processes) {
      processes = samples; didPublishDuringTick = true
  }
  ```
  `visibleSliceUnchanged` 只比「首 50 行的 (pid, cpu 0.1pp, rss 1MB, 状态) + 总数」，O(50) 而非 O(1140)。

### P1-b 页切换仍整页重建（切页 max 391–425 ms 的来源）

- **证据**：A/B 切页 32 hitch 但 max 391.7、6 次 ≥100 ms；矩阵切页 P95 hitch 154–375 ms。
- **位置**：`Sources/MacToolboxApp/Shell/RootView.swift:212` `.id(app.selection)`（每次切页销毁/重建整页，含 50 行 × 图标请求）。
- **最小改法**（二选一，均只动一处）：
  1. 保留 `.id()` 但给**最重的两页**（进程/启动项）加轻量缓存：把 `pageView` 的 `id` 改为 `app.selection.isPaginatedList ? .constant(0) : app.selection`（牺牲"跨页状态重置"，换首次帧复用）；
  2. 或改 `ZStack { 页面们.opacity(当前 ? 1 : 0) }` 但仅常驻最近一页（`lastSelection`），其余照旧销毁——把"重建"从 100% 降到 50%。
- **备选更省事**：把 `SBAppIcon` 冷启动请求合并为一次预取（当前每行独立 Task），切页时可省首帧等待。

### P2-a 审计页体量增长导致切页变慢

- **证据**：tablat 164.7→210.1 ms（+28%）；`AccessAuditView.swift` +373 行。
- **位置**：`Sources/MacToolboxApp/Features/Access/AccessAuditView.swift:63` 的 `SBPageScroll`（非惰性 VStack）内包含状态中心、权限卡、健康检测等重块。
- **最小改法**：把「管理员助手状态中心」的健康检测明细放进 `DisclosureGroup(isExpanded: false)`（默认收起、展开才构建），首帧只建摘要卡。

### P2-b 侧栏对 `selection` 挂动画

- **位置**：`Sources/MacToolboxApp/Shell/SidebarView.swift:131` `.animation(reduceMotion ? nil : SBMotion.snappy, value: app.selection)`。
- **最小改法**：把动画从侧栏外壳下沉到行背景（`SidebarRailRow` 的选中高亮层加 `.animation(SBMotion.snappy, value: isSelected)`），避免整侧栏参与同一事务。

### P2-c 外部跳转仍带动画定位

- **位置**：`Sources/MacToolboxApp/Features/Processes/ProcessesView.swift:348-353`（`asyncAfter(0.05)` + `withAnimation(0.2) { proxy.scrollTo(…) }`）。
- **最小改法**：外部跳转也改为无动画定位（与 R9 一致），把 0.05 s 延后改为下一帧 `onAppear` 触发。

### P3 图标缓存线性查找

- **位置**：`SBAppIcon.swift:47` `order.firstIndex(of:)`（512 项 × 每页 50 次渲染）。
- **最小改法**：`order` 改环形缓冲 + `[String: Int]` 槽位表，或直接删掉 LRU 顺序（键空间本就有界，与 v0.8 P2-5"清理过期 LRU 注释"一致）。

### P3 卡片双 shadow（非四页问题，留清账）

- **位置**：`SBCard.swift:123-124`。目前只有 `ToolsView.swift:203` 使用 `.sbInteractiveCard`；若后续把交互卡用到核心页，双 shadow 会立刻回到 render 归因里。建议常态 shadow 与 glow 收敛为单层 + 描边。

---

## 8. 复测口径建议（重要：HTR 绝对值受环境影响很大）

本次两次测量（t6 48% 遮挡 / 本轮 31.5%）与系统负载差异，足以让同一构建的 HTR 相差 30–60%。建议 v0.8 验收固定如下流程：

1. **单实例**：`ps -Ao pid,comm | awk '/MacToolboxApp/'` 确认只有 1 个进程（多实例会互相遮挡，直接污染 hitch）。
2. **固定几何**：窗口 `1440×900 @ (0,0)`，记录 `CGWindowList` 计算的遮挡率（应为 0%）；记录 `vm.loadavg` 与 `ps -A -o %cpu | sort -rn | head`。
3. **n≥3 取中位数**，新老构建**交替**跑（A/B/A/B/A/B），用"差值"判定回归，不用绝对值判定门禁。
4. 门禁判定仍需绝对值，但应标注环境：`遮挡 ≤5%`、`loadavg < 8`、无并发构建/录屏/虚拟机。
5. 复核脚本：`/tmp/v08/run_measure.sh`（矩阵）、`/tmp/v08b/run_ab.sh`（单实例 A/B）、`/tmp/v08b/run_ab2.sh`（重复滚动）、`/tmp/v08/parse_frames.py`（HTR/分位/卡死统计）。

---

## 9. 附带发现（非性能，需发布侧确认）

`build/MacToolbox.app/Contents/Info.plist` 仍是 **0.7.0 / Build 3**，而 `Resources/Info.plist` 已是 **0.8.0 / Build 4**（两者 md5 不同）。07:44 那次组装沿用旧版本号（`scripts/build_app.sh` 的 `APP_VERSION`/`APP_BUILD` 覆盖），因此"Info 0.8.0/Build 4"在当前 `build/` 产物上不成立；`dist/` 下也没有 0.8.0 DMG（只有 0.6.0 / 0.7.0）。建议发布前重跑 `scripts/build_app.sh` 并校验 `PlistBuddy -c 'Print :CFBundleShortVersionString'`。

---

## 10. Not checked / 风险

- 未测真实触控板滚动、前台 `active=true`、图表 hover（后台追踪区不触发）、深色模式、外接 60 Hz 屏。
- 滚动 A/B 样本 n=3/构建，中位数差 +12%（hitches）/ +28%（HTR）仍在噪声带内；若要断言"无回归"，建议再跑 5 次/构建。
- 本轮"启动项/网络/审计空闲"为新增对照，t6 未测，只能与"同负载老构建"比（老 `launch-idle` 22 vs 新 93 → 启动项页空闲仍有 4 倍差，需按 P1-a 思路补该页的发布去重）。
- 报告未更新 `AGENTS.md` 索引、未 `git commit`（本任务约定只写 docs 与 `/tmp` 脚本）。

---

## 附录 A：本轮文件

| 路径 | 说明 |
|---|---|
| `/tmp/v08b/run_after.sh` | 复测主编排（4 页 × idle/scroll/switch/resize + 网络 displayAll + tablat） |
| `/tmp/v08b/run_control.sh` | 同负载控制（v0.7.0 DMG 应用复跑关键场景） |
| `/tmp/v08b/run_ab.sh` / `run_ab2.sh` | 单实例同位置 A/B（idle/scroll/switch；滚动重复 n=3） |
| `/tmp/v08b/compare.py` | before/after 表生成 |
| `/tmp/v08/parse_frames.py` | hitches / 帧寿命 → HTR、分位、≥100 ms 统计（与 t6 同一脚本） |
| `/tmp/v08b/measures/*.xml` | 本轮全部原始导出（trace 已删除，单场景 ~16 MB） |

## 附录 B：复现（最小集）

```bash
# 1) 单实例 + 固定几何
ps -Ao pid,comm | awk '/MacToolboxApp/ && !/grep/ {print $1}'   # 必须只有 1 个
/tmp/v08/sbdrive resize --w 1440 --h 900; /tmp/v08/sbdrive move --x 0 --y 0
/tmp/v08/sbdrive occlusion        # 期望 occluded=0.0%
/tmp/v08/sbdrive press "进程"

# 2) 9 s trace + 5 s 滚动
xcrun xctrace record --instrument 'Hitches' --attach $(ps -Ao pid,comm | awk '/MacToolboxApp/ && !/grep/ {print $1}' | head -1) \
  --time-limit 9s --output /tmp/v08b/m/x.trace --no-prompt &
sleep 2.6; /tmp/v08/sbdrive barstep --steps 400 --gap 5 --to 1; /tmp/v08/sbdrive barstep --steps 400 --gap 5 --to 0; wait

# 3) 导出 + 统计
xcrun xctrace export --input /tmp/v08b/m/x.trace --xpath '/trace-toc/run[@number="1"]/data/table[@schema="hitches"]' > /tmp/v08b/m/x.hitches.xml
python3 /tmp/v08/parse_frames.py /tmp/v08b/m
```
