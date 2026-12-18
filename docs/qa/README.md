# QA 证据索引（docs/qa/）

> **历史说明**：本目录是首轮验收（2026-12-19 02:50–03:30）的证据库，首轮结论为不通过。
> 阻塞项 D-01/D-02/D-03 及 D-04/D-05/D-06/D-07 已在 t8/t9 修复，并由 `docs/qa-rerun-report.md` 复验通过（Release Gate 解除）。
> 当前构建的最终截图见 `docs/qa/rerun/shots/r2-*.png` 与 `docs/screenshots/`。

本目录是 `docs/qa-report.md` 的证据库。所有文件由 QA 会话真实生成，可复跑（见报告 §11）。

## 1. 门禁日志
| 文件 | 说明 |
|---|---|
| `build.log` | `swift build` 原始输出（退出 0，1 条资源告警） |
| `test.log` | `swift test` 原始输出（56/56 通过） |
| `build_app.log` | `scripts/build_app.sh` 原始输出（退出 0，签名校验通过） |

## 2. 数据与实测（`data/`）
| 文件 | 说明 |
|---|---|
| `core-probe.md` | 核心层真实数据全量探测（11 节） |
| `security-probe.md` | 注入拒绝 / 提权白名单 / 引用 / 外发面 |
| `render-report.md` | 离屏渲染清单 + 单页渲染 CPU |
| `coldstart.txt` | 冷启动 3 次（0.361/0.360/0.428 s） |
| `idle-resource.txt` | 新实例 60 s 资源（App Nap 生效态） |
| `foreground-cpu.txt` | **前台 CPU 29–44% / Footprint 328 MB（阻塞缺陷 D-01 证据）** |
| `cpu-caliber.txt` | CPU 口径交叉核对（整机归一化 vs 单核合计） |
| `system-crosscheck-proxy.txt` | `scutil --proxy` / `networksetup` 对照 |
| `system-crosscheck-launchctl.txt` | `launchctl list/print` 对照与抽样 |
| `system-crosscheck-net.txt` | `ifconfig`/`netstat`/`scutil --dns`/`df`/`pmset`/`system_profiler` 对照 |
| `code-evidence.txt` / `code-evidence2.txt` / `code-evidence3.txt` | 功能、动效、安全的源码走查证据 |
| `capture-limitation.txt` | 锁屏下三种系统截图路径失败留痕 |

## 3. 性能采样（`profiles/`）
| 文件 | 说明 |
|---|---|
| `sample-app-idle.txt` | 主线程 1800/1800 样本落在 SwiftUI 布局引擎 |
| `sample-foreground-sampling.txt` | 前台采样期热点（布局为主） |

## 4. 截图（`shots/`）
- `live-*.png`：**真实运行窗口**系统截图（阶段 B，9 张）
- `shell-*.png`：离屏 composite 整窗（侧栏 + 内容区，10 张）
- `page-*.png`：单页离屏渲染（含深色、Wi-Fi 完整高度、设置）
- `overlay-*.png`：Toast 堆叠 / 命令面板
- `sheet-confirm-admin.png`：提权预确认面板
- `panel-menubar.png`：菜单栏面板
- `probe-fullscreen.png`：锁屏全屏截图（全黑，限制留痕）

## 5. 复跑脚本（`harness/`）
| 文件 | 说明 |
|---|---|
| `probe/main.swift` | 核心层数据探测（只读） |
| `security/main.swift` | 安全回归（只读，不写系统配置） |
| `render/main.swift` | 离屏渲染 harness（composite / 浮层 / 提权面板） |

> harness 通过 `swiftc` 直接编译产品源码（排除含 `@main` 的 `SysBoxApp.swift`）并链接 `.build/release` 的 MacToolboxCore 目标文件，**未修改任何产品文件、未新增 SwiftPM target**。
