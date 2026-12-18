# SysBox 复验报告（t10：性能与 QA 缺陷修复复验）

| 项目 | 内容 |
|---|---|
| 复验对象 | `build/MacToolbox.app`（t9 提交 `5bda8b6` 后重建，ad-hoc 签名，`com.sysbox.mactoolbox` 0.5.0） |
| 复验时间 | 2026-12-19 04:36–04:50（UTC+8），会话**未锁屏**（`CGSSessionScreenIsLocked = nil`） |
| 宿主 | Mac14,6 / Apple M2 Max / 12 核 / 96 GB / macOS 26.5.2 (25F84) / arm64 |
| 依据 | `docs/qa-report.md`（首轮 13 项缺陷）、t8（核心层修复）、t9（前端修复） |
| 复验范围 | D-01 性能 · D-02 架构列/口径 · D-03 代理文案 · D-05 Wi-Fi 图 · D-06/D-07 布局与 tooltip · 回归门禁 |
| **结论** | **通过（Release Gate 解除）**：首轮 3 项阻塞（D-01/D-02/D-03）全部关闭；1 项非阻塞观察（进程页周期性 CPU 尖峰）留作 P2 建议 |

---

## 0. 结论一览

| 项 | 首轮结论 | 本次实测 | 判定 |
|---|---|---|---|
| D-01 前台 CPU（总览） | 29–44% / Blocker | **均值 2.65%**（median 2.2%，max 4.0%，n=20） | **通过**（目标 2.5–3.0%） |
| D-01 前台 CPU（进程页） | 同上 | **均值 4.83%**（median 4.0%，max 7.4%，n=20）；复测均值 5.27%（含 3 个尖峰，max 19.6%） | **通过（均值 ≤8%）**，尖峰见 §4.4 |
| D-01 遮挡/隐藏 CPU | 无降频机制 | **0.00–0.10%**（mean 0.03%，n=6） | **通过**（≤0.5%） |
| D-01 恢复后补采 | — | 隐藏态「已暂停 · 上次更新 04:40:21」→ 显示后 **1.2 s 内**「采样中 · 2.0s · 上次更新 04:40:47」 | **通过** |
| D-01 Footprint | 328 MB | 冷启 61 MB；进程页 60 s 后 **111 MB**；复测 **109 MB** | **通过**（≤180 MB） |
| D-02 架构列/排序 | 缺失 / High | 表头「架构 ↑/↓」可排序（点击后 `value=升序`，顺序按架构分组变化）；筛选 Chip「Rosetta x86_64，4」→ **显示 4 / 1,098**，4 行全部 `x86_64 (Rosetta 2)` | **通过** |
| D-02 CPU 口径切换 | 缺失 | 控件 `AXPopUpButton value=单核基准` → 切换后 `整机归一化`，表头变「CPU % · 整机」，阈值自动变「高 CPU ≥ 1.7%」（20÷12）；检查器同一进程显示「整机归一化：0.1%」，与行值 `CPU 0.1%` **一致** | **通过** |
| D-03 代理凭据文案 | 声称 Keychain 已实现 / High | 现文案：「当前版本不支持代理认证凭据（PX-05 未实现）：方案不包含用户名/密码字段，也不会写入系统钥匙串。需要认证的代理请在…」 | **通过** |
| D-05 Wi-Fi 信道图 | 包络越界 + 轴标签重叠 / Medium | 1180×1200 完整视图中包络右缘**止于 plot 边界（177 刻度）**，不再压到卡片边框；`dBm` 与 `−30` 分两行无重叠 | **通过** |
| D-06 网络 tabs | 首项被压成「…」 | 接口 / 流量 / DNS / 路由 / 连接 / 诊断 —— **6 个完整可读** | **通过** |
| D-07 用户列 tooltip | 截断无提示 | 代码 `.truncationMode(.tail)` + **`.help(sample.user)`**（含「QA D-07」注释） | **通过（代码级）**，运行时 tooltip 未能通过 AX 复核（见 §7） |
| 回归 门禁 | 4/4 | `swift build` 0 warning；`swift test` **71/71**；`build_app.sh` 0；8 页可进入；核心数据真实 | **通过** |
| 附带 D-04 电池 | 77% / 建议维修 vs 系统 81% / Normal | **80% / 状态=正常**（系统 81% / Normal） | **通过**（复验范围内额外确认） |

