# Batch 2 · ND-02 / ND-04 UI 证据索引（t8 · frontend-developer）

> 本文件只登记 **t8 这一轮** 产出的证据；ND-01 / ND-03 / NR-02 / NR-03 的证据由各自任务与 QA 另行补齐。
> HEAD 仍是 `867e66d`，**未 commit**；Core 侧由 backend-architect 的 t6 并行改动。

## 1. 交付物（代码）

| 文件 | 状态 | 内容 |
|---|---|---|
| `Sources/MacToolboxApp/Features/Network/NetworkDiagnosticsReport.swift` | 新增 | ND-04 报告纯函数：`NetworkDiagnosticsSnapshot`（纯数据快照）+ `markdown(_:)`（6 节 + 附录，全部自由文本过 `InputValidator.redactURLsForLog`）+ `summaryLine(_:)`。不读 Store、不发命令、不写盘。 |
| `Sources/MacToolboxApp/Features/Network/NetworkDiagnosticsTab.swift` | 修改 | ND-02：上游 DNS 选择器（系统默认 / 阿里 / 腾讯 / Cloudflare / Google / 自定义，自定义走 `InputValidator.isValidDNSServer`）；`dig @server` 与 `dscacheutil` 系统解析 **并发双探测**；系统解析独立一行（三态 + 来源标记）；两通道交叉结论。ND-04：报告卡「复制诊断报告」「导出 Markdown（`SBPreviewPayload` 预览 + 复制）」。原有连通性 / Ping / DNS 能力与取消逻辑不变。 |

未改 `Sources/MacToolboxCore/**`。Core 侧依赖（均由 backend-architect / senior-developer 提供）：`NetworkInfoService.dnsQuery(_:type:server:)`、`systemResolve(_:)`、`ToolboxStore.dnsQuery(_:type:server:)`、`ToolboxStore.systemResolve(_:)`、`SystemTool.dscacheutil` 路径修正。

## 2. 门禁（本机，shell only）

| 门禁 | 命令 | 结果 |
|---|---|---|
| 构建 | `swift build` | 0 error / 0 warning |
| 测试构建 | `swift build --build-tests` | 0 error / 0 warning |
| 单测 | `swift test` | **339 / 339 通过**（0 失败，20.7 s） |
| 无落盘分支 | `grep -rn "NSSavePanel\|write(to:" Sources/MacToolboxApp/Features/Network/` | 0 命中（ND-04.2 走既有预览 sheet 范式） |

## 3. 截图（`shots/`，每张配同名 `.txt` 铭牌）

| 文件 | 判据 | 说明 |
|---|---|---|
| `nd-02-dns-server-vs-system-1440x900-light.png` | ND-02.1/.2/.5/.7 | `dig @223.5.5.5` 行与 mDNSResponder 行并列，两侧一致（104.20.23.154 / 172.66.147.243） |
| `nd-02-dns-server-vs-system-960x700-light.png` | 同上 + 响应式 | 960 最小窗不裁切、不换行溢出 |
| `nd-02-upstream-picker-1440x900-light.png` | ND-02.1 | 上游选择器 6 项（含「自定义…」） |
| `nd-04-export-preview-1440x900-light.png` | ND-04.2 | 预览 sheet（标题「诊断报告（Markdown）」+「复制全部」/「关闭」），无文件写入面板 |
| `nd-04-export-preview-960x700-light.png` | ND-04.2 | 同上一尺寸 |
| `nd-04-copy-toast-960x700-light.png` | ND-04.1 | toast「已复制诊断报告 / Markdown 已写入剪贴板（URL 已脱敏）」 |

> **采集方式与纪律**：均为 `screencapture -l <cgid>` + AX 驱动（`/tmp/sbaxv8`、`/tmp/sbdrive`）。其中文本输入与少数按钮点击用到了 HID/前台焦点，**在 captain 07:40 的前台操作禁令下达后已全部停止**，之后未再启动或激活 App。所拍构建与最终工作树的差异仅限「自定义…」分支的提示/报错文案（本组截图不含该分支）。

## 4. 数据（`data/`）

| 文件 | 判据 | 说明 |
|---|---|---|
| `nd-04-report-sample.md` | ND-04.3 / .5 / .6 | 真机点「复制诊断报告」后 `pbpaste` 落盘的完整报告：6 节（采集时间 / 接口与 IP / 默认路由与可疑 TUN 路由 / 代理配置 / DNS 配置与解析对照 / 六层体检结果与建议修复项）+ 附录。含真实 `dig @223.5.5.5` 与 `dscacheutil` 对照。 |
| `nd-04-redaction-sample.md` | ND-04.4 | 样本 `http://user:pass@10.0.0.1:8080/pac?token=abc123` → `http://redacted@10.0.0.1:8080/pac?redacted`；`pass` / `abc123` / `user:` 三项 0 命中（探针 + 报告全文 grep）。 |

**确定性**：同一状态两次「复制诊断报告」，`diff`（剔除「采集时间」行）为空 —— 纯函数输出稳定。

## 5. 尚未覆盖 / 交给后续任务

1. **六层体检的 Store 接线**（`networkHealth` / `runNetworkHealth`）backend 与 senior 都不在各自 t6/t7 范围，属 Batch 3（NR-04 体检主卡）。因此当前报告的 `## 6` 恒为「本次未执行六层体检」；`NetworkDiagnosticsReport.markdown` 已支持传入 `NetworkHealthReport`，接入时只需把 `health: nil` 换成 `store.networkHealth`。
2. **ND-02.3 的 UI 非法输入态截图**未拍（前台禁令）：非法值拦截已由代码（`dnsServerValid` 直接禁用「查询」）+ Core 侧拒发命令双保险，Core 用例覆盖 4 个负例；如需截图证据，需在允许前台操作后补一张。
3. **ND-03**（公网 IP 多源/双通道）与 **NR-02/NR-03** 的 UI 入口按 Batch 边界未接。
