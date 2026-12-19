# SysBox 二次打磨最终回归报告（t5）

| 项目 | 内容 |
|---|---|
| 回归对象 | HEAD `9526b04`（t3 核心修复 `463050d` + t4 UI 修复 `9526b04`） |
| 构建 | `build/MacToolbox.app`（Release，ad-hoc 签名，`com.sysbox.mactoolbox` 0.5.0 / Build 1），2026-12-19 18:38–18:40 由 `scripts/build_app.sh` 重建 |
| 回归时间 | 2026-12-19 18:38–19:10（UTC+8），会话**未锁屏**，真实窗口截图 |
| 宿主 | Mac14,6 / Apple M2 Max / 12 核 / 96 GB / macOS 26.5.2 (25F84) / arm64 |
| 证据根目录 | `docs/qa/polish/`（`logs/` 门禁、`data/` 数据与探针、`shots/` 真实截图、`harness/` 可复跑工具） |
| 结论 | **通过（有条件）**：构建/测试/签名/性能/安全抽查全部达标；UI 复验 9 项中 8 项通过、1 项未完全达成（子网掩码仍为点分十进制而非 CIDR），另有 3 项 P2/P3 文案与无障碍残留。**无 P0/P1，Release Gate 保持解除**。 |

---

## 0. 结论一览

| # | 验证项 | 结果 | 关键证据 |
|---|---|---|---|
| 1 | 门禁：干净重建 0 warning / 98 测试 / 打包 / 签名 | **通过** | `logs/build-clean.log`、`logs/test-final.log`、`logs/build-app.log`、`logs/codesign.log` |
| 2 | 性能：总览 ≤3%、进程 ≤8%、遮挡 ≤0.5%、footprint ≤180MB | **通过**（2.30% / 2.96% / 0.01% / 98MB） | `data/perf-overview.txt`、`data/perf-processes.txt`、`data/perf-occluded.txt`、`data/footprint.txt` |
| 3 | UI 复验（9 项） | **8 通过 / 1 未达成**（网络掩码非 CIDR） | `shots/live-*.png`、`data/ax-*.txt` |
| 4 | 安全/正确性抽查（8 项） | **全部通过** | `data/security-tests.txt`、`data/feature-file-probe.md`、`shots/live-dns-edit.png` |
| 5 | 回归：8 页可进入 / 数据真实 / 无崩溃 / 无 CPU 自旋 | **通过** | `shots/live-page-*.png`、`data/system-crosscheck.txt`、`data/sample-idle.txt` |

---

## 1. 门禁回归（全绿）

| # | 命令 | 结果 | 证据 |
|---|---|---|---|
| 1 | `rm -rf .build && swift build --build-tests` | **退出 0，`warning:` 计数 0**（82 个编译步骤，全量重建含测试 target） | `docs/qa/polish/logs/build-clean.log` |
| 2 | `swift test` | **退出 0，Executed 98 tests, 0 failures**（3.541 s），测试日志 `warning:` 0 | `docs/qa/polish/logs/test-final.log` |
| 3 | `bash scripts/build_app.sh` | **退出 0**（release 编译 → 组装 → Asset Catalog → PrivacyInfo → 签名校验通过），`warning:` 0 | `docs/qa/polish/logs/build-app.log` |
| 4 | `codesign --verify --deep --strict --verbose=2 build/MacToolbox.app` | **退出 0**：`valid on disk`、`satisfies its Designated Requirement`；`flags=0x2(adhoc)`，Identifier `com.sysbox.mactoolbox` | `docs/qa/polish/logs/codesign.log` |

> 与 t4 报告（98/98、0 warning）一致；本次为**删除 `.build` 后全量重建**，排除了增量缓存掩盖告警的可能。

---

## 2. 性能回归（Release 新实例，前台，无交互）