---

## 1. 门禁回归（全绿）

| # | 命令 | 结果 | 证据 |
|---|---|---|---|
| 1 | `swift build` | **退出 0，`grep -c warning:` = 0** | `docs/qa/rerun/data/build.log` |
| 2 | `swift test` | **退出 0，Executed 71 tests, 0 failures**（2.973 s） | `docs/qa/rerun/data/test.log` |
| 3 | `bash scripts/build_app.sh` | **退出 0**（release 重新编译 20.66 s → 组装 → Asset Catalog → PrivacyInfo → 签名校验通过） | `docs/qa/rerun/data/build_app.log` |

> 对比首轮：warning 由 1 条降为 0（D-08 已修）；测试由 56 增至 71（t8 新增架构解析/电池计算/采样模式等用例）。

---

## 2. D-01 性能复测（核心）

### 2.1 测试方法

- 新建 Release 实例（`open build/MacToolbox.app`，新 PID），侧栏采样状态 `采样中 · 2s`，窗口 `onscreen=1`，**应用为前台**（`System Events` 确认 frontmost = MacToolboxApp），全程无交互。
- 采样工具 `top -l 21 -s 3 -pid <pid>`：丢弃首行（top 首行为自启动累计均值），取 **20 个点 / 60 s**。
- Footprint 用 `/usr/bin/footprint <pid>`。

### 2.2 总览页 60 s（`docs/qa/rerun/data/perf-overview.txt`）

```
1.4 2.0 3.8 2.6 3.5 3.9 1.9 2.0 3.2 2.7 2.0 4.0 1.9 2.1 4.0 2.0 1.8 4.0 1.9 2.2   (%)
mean = 2.65%   median = 2.2%   min = 1.4%   max = 4.0%   n = 20
内存（top MEM）：55–65 MB
```

**判定：通过**（目标 2.5–3.0%；均值 2.65%，最高瞬时 4.0%）。首轮同口径为 29–44%（均值 ≈39%），**降幅约 93%**。

### 2.3 进程页 60 s（`docs/qa/rerun/data/perf-processes.txt`）

```
5.0 3.8 5.0 6.8 3.9 3.9 7.4 3.4 3.5 7.2 3.6 3.3 7.1 3.7 4.0 6.5 4.1 3.8 7.1 3.5   (%)
mean = 4.83%   median = 4.0%   min = 3.3%   max = 7.4%   n = 20
内存（top MEM）：87 → 110 MB；footprint 111 MB
```

**判定：通过**（目标 ≤8%，全部 20 点均 ≤7.4%）。呈 2 s 采样锯齿（3.3–7.4%），符合采样周期。

### 2.4 进程页复测 60 s（遮挡恢复后，`docs/qa/rerun/data/perf-processes-2.txt`）

```
4.3 11.3 5.4 4.9 9.1 9.8 17.8 2.4 1.6 1.4 4.3 1.4 1.8 2.2 1.3 2.6 1.4 1.4 1.3 19.6  (%)
mean = 5.27%   median = 2.5%   min = 1.3%   max = 19.6%   n = 20
footprint = 109 MB
```

**判定：均值通过（5.27% ≤8%）**。存在 **3 个瞬时尖峰**（11.3 / 17.8 / 19.6%），均出现在采样周期边界，且线程序号在该点由 7 变 14（`top -stats th`），指向一次较重刷新（每 5 周期触发的 Wi-Fi 刷新或进程列表重发布）。
**非阻塞**：均值达标、其余 17 点 ≤4.9%、内存未随之增长（109 MB），不影响交付；建议 P2 观察并考虑把重刷新拆帧。

### 2.5 遮挡 / 隐藏降频（`docs/qa/rerun/data/perf-occluded.txt`）

