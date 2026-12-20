# SysBox v0.8 Batch1 测量校准 + footprint 拆账 + A/B

- 时间：2026-12-20 12:33 (UTC+8)
- 基线构建（pre）：`412aab3`（09:24，bundle 0.8.0/4），快照 `/tmp/v08c/pre.app`
- Batch1 构建（post）：`76b85de`（t19：RootView 去 `.id`、TabSwitch signpost、SBLineChart 几何缓存），用干净 `git worktree` 构建后保留为 **`/tmp/v08c/post.app`**（sha `9d2d507d4beaec24…`，**不含 t21 的 NSTableView 原型**；worktree 已移除，构建产物已备份）
- 口径：`xcrun xctrace --instrument 'Hitches'` 单仪器 9 s/场景；`AXScrollBar` 步进滚动（400 步 × 5 ms）；`log stream --signpost` 取 t0/t1/t2；`footprint -p` + `vmmap -summary` + `heap -s`

**一句话结论**：footprint 拆账完成（**增长几乎全在 MALLOC/SwiftUI，图形表面只占 2–3%**）；0% 遮挡在本机**做不到**（最佳 57%），已改用 **Commit hitch**（`hitches-updates`）作为抗遮挡口径并验证；**Batch1 的 A/B 在当前环境不可判定**——loadavg **23.6**、并发 `swift-frontend` 98.7%、两个他人实例（`/tmp/sb-t21`、`/tmp/sysbox-t19`）且我的 pre 实例在 12:21 被外部 kill，交错采样自相矛盾（pre 38↔94、post 32↔80）。t0/t1/t2 打点已验证可采（`进程 369 ms / 总览 130 ms`，受同负载污染）。

---

## 1. 环境与干扰证据（为什么 A/B 不可判定）

| 项 | 值 |
|---|---|
| loadavg | **23.58 / 22.59 / 20.40**（t14 同时段为 8.66） |
| Top CPU | `swift-frontend` **98.7%**（并发 release 构建中）、`remotepairingd` 65.9%、`Virtualization.VM` 58.2%、`WindowServer` 37.9% |
| 他人实例 | `/private/tmp/sb-t21/…`（NSTableView 原型）、`/private/tmp/sysbox-t19/…` 同时运行 |
| 我的实例 | pre（`412aab3`）在 12:21:19 后全部场景返回 0 hitch（被外部 `killall MacToolboxApp`），有日志 `/tmp/v08c/pre2.log` |
| 桌面遮挡 | 7 个 layer-0 窗口压在 SysBox 之上；网格扫描 25 个位置 × 3 种尺寸，**最低 57.0%（1440×900 @1560,1150）**，见 §3 |

> 结论：本轮只能交付「静态量」（footprint 拆账）与「方法校准」（遮挡/Commit 口径/signpost 通路）；**任何 hitches 的 A/B 数字都不足以下结论**，需在无并发构建、单实例、固定位置下重跑（§7 给了可执行协议）。

---

## 2. footprint 拆账（核心交付）

### 2.1 状态矩阵（构建 `412aab3`，窗口 1440×900）

| 状态 | footprint | MALLOC | AG(zone) | QuartzCore | IOSurface | IOAccel | CG raster¹ |
|---|---|---|---|---|---|---|---|
| 冷启动（总览 57 s） | 96 MB | 53.3 MB | 7.7 MB | 1.6 MB | 0 KB | 0.1 MB | 0.5 MB |
| 总览静置（1 min） | 93 MB | 65.3 MB | 7.7 MB | 2.1 MB | 400 KB | 0.9 MB | 1.0 MB |
| 访问全部 8 页后回总览 | 102 MB | 75.3 MB | 7.8 MB | 2.2 MB | 0 KB | 0.9 MB | 0.6 MB |
| 进程页翻 7 页（图标预热） | 143 MB | — | — | — | 1.0 MB | 0.8 MB | — |
| **进程页翻 10 页（峰值区）** | **241 MB** | **160.3 MB** | **34.8 MB** | 2.2 MB | 0 KB | 0.9 MB | 0.8 MB |
| 磁盘页静置 | 95–110 MB | 70.3 MB | 7.8 MB | 2.2 MB | 1.2 MB | 0.8 MB | 0.6 MB |
| 磁盘清理扫描中/后 | **158 MB** | — | — | — | 1.2 MB | 0.8 MB | — |

¹ CG raster = `CoreGraphics` + `CG image` + `CoreUI image data` + `Accelerate image backing stores` + `IOSurface`。

### 2.2 构成（按占比）

对 QA 口径的 178 MB（总览）/199 MB（磁盘）不可精确复现（构建与状态都不同：QA 为 `8939ac8` 且含更久预热），但**同一进程内各成分的占比是稳定的**：