**方法**：`open build/MacToolbox.app` 启动新实例（PID 40597），窗口 1180×760、`onscreen=1`、侧栏「采样中 · 2s」；`top -l 21 -s 3 -pid <pid>`（丢弃首行累计均值，取 20 点 / 60 s）；遮挡态用 `System Events` 隐藏进程后 `top -l 11 -s 3`（10 点 / 30 s）；`/usr/bin/footprint` 读内存。

| 场景 | 数值 | 门槛 | 判定 | 证据 |
|---|---|---:|---:|---|---|
| 总览页 60 s | **mean 2.30%**（median 2.0，min 1.1，max 4.2，n=20） | ≤3% | **通过** | `data/perf-overview.txt` |
| 进程页 60 s | **mean 2.96%**（min 1.6，max 4.8，n=20） | ≤8% | **通过** | `data/perf-processes.txt` |
| 遮挡/隐藏 30 s | **mean 0.010%**（min 0.0，max 0.1，n=10） | ≤0.5% | **通过** | `data/perf-occluded.txt` |
| Footprint | **98 MB**（peak 105 MB） | ≤180 MB | **通过** | `data/footprint.txt` |
| 自旋检查 | idle `sample` 2 s：主线程 1176/1609 样本停在 `CFRunLoopRun` 等待事件，无忙循环热点 | 无自旋 | **通过** | `data/sample-idle.txt` |

> 对比 `docs/qa-rerun-report.md`（2.65% / 4.83% / 0.03% / 111MB），本轮同口径进一步下降；t4 未引入性能回归。

---

## 3. UI 复验（真实窗口截图）

采集方式：`screencapture -l <CGWindowID>` 逐窗抓取（1x 点尺寸），AX 几何/文案用 `docs/qa/polish/harness/ax` 读取；全部截图见 `data/shots-manifest.md`。

| # | 检查项 | 结果 | 证据与观察 |
|---|---|---|---|
| 3.1 | 总览：磁盘红色阈值、接口数口径、状态行 | **通过（含 P3 截断）** | 磁盘 1.7TB/1.8TB（95%）→ 数值朱砂红 + 「空间严重不足」（阈值 ≥92% 红 / ≥85% 琥珀，与 `SBStorageBar` 一致）；网络卡页脚「en0 默认路由 · 显示 22 / 共 30…」口径已改为“显示/共”，但 1180 宽下尾部「个接口」被省略（P3）；状态行「去授权」已去箭头。`shots/live-overview.png` |
| 3.2 | 网络：en0 置顶、无 IP 灰、CIDR/掩码格式 | **部分通过** | en0 固定第一张并带「默认路由」橙标；`ap1/bridge0/en1/en2` 显示灰色「Up · 无 IP」且「复制 IP」置灰；子导航 6 项完整。**未达成**：地址仍显示 `192.168.50.66 /255.255.255.0`，Gemini 视觉评审第 8 条要求改 CIDR `/24`，3 处（主地址、其他 IPv4、复制 JSON）均未改。`shots/live-page-network.png` |
| 3.3 | 设置：760×540、登录启动、演示模式移至关于、无内部代号 | **通过（含 P2 残留）** | AX：设置窗 `760×540`；「通用」首组为「启动与窗口」，含「登录时自动启动 SysBox」（开关开态实拍为品牌橙，非灰）；「演示模式」位于「关于 → 演示与走查」；无 `设计验收 DR-22`、`sysbox.settings.v1`。**残留**：通知页仍有 `（PR-06）` 内部单号。`shots/live-settings-general.png`、`live-settings-about.png`、`live-settings-notifications.png`、`data/ax-settings*.txt` |
| 3.4 | 命令面板：分组 / ⌘1–8 / 无重复 esc / 占位符 | **通过** | ⌘K 实拍：占位符「搜索模块、进程、端口、动作或方案…」；分组头「导航模块」；8 个模块右侧 `⌘1…⌘8`；输入框内**无** esc 芯片，仅页脚「↵ 选择 · 执行 · esc 关闭」一处；底部「20 个结果」。`shots/live-command-palette.png` |
| 3.5 | Toast：340 宽 / 间距 / 语义条 / 错误常驻 | **通过（含 P2 文案）** | 实拍 info Toast：固定 340 pt 宽、`s2_5` 堆叠间距、左侧 3 pt 语义条、4 s 自动消失；错误常驻为代码级（`.error` → `duration = nil`，`SBToastCenter`）。**残留**：设置「通知」页文案仍写「带动作 / 警告 6 s」，代码已改 8 s。`shots/live-toast-info.png`、`shots/live-settings-notifications.png` |
| 3.6 | 权限 2×2 | **通过** | 实拍 2×2 对称网格：定位服务 / 完全磁盘访问 / 管理员助手（SMAppService）/ 当前账户；标题不再截断；当前账户底部改为「只读 / 用户写入 / 系统授权 / 禁止项」语义徽标（非裸 L0–L3）；审计时间 `12-19 18:05:10`。`shots/live-page-access.png` |
| 3.7 | 工具页主按钮 | **通过** | 所有动作按钮统一 Secondary 描边，无实心琥珀主按钮；按「查看与打开 / 状态开关 / 进程重启与缓存 / 系统级维护」分组；无「尚未执行」占位；命令片段可点开完整预览。`shots/live-page-tools.png` |
| 3.8 | 进程检查器 960 / 1180 浮层无溢出 | **通过** | 1180：检查器右侧浮层（344 pt）在窗内；960：检查器仍在窗内（关闭按钮 x=912+24 < 960），表格转紧凑列，无横向溢出/裁切。`shots/live-process-inspector-1180.png`、`live-process-inspector-960.png`、`data/ax-process-inspector-960.txt` |
| 3.9 | Wi-Fi 信道图柱宽 / 文案 | **通过** | 5 GHz：本机 80 MHz 柱宽约 86 px / plot 835 px（≈16 信道 / 145 跨度，符合 `MHz÷5÷span`），不再越界；文案「5 GHz 未扫描到邻居网络（仅显示本机信道 157）」。`shots/live-wifi-channel.png` |

