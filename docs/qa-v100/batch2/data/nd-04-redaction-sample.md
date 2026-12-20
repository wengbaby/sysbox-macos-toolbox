# ND-04.4 脱敏样本（输入 → 输出）

判据：样本 `http://user:pass@10.0.0.1:8080/pac?token=abc123` 进入报告后，**不得**出现 `pass`、`abc123`、`user:`。

## 1. 直接调用 `InputValidator.redactURLsForLog`（来历：Core 单测同口径）

用一个只依赖 `MacToolboxCore` 的一次性探针（本地 `swift run`，不写入仓库）打印：

```
input : http://user:pass@10.0.0.1:8080/pac?token=abc123
output: http://redacted@10.0.0.1:8080/pac?redacted
containsPass=false
containsToken=false
containsUser=false
```

结论：userinfo 整体替换为 `redacted`（不含 `user:` 与 `pass`），查询串替换为 `redacted`（不含 `abc123`）。

## 2. 报告里的调用面

`Sources/MacToolboxApp/Features/Network/NetworkDiagnosticsReport.swift` 里所有自由文本都走同一条通道
`private static func redact(_:)` → `InputValidator.redactURLsForLog(text, maxLength: 600)`：

| 报告位置 | 自由文本来源 |
|---|---|
| 4. 系统代理配置 | `ProxyConfiguration.pacURL`（最常见带 token 的字段）、`bypassDomains` 计数 |
| 5. DNS 配置与解析对照 | 解析结果与 `message`（命令错误可能内嵌 URL） |
| 6. 六层体检 | `summary` 与逐层 `details` |
| 1. 采集时间 | 主机名 |
| 附录 | 公网 IP `provider`、不可用 `reason`、连通性 `message` |

命令路径（`/usr/bin/dig` 之类）与接口名不经过脱敏、也不需要——它们不含凭据。

## 3. 真机报告复核

`docs/qa-v100/batch2/data/nd-04-report-sample.md`（点「复制诊断报告」后 `pbpaste` 落盘）全文 grep：

```
$ grep -E "token=|pass@|user:|abc123" docs/qa-v100/batch2/data/nd-04-report-sample.md
（无输出）
```
