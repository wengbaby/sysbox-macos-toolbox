# SysBox 视觉评审证据包（docs/visual-audit/）

> 给 Gemini 做视觉 / 交互评审用的**真实截图归档 + 索引 + 逐项判定表**。本目录只做归档与描述，**不改代码、不重新截图、不合成画面**。

| 文件 | 内容 |
|---|---|
| [MANIFEST.md](MANIFEST.md) | 20 张图的索引（尺寸 / sha256 / 来源路径 / 构建 / 规范章节）+ 逐图「重点看 3–5 个 UX 细节」+ 证据缺口 + 已知不一致清单 |
| [../visual-review-checklist.md](../visual-review-checklist.md) | 28 条逐项判定表（8 页 + 4 浮层 + 1 条跨页一致性），每条含判据与证据 |
| `shots/` | 20 张归档截图（文件名前缀 = 页面顺序，后缀 = 构建标签） |

## 命名规则

```
shots/<序号><可选字母>-<页面或组件>-<构建标签>.png
        │                │              └── r2     = 04:37 旧构建（DR-02/03/04 修复前）
        │                │                  current = t12 新构建（a2e3428，当前构建）
        │                │                  old     = 首轮构建（03:15，仅历史参考）
        │                └── overview / processes / launch / proxy / wifi / network / tools / access / settings / overlay-* / panel-menubar / sheet-confirm-admin
        └── 01…14，b = 同一位置的第二张（修复后或扩展高度）
```

## 清单速览

| # | 文件 | 页面 / 浮层 | 尺寸 | 构建 |
|---|---|---|---|---|
| 01 | `01-overview-r2.png` | 总览 | 1180×760 | r2 旧 |
| 01b | `01b-overview-current.png` | 总览 | 1292×872 | current 新 |
| 02 | `02-processes.png` | 进程 | 1180×760 | r2 旧 |
| 02b | `02b-processes-inspector.png` | 进程 + 检查器 | 1180×760 | r2 旧 |
| 03 | `03-launch-r2.png` | 启动项（末项裁切） | 1180×760 | r2 旧 |
| 03b | `03b-launch-current.png` | 启动项（修复后） | 1292×872 | current 新 |
| 04 | `04-proxy.png` | 代理（空态） | 1180×760 | r2 旧 |
| 05 | `05-wifi.png` | Wi-Fi（默认窗口） | 1180×760 | r2 旧 |
| 05b | `05b-wifi-tall.png` | Wi-Fi（拉高） | 1180×1200 | r2 旧 |
| 06 | `06-network.png` | 网络（接口 tab） | 1180×760 | r2 旧 |
| 07 | `07-tools-r2.png` | 系统工具（主按钮过载） | 1180×760 | r2 旧 |
| 07b | `07b-tools-current.png` | 系统工具（修复后） | 1292×872 | current 新 |
| 08 | `08-access.png` | 权限与审计 | 1180×760 | r2 旧 |
| 09 | `09-settings-r2.png` | 设置 · 通用（非 key） | 900×592 | r2 旧 |
| 09b | `09b-settings-current.png` | 设置 · 通用（修复后） | 1012×704 | current 新 |
| 10 | `10-overlay-command-palette.png` | 浮层 · ⌘K | 940×760 | old 首轮 |
| 11 | `11-overlay-toast-stack.png` | 浮层 · Toast 堆叠 | 940×760 | old 首轮 |
| 12 | `12-panel-menubar.png` | 浮层 · 菜单栏面板 | 360×480 | old 首轮 |
| 13 | `13-sheet-confirm-admin.png` | 浮层 · 提权 Sheet | 560×540 | old 首轮 |
| 14 | `14-dark-overview-old.png` | 总览深色（仅参考） | 940×760 | old 首轮 |

## 覆盖与缺口（一句话版）

- **有图**：8 个页面全部有真实窗口截图；6 页为 `r2` 旧构建，4 页有 `current` 新构建（总览 / 系统工具 / 启动项 / 设置），因此这 4 页可做**修复前后对照**；进程检查器、Wi-Fi 长图、4 个浮层各有 1 张。
- **无图（评审请按 N/A 处理）**：当前构建的深色模式、960 pt 最小宽度、空态/加载态/错误态全量、hover/focus/press 与全部动效、设置其余 7 个标签页。详见 [MANIFEST.md](MANIFEST.md) §0.3。

## 建议读取顺序

1. 当前构建 4 页：`01b` → `03b` → `07b` → `09b`（建立现状基线）
2. 对应旧构建：`01` → `03` → `07` → `09`（判修复是否彻底、有无回归）
3. 其余页面：`02` / `02b` → `04` → `05` + `05b` → `06` → `08`
4. 浮层：`10` → `11` → `12` → `13`，最后 `14`（深色仅参考）
5. 逐项判定：用 [../visual-review-checklist.md](../visual-review-checklist.md) 的 28 条

---

**UI Designer** · SysBox 视觉评审证据包 v1.0 · 2026-12-19
