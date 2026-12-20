# SysBox v0.9.0 发布说明（结构调整与扫描提速）

- 发布日期：2026-12-21
- 构建：0.9.0 / Build 7
- 基线：v0.8.2 Build 6
- 范围：PRD AU-19（三大视图拆分）、AU-20（磁盘 4 根并发扫描）。

## 变更

1. **AU-19 视图拆分（纯结构移动，行为/视觉零变化）**
   - `LaunchItemsView.swift` 1179 → **380**；新增 `LaunchItemDetailDrawer` 212、`LaunchItemSheets` 85、`LaunchItemTable` 428、`LaunchItemFilters` 108。
   - `ProcessesView.swift` 1155 → **390**；新增 `ProcessDetailDrawer` 277、`ProcessActionSheets` 61、`ProcessTable` 402、`ProcessToolbar` 55。
   - `ProxyView.swift` 957 → **386**；新增 `ProxyBatchSheet` 331、`ProxyDiagnosticsSection` 258。
   - 逐字移动 93–99%，只做 `private`→`internal`、`import`、文件头、extension 包装。
2. **AU-20 磁盘并发扫描**：4 个清理根 `async let` 并发，每根独立超时/预算；固定顺序合并与排序；4×2s mock 总耗时 **2.103s**（串行 8s），结果与串行逐字段相等，find 区间真实重叠，单根超时只标该类别。

## 验证

- `swift build`：0 warning / 0 error
- `swift test`：**260/260**
- QA：G1–G5 PASS；AU-19 8/8 页 AX_IDENTICAL、侧栏/顶栏像素差 0.0、行数 380/390/386；AU-20 PASS
- `SysBox-0.9.0.dmg`：5.3 MB，CRC32 VALID；ad-hoc 签名通过

## 已知限制

- 启动项详情抽屉的后台截图缺口（入口为 AppKit 行内菜单，后台合成点击无效），证据为纯移动 diff + 入口保留 + AX 结构；需前台手点补一张。
- AU-20 取消传播未单独加用例；并发化未改取消/超时路径，仍由 executor 子进程超时控制。
- AU-11~18 的已知限制延续 v0.8.2。