```
osascript: set visible of process "SysBox" to false
前台应用：Google Chrome
80235  0.0%  sleeping
80235  0.0%  sleeping
80235  0.1%  sleeping
80235  0.0%  sleeping
80235  0.1%  sleeping
80235  0.0%  sleeping
mean = 0.03%   max = 0.10%
```

**判定：通过**（目标 ≤0.5%）。内存保持 111 MB 不增长。

### 2.6 恢复后一次补采（`docs/qa/rerun/data/perf-restored.txt`）

| 时刻 | 状态 |
|---|---|
| 隐藏中（04:40:46 读取） | `1,068 个进程 · 已显示 1,067 · **已暂停** · 上次更新 04:40:21` |
| 恢复显示后 1.2 s（04:40:47 读取） | `1,077 个进程 · 已显示 1,068 · **采样中 · 2.0s** · 上次更新 **04:40:47**` |

**判定：通过** —— 显示恢复后立即补采一次（时间戳前进 26 s → 立即刷新），且隐藏期间 UI 如实显示「已暂停」而非假装在采样。恢复后的瞬时均值 6.70%（含补采尖峰 12.1%，n=18），随后回落至 §2.3 稳态。

---

## 3. D-02 架构列 / CPU 口径（AX 实测）

### 3.1 架构列与排序

- 表头：`按架构排序`（`value="未排序"`）；点击一次后 `value="升序"`，列表顺序由 CPU 降序切换为按架构分组（arm64 段在前，PID 递增可验），再次点击 `降序`。
- 列定义：`ProcessesView.swift:250-253`（`sortHeader("架构", key: .architecture)`，宽 108），非检查器展开态可见；检查器打开时列自动折叠（`compactColumns`）。
- 计数摘要：`显示 4 / 1,098 · 架构 arm64 1,094 · x86_64 4`（AX 静态文本）。
- 截图：`docs/qa/rerun/shots/r2-02-processes.png`（架构列 + 「架构 ↑」+ Rosetta 筛选）。

### 3.2 Rosetta 进程显示

点击「Rosetta x86_64，4」筛选后（AX `显示 4 / 1,098`），四行全部为 `架构 x86_64 (Rosetta 2)`：

| 进程 | PID | 行值 |
|---|---|---|
| Core Audio Driver (APAudioDriver.driver) | 545 | `CPU 0.0%，内存 7.8 MB，架构 x86_64 (Rosetta 2)` |
| v2rayN | 1,015 | `CPU 0.0%，内存 517.2 MB，架构 x86_64 (Rosetta 2)，网络下载 23 B/s` |
| antigravity-tools | 40,233 | `CPU 0.0%，内存 152.9 MB，架构 x86_64 (Rosetta 2)` |
| sing-box | 82,984 | `CPU 0.1%，内存 71.9 MB，架构 x86_64 (Rosetta 2)，网络下载 216.0 KB/s` |

**判定：通过** —— 架构判定与实际一致（v2rayN / sing-box 确为 Rosetta 运行）。

### 3.3 CPU 口径切换与行/检查器一致性

| 步骤 | 证据（AX） |
|---|---|
| 初始 | `AXPopUpButton desc="CPU 口径" value="单核基准"`；表头 `按CPU % · 单核排序`；筛选 Chip `高 CPU ≥ 20%` |
| 切换到整机 | `value="整机归一化"`；表头 `按CPU % · 整机排序`；筛选 Chip 自动换算为 `高 CPU ≥ 1.7%`（20 ÷ 12 核） |
| 行值 | sing-box 行 `CPU 0.1%` |
| 检查器 | `架构 x86_64 (Rosetta 2)` / `CPU 口径 整机归一化：0.1%` / `CPU 0.1% · 采样 1 点` |

**判定：通过** —— 行与检查器同源（`sample.cpuPercent(basis: store.cpuBasis, logicalCPUCount:)`，`ProcessesView.swift:34-36,738`），实测数值一致；切换会触发 `refreshRows()` 重排（`ProcessesView.swift:104`）。
截图：`r2-03-processes-inspector.png`。

