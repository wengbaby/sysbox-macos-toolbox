# QA 可视化走查报告（离屏渲染 composite）

生成时间（UTC）：`2026-12-18T19:15:06Z`

> 采集方式说明：本次 QA 会话全程处于 **macOS 锁屏状态**（`CGSessionCopyCurrentDictionary().CGSSessionScreenIsLocked = 1`），
> `screencapture` 只能得到全黑图、`CGWindowListCreateImage` 在 macOS 26 已废弃、`ScreenCaptureKit` 在锁屏下无有效帧。
> 因此改用**离屏渲染**：以真实视图代码（`SidebarView` / 各页面视图 / `SBToastHost` / `CommandPaletteOverlay`）
> 通过 `NSHostingView` + `bitmapImageRepForCachingDisplay` 逐帧渲染，再把侧栏与内容区水平拼接为整窗效果图。
> 拼接图文件名前缀 `shell-`；单页图前缀 `page-`；两者都来自产品源码真实渲染，非手工绘制。

- 数据加载：`refreshAll()` 1.94 s；进程 1011、启动项 947、接口 30、Resolver 10
- 已停止自动刷新，避免采样线程干扰渲染计时

## 0. 侧栏（Signal Rail）

- ✅ `docs/qa/shots/shell-sidebar-light.png`（240×760，非透明 100.0%）
- 含品牌头（Pulse Mark + SysBox + v0.5.0）、三组模块（监测/网络/系统）、选中态琥珀 Signal Rail、启动项徽章、采样胶囊、设置入口

- ✅ 深色侧栏 `docs/qa/shots/shell-sidebar-dark.png`

## 1. 八个模块页（单页 + 整窗 composite）

- **总览**（rawValue=`overview`，快捷键 ⌘1） · 单页 `docs/qa/shots/page-overview.png` · 整窗 `docs/qa/shots/shell-overview.png` · 非透明 100.0%
- **进程**（rawValue=`processes`，快捷键 ⌘2） · 单页 `docs/qa/shots/page-processes.png` · 整窗 `docs/qa/shots/shell-processes.png` · 非透明 100.0%
- **启动项**（rawValue=`launch`，快捷键 ⌘3） · 单页 `docs/qa/shots/page-launch.png` · 整窗 `docs/qa/shots/shell-launch.png` · 非透明 100.0%
- **代理**（rawValue=`proxy`，快捷键 ⌘4） · 单页 `docs/qa/shots/page-proxy.png` · 整窗 `docs/qa/shots/shell-proxy.png` · 非透明 100.0%
- **Wi-Fi**（rawValue=`wifi`，快捷键 ⌘5） · 单页 `docs/qa/shots/page-wifi.png` · 整窗 `docs/qa/shots/shell-wifi.png` · 非透明 100.0%
- **网络**（rawValue=`network`，快捷键 ⌘6） · 单页 `docs/qa/shots/page-network.png` · 整窗 `docs/qa/shots/shell-network.png` · 非透明 100.0%
- **系统工具**（rawValue=`tools`，快捷键 ⌘7） · 单页 `docs/qa/shots/page-tools.png` · 整窗 `docs/qa/shots/shell-tools.png` · 非透明 100.0%
- **权限与审计**（rawValue=`access`，快捷键 ⌘8） · 单页 `docs/qa/shots/page-access.png` · 整窗 `docs/qa/shots/shell-access.png` · 非透明 100.0%

## 2. 深色模式（阳极氧化石墨）

- ✅ `docs/qa/shots/page-overview-dark.png`
- ✅ 深色整窗 `docs/qa/shots/shell-overview-dark.png`
- ✅ `docs/qa/shots/page-processes-dark.png`
- ✅ 深色整窗 `docs/qa/shots/shell-processes-dark.png`

## 3. Wi-Fi 页面完整高度（1400 pt，用于核对信道拥塞图）

- ✅ `docs/qa/shots/page-wifi-tall.png`（940×1400）

## 4. 浮层

- ✅ Toast 三级堆叠（成功/警告/错误）`docs/qa/shots/overlay-toast-stack.png`
- ✅ 整窗 `docs/qa/shots/shell-overlay-toast.png`
- ✅ 命令面板（⌘K）`docs/qa/shots/overlay-command-palette.png`

## 4.1 提权预确认面板（SBConfirmSheet）

- ✅ 提权预确认 `docs/qa/shots/sheet-confirm-admin.png`（动作/对象/可逆性/权限等级四要素 + 管理员说明 + 二次勾选）

## 5. 设置与菜单栏

- ✅ 设置场景 `docs/qa/shots/page-settings.png`
- ✅ 菜单栏面板 `docs/qa/shots/panel-menubar.png`（非透明 69.6%）

## 6. 单页渲染 CPU（离屏，不含采样线程；仅参考）

| 页面 | CPU% |
| --- | ---: |
| 总览 | 0.8 |
| 进程 | 0.8 |
| 启动项 | 0.8 |
| 代理 | 0.8 |
| Wi-Fi | 0.8 |
| 网络 | 0.8 |
| 系统工具 | 0.8 |
| 权限与审计 | 0.8 |
