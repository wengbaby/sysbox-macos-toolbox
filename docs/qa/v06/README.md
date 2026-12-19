# docs/qa/v06 — v0.6 回归证据库（准备态）

> 状态：**最终回归已完成（HEAD 12544c7 / v0.6.0 Build 2）**，判定见 `docs/qa-v06-report.md`（通过，有条件）。
> 与 `docs/qa/polish/`（v0.5 打磨回归）同构，沿用其门禁口径与 harness 思路。

## 状态

- 21:09 工具链全部编译/运行验证通过：`axv6`（dump/press/frame/count/type/key/windows）、`shots.sh`（真实窗口 1180×760 抓取）、`headerline.py`、`sensors.sh`（4.7KB 有界取证）。
- 21:15 探针对新核心 API 冒烟（非验收）：内存误差 0.06–0.25%（旧口径 +82%）、CPU 对 top 0.35–3.76pp、传感器 CPU 60.4°C / GPU 59.7°C / 电池 35.1°C、风扇「不支持（AppleSMC 未提供 F0Ac）」——见 `data/toolchain-selfcheck.md`。
- 21:11 基线（v0.5）：旧口径内存 +82.9% / CPU 低报约 45pp——见 `data/baseline-accuracy-2pt.md`。


## 目录

| 路径 | 内容 |
|---|---|
| `checklist.md` | 完整验收清单（A 门禁 / B 准确性 / C 传感器 / D 应用名 / E 启动项 / F 分页 / G 顶部栏 / H 不破坏），含复跑顺序 |
| `harness/gate.sh` | 干净构建 → swift test → build_app → codesign → DMG，日志落 `logs/`；汇总 `logs/gate-summary.txt` |
| `harness/accuracy/main.swift` | CPU / 内存 10 点对照探针：应用口径 vs `top -l 2 -s 1` vs `host_statistics` tick 增量 vs `vm_stat`（active+wired+compressor） |
| `harness/axv6/main.swift` | AX 工具 v2：`dump / press / frame / raise / count / type / key / windows`（分页、搜索、键盘、toolbar 残留检查） |
| `harness/shots.sh` | 设窗宽 1180/960 → 抓真实窗口（`screencapture -l`，无阴影） |
| `harness/headerline.py` | 顶部栏「整行横线」像素判定（整行同色 + 与邻行色差 ≥12 即 FAIL） |
| `harness/sensors.sh` | 传感器可读面取证（SMC 端点、电池节点、pmset therm、powermetrics 可用性、温感类名、风扇键） |
| `harness/launch-qa-item.sh` | 启动项可逆夹具：`~/Library/LaunchAgents/com.sysbox.qa.v06.*`（orphan / ok），支持 cleanup |
| `logs/` | 门禁日志（执行后生成） |
| `data/` | 探针与 AX 取证（执行后生成） |
| `shots/` | 真实窗口截图（执行后生成） |

## 编译与运行

```bash
# AX 工具（无需产品依赖）
swiftc -O -o /tmp/sbaxv6 docs/qa/v06/harness/axv6/main.swift

# 准确性探针（依赖 .build/release，先跑 build_app）
swiftc -O -swift-version 5 -I .build/release/Modules -o /tmp/sbv6acc \
  docs/qa/v06/harness/accuracy/main.swift .build/release/MacToolboxCore.build/*.o

# 其余脚本直接 bash / python 运行，见 checklist.md §0
```

## 约束

- 只读产品代码；不改源码、不新增 SwiftPM target、不执行 `git commit`。
- 写入范围仅 `docs/qa-v06-report.md` 与 `docs/qa/v06/**`。
- 启动项破坏性操作只用 QA 自建夹具；「删除全部失效项」只做受控验证（看确认面板后取消），避免删除用户真实失效项。
- 传感器结论要么给真实读数与来源，要么给「不可用 + 原因」，不接受 0 或伪造值。

## 最终回归结果（2026-12-19 23:15–23:35）

| 项 | 结果 | 证据 |
|---|---|---|
| 门禁 | clean build 0 warning / 142 测试 / build_app / codesign / DMG verify VALID | `logs/gate-summary.txt` |
| CPU/内存 10 点 | CPU 对 top mean 2.63pp / max 7.02pp；对 host tick mean 2.33%；内存 mean 0.08% / max 0.19% | `data/accuracy-10pt.md` |
| 传感器 | CPU 57.3℃/11 路、GPU 56.8℃/3 路、电池 35.0℃、风扇 2784 RPM/2（1350–5349） | `data/ax-sensors.txt` |
| 顶部栏 | AXToolbar=0；像素横线检测 PASS（v0.5 对照 FAIL）；滚动后 1pt 线 | `data/ax-toolbar-count.txt`、`data/headerline-*.txt` |
| 分页 | 50/25/100、翻页、搜索重置、⌥←/⌥→ 全部通过 | `data/ax-processes-page2.txt`、`data/ax-processes-search-reset.txt` |
| 启动项 | 友好名/失效项/真实批量删除入废纸篓/管理员授权面板/抽屉 960·1180 全部通过 | `data/ax-launch-*.txt`、`shots/launch-*.png` |
| 性能 | 总览 3.08%（临界 +0.08pp）、进程页 5.23%、遮挡 0.000%、footprint 111MB | `data/perf-summary.txt` |
| 截图 | 26 张真实窗口截图（8 页冒烟 + 1180/960 + 抽屉 + 面板） | `data/shots-manifest.md` |