| 成分 | 冷 96 MB | 暖 241 MB | 说明 |
|---|---|---|---|
| MALLOC（含各 zone） | 53.3 MB（**56%**） | 160.3 MB（**67%**） | 增长主因 |
| AttributeGraph（AG zone） | 7.7 MB（8%） | **34.8 MB（14%）** | SwiftUI 依赖图，翻页累积后不回缩 |
| QuartzCore zone | 1.6–2.2 MB（2%） | 2.2 MB（0.9%） | 稳定 |
| IOSurface + IOAccelerator | 0.1–1.0 MB（≈1%） | 0.9 MB（0.4%） | **与内存无关** |
| CG raster | 0.5–1.0 MB（≈1%） | 0.8 MB（0.3%） | **与内存无关** |
| 其余（`__DATA`、栈、dyld 共享缓存 dirty） | ≈4–5 MB | 4–5 MB | 稳定 |

→ **图形类（IOSurface/IOAccelerator/CA/CG raster）合计只有 2–3 MB（≈2%），内存问题不是 GPU 表面**；178/199 MB 的增量来自 **MALLOC + AttributeGraph**。

### 2.3 heap 归因（暖态 241 MB 时，`heap -s`）

| 类 | 字节 | 节点 |
|---|---|---|
| `non-object`（malloc 原始块） | 43.3 MB | 702,008 |
| **`Swift._DictionaryStorage<ObjectIdentifier, SwiftUI.AnyTrackedValue>`** | **17.6 MB** | 16,678 |
| `Closure context` | 8.7 MB | 84,544 |
| **`_ContiguousArrayStorage<SwiftUI.AccessibilityAttachmentStorage>`** | **6.8 MB** | 4,460 |
| `Swift Metadata` | 4.4 MB | 287 |
| `_ContiguousArrayStorage<SwiftUI.DisplayList.Item>` | 3.7 MB | 20,774 |
| `SwiftUI.LayoutEngineBox<UnaryLayoutEngine<_FrameLayout>>` | 3.5 MB | 5,533 |
| `SVGAttribute`（CoreSVG，SF Symbol 解析） | 0.9 MB | 7,949 |
| `SwiftUI.TypedElement<HelpStyleConfiguration>`（`.help()` 提示） | 0.4 MB | 5,124 |

**读法**：暖态内存的四大块是 **SwiftUI 依赖跟踪（AnyTrackedValue）/闭包 / AX 附件 / DisplayList**——都是「视图树规模」的函数，不是数据缓存。`.help()` 与 SF Symbol 解析也在列表里，属于可优化项（见 §6）。

### 2.4 结论

1. 「178 MB 总览 / 199 MB 磁盘」= **预热 + 翻页/扫描后的峰值态**，不是冷启动态；本机构建上对应 143 MB（7 页）与 158 MB（扫描），241 MB（10 页）为上限。
2. 要压 footprint，唯一有效的方向是 **削减视图树与 AX 附件规模**（AG zone 34.8 MB 是直接证据），而不是动 CG/GPU 表面。
3. AG zone 从 7.7 → 34.8 MB 且离开页面后**不回缩**：`malloc_zone_pressure_relief` 或减少 `.id()` 重建都值得试；v0.8 Batch1 去掉 `.id()` 后应能抑制这部分（本轮被并发干扰，未取到可信前后值）。

---

## 3. 遮挡校准（0% 做不到 → 改用 Commit 口径）

### 3.1 网格扫描（25 点位 × 3 尺寸，`CGWindowListCopyWindowInfo` 40×40 采样）

| 尺寸 | 最佳位置 | 遮挡率 |
|---|---|---|
| 1440×900 | (1560, 1150) | **57.0%** |
| 960×700 | (0, 0) | 69.9% |
| 1180×760 | (0, 0) | 73.5% |

桌面被 7 个窗口（抖音、Chrome、ego lite、v2rayN、Windows App…）覆盖，**不可能在不移动用户窗口的前提下取到 0%**。本轮所有测量固定在 (1560,1150) 1440×900、遮挡 57.0%。

### 3.2 Commit hitch 口径（抗遮挡）

```
Commit 帧   = xctrace `hitches-updates` 表中 process = MacToolboxApp 的行（每行 = 一次 app update / commit）
帧色        = Green（按时）/ Purple（次优）/ Brown（超预算）/ Red（严重）
Bad ratio   = (Brown + Red) / Commit 帧
Commit HTR  = Σ max(0, duration − 8.33 ms) over Brown+Red ÷ 9 s
```
实测证明该口径可用且**与遮挡无关**（同一场景遮挡 57% 时，总 hitch 从 32 波动到 132，而 commit P50/P95 稳定在 1.7–10 / 10–17 ms）：

