# SysBox v1.0.1 进程表与卡片布局修复

- 基线：v1.0.0 / Build 9（HEAD `f2dfb05`）
- 修复构建：v1.0.1 / Build 10
- Gemini 诊断会话：<https://gemini.google.com/app/8a758368d238003c>（Helium 高）
- 纪律：验证只用 `open -g`、`screencapture -l`、AX 读写；未激活窗口、未移动系统鼠标/键盘。

## 1. 进程表

### 1.1 应用列无图标
根因有三层：
1. `SBAppCell.configure` 在 `tableView(_:viewFor:row:)` 阶段调用 `hostingTableView()?.row(for:)`；此时 cell 尚未挂进 NSTableView，返回 nil，`requestIcon` 从未发起。
2. 图标缓存键使用原始路径；进程可执行路径可能是 `.app/Contents/MacOS/...`，未归一到 bundle 根。
3. 首次占位后缺少可观察的完成路径，cell 复用会早退。

修复：
- `SBAppCell` 不再依赖 `hostingTableView()`；`viewFor` 直接把 `row` 捕获进 `requestIcon` 闭包。
- `SBAppIconStore.canonicalBundlePath` 把路径归一化到最近的 `.app/.appex/.xpc`，缓存、in-flight、负缓存和 ImageIO 都使用该键。
- 图标失败时移除 `requestedIcons` 去重标记，下个 tick 可重试；不在主线程同步调用 `NSWorkspace`。

### 1.2 选中高亮慢
根因：`selectionHighlightStyle = .none` + 自绘 `rowSelected` 只在 `rowViewForRow` 创建时赋值；`selectionDidChange`/`syncSelection` 不重绘 row view，选中底要等下一次整表刷新。

修复：行视图改用 `NSTableRowView.isSelected` 的 `didSet` 触发 `needsDisplay`；`syncSelection` 只改 selectedRowIndexes，由 AppKit 同步更新 `isSelected`。删除 `lastSelectedRow`/手工 row 重载。

### 1.3 关闭检查器后再次点击已选中行无反应
根因：NSTableView 对已选中行不再发 `selectionDidChange`。

修复：使用 `table.target/action = handleRowAction(_:)`；在 `clickedRow`/唯一选中/单击/无修饰键守卫下调用 `notifySelection`，与 selectionDidChange 共用 0.12s 去重，既覆盖首点也覆盖已选中行再点。没有使用 `mouseDown` 或系统鼠标事件。

## 2. 卡片等高与响应式宽度

新增 `SBEqualCardLayout`（自定义 `Layout`）：
- 宽 ≥ 2×minColumn + spacing：两列等宽、行内高度取两卡最大，`SBCard(fillsHeight: true)` 让内容卡片填满行高；
- 窄窗退化为单列，宽度铺满；
- 总览使用 minColumn 260：系统状态/快捷动作、资源占用/最近操作两行等高；
- DNS 使用 minColumn 380：系统 DNS 服务器/分域解析器等高，宽度随窗口；窄窗单列；
- 电池使用 minColumn 380：电池健康/电池详情等高，宽度随窗口；窄窗单列。

## 3. 证据（后台截图，`screencapture -l`）

- 进程应用图标：`/tmp/process-fix7.png`（实机 1440×900，图标已显示）
- 总览两行等高：`/tmp/overview-fix2.png`
- DNS 两卡等高/等宽：`/tmp/dns-fix3.png`
- 电池两卡等高/等宽：`/tmp/battery-fix.png`
- 构建：`swift test` 390/390、0 warning；DMG 1.0.1 VALID

## 4. 未取证

- 真实鼠标点击与关闭弹窗后第二次点击：后台不能可靠合成 SwiftUI/AppKit 点击；选中/再点逻辑以 AppKit target/action + 0.12s 去重代码审查为准，未做前台录屏。
- 960 窄窗 DNS/电池单列截图未单独采集；布局按 minColumn 380 分支，代码级完成。