> 未复验（标注）：深色模式（本轮为白天浅色会话）、提权确认 Sheet / 危险操作 Sheet（未触发真实写操作）、菜单栏面板。

---

## 4. 安全 / 正确性抽查（8 项）

| # | 检查项 | 结果 | 证据 |
|---|---|---|---|
| 4.1 | Privileged batch 使用 `&&` 串联，`|| true` 仅包裹显式 `allowsFailure` 命令，批次内无 `;` | **通过** | `ValidatorAndQuotingTests.testPrivilegedScriptChainsWithAndAndIgnoresOnlyMarkedCommands`、`testPrivilegedSubcommandWhitelistIsNarrowed`、`testPrivilegedBatchErrorIsLabelledAndRedacted`（`data/security-tests.txt`） |
| 4.2 | InputValidator：尾随换行、前导 `-`、PAC userinfo | **通过** | `testTrailingNewlineIsRejectedByAnchoredPatterns`、`testBypassEntryRejectsLeadingDashAndLeadingSpace`、`testPACURLRejectsUserInfoAndUnsafeFileURLs`（拒绝 `user:pass@`、`file://evil`、`javascript:`） |
| 4.3 | PID 身份缺失 fail-closed | **通过** | `testSignalRefusedWhenExpectedStartTimeMissing`、`testSignalRefusedWhenLiveStartTimeMissing`、`testSignalRefusedWhenStartTimeShiftedBeyondHalfSecond`、`testPIDReuseProtectionWithSpawnedProcess` |
| 4.4 | Proxy 预读失败不伪造 `.direct`、不进提权写入 | **通过** | `testApplyAbortsWhenPreReadFails`（断言 `privilegedBatches.isEmpty`、原配置未改）、`testReadConfigurationsThrowsInsteadOfFakingDirect`、`testRepositoryFilesAreOwnerOnly` |
| 4.5 | LaunchItem 系统级 plist 软链 / 非 .plist / 越界目录拒绝 | **通过** | `ParserTests.testPrivilegedPlistPathGuardRejectsUnsafeTargets`（lstat 拒绝符号链接，校验父目录、扩展名、root 属主与组/其他可写） |
| 4.6 | DNS 默认仅选 1 个网络服务 | **通过** | 实拍「编辑 DNS 服务器」Sheet：默认仅勾选 Wi-Fi，并有「默认只选择 1 个网络服务…」说明；`DNSEditSheet.preferred` 逻辑按默认路由/Wi-Fi 优先。`shots/live-dns-edit.png` |
| 4.7 | FeatureComponents 拒绝 FIFO / 软链 / 设备 / 目录 / 超限 | **通过（9/9 探针）** | `data/feature-file-probe.md`：`O_NOFOLLOW + fstat S_IFREG`，普通文件正对照可读，软链/FIFO/`/dev/null`/目录/600KB 超限/日志尾部软链与 FIFO 全部返回 nil |
| 4.8 | 可执行文件路径拒绝 FIFO / 环状软链，放行安全软链 | **通过** | `ValidatorAndQuotingTests.testExecutableFileRejectsSpecialFilesAndFollowsSafeSymlinks` |