| 场景（post，57% 遮挡） | commit 帧 | commit P50 | P95 | P99 | Bad ratio | Commit HTR |
|---|---|---|---|---|---|---|
| 进程-滚动 | 326 | 1.71 | 10.54 | 17.04 | 36% | 7.4 |
| 进程-切页 | 337 | 7.93 | 17.26 | 46.44 | 38% | 37.6 |
| 启动项-滚动 | 351 | 9.99 | 28.78 | 53.02 | 36% | 64.8 |
| 启动项-切页 | 317 | 8.15 | 16.22 | 59.13 | 36% | 34.5 |
| 网络-滚动 | 191 | 3.40 | 17.10 | 20.76 | 13% | **3.4** |
| 网络-切页 | 378 | 8.17 | 12.55 | 33.15 | 36% | 49.1 |
| 审计-滚动 | 318 | 1.80 | 10.00 | 15.22 | 35% | 5.1 |
| 审计-切页 | 267 | 8.24 | 15.42 | 43.09 | 39% | 30.1 |

→ **门禁仍未达标**：Commit HTR 3.4–64.8 ms/s（≤5），且 **35–39% 的 commit 帧超 8.33 ms 预算**。唯一低于门禁的是「网络-滚动 3.4」和「审计-滚动 5.1」——说明滚动侧已接近，**切页侧（30–49）仍是主瓶颈**。

> 注：`启动项-resize` / `审计-resize` 两段导出为空（0 行）：57% 遮挡下缩放期间该窗口未提交新帧 → **遮挡 >50% 时缩放不可测**，必须列入协议（§7）。

---

## 4. Batch1 A/B（不可判定，附原始样本）

### 4.1 交错单场景（pre `412aab3` / post `76b85de`，同位置 57% 遮挡，成对交替）

| 轮次 | 场景 | post hitch / HTR / commit HTR | pre hitch / HTR / commit HTR |
|---|---|---|---|
| r1 | 进程-滚动 | 38 / 84.3 / 12.9 | 43 / 72.2 / 13.5 |
| r2 | 进程-滚动 | 80 / 179.6 / 24.6 | 38 / 81.5 / 6.9 |
| r1 | 进程-切页 | 50 / 321.3 / 46.5 | 43 / 392.6 / 50.4 |
| r2 | 进程-切页 | 53 / 412.0 / 66.5 | 43 / 391.7 / 69.1 |

同构建两轮之间摆动 **post 38↔80、pre 38↔94**，量级超过待测差异（t19 自报切页 −26%）——**判定：不可判定**，不做结论。

### 4.2 t0/t1/t2（仅 post 有打点；`log stream --signpost`）

20 次切页（进程/总览交替，按奇偶配对分工），当前 loadavg 23.6：

| 目标页 | n | t0→t1 P50 | P95 | max | t0→t2 P50 | P95 | max |
|---|---|---|---|---|---|---|---|
| 进程 | 10 | **369 ms** | 394 | 394 | 380 | 801 | 801 |
| 总览 | 10 | **130 ms** | 146 | 146 | 131 | 300 | 300 |

- 打点链路**已验证可用**：`log stream --signpost --predicate 'subsystem == "com.sysbox.perf"'` 能拿到 begin/t1/t2/end 四行，时间戳可直接算 t1−t0、t2−t0。
- **但消息体全部 `<private>`**（格式串未标 `privacy: .public`），数字只能靠时间戳差；且当前数值被并发构建抬高（t19 自报 159 ms）。
- 建议：把 `measureTabSwitch` 三个格式化参数加 `privacy: .public`，QA 就能不开 Instruments 直接 `log show` 取分布。

---

## 5. 结论清单

1. **footprint**：构成已拆清；MALLOC 56–67%、AG 8–14%、图形类仅 ≈2%。「178/199 MB」是预热/扫描峰值，不是基线；要降只能削视图树与 AX 附件（AG zone 34.8 MB @ 241 MB 态）。
2. **遮挡**：本机 0% 不可达（最好 57%）；已建立 Commit hitch 口径并证明其稳定性；**缩放需 ≥30% 可见**才测得到。
3. **Batch1**：打点通路与 `.id` 去除都已落地，但 A/B 在当前争用环境（loadavg 23.6 + 并发构建 + 他人实例）**无法判定**；唯一可信的是 commit 侧绝对值仍超标（§3.2）。
4. 门禁（P95≤10 ms / 无≥100 ms / HTR≤5）**仍未达标**，滚动侧接近（3.4–7.4），切页侧 30–49 ms/s。

---

## 6. 下一步最小改法