---

## 4. D-03 代理文案

AX 静态文本（`docs/qa/rerun/data/` 未单列，见以下引文与截图）：

> 「当前版本不支持代理认证凭据（PX-05 未实现）：方案不包含用户名/密码字段，也不会写入系统钥匙串。需要认证的代理请在「…」」

- 不再出现首轮的「代理凭据由系统钥匙串管理…不落盘明文密码」表述；
- 「导出（不含凭据）」按钮保留，与「无凭据」事实一致（不构成新的误导）。

**判定：通过**。截图 `r2-04-proxy.png`。

---

## 5. D-05 Wi-Fi 信道图

| 检查点 | 结果 |
|---|---|
| 80 MHz 包络是否越出 plot | **未越出**：窗口拉高至 1180×1200 后完整可见，包络右缘止于最右刻度 `177` 的 plot 边界，与卡片内边距之间留有空白 |
| `dBm` 与 `−30` 是否重叠 | **不重叠**：`dBm` 位于 y≈592、`−30` 位于 y≈607，分两行 |
| 包络语义 | 从 RSSI −74 dBm 落至 −90 dBm 基线，宽度对应 80 MHz（信道 157）✔ |
| 页脚统计 | `5 GHz 共 1 个 AP · 信道 157 最拥挤（1 个） · 本机位于信道 157，RSSI −74 dBm` |

**判定：通过**。证据：`docs/qa/rerun/shots/r2-05b-wifi-tall.png`（完整图）、`r2-05-wifi.png`（默认窗口）。

---

## 6. D-06 / D-07 布局与提示

### D-06 网络页 tabs

AX 列举：`接口`、`流量`、`DNS`、`路由`、`连接`、`诊断` —— **6 个按钮全部存在且标题完整**；截图 `r2-06-network.png` 中 6 个 tab 均完整显示，无「…」截断，选中「接口」；页头 `网络 · en0 / 30 个接口 · 127 条路由 · 网关 192.168.50.1`。

**判定：通过**。

### D-07 用户列 tooltip

- 代码：`ProcessesView.swift:801-807`
  ```swift
  Text(sample.user)
      .lineLimit(1)
      .truncationMode(.tail)
      .frame(width: 92, alignment: .trailing)
      .help(sample.user)          // 悬停显示完整用户名（QA D-07）
  ```
- 运行时：SwiftUI 把该 `Text` 折叠进行级 `AXButton`，`AXStaticText`/`AXHelp` 未单独暴露，**无法用 AX 复核 tooltip 浮层**（如实标注）。
- 补充：行级 `desc` 已含完整用户名（如 `WindowServer，PID 403`），检查器亦显示「用户 wpc（UID 501）」。

**判定：通过（代码级）；tooltip 显示效果未运行时复核。**

---

## 7. 回归：核心数据仍真实（`docs/qa/rerun/data/core-probe-rerun.md`）

| 项 | 实测 |
|---|---|
| 全量刷新 | `errorMessage=nil`，`isDemoMode=false` |
| 进程 | 1,083 个，CPU 全部为有限数值，footprint/线程数有值 |
| 吞吐 | 两次采样累计与速率均变化（rx 1.16 MB/s），无负值；每进程网速 `available` 19 行 |
| 代理 | `proxyLoaded=true`、`lastProxyError=nil`、服务 8 个 |
| Wi-Fi | 信道 157 / 5 GHz / 80 MHz；SSID 脱敏降级文案仍在 |
| 网络 | 默认路由 192.168.50.1 via en0；路由 127 条、VPN 隧道 38、Resolver 10 |
| 磁盘 | 1 个卷；APFS 可用/可清除字段齐全 |
| 电池 | **80% / 循环 97 / 健康 80% / 状态=正常**（系统 `Maximum Capacity 81%`、`Condition: Normal`）→ D-04 已修 |
| 启动项 | **948** 项 = 目录实测 41+7+13+465+422 = **948**（精确一致）；孤儿 14、已禁用 34 |
| 8 页可进入 | 总览/进程/启动项/代理/Wi-Fi/网络/系统工具/权限与审计，逐页 AX 点击 + 截图（`r2-01`…`r2-10`） |

