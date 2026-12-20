## J 磁盘清理 · 注入根目录探针（PASS）

- 时间：2026-12-20T00:19:13Z
- 方法：`DiskCleanupService(roots:)` 指向 /tmp 夹具（public 注入点），跑同一份生产代码；
  真实 `find`/`du` 子进程、真实 `hdiutil` 挂载检测、真实 `FileManager.trashItem`。
- **不是 UI 点击取证**：本机 `~/Downloads` readdir 阻塞（`ls -f` >8s），UI 扫描 installers 必然超时跳过。
- 扫描耗时 0.85 s（夹具规模；超时上限 = 4×rootTimeout + du 6s + hdiutil 3s）
- 条目 8：安装包=5 · Xcode 构建缓存=1 · 用户缓存=1 · 废纸篓=1
- timedOut=[] unsized=[] denied=[]

| 判据 | 结果 | 证据 |
| --- | --- | --- |
| J.3 挂载 DMG 跳过 | PASS | `qa-mounted.dmg` mounted=true skip=Optional(MacToolboxCore.DiskSkipReason.mountedImage) |
| J.4 符号链接（文件/目录） | PASS | skip=Optional(MacToolboxCore.DiskSkipReason.symbolicLink)/Optional(MacToolboxCore.DiskSkipReason.symbolicLink) |
| J.5 真实进废纸篓 | PASS | /Users/wpc/.Trash/qa-old.dmg |
| J.12 TOCTOU | PASS | skipped(outsideWhitelist)；外部 sha 不变=true |
| J.3 强行删除挂载项 | 已测 | 见 stdout `J.3 强行删除挂载项仍跳过` |
| J.13 白名单外真实文件 | PASS | outcome=outsideWhitelist |
| J.13 不存在越界路径 | PASS | outcome=outsideWhitelist |
| J.13 Deny-List 常量 | PASS | absolute=8 home=16 |
| J.10 废纸篓不可勾选 | PASS | category=trash selectable=Optional(false) |

结论：**PASS**（全部断言通过）

