# SysBox v0.7 列表卡顿 Ponytail 深度分析

- 时间：2026-12-20 04:20 (UTC+8)
- 范围：进程/启动项列表卡顿与全局 UI 阻塞；HEAD `5a4b17d`
- 负载假设：单机桌面 App，1 个用户，前台 2 s 采样，约 1,140 进程 / 913 启动项，50 条/页。
- 方法：后台实例 `open -g` + AXPress + `sample` 8–10 s@1 ms；signpost begin/end；footprint；不激活、不移动光标。

## What this repo does

SysBox 是 macOS 原生系统工具箱，进程/启动项是最大的两个列表。v0.7 已分页 50 条，但用户仍反馈卡顿，因此继续查主线程阻塞与内存。

## Must fix（已修，a69b758 / 1daa32b）

1. **Wi-Fi 每 2 s 在主线程做 CoreWLAN XPC**
   - What：`WiFiService.readCurrent()` 同步读取 `CWInterface`，`ToolboxStore.refreshPeriodic` 每 5 tick 调一次，即使不在 Wi-Fi 页。
   - Problem：单次阻塞 **140–570 ms/8 s**；进程/启动项页会周期性卡一下。
   - Fix：`setWiFiRefreshEnabled` 可见性闸门；`readCurrent` 改 async，整段放 `CoreWLANSession` 串行后台队列；授权状态改 delegate 缓存。进程/启动项页 Wi-Fi 栈帧 **570 ms → 0**。
2. **应用图标缓存全尺寸 NSImage**
   - What：50 行每页读 `.icns`/LaunchServices，把全尺寸位图缓存 512 个。
   - Problem：10 页翻页 footprint **196 MB → 1,769 MB**，RSS +1.6 GB，翻页/滚动明显卡。
   - Fix：ImageIO 只解码 **72×72** PNG；Assets.car 也直接画 72×72。同协议 footprint **50 → 50 MB（+0.9 MB）**。
3. **每 2 s 两次全量 filter/sort + 每键同步排序**
   - What：`$processes` 与 `$processSummary` 双触发；搜索每个按键都 `ProcessFilter.apply` 1,200 行。
   - Problem：主线程 5–13 ms/次 ×2，名称排序时可感；输入时连续掉帧。
   - Fix：删 `$processSummary` 二次 refresh；filter/sort `Task.detached` + 代次校验；搜索 150 ms 防抖；首帧同步。主线程单次 refresh **<1 ms**（≤4 ms 目标）。
4. **页码越界**
   - What：`page=24 / 共 23 页` 的 signpost 读数。
   - Problem：旧结果/越界页可能渲染空页。
   - Fix：`SBPager.clamped` + begin/end 按夹紧页码打点；实测 23/23、4/19。
5. **启动项搜索同步重排 913 行**
   - Fix：150 ms 防抖；排序 0.8 ms，未后台化（避免过度设计）。

## Should fix（不阻塞）

6. **tick 布局约 150–200 ms/8 s**：50 行表格占大部分（进程页 12.1% 忙 vs 权限页 2.5%），t8 后 10.3%；未改行结构，避免过度改。
7. **960 启动项 6 个来源分段压缩省略**：可用宽 728 放不下；1180/1440 正常。
8. **少数 daemon 无 `.app` 图标**：走 `app.fill`/SF Symbol 回退，不是空白。
9. **进程页底部仍有重复统计行**：P2，删一行即可。

## Verdict

健康。v0.7 的卡顿主因不是分页逻辑，而是 **Wi-Fi 同步 XPC + 图标全尺寸缓存 + 主线程重复排序**；三者已修，翻页 signpost P95 **1.0 ms**，进程页后台 CPU **4.26%**，总览 **2.57%**。

**Lean:** 可再删约 30–50 行：合并两个抽屉壳、删进程页重复页脚、把 `SBPager` 的重复 clamp 收口；无新增依赖。

**Not checked:** 深色模式、真实鼠标滚动帧率、全屏/快捷键本体（后台注入受限）、`/Library` 真实管理员删除。