---

## 5. 回归检查

| 检查 | 结果 | 证据 |
|---|---|---|
| 8 页可进入 | **通过**：⌘1–⌘8 逐页实拍（总览/进程/启动项/代理/Wi-Fi/网络/系统工具/权限与审计），页面标题与侧栏选中一致 | `shots/live-page-*.png` |
| 核心数据真实 | **通过**：磁盘 1.7Ti/1.8Ti（`df /System/Volumes/Data` 95%）、默认路由 en0/192.168.50.1（`route`）、en0 `192.168.50.66/0xffffff00`（`ifconfig`）、进程 CPU 排序与 `ps` 同量级、PID 1/WindowServer 存在 | `data/system-crosscheck.txt` |
| 无崩溃 | **通过**：运行 ~30 min（含隐藏/恢复、8 页切换、Sheet、Toast），`~/Library/Logs/DiagnosticReports` 无 MacToolboxApp 崩溃报告 | `data/system-crosscheck.txt` |
| 无 CPU 自旋 / 遮挡降频 | **通过**：隐藏态 mean 0.01%，恢复后正常采样；idle sample 主线程等待事件 | `data/perf-occluded.txt`、`data/sample-idle.txt` |

---

## 6. 遗留问题（均不阻塞发布）

| ID | 级别 | 问题 | 位置 / 证据 | 建议修复 |
|---|---|---|---|---|
| R-01 | **P2** | 设置「通知」页仍显示内部单号 `（PR-06）`（Gemini 把内部代号泄漏列为 P0 类问题，属清理遗漏） | `Features/Settings/SettingsView.swift:410`；`shots/live-settings-notifications.png` | 改为用户语言「高 CPU / 高功耗阈值通知将在后续版本提供」 |
| R-02 | **P2** | Toast 时长文案与实现不一致：界面写「带动作 / 警告 6 s」，代码为 8 s | `SBToast.swift` resolvedDuration=8；`SettingsView` 通知页文案；`shots/live-settings-notifications.png` | 文案改为「8 s」或由常量生成 |
| R-03 | **P2** | 网络接口子网掩码仍为点分十进制 ` /255.255.255.0`，未按 Gemini 第 8 条改 CIDR `/24`（3 处：主地址、其他 IPv4、复制 JSON） | `Features/Network/NetworkInterfacesTraffic.swift:120/136/141`；`shots/live-page-network.png` | 由 `netmask` 计算前缀长度（如 `prefixLength`），展示 `/24` |
| R-04 | P3 | 总览 NET 卡页脚在 1180 宽下被省略号截断：「显示 22 / 共 30…」丢失「个接口」 | `shots/live-overview.png` | 缩短为「22/30 接口」或允许两行 |
| R-05 | P3 | 进程行无障碍标签的 PID 带千分位（AX 实测「PID 44,937」「PID 1,839」），与表格列 `Text(verbatim:)` 的无逗号口径不一致；VoiceOver 复制 PID 会带逗号 | `data/ax-processes.txt`；`ProcessesView.swift:939`（`accessibilityLabel("\(sample.name)，PID \(sample.pid)")` 疑似被 LocalizedStringKey 数字格式化） | 用 `String(pid)` 或 `Text(verbatim:)` 构造无障碍标签；击杀确认文案同理 |
| R-06 | P3 | 设置「关于」的「演示与走查」位于首屏之下（需滚动），AX 中该组 y≈1724 > 窗口底 1549 | `data/ax-settings-about.txt` | 可接受；若强调可置于「数据与隐私」或首屏底部 |

