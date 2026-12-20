# v0.9.0 Batch 3（AU-19 / AU-20）QA 用例

- 归属：QA t16。判据来源：PRD AU-19 / AU-20（拆分与并发扫描）。
- 状态：**准备阶段**（t14/t15 实现中）。只写 `docs/qa-v090/**` 与 `docs/qa-v090-report.md`，不改产品代码、不 commit。
- 门禁目标：build（release + tests）0 warning / 0 error、`swift test` 全绿且不低于 258 基线、app + codesign、
  `dist/SysBox-0.9.0.dmg` hdiutil VALID、行数与对比断言全 PASS。

## AU-19 三个超大视图拆分（行为不变）

| # | 判据 | 探针 | 阈值/证据 |
| --- | --- | --- | --- |
| 19.1 | 三个主文件行数 | S | `LaunchItemsView.swift` / `ProcessesView.swift` / `ProxyView.swift` 各 **≤400 行**（`line-counts.sh`） |
| 19.2 | 目录拆分结构存在 | S | `LaunchItems/`、`Processes/`、`Proxy/` 各含职责子文件（抽屉/弹窗/诊断等），主文件仅保留壳层 |
| 19.3 | 8 页 AX 结构一致 | S | 拆分后重新采集 8 页 AX（depth 24），`ax_normalize.py` 规范化后与 `baseline/ax/*` **逐页一致**（表格行内容不计） |
| 19.4 | 8 页静态区域像素一致 | S | 侧栏 x<232 与顶栏 y<70 的像素差 **0**；内容区因实时数据不计（`pixel_diff.py`） |
| 19.5 | 关键抽屉/弹窗行为不变 | C+T | 拆分 diff 为纯移动（无逻辑/文案改动）；抽屉/弹窗入口符号仍在；如可后台触发则 AX 对比（后台 CGEvent 对本应用无效，见 §限制） |
| 19.6 | 编译与测试不回归 | T | 0 warning；258+ 测试全绿 |

**基线**：`baseline/ax/*.txt`（depth 24）+ `baseline/shots/*.png`（1440×900 light，0.8.2/6，`be8c1bb`），
`MANIFEST.txt` 记录 sha256；拆分后采集到 `after/` 并用 `compare-baseline.sh after` 对比。

## AU-20 磁盘 4 根目录并发扫描

| # | 判据 | 探针 | 阈值/证据 |
| --- | --- | --- | --- |
| 20.1 | 4 个互不依赖根并发 | S+C | `DiskCleanupService` 出现 `async let` / `withTaskGroup` 扫描 4 根 |
| 20.2 | 墙钟从 ~4×单根降到 ≈单根 | T/R | mock 4 根各 2 s → 总耗时 **< 2.2 s**（容差按实现测试） |
| 20.3 | 结果集合与排序与串行一致 | T | 条目集合差 = 0；排序规则不变 |
| 20.4 | 取消传播不变 | T | 取消后所有根停止；无残留任务/结果回填 |
| 20.5 | 单根超时语义不变 | T | 某根超时只影响该根（unsized/降级），其余根仍返回 |
| 20.6 | 重复扫描/空目录不崩 | T | 既有 DiskCleanupTests 全绿 |

## 门禁

| 门禁 | 通过阈值 | 命令 |
| --- | --- | --- |
| G1 构建 | release + tests 0 warning / 0 error | `gates.sh` |
| G2 测试 | 全绿且 ≥258（v0.8.2 基线不回归） | `gates.sh` |
| G3 app | `build_app.sh` + `codesign --deep --strict` | `gates.sh` |
| G4 DMG | `dist/SysBox-0.9.0.dmg` hdiutil VALID | `gates.sh` |
| G5 拆分 | 行数 ≤400 + 8 页 AX/像素对比通过 | `line-counts.sh`、`compare-baseline.sh` |

## 限制

- 后台纪律下无法注入真实鼠标/键盘（`CGEvent.postToPid` 对本应用已实证无效），
  进程/启动项抽屉与代理弹窗**不能**由 QA 后台点开 → 抽屉/弹窗以「拆分 diff 纯移动 + 入口符号 + 现有测试」为证据，记录为限制。
- 8 页像素对比只比静态 chrome（侧栏/顶栏）；内容区含实时采样值，不做逐像素相等判定。
- AU-20 的墙钟以实现方注入延迟的测试为主证据；QA 侧复跑该测试并核对结果集合断言。