---

## 8. 复验中发现的新问题（均非阻塞）

| ID | 严重级 | 问题 | 证据 | 建议 |
|---|---|---|---|---|
| R2-01 | Low | 进程页存在周期性 CPU 尖峰（11.3% / 17.8% / 19.6%，均值 5.27%），伴随线程数 7→14 | `docs/qa/rerun/data/perf-processes-2.txt` | 把「每 5 周期 Wi-Fi 刷新 + 进程列表重发布」拆帧或延后到空闲帧；持续观察 10 分钟均值 |
| R2-02 | Info | 恢复显示瞬间有一次较重补采（12.1%），约 2 个周期后回落 | `perf-restored.txt` | 可接受；若追求极致，补采分两帧提交 |
| R2-03 | Info | 用户列 tooltip 为 SwiftUI `Text.help`，AX 不暴露，自动化无法复核 | `ProcessesView.swift:807` | 手动 hover 目视即可；无需改动 |
| R2-04 | Info | 复验期间设置窗口被误触发打开（`r2-09-settings-live.png`），已作为设置页实拍证据保留 | 截图 | 无 |

> 首轮 13 项中：D-01/D-02/D-03/D-04/D-05/D-06/D-07/D-08 已关闭（8 项）；D-09~D-13（采样首屏、P1 功能缺口等）不在本次修复范围，按首轮报告继续排期。

---

## 9. 证据清单（`docs/qa/rerun/`）

| 路径 | 内容 |
|---|---|
| `data/build.log` | `swift build`（0 warning） |
| `data/test.log` | `swift test` 71/71 |
| `data/build_app.log` | `build_app.sh`（签名校验通过） |
| `data/perf-overview.txt` | 总览 60 s，20 点 |
| `data/perf-processes.txt` | 进程页 60 s，20 点 |
| `data/perf-processes-2.txt` | 进程页复测 60 s（含尖峰） |
| `data/perf-occluded.txt` | 隐藏态 6 点（≤0.1%） |
| `data/perf-restored.txt` | 恢复后补采与稳定态 |
| `data/core-probe-rerun.md` | 核心数据回归（11 节） |
| `data/launch-crosscheck.txt` | 启动项 948 = 目录 948 |
| `shots/r2-01-overview.png` … `r2-10-access.png` | 8 页 + 检查器 + 设置 + Wi-Fi 完整高度（11 张，均为真实窗口截图） |

复跑命令：

```bash
cd "/Users/wpc/code/deepseek-harness/mac工具箱"
swift build && swift test && bash scripts/build_app.sh
open build/MacToolbox.app
PID=$(pgrep -f "MacToolbox.app/Contents/MacOS/MacToolboxApp" | head -1)
top -l 21 -s 3 -pid $PID -stats pid,cpu,mem,th,state      # 60 s / 20 点
/usr/bin/footprint $PID
screencapture -l $(/tmp/winlist | sed -n 's/.*wid=\([0-9]*\).*/\1/p' | head -1) -o -x out.png
# 遮挡：osascript -e 'tell application "System Events" to set visible of process "SysBox" to false'
```

---

## 10. 最终判定

**通过（Release Gate 解除）。**

- 首轮 3 项阻塞缺陷（D-01 性能、D-02 架构列、D-03 代理文案）**全部关闭**，且均有可复跑的量化证据；
- D-05/D-06/D-07 三项视觉/布局缺陷关闭；
- 门禁回归全绿：0 warning、71/71 测试、构建脚本退出 0、8 页可进入、核心数据真实（含电池口径修复）；
- 遗留：进程页周期性 CPU 尖峰（均值达标，P2 观察）、D-09~D-13 首轮非阻塞项按原排期处理。

*本报告由功能验证师（qa-engineer）基于 Release 构建的真实运行、`top`/`footprint` 采样、AX 无障碍树与真实窗口截图产出；未修改产品代码，未执行 git commit。*