> 说明：R-01/R-02 与 t4 的“清理内部代号 / Toast 规范”目标直接相关，建议下一次小修一并处理；R-03 属 Gemini 视觉评审未闭环项。

---

## 7. 复跑方式

```bash
# 门禁
rm -rf .build && swift build --build-tests          # → docs/qa/polish/logs/build-clean.log
swift test                                           # → docs/qa/polish/logs/test-final.log
bash scripts/build_app.sh                            # → build/MacToolbox.app
codesign --verify --deep --strict --verbose=2 build/MacToolbox.app

# 性能（新实例，前台；top 丢弃首行后取 20 点）
top -l 21 -s 3 -pid "$(pgrep -x MacToolboxApp | head -1)" -o cpu

# FeatureComponents 文件类型探针
swiftc -O -swift-version 5 -I .build/release/Modules -o /tmp/sbfc \
  docs/qa/polish/harness/featurefile/main.swift \
  Sources/MacToolboxApp/Features/Shared/FeatureComponents.swift \
  Sources/MacToolboxApp/DesignSystem/DesignTokens.swift \
  .build/release/MacToolboxCore.build/*.o && /tmp/sbfc

# AX 取证（dump / 点按 / 改窗宽）
swiftc -O -o /tmp/sbax docs/qa/polish/harness/ax/main.swift
/tmp/sbax <pid> dump 14 > docs/qa/polish/data/ax-<page>.txt
```

> 所有 harness 位于 `docs/qa/polish/harness/`，以 `swiftc` 直接编译产品源码或调用公开 API，**未修改产品代码、未新增 SwiftPM target、未执行 git commit**。

---

## 7. 收尾补记（t6，2026-12-19 19:23）

t5 列出的 P2/P3 已由前端 t6 收口，最终代码 HEAD `39ab29c`（含 DMG 重建）：
- R-01：设置「通知」页 `（PR-06）` 已删除，改为用户语言。
- R-02：Toast 时长统一由 `SBToastTiming` 提供：成功 4s / 警告 8s / 错误常驻；通知页文案同步。
- R-03：网络接口掩码显示改为 CIDR（`/24`、`/16`），原始掩码保留在 help 与复制 JSON。
- R-04：总览 NET 页脚缩短为「22/30 接口 · en0 默认路由」，1180 宽完整。
- R-05：进程/端口/TOP5 的 accessibilityLabel 使用 String 拼接，PID 不再千分位。
- R-06：设置「关于」的演示模式分组上移，760×540 首屏可见分组标题+开关。

验证：`swift build` 0 warning；`swift test` 98/98；`scripts/build_app.sh` 成功；DMG 重建并通过 `hdiutil verify`；DMG 内 App 启动 smoke 通过。深色、提权/危险操作 Sheet、菜单栏面板仍属未复验项（t5 §6 已列），不阻塞 v0.5.0。