| # | 目标 | 位置 | 最小改法 |
|---|---|---|---|
| M1 | 让 t0/t1/t2 免 Instruments 可取 | `Sources/MacToolboxApp/Shell/RootView.swift:206-211`（`emitEvent` 的插值） | 三处格式化参数加 `privacy: .public`（`"\(seq, privacy: .public) … \(String(format: "%.2f", t1), privacy: .public)ms"`），一行改动，QA 可 `log show --signpost` 直接出表 |
| M2 | 压 AG zone（7.7→34.8 MB 不回缩） | 页宿主 / 列表容器 | Batch1 已去 `.id()`；再加「离开页面 2 s 后 `malloc_zone_pressure_relief(nil, 0)`」一次（一行 `Darwin` 调用，需在 `WindowActivityMonitor` 的可见性回调里），仅在后台/遮挡态触发 |
| M3 | 削 AX 附件 6.8 MB / 4,460 条 | `ProcessesView` 行、`SBKVRow` | 行内 `Text` 的 `.accessibilityElement(children: .combine)` 合并为 1 个元素；列表行不再逐字段加 `.help()`（→ 减少 `HelpStyleConfiguration` 5,124 个 TypedElement） |
| M4 | 图标/SF Symbol 解析 0.9 MB（`SVGAttribute` 7,949 条） | `SBAppIcon`/行图标 | 每个 SF Symbol 名做 `NSImage(systemSymbolName:)` 静态缓存（同 symbol 只解析一次） |
| M5 | 切页 30–49 ms/s 的 commit 成本 | 各页首帧 body | 首帧只渲染「骨架 + 折叠态重块」：审计页状态中心健康明细、网络页卡片次级 KV 行延后一帧（`Task { await Task.yield() }` 后再展开） |
| M6 | 测量协议 | `/tmp/v08c/one.sh` | 固定：单实例（先 kill 全部 MacToolboxApp）、窗口 (1560,1150) 1440×900、记录 loadavg<10、pre/post 交替 ≥3 轮、只用 Commit HTR 判定、缩放场景要求遮挡 ≤30% |

---

## 7. 复测协议（可直接执行）

```bash
# 0) 前提：无并发构建、无他人实例；loadavg < 10
ps -Ao pid,comm | awk '/MacToolboxApp/ && !/grep/ {print $1}' | xargs -r kill -TERM
pgrep -fl swift-build && echo "等构建结束再测"

# 1) 单场景：<app> <页> <scroll|switch|resize> <前缀> [--signpost]
/tmp/v08c/one.sh /tmp/v08c/post.app 进程 switch post-r1 --signpost
/tmp/v08c/one.sh /tmp/v08c/pre.app              进程 switch pre-r1

# 2) 统计（Commit 口径 + t0/t1/t2）
python3 /tmp/v08c/parse2.py /tmp/v08c/ab
python3 /tmp/v08c/parse_tabs.py /tmp/v08c/ab/post-r1-进程-switch.signpost.log
```

---

## 8. Not checked / 风险

- Batch1 与 t21（NSTableView 原型）的实际收益**没有可信测量**；本轮所有 hitches A/B 差异都在噪声内。
- footprint 的「178/199 MB」未复现原值（构建/状态不同）；本报告给的是同进程内的构成比例与最近状态（143/158/241 MB）。
- 未测：真实触控板、前台 `active=true`、外接屏、深色模式、图表 hover（后台追踪区不触发）。
- 未改产品代码、未 commit（`git status` 中 5 个改动均属 t21）；本报告只新增 docs 与 `/tmp` 脚本。

## 附录：本轮脚本与证据

| 路径 | 说明 |
|---|---|
| `/tmp/v08c/fp/snap.sh` + `parse.py` | footprint/vmmap/heap 快照与拆账（MALLOC/AG/QuartzCore/图形） |
| `/tmp/v08c/parse2.py` | 总 hitch + **Commit hitch**（hitches-updates 帧色/分位/HTR） |
| `/tmp/v08c/parse_tabs.py` | TabSwitch signpost → t0→t1 / t0→t2 分位 |
| `/tmp/v08c/one.sh` | 单场景 A/B 运行器（kill→launch→定位→9 s trace→导出） |
| `/tmp/v08c/fp/*.{footprint,vmmap,heap}.txt` | 7 个状态的内存快照原始输出 |
| `/tmp/v08c/post/`、`/tmp/v08c/ab/` | Batch1 12 场景与交错 A/B 的 XML 导出 |
| `/tmp/v08c/post.app`、`/tmp/v08c/pre.app` | Batch1 / 基线两个二进制快照（可直接复跑 A/B，不受他人重建 build/ 影响） |
| `/tmp/v08c/sp_post.log`、`/tmp/v08c/sig3.log` | TabSwitch signpost 原始日志 |
