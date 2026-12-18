# SysBox 设计系统（Design System）

| 文档属性 | 内容 |
| :--- | :--- |
| **文档版本** | v1.0（设计交付稿） |
| **撰写日期** | 2026-12-19 |
| **作者** | UI Designer（Workbuddy 专家团队 · ui-designer） |
| **上游依据** | [macOS 工具箱 PRD](2026-12-19-macos-toolbox-prd.md) v1.0（GL / ST / PR / PX / WF / NW / DK / BT / SN / QT 全部模块） |
| **姐妹文档** | [动效规范 motion-spec.md](motion-spec.md)（时长、曲线、SwiftUI 动效实现） |
| **适用平台** | macOS 14.0+ · SwiftUI 原生 · 深浅色双主题 · 简体中文为主、预留英文扩展 |
| **读者** | 架构师、SwiftUI 开发、美工（图标 / 资源）、功能验证（设计 QA） |
| **状态** | 可直接落地：全部颜色令牌、字号、间距、圆角、组件规格与页面线框均已给出确定值 |

> **约定**：本文档是视觉与交互规格的**唯一事实来源**。代码中的令牌命名空间统一为 `SB`（SysBox）。凡本文档与实现冲突，以实现评审时对本文件的修订为准；未覆盖的边界，按「§1.3 设计原则」推导并回写本文档。

---

## 0. 如何使用本文档

| 角色 | 先读 | 再读 | 产出 |
| :--- | :--- | :--- | :--- |
| 架构师 | §1 品牌概念、§2 颜色、§5 壳层 | §6 组件、§10 落地约定 | 设计令牌与组件目录结构纳入架构文档 |
| SwiftUI 开发 | §2–§5、§10.1 | §6 对应组件、§8 对应页面线框、motion-spec.md | `DesignTokens.swift` + 组件库 + 页面 |
| 美工 | §1.6 品牌标记、§7 图标风格 | §6.11 空状态插画、§8 线框 | AppIcon（1024 / 16–512@2x）、空状态线稿、菜单栏模板图标 |
| 功能验证 | §9.8 设计验收清单、§9.1 对比度表 | motion-spec.md §9 验收清单 | 设计 QA 报告（对照 PRD AC-12 可访问性） |

**文档结构**：§1 概念 → §2 颜色 → §3 字体 → §4 空间/材质/阴影 → §5 壳层 → §6 组件 → §7 图标 → §8 页面线框 → §9 可访问性 → §10 落地约定。动效单独成册：[motion-spec.md](motion-spec.md)。

---

## 1. 品牌与视觉概念

### 1.1 品牌名与口号

| 项 | 定义 |
| :--- | :--- |
| **品牌名（英文词标）** | **SysBox**（保持 PRD 工作代号为正式品牌名，大小写固定：`SysBox`，不写 SYSBOX / Sysbox） |
| **中文名** | **系统匣**（仅用于关于页、DMG 卷名与首次启动欢迎语，不进入侧边栏词标） |
| **主口号** | **看清系统，再动手。** |
| **英文副口号** | *Read the machine. Then act.* |
| **品牌人格** | 冷静、精确、透明、可逆。像一位把万用表递给你、并告诉你每一根表笔接在哪里的工程师——不替你决定，但让你看得清清楚楚。 |
| **品牌承诺（落到 UI）** | ① 每个读数有单位、有时间、有来源；② 每个写操作先展示目标与后果；③ 每个危险动作可回退或有明确警示；④ 界面里没有一个装饰性的数字。 |

### 1.2 视觉概念：「精密仪表台 / The Instrument Bench」

SysBox 不是又一款「系统管家」——没有渐变紫、没有玻璃拟态堆叠、没有彩色光晕卡片。它的视觉母题来自**台面上的精密仪器**：示波器的磷光轨迹、万用表的琥珀色刻度、阳极氧化铝的哑光面、工程图纸上的细刻线。

| 母题 | 视觉转译 | 落在哪里 |
| :--- | :--- | :--- |
| **读数（Readout）** | 大号等宽数字 + 小号单位后缀；等宽数字永远右对齐 | 总览指标卡、Wi-Fi 信号、电池健康、进程表数值列 |
| **刻度（Graduation）** | 4 pt 基线网格、1 pt 蚀刻分割线、10 pt 大写字母间距的 Overline | 卡片标题、分组表头、图表轴 |
| **信号（Signal）** | **唯一**的暖色「校准琥珀」只标记当前、选中、主要动作与正在变化的值；**磷光青**只画数据轨迹 | 侧栏 Signal Rail、主按钮、图表折线 |
| **机加工面（Machined surface）** | 浅色 = 暖纸白（骨白 / 米灰）；深色 = 阳极氧化石墨。平面为主，深度靠 1 pt 描边与极轻的环境阴影 | 窗口、卡片、列表、侧栏 |
| **图纸点阵（Dot grid）** | 8 pt 间距、3% 不透明度的点阵，只出现在空状态插画底与图表绘图区 | 空状态、图表背景 |

> **辨识度一句话**：把 SysBox 截图去色，你仍能通过「等宽读数 + 刻度线 + 通道编号（01 · CPU）」认出它；恢复颜色，你看到的是**石墨 + 暖纸 + 一点琥珀**，而不是蓝紫渐变。

### 1.3 设计原则

1. **读数先于装饰（Readout first）**：页面第一眼必须落在「当前值 / 当前状态」上；数字的字号 ≥ 标签字号的 2 倍，单位比数字小一号且降为次级色。任何不承载状态的装饰元素不得使用品牌琥珀。
2. **一屏一焦点（One focal readout）**：每个页面只有一个「英雄读数区」——总览是四联指标条，Wi-Fi 是当前连接 + 信号质量，电池是健康度环形。其余信息降为次级卡片，不与英雄区争抢琥珀色。
3. **透明可逆（Visible consequences）**：写操作（代理、DNS、启动项、清理、强退）在触发前必须用同一套「影响清单」组件展示：目标对象（等宽路径 / 服务名）、预期变更、是否可逆、回滚方式。危险动作用危险色 + 文字 + 形状三重标识。
4. **克制的信号色（Restrained signal）**：一屏中琥珀色面积 ≤ 8%；磷光青只用于数据轨迹与图表；状态色只出现在徽章、横幅、图表序列中，不做大面积背景。
5. **原生骨骼，自有皮肤（Native bones, own skin）**：保留 macOS 原生结构——`NavigationSplitView`、统一工具栏、系统材质、原生 `Toggle` / `Slider` / `Table` / 菜单与快捷键行为；在此之上只换一套有辨识度的令牌与组件外观。系统「减少动态效果 / 降低透明度 / 增强对比度 / 区分而不依赖颜色」必须全部生效。
6. **密集但不拥挤（Dense, not cramped）**：面向工程师的高信息密度；用 4 pt 间距节奏、细分割线、右对齐等宽数字建立秩序，而不是靠缩小字号（正文最小 11 pt，且仅用于辅助信息）。

### 1.4 品牌签名元素（Signature）

| 名称 | 形态规格 | 使用位置 | 禁止 |
| :--- | :--- | :--- | :--- |
| **Signal Rail 信号轨** | 3 × 18 pt 圆角胶囊，填充 `accent.text`（浅 `#B5470B` / 深 `#FFAA6B`），位于侧栏选中行最左侧，随选中项用 `matchedGeometryEffect` 滑动 | 侧栏选中项；设置窗口左侧标签同样复用 | 不在卡片、表格里重复使用；不做呼吸闪烁 |
| **Channel Index 通道编号** | Overline 等宽 10 pt + 0.08em 字距：`01 · CPU`、`02 · MEM`、`03 · DISK`、`04 · NET`；编号按页面内顺序固定 | 总览指标卡、详情检查器分区、图表标题 | 不跨页复用同一编号；不用作装饰序号 |
| **Readout 读数** | 等宽数字（`monospacedDigit`）主值 + 60% 字号单位 + 次级色；变化时用 `numericText` 滚动（见 motion-spec §4.6） | 所有实时数值 | 不用非等宽字体显示会跳动的数字 |
| **Pulse Mark 脉冲标** | 圆角方框内一条「基线—上升—回落—端点」的脉冲折线，端点为一枚琥珀圆点（详见 §1.6） | App 图标、关于页、启动欢迎页、空状态 | 不把脉冲标当通用图标重复铺满界面 |
| **Tick Ruler 刻度尺** | 分组标题左侧 6 × 1 pt 短刻度线（`text.tertiary`）；图表 Y 轴 4 pt 刻度；滑杆每 25% 一短刻度 | 分组表头、图表、滑杆 | 不在正文段落间画装饰线 |

### 1.5 明确不做（反模式清单）

- ✕ 紫色 / 蓝紫渐变、彩色渐变文字、霓虹外发光、大面积玻璃拟态（Liquid Glass 式高光堆叠）。
- ✕ 每个卡片都 hover 放大；所有按钮都弹跳；图标无意义循环旋转。
- ✕ 用 emoji 当功能图标；用红绿圆点单独表示状态（必须「形状 + 颜色 + 文字」三件套）。
- ✕ 圆角滥用：容器最大 16 pt，卡片 12 pt，按钮 8 pt；不做 24 pt 以上的「气泡卡片」。
- ✕ 浅色模式用纯黑 `#000000` 文字或纯白 `#FFFFFF` 背景卡片；深色模式用纯黑 `#000000` 底。
- ✕ 半透明卡片叠在数据表格上导致读数对比度不足；材质只用于壳层（侧栏、工具栏、浮层），不用于内容卡片。
- ✕ 在界面中显示无单位、无时间戳、无来源的「魔法数字」。

### 1.6 品牌标记与应用图标

**App 图标（macOS 1024 × 1024 画布，squircle 圆角）**

- **底板**：824 × 824 pt 居中圆角矩形（连续圆角 ≈ 185 pt），阳极氧化石墨垂直微渐变 `#2B3035 → #14171A`；外沿 1 pt 内高光 `#FFFFFF 8%`，底部 24 pt 柔和投影（`#000000 35%`）。
- **主图形**：居中 480 × 480 pt 的「匣」——圆角方框描边 44 pt，颜色 `#F2F0EA`（暖白），开口位于右侧中点，形成「盒子的门」。
- **信号线**：从左侧开口进入的 44 pt 脉冲折线（基线 → 上升 → 回落 → 基线），颜色 **Calibration Amber `#FF8F45`**，末端一枚 44 pt 实心圆点 `#FFAA6B` 停在开口处，寓意「读数从匣中出来」。
- **小尺寸（16 / 32 px）**：去掉渐变与外高光，只保留石墨底 + 白色方框 + 琥珀脉冲折线与圆点；16 px 下脉冲线宽 ≥ 1.5 px，圆点 ≥ 1.5 px。
- **菜单栏模板图标**：18 × 18 pt 单色模板（`isTemplate = true`），仅「方框 + 脉冲线 + 端点圆」，不填底色；选中 / 深色由系统自动反色。

**词标**：`SysBox`，SF Pro Display Semibold 15 pt，字距 −0.2 pt；`Sys` 用 `text.primary`，`Box` 用 `accent.text`（浅 `#B5470B` / 深 `#FFAA6B`）。最小显示高度 20 pt，不得拉伸或加描边。

**关于页 / 欢迎页**：可放 128 pt 图标 + 口号「看清系统，再动手。」+ 版本号等宽 11 pt；背景使用 `bg.canvas` + 3% 点阵，不使用插画照片。

### 1.7 语气与微文案（Microcopy）

| 场景 | 写法 | 不写 |
| :--- | :--- | :--- |
| 空状态 | 说明「为什么空」+ 下一步：`未检测到活跃 Wi-Fi 接口` / `这台 Mac 没有可用的无线网卡，或无线已关闭。` `[打开网络设置]` | 「暂无数据」 |
| 权限缺失 | 说明用途与数据边界：`读取 SSID/BSSID 需要定位权限（macOS 要求）。数据只在本机使用。` `[去授权]` | 「请开启权限」 |
| 危险确认 | 动词 + 对象 + 后果 + 可逆性：`将 com.old.residue 移入废纸篓？` `plist 与日志会保留在废纸篓，可恢复。` | 「确定要删除吗？」 |
| 成功 Toast | 过去式结果 + 耗时：`已切换到「直连」· 0.4 s` | 「操作成功」 |
| 失败 Toast | 原因 + 下一步：`端口 8888 无响应（超时 300 ms）。仍要启用？` `[仍然启用]` | 「出错了」 |
| 管理员操作 | 明示：`需要管理员权限`（锁盾图标 + 文字），不写「点击即可」 | 隐藏提权事实 |
| 数值 | 带单位与口径：`CPU 42.8%（单核基准 800%）`、`−52 dBm`、`13.2 / 18 GB` | 裸数字 `42.8` |

---

## 2. 颜色系统 Color Tokens

### 2.1 命名规范

```
SBColor.<semantic>.<role>        例：SBColor.text.primary、SBColor.accent.fill、SBColor.status.danger.text
```

- 原始色阶（raw ramp）**只允许**出现在 `DesignTokens.swift` 与本文档，业务视图禁止直接引用 hex。
- 所有语义色都是「浅色值 / 深色值」成对定义，通过动态 `NSColor` 随 `NSAppearance` 切换；AppKit 桥接视图（`NSTableView` 包装）与 SwiftUI 视图读同一组令牌。
- 新增令牌必须同时在 §2.6 语义表登记；不得在视图里写 `.opacity()` 临时造色（除本文件明确规定的 hover/选中叠加层）。

### 2.2 中性色阶（Ink / Paper / Graphite）

浅色模式是**暖纸白**（米灰底 + 纸白面），深色模式是**阳极氧化石墨**（冷石墨底 + 暖白字）。两者共享同一套层级顺序：`sunken < canvas < surface < elevated`。

| 语义令牌 | Light | Dark | 用途 |
| :--- | :--- | :--- | :--- |
| `bg.canvas` | `#F1F0EC` | `#121416` | 内容区窗口底、滚动区底 |
| `bg.surface` | `#FBFAF7` | `#1A1D20` | 卡片、列表容器、检查器面板 |
| `bg.elevated` | `#FFFFFF` | `#22262A` | 浮起元素：弹窗、Toast、Popover、下拉菜单 |
| `bg.sunken` | `#E8E6E0` | `#0C0E10` | 输入框底、滑杆轨道、代码 / plist 预览底、分段控件槽 |
| `bg.sidebar` | 系统侧栏材质（回退 `#ECEAE4`） | 系统侧栏材质（回退 `#17191C`） | 侧栏；材质关闭时用回退实色 |
| `bg.hover` | `#191B1D` @ 5% | `#F2F0EA` @ 5% | 列表行、侧栏项、幽灵按钮 hover 叠加 |
| `bg.pressed` | `#191B1D` @ 9% | `#F2F0EA` @ 9% | 幽灵按钮 / 行按下叠加 |
| `bg.scrim` | `#0B0C0D` @ 32% | `#000000` @ 56% | 弹窗遮罩 |
| `border.hairline` | `#DCD9D1` | `#2C3136` | 卡片描边、分割线（装饰性） |
| `border.strong` | `#C9C5BB` | `#3D444B` | 分组边界、表格表头下沿 |
| `border.control` | `#85817A` | `#6E767D` | **表单控件轮廓**（输入框、次级按钮、复选框、滑杆滑块边），对相邻表面 ≥ 3:1 |
| `text.primary` | `#191B1D` | `#F2F0EA` | 标题、正文、读数主值 |
| `text.secondary` | `#4E555B` | `#A8B0B6` | 辅助说明、标签、未选中侧栏项 |
| `text.tertiary` | `#60686E` | `#8A939A` | 单位、时间戳、Overline、占位提示（仍 ≥ 4.5:1） |
| `text.disabled` | `#9AA0A5` | `#5B646B` | 禁用文字（不要求 4.5:1，但需与可用态可辨） |
| `text.onAccent` | `#1A1208` | `#1A1208` | 琥珀填充上的墨色文字（主按钮、选中 Chip） |
| `text.inverse` | `#FBFAF7` | `#121416` | 危险实心按钮上的反色文字 |

**增强对比度（`colorSchemeContrast == .increased`）**：`border.hairline` → 浅 `#A9A499` / 深 `#5A646D`；`text.tertiary` 提升为 `text.secondary`；`border.control` 加深为浅 `#5E5A53` / 深 `#9AA4AC`；所有 1 pt 描边加粗到 1.5 pt。

### 2.3 品牌色：Calibration Amber（校准琥珀）

> 取自万用表刻度与示波器磷光琥珀。**只标记「当前 / 选中 / 主操作 / 正在变化」**，不做装饰性大面积铺色。

| 色阶 | Hex | 说明 |
| :--- | :--- | :--- |
| amber-50 | `#FFF4E8` | 极浅底（仅深色不用的提示底色） |
| amber-100 | `#FFE5CC` | — |
| amber-200 | `#FFC99E` | — |
| amber-300 | `#FFAA6B` | **深色强调文字 / 图标 / 焦点环**（对深色 surface 9.04:1） |
| amber-400 | `#FF8F45` | 主按钮 hover 填充；深色图表强调点 |
| amber-500 | `#F2711C` | **品牌核心**：主按钮填充、开关 tint、滑杆填充、图表当前点 |
| amber-600 | `#D95A0E` | 主按钮 pressed 填充 |
| amber-700 | `#B5470B` | **浅色强调文字 / 图标 / 焦点环**（对纸白 5.20:1） |
| amber-800 | `#8E380C` | 浅色强调文字在 sunken 底上的替代（6.18:1） |
| amber-900 | `#6E2D0E` | 深色选中底叠加基色 |

**语义令牌**

| 令牌 | Light | Dark | 用途 |
| :--- | :--- | :--- | :--- |
| `accent.fill` | `#F2711C` | `#F2711C` | 主按钮、开关开态、滑杆已填充轨道 |
| `accent.hover` | `#FF8F45` | `#FF8F45` | 主按钮 / 可交互强调元素 hover |
| `accent.pressed` | `#D95A0E` | `#D95A0E` | 主按钮 pressed |
| `accent.text` | `#B5470B` | `#FFAA6B` | 强调文字、图标、Signal Rail、链接 |
| `accent.selection` | `#F2711C` @ 12% over surface → 视觉 `#FAEADD` | `#F2711C` @ 16% over surface → 视觉 `#3D2A1F` | 侧栏选中行底、列表选中行底 |
| `accent.border` | `#F2711C` @ 40% | `#FF8F45` @ 40% | 可交互卡片 hover 描边 |
| `accent.glow` | `#FF8F45` @ 10% | `#FF8F45` @ 14% | 卡片 hover 光晕、开关切换脉冲环 |
| `focus.ring` | `#B5470B` | `#FFAA6B` | 键盘焦点环（对 surface 5.20 / 9.04 : 1） |

**对比度实测（WCAG 2.1）**

| 前景 / 背景 | 比值 | 结论 |
| :--- | :--- | :--- |
| `text.onAccent #1A1208` / `accent.fill #F2711C` | **6.31:1** | AA 正文 ✓ |
| `text.onAccent` / `accent.hover #FF8F45` | **8.17:1** | AAA 正文 ✓ |
| `text.onAccent` / `accent.pressed #D95A0E` | **4.78:1** | AA 正文 ✓ |
| `accent.text #B5470B` / 纸白 `#FBFAF7` | **5.20:1** | AA 正文 ✓ |
| `accent.text #B5470B` / 浅色选中底 `#FAE7D8`（14% 叠加） | **4.52:1** | AA 正文 ✓ |
| `accent.text #B5470B` / canvas `#F1F0EC` | **4.76:1** | AA 正文 ✓ |
| `accent.text #FFAA6B` / 深色 surface `#1A1D20` | **9.04:1** | AAA ✓ |
| `accent.text #FFAA6B` / 深色选中底 `#3D2A1F`（16% 叠加） | **7.24:1** | AAA ✓ |
| `focus.ring #B5470B` / 纸白 | **5.20:1** | 焦点指示 ≥ 3:1 ✓ |
| `focus.ring #FFAA6B` / 深色 surface | **9.04:1** | ✓ |

> 注意：白字放在 `#F2711C` 上只有 2.94:1，**禁止**主按钮使用白字；琥珀填充一律配墨色字 `#1A1208`。这是 SysBox 的识别特征之一（类似校准标签）。

### 2.4 数据色：Phosphor Teal（磷光青）与图表序列

> 只用于**数据轨迹、图表、实时吞吐**，不用于主按钮或选中态，避免与琥珀的「当前/动作」语义混淆。

| 色阶 | Hex | 说明 |
| :--- | :--- | :--- |
| teal-300 | `#5FE0CC` | 深色图例点、正向增量文字（可选） |
| teal-400 | `#2FCBB5` | 深色图表主线 / 面积 |
| teal-500 | `#12A594` | 品牌数据色核心（深色面积渐变起点、进度环） |
| teal-600 | `#0C8578` | 浅色图表主线（对纸白 4.33:1，非文本 ≥ 3:1 ✓） |
| teal-700 | `#0B6B61` | 浅色数据文字 / 图标（对纸白 6.12:1） |

**图表序列色序（固定顺序，不循环复用）**

| 序号 | 语义 | Light | Dark | 对 surface 对比度（Light / Dark） |
| :--- | :--- | :--- | :--- | :--- |
| 1 | 主序列 / Rx / 下载 | `#0C8578` | `#2FCBB5` | 4.33 / 8.33 |
| 2 | 次序列 / Tx / 上传 | `#B5470B` | `#FF9A52` | 5.20 / 8.06 |
| 3 | 第三序列 | `#2E6CA4` | `#7DB7F0` | 5.30 / 7.98 |
| 4 | 第四序列 | `#B03A5B` | `#F08CA8` | 5.59 / 7.27 |
| 5 | 其余 / 系统项 | `#5F6B76` | `#9AA7B2` | 5.22 / 6.89 |

- **线型编码**：除颜色外，序列 1 实线、序列 2 虚线（`dash: [5, 3]`）、序列 3 点划线（`dash: [2, 3]`）；折线数据点使用不同 `symbol`（圆 / 方 / 菱形 / 三角）。
- **面积渐变**：只允许「序列色 22% → 0%」的垂直线性渐变填充折线下方；禁止彩虹渐变。
- **Wi-Fi 信号等级**：不用红绿；用「柱数（1–4 格）+ 文字等级（优秀 / 良好 / 一般 / 较弱）+ 单色琥珀或中性色」；信道拥塞图用**柱高 + 图案填充**区分本机（实心琥珀 + 顶部三角标记）与邻居（青灰斜线纹或空心描边）。

### 2.5 语义状态色

| 语义 | 令牌 | Light | Dark | 使用 |
| :--- | :--- | :--- | :--- | :--- |
| 成功 / 运行中 / 已连接 | `status.success.text` | `#1B7A4B` | `#5BD68F` | 徽章文字、图标、Toast 图标 |
| | `status.success.bg` | `#E4F3EA` | `#123326` | 徽章底、内联横幅底 |
| | `status.success.border` | `#A9D9BC` | `#1E4D36` | 横幅描边 |
| | `status.success.fill` | `#1B7A4B` | `#1F8F5A` | 实心小圆点（运行中）、图表正向 |
| 警告 / 失效 / 需注意 | `status.warning.text` | `#8A5300` | `#F3B94C` | 徽章、横幅标题 |
| | `status.warning.bg` | `#FCF0D7` | `#3A2B0E` | 横幅底、徽章底 |
| | `status.warning.border` | `#EBCB8B` | `#5C4516` | 横幅描边 |
| | `status.warning.fill` | `#B45309` | `#E0A43A` | 实心小圆点 |
| 危险 / 失败 / 不可逆 | `status.danger.text` | `#B3261E` | `#FF7B70` | 危险按钮文字、失败 Toast |
| | `status.danger.bg` | `#FBE9E7` | `#3D1714` | 危险横幅底 |
| | `status.danger.border` | `#F0B4AE` | `#632621` | 危险横幅描边 |
| | `status.danger.fill` | `#B3261E` | `#CC3B33` | 危险实心按钮底（白字：浅 6.54:1 / 深 4.95:1） |
| 信息 / 提示 / 进行中 | `status.info.text` | `#1C5D99` | `#72B5F2` | 提示横幅、链接次选 |
| | `status.info.bg` | `#E6F0FA` | `#10273B` | 提示横幅底 |
| | `status.info.border` | `#A9C8E8` | `#1D4366` | 提示横幅描边 |
| | `status.info.fill` | `#1C5D99` | `#3E8FD9` | 进度条 / 实心点 |

**状态色对比度实测**

| 组合 | Light | Dark |
| :--- | :--- | :--- |
| success text on success.bg | 4.66:1 ✓ | 7.50:1 ✓ |
| success text on surface | 5.12:1 ✓ | 9.24:1 ✓ |
| warning text on warning.bg | 5.60:1 ✓ | 7.74:1 ✓ |
| warning text on surface | 6.06:1 ✓ | 9.56:1 ✓ |
| danger text on danger.bg | 5.58:1 ✓ | 6.25:1 ✓ |
| danger text on surface | 6.26:1 ✓ | 6.71:1 ✓ |
| info text on info.bg | 5.92:1 ✓ | 6.99:1 ✓ |
| info text on surface | 6.54:1 ✓ | 7.74:1 ✓ |
| `#FFFFFF` on `danger.fill`（浅 `#B3261E` / 深 `#CC3B33`） | 6.54:1 ✓ | 4.95:1 ✓ |

### 2.6 语义令牌总表（速查）

| 类别 | 令牌 | Light | Dark |
| :--- | :--- | :--- | :--- |
| 背景 | `bg.canvas` | `#F1F0EC` | `#121416` |
| | `bg.surface` | `#FBFAF7` | `#1A1D20` |
| | `bg.elevated` | `#FFFFFF` | `#22262A` |
| | `bg.sunken` | `#E8E6E0` | `#0C0E10` |
| | `bg.sidebarFallback` | `#ECEAE4` | `#17191C` |
| 描边 | `border.hairline` | `#DCD9D1` | `#2C3136` |
| | `border.strong` | `#C9C5BB` | `#3D444B` |
| | `border.control` | `#85817A` | `#6E767D` |
| 文字 | `text.primary` | `#191B1D` | `#F2F0EA` |
| | `text.secondary` | `#4E555B` | `#A8B0B6` |
| | `text.tertiary` | `#60686E` | `#8A939A` |
| | `text.disabled` | `#9AA0A5` | `#5B646B` |
| | `text.onAccent` | `#1A1208` | `#1A1208` |
| | `text.inverse` | `#FBFAF7` | `#121416` |
| 强调 | `accent.fill` | `#F2711C` | `#F2711C` |
| | `accent.hover` | `#FF8F45` | `#FF8F45` |
| | `accent.pressed` | `#D95A0E` | `#D95A0E` |
| | `accent.text` | `#B5470B` | `#FFAA6B` |
| | `accent.selection` | `#F2711C` @ 12% | `#F2711C` @ 16% |
| | `accent.border` | `#F2711C` @ 40% | `#FF8F45` @ 40% |
| | `focus.ring` | `#B5470B` | `#FFAA6B` |
| 数据 | `trace.primary` | `#0C8578` | `#2FCBB5` |
| | `trace.secondary` | `#B5470B` | `#FF9A52` |
| | `trace.tertiary` | `#2E6CA4` | `#7DB7F0` |
| | `trace.quaternary` | `#B03A5B` | `#F08CA8` |
| | `trace.muted` | `#5F6B76` | `#9AA7B2` |
| | `trace.grid` | `#191B1D` @ 8% | `#F2F0EA` @ 10% |
| 状态 | `status.success.*` | 见 §2.5 | 见 §2.5 |
| | `status.warning.*` | 见 §2.5 | 见 §2.5 |
| | `status.danger.*` | 见 §2.5 | 见 §2.5 |
| | `status.info.*` | 见 §2.5 | 见 §2.5 |

### 2.7 用色规则

1. **60-30-10**：约 60% 中性面（canvas / surface）、30% 文字与线条、≤ 10% 信号色（琥珀 + 青 + 状态色合计）。一屏琥珀填充面积 ≤ 8%。
2. **琥珀只给四件事**：当前选中（Signal Rail / 选中底）、主操作按钮、开态控件（开关/滑杆/选中 Chip）、「正在变化/当前点」（图表端点、delta 提示）。链接与强调文字用 `accent.text`。
3. **青只给数据**：折线、面积、sparkline、进度环、实时吞吐。不用青做按钮、选中底、导航指示。
4. **状态色不做背景大面积铺色**：徽章底最多占其文本宽度 + 16 pt 内边距；内联横幅底色用 `status.*.bg` 且高度 ≤ 64 pt。
5. **颜色不单独承载语义**：任何状态必须同时具备「形状/图标 + 文字标签」；图表必须同时具备线型或标记差异（PRD 6.5）。
6. **深色模式不使用纯黑底 + 纯白字**：底为 `#121416`，字为暖白 `#F2F0EA`；深色下阴影减弱，层级主要靠 `surface → elevated` 明度差 + 描边。
7. **禁止**在业务视图使用 `.opacity()` 把 `text.primary` 调淡来当次级文字——用 `text.secondary / tertiary` 令牌。
8. **图表网格线**：仅水平网格，1 pt 虚线 `[2, 4]`，`trace.grid`；Y 轴刻度文字等宽 10 pt `text.tertiary`；不画外框。

### 2.8 Swift 实现（动态颜色）

```swift
// DesignTokens.swift — 颜色令牌（节选）
import SwiftUI
import AppKit

extension NSColor {
    convenience init(sbHex hex: UInt32, alpha: CGFloat = 1) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                  green:   CGFloat((hex >> 8) & 0xFF) / 255,
                  blue:    CGFloat(hex & 0xFF) / 255,
                  alpha:   alpha)
    }
}

extension Color {
    /// 成对定义浅色 / 深色值；AppKit 桥接视图与 SwiftUI 共用。
    static func sb(light: UInt32, dark: UInt32, alpha: CGFloat = 1) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return NSColor(sbHex: isDark ? dark : light, alpha: alpha)
        })
    }
    /// 独立 sRGB 颜色（用于按 colorScheme 手工叠加的透明层）
    init(sbHex hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }
}

enum SBColor {
    enum bg {
        static let canvas   = Color.sb(light: 0xF1F0EC, dark: 0x121416)
        static let surface  = Color.sb(light: 0xFBFAF7, dark: 0x1A1D20)
        static let elevated = Color.sb(light: 0xFFFFFF, dark: 0x22262A)
        static let sunken   = Color.sb(light: 0xE8E6E0, dark: 0x0C0E10)
        static let hover    = Color.sb(light: 0x191B1D, dark: 0xF2F0EA, alpha: 0.05)
        static let pressed  = Color.sb(light: 0x191B1D, dark: 0xF2F0EA, alpha: 0.09)
    }
    enum border {
        static let hairline = Color.sb(light: 0xDCD9D1, dark: 0x2C3136)
        static let strong   = Color.sb(light: 0xC9C5BB, dark: 0x3D444B)
        static let control  = Color.sb(light: 0x85817A, dark: 0x6E767D)
    }
    enum text {
        static let primary   = Color.sb(light: 0x191B1D, dark: 0xF2F0EA)
        static let secondary = Color.sb(light: 0x4E555B, dark: 0xA8B0B6)
        static let tertiary  = Color.sb(light: 0x60686E, dark: 0x8A939A)
        static let disabled  = Color.sb(light: 0x9AA0A5, dark: 0x5B646B)
        static let onAccent  = Color.sb(light: 0x1A1208, dark: 0x1A1208)
        static let inverse   = Color.sb(light: 0xFBFAF7, dark: 0x121416)
    }
    enum accent {
        static let fill     = Color.sb(light: 0xF2711C, dark: 0xF2711C)
        static let hover    = Color.sb(light: 0xFF8F45, dark: 0xFF8F45)
        static let pressed  = Color.sb(light: 0xD95A0E, dark: 0xD95A0E)
        static let text     = Color.sb(light: 0xB5470B, dark: 0xFFAA6B)
        static let focusRing = Color.sb(light: 0xB5470B, dark: 0xFFAA6B)
        /// 可交互卡片 hover 描边：浅 #F2711C @40%，深 #FF8F45 @40%
        static let border = Color.sb(light: 0xF2711C, dark: 0xFF8F45, alpha: 0.40)
        /// 选中底：叠在 bg.surface 上；浅 12%，深 16%
        static func selection(for scheme: ColorScheme) -> Color {
            Color(sbHex: 0xF2711C, opacity: scheme == .dark ? 0.16 : 0.12)
        }
        /// 卡片 hover 光晕：浅 #FF8F45 @10%，深 @14%
        static func glow(for scheme: ColorScheme) -> Color {
            Color(sbHex: 0xFF8F45, opacity: scheme == .dark ? 0.14 : 0.10)
        }
    }
    enum trace {
        static let primary    = Color.sb(light: 0x0C8578, dark: 0x2FCBB5)
        static let secondary  = Color.sb(light: 0xB5470B, dark: 0xFF9A52)
        static let tertiary   = Color.sb(light: 0x2E6CA4, dark: 0x7DB7F0)
        static let quaternary = Color.sb(light: 0xB03A5B, dark: 0xF08CA8)
        static let muted      = Color.sb(light: 0x5F6B76, dark: 0x9AA7B2)
        /// 图表网格线：浅 8%，深 10%
        static func grid(for scheme: ColorScheme) -> Color {
            scheme == .dark ? Color(sbHex: 0xF2F0EA, opacity: 0.10)
                            : Color(sbHex: 0x191B1D, opacity: 0.08)
        }
    }
    // status.success / warning / danger / info 的 text / bg / border / fill
    // 按同一模式成对定义（数值见 §2.5）；例如：
    // static let successText = Color.sb(light: 0x1B7A4B, dark: 0x5BD68F)
}
```

> **按主题不同透明度的写法**：选中底、hover 光晕、图表网格线在浅 / 深模式下透明度不同，因此用 `selection(for:)`、`glow(for:)`、`grid(for:)` 三个函数接收 `@Environment(\.colorScheme)` 解析；业务视图不得再对这些颜色二次 `.opacity()`。若团队更偏好 Asset Catalog，可建立 `AccentSelection`、`AccentGlow`、`TraceGrid` 三个带浅 / 深外观的颜色集，并把令牌改为 `Color("AccentSelection")`；两种方式二选一，不可混用。

---

## 3. 字体 Typography

### 3.1 字体家族

| 用途 | 字体 | SwiftUI | 理由 |
| :--- | :--- | :--- | :--- |
| 界面 / 标题 / 正文 | **SF Pro**（系统字体） | `Font.system(size:weight:design:.default)` | macOS 原生字形、动态字重、无需打包字体（守住 DMG ≤ 25 MB）、与系统控件一致 |
| 读数 / PID / 路径 / Hex / 命令 / 代码 | **SF Mono**（系统等宽） | `Font.system(size:weight:design:.monospaced)` 或 `.monospacedDigit()` | 数字等宽防跳动；路径与命令可逐字符核对 |
| Overline / 通道编号 | SF Pro + 等宽数字 + 大写 + 字距 | `.tracking(0.8)`、`.textCase(.uppercase)` | 仪表刻度标签感 |

- **不引入第三方字体**。品牌个性来自「等宽读数 + 紧凑字距 + Overline 大写」的排版语法，而非字体本身。
- 所有会实时变化的数字必须加 `.monospacedDigit()`；仅 `Readout` 与 `Mono` 使用完整等宽字形（`design: .monospaced`）。

### 3.2 字号层级表

| 名称 | 令牌 | 字号 / 行高 | 字重 | 字距 | 颜色 | 使用场景 |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **Readout XL** | `SBFont.readoutXL` | 34 / 38 pt，等宽数字 | Semibold 600 | −0.4 | `text.primary` | 总览四联指标主值、Wi-Fi 信号主值（可降至 28） |
| **Readout L** | `SBFont.readoutL` | 26 / 30 pt，等宽数字 | Semibold 600 | −0.3 | `text.primary` | 卡片内大读数、电池健康、磁盘可用 |
| **Readout M** | `SBFont.readoutM` | 19 / 24 pt，等宽数字 | Semibold 600 | −0.2 | `text.primary` | 次级卡片读数、详情检查器数值 |
| **Title / 页面标题** | `SBFont.pageTitle` | 17 / 22 pt | Semibold 600 | −0.1 | `text.primary` | 工具栏页面标题、弹窗标题 |
| **Section** | `SBFont.section` | 15 / 20 pt | Semibold 600 | −0.1 | `text.primary` | 卡片标题、分组标题、设置分组 |
| **Body** | `SBFont.body` | 13 / 18 pt | Regular 400 | 0 | `text.primary` | 正文、列表主文本、表单值 |
| **Body Strong** | `SBFont.bodyStrong` | 13 / 18 pt | Semibold 600 | 0 | `text.primary` | 列表主名称强调、选中侧栏项、按钮标签 |
| **Button** | `SBFont.button` | 13 / 16 pt | Medium 500（大按钮 Semibold 600） | 0 | 随按钮 | 按钮、分段控件、Chip |
| **Callout** | `SBFont.callout` | 12 / 16 pt | Regular 400 | 0 | `text.secondary` | 说明、卡片副标题、表格次级信息 |
| **Caption** | `SBFont.caption` | 11 / 14 pt | Regular 400 | 0 | `text.tertiary` | 时间戳、单位、辅助提示、表格列头 |
| **Overline / 通道编号** | `SBFont.overline` | 10 / 12 pt，等宽，大写 | Medium 500 | +0.8 | `text.tertiary` | 通道编号 `01 · CPU`、分组表头、图表轴标题 |
| **Mono M** | `SBFont.monoM` | 12 / 17 pt，等宽 | Regular 400 | 0 | `text.primary` | plist 预览、路径、argv、日志 |
| **Mono S** | `SBFont.monoS` | 11 / 15 pt，等宽 | Regular 400 | 0 | `text.secondary` | PID、表格数值、徽章计数、端口 |
| **Badge** | `SBFont.badge` | 11 / 14 pt | Semibold 600 | 0 | 随状态 | 状态徽章、Chip 计数 |

**字重白名单**：Regular 400、Medium 500、Semibold 600、Bold 700（仅 34 pt 以上可考虑 Bold；本系统默认最高 Semibold）。**禁止** Light / Thin / Ultralight（小字号可读性差）。

**层级规则**

- 页面内字号层级不超过 4 级；同一张卡片内最多 3 级（Section / Body / Caption）。
- 单位、百分号、时间戳比主值小 2 级且用 `text.tertiary`：`42.8`（34 pt）+ `%`（15 pt）；`−52`（26 pt）+ `dBm`（12 pt）。
- 表格数值列：`monoS` 11 pt，右对齐；行主名称 `body` 13 pt；行副信息 `caption` 11 pt。
- 英文 / 数字与中文混排不加空格（系统字体自动处理）；路径过长使用**中间截断** `.truncationMode(.middle)`，名称使用尾部截断 `.truncationMode(.tail)`，argv 使用尾部截断并支持复制全文。

### 3.3 数字格式规范

| 类型 | 格式 | 示例 |
| :--- | :--- | :--- |
| 百分比 | 一位小数（CPU、内存压力）；整数（电量、健康度） | `42.8%`、`86%` |
| 内存 / 磁盘 | 二进制单位，一位小数；`GB` 与数值间不断行 | `13.2 GB`、`312 GB` |
| 速率 | 一位小数 + 单位，空格分隔 | `1.2 MB/s`、`84 KB/s` |
| 信号 | 负号用 U+2212 `−`，整数 + 空格 + 单位 | `−52 dBm`、`−90 dBm`、`SNR 38 dB` |
| 延迟 / 耗时 | 整数或一位小数 + `ms` / `s` | `12 ms`、`0.4 s` |
| 字节 | 单位自动进位，保留 1 位小数 | `1.2 MB`、`4.2 GB` |
| PID / 端口 | 等宽整数，不加千分位 | `4210`、`8888` |
| 时间 | 24 小时制 `HH:mm:ss`，本地时区；日志日期 `MM-dd HH:mm:ss` | `14:32:08` |
| 差值 / 增量 | 显式符号 `+ / −`，并配 ▲ / ▼ 形状 | `▲ +3.1` |

### 3.4 截断、换行与文本缩放

- **单行**：标题、按钮、表格单元格、Chip、徽章一律单行；按钮标签不换行，空间不足时优先缩为图标 + `.help()`。
- **多行**：说明文字最多 3 行，超出用尾部截断；空状态描述最大宽度 320 pt。
- **长对象名**：`com.example.very.long.launchd.label` 在列表中允许尾部截断，在检查器中完整显示并支持复制。
- **文本缩放**：以 13 pt 为 100%，支持 115% / 130% / 150% / 180% / 200% 六档（`@ScaledMetric` 或应用内「界面字号」设置）。放大后：工具栏可折叠次要按钮为 `⋯` 菜单；卡片由 4 列自动降为 2 列 / 1 列；表格行高由内容撑开（最小 32，最大 48），数值列不换行；侧栏宽度随字号 +12 pt。200% 下不得出现文字裁切或控件重叠。

### 3.5 Swift 实现

```swift
enum SBFont {
    static let readoutXL  = Font.system(size: 34, weight: .semibold).monospacedDigit()
    static let readoutL   = Font.system(size: 26, weight: .semibold).monospacedDigit()
    static let readoutM   = Font.system(size: 19, weight: .semibold).monospacedDigit()
    static let pageTitle  = Font.system(size: 17, weight: .semibold)
    static let section    = Font.system(size: 15, weight: .semibold)
    static let body       = Font.system(size: 13, weight: .regular)
    static let bodyStrong = Font.system(size: 13, weight: .semibold)
    static let button     = Font.system(size: 13, weight: .medium)
    static let callout    = Font.system(size: 12, weight: .regular)
    static let caption    = Font.system(size: 11, weight: .regular)
    static let overline   = Font.system(size: 10, weight: .medium, design: .monospaced)
    static let monoM      = Font.system(size: 12, weight: .regular, design: .monospaced)
    static let monoS      = Font.system(size: 11, weight: .regular, design: .monospaced)
    static let badge      = Font.system(size: 11, weight: .semibold)
}

// Overline 样式
extension View {
    func sbOverline() -> some View {
        self.font(SBFont.overline)
            .textCase(.uppercase)
            .tracking(0.8)
            .foregroundStyle(SBColor.text.tertiary)
    }
}

// 读数组合：主值 + 单位
struct SBReadout: View {
    let value: String
    let unit: String?
    var size: Size = .xl
    enum Size { case xl, l, m
        var valueFont: Font { switch self { case .xl: SBFont.readoutXL; case .l: SBFont.readoutL; case .m: SBFont.readoutM } }
        var unitFont: Font { switch self { case .xl: .system(size: 15, weight: .medium); case .l: .system(size: 13, weight: .medium); case .m: .system(size: 12, weight: .medium) } }
    }
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(value).font(size.valueFont).foregroundStyle(SBColor.text.primary)
            if let unit { Text(unit).font(size.unitFont).foregroundStyle(SBColor.text.tertiary) }
        }
    }
}
```

> 应用内「界面字号」建议实现为环境值 `sbTextScale`，通过 `.environment(\.sbTextScale, scale)` + 自定义 `SBFont.scaled(_:)` 统一缩放；不要逐个视图硬编码乘数。

---

## 4. 空间、圆角、描边、材质与阴影

### 4.1 间距系统（4 pt 基线）

| 令牌 | 值 | 典型用途 |
| :--- | :--- | :--- |
| `space.0` | 0 | — |
| `space.0_5` | 2 pt | 图标与徽章内边距、行内紧密元素 |
| `space.1` | 4 pt | 图标与文字间隙（紧凑）、表格单元内垂直间距 |
| `space.1_5` | 6 pt | Chip 内边距、徽章水平内边距 |
| `space.2` | 8 pt | 控件之间、列表行内水平间隙、图标按钮内边距 |
| `space.2_5` | 10 pt | 侧栏行水平内边距、列表行左右内边距 |
| `space.3` | 12 pt | 卡片内小分组间距、表单标签与控件间距 |
| `space.4` | 16 pt | 卡片内边距（标准）、栅格 gutter、行间距 |
| `space.5` | 20 pt | 卡片内边距（英雄卡）、内容区上边距 |
| `space.6` | 24 pt | 内容区左右边距、页面区块间距、弹窗内边距 |
| `space.8` | 32 pt | 大区块间距、空状态上下留白 |
| `space.10` | 40 pt | 设置分组间距、空状态插画与标题间距 |
| `space.12` | 48 pt | 页面顶部留白（大屏） |
| `space.16` | 64 pt | 欢迎页 / 关于页大留白 |

**规则**：只有这 13 个值；禁止 5 / 7 / 9 / 11 / 13 / 14 / 18 / 22 等游离值。例外仅限「光学修正」：图标与 13 pt 中文基线视觉居中可 ±1 pt，需在代码注释标注 `// optical`。

### 4.2 圆角（连续曲率 `style: .continuous`）

| 令牌 | 值 | 用途 |
| :--- | :--- | :--- |
| `radius.xs` | 4 pt | 徽章、Chip 小标签、键帽 `⌘K` |
| `radius.sm` | 6 pt | 小按钮（28 pt 高）、输入框内嵌按钮、小缩略图 |
| `radius.md` | 8 pt | 标准按钮（32–36 pt）、输入框、下拉框、侧栏行、列表行 hover、分段控件外框 |
| `radius.lg` | 12 pt | 卡片、分组列表容器、Toast、检查器分区、图表容器 |
| `radius.xl` | 16 pt | 弹窗 / Sheet、⌘K 命令面板、菜单栏面板 |
| `radius.full` | 999 pt（胶囊） | 状态 Pill、开关、滑杆滑块、Signal Rail、头像 |

**嵌套规则**：内层圆角 = 外层圆角 − 内边距（如 12 pt 卡片内边距 8 pt 的缩略图圆角 4 pt）。同一组件内不混用连续与圆形样式。

### 4.3 描边与分割线

| 令牌 | 值 | 用途 |
| :--- | :--- | :--- |
| `stroke.hairline` | 1 pt `border.hairline` | 卡片、分组容器、检查器描边；表格行分割线 |
| `stroke.strong` | 1 pt `border.strong` | 表头下沿、分栏竖线（仅在需要时） |
| `stroke.control` | 1 pt `border.control` | 输入框、次级按钮、复选框、下拉框轮廓（≥ 3:1） |
| `stroke.focus` | 2.5 pt `focus.ring` + 2 pt 间隙（间隙用背景色） | 键盘焦点环，圆角 = 控件圆角 + 3 pt |
| `stroke.selected` | 1 pt `accent.border` | 选中卡片 / 选中行强调描边 |
| 分割线 | 1 pt `border.hairline`，左右缩进 16 pt（与内容对齐） | 列表行之间；最后一行不画 |

- 深色模式下 `bg.elevated` 顶部可加 1 pt `#FFFFFF` @ 6% 内高光，模拟机加工倒角；浅色模式不加。
- 禁止用阴影代替描边来区分同层卡片（阴影只表达层级抬升）。

### 4.4 材质与透明度策略

| 层级 | 材质 | 使用位置 | 回退（降低透明度开启时） |
| :--- | :--- | :--- | :--- |
| 壳层 | 系统侧栏材质（`NavigationSplitView` 自带 `.sidebar` 材质 / `Material.thin`） | 侧栏背景 | `bg.sidebarFallback` 实色 |
| 工具栏 | `.bar` 材质（系统统一工具栏） | 顶部工具栏 | `bg.canvas` 实色 |
| 浮层 | `Material.regular` + `bg.elevated` @ 92% 叠加 | Toast、Popover、⌘K 面板、菜单栏面板 | `bg.elevated` 实色 |
| 模态 | `Material.thick` 或直接 `bg.elevated` 实色（推荐实色，保证表单可读） | Sheet、确认弹窗 | `bg.elevated` 实色 |
| 内容 | **禁止材质** | 卡片、表格、检查器、输入区一律实色 | — |

- 材质上文字优先用系统语义色（`.primary` / `.secondary`），自定义令牌文字在材质上必须通过对比度验证（≥ 4.5:1）；侧栏在浅色材质上使用 `text.primary / secondary`，已在回退实色上验证（浅 14.36 / 6.29；深 15.46 / 8.01）。
- 毛玻璃只用于「悬浮于内容之上」的壳层；任何数据读数不得放在会透出背后图表颜色的材质上。

### 4.5 阴影与层级 Elevation

> 阴影是**层级提示**，不是装饰。阴影色相统一带一点冷石墨；深色模式阴影加重但可见度降低，主要靠表面明度差。

| 层级 | 令牌 | Light 值（color / radius / y） | Dark 值 | 使用 |
| :--- | :--- | :--- | :--- | :--- |
| E0 | `shadow.none` | 无（仅 1 pt 描边） | 无 | 平面卡片、列表容器、内联横幅 |
| E1 | `shadow.l1` | `#1A1C1E` 5% / 2 / 1 ＋ `#1A1C1E` 4% / 6 / 2 | `#000000` 28% / 4 / 2 | 静止卡片、分组列表 |
| E2 | `shadow.l2` | `#1A1C1E` 7% / 4 / 2 ＋ `#1A1C1E` 9% / 16 / 6 | `#000000` 45% / 18 / 8 | 可交互卡片 hover、拖拽中、选中抬升 |
| E3 | `shadow.l3` | `#1A1C1E` 10% / 10 / 4 ＋ `#1A1C1E` 8% / 24 / 8 | `#000000` 55% / 28 / 12 | Toast、Popover、⌘K 面板、菜单栏面板 |
| E4 | `shadow.l4` | `#000000` 24% / 48 / 24 ＋ `#1A1C1E` 10% / 12 / 4 | `#000000` 65% / 56 / 28 | Sheet、确认弹窗、提权预确认 |
| 强调光晕 | `shadow.glow` | `#FF8F45` 10% / 18 / 0（仅 hover 时可叠） | `#FF8F45` 14% / 20 / 0 | 仅可交互卡片的 hover，与 E2 同时；不用于静态元素 |

**规则**：同一屏同时处于 E2 的卡片 ≤ 1 张（指针只能悬停一个）；列表行 hover 不加阴影，只加 `bg.hover`；不为列表中的每一行添加 `.shadow()`（性能）。

### 4.6 布局尺寸与断点

| 项 | 规格 |
| :--- | :--- |
| 窗口最小尺寸 | **960 × 640 pt**（PRD GL-01）；默认 1180 × 760 pt；记住上次尺寸与位置 |
| 侧栏 | 展开：最小 200 / 理想 **232** / 最大 280 pt；折叠后由系统处理（工具栏 `sidebar.left` 切换）。`navigationSplitViewColumnWidth(min: 200, ideal: 232, max: 280)` |
| 工具栏 | 高度 **52 pt**（系统统一工具栏）；页面标题 17 pt 左对齐；右侧动作组间距 8 pt；搜索框宽 220 pt（获得焦点或输入时展开到 320 pt） |
| 内容区内边距 | 左右 **24 pt**，上 20 pt，下 24 pt；表格页底部状态条高 28 pt |
| 栅格 | 12 列，gutter 16 pt，行间距 16 pt；卡片按 3 / 4 / 6 / 8 / 12 列跨列 |
| 内容最大宽度 | 1280 pt（超宽屏居中，两侧留白）；表格页与图表页不限宽（填满内容区） |
| 详情检查器（`.inspector`） | 宽 **340–380 pt**（理想 360）；与内容区之间 1 pt `border.hairline`；可收起 |
| 断点（按内容区实际宽度，不含侧栏） | **Compact** < 720 pt：指标卡 2 列、主内容单列、检查器改为底部 Sheet 或全屏覆盖<br>**Regular** 720–1080 pt：指标卡 2 或 4 列（`adaptive(minimum: 200)`）、主内容可 6+6 或 8+4<br>**Wide** > 1080 pt：指标卡 4 列、主内容 8+4 或 4+4+4 |
| 行高 | 侧栏行 32 pt；设置行 44 pt（紧凑 36）；表格行 32 pt（紧凑 28）；列表卡片行 ≥ 52 pt |
| 最小点击目标 | 指针目标 ≥ **28 × 28 pt**（图标按钮），主按钮高 ≥ 32 pt；行内小控件可 24 × 24 但需扩大 `contentShape` 到 28 pt 命中区 |

### 4.7 Swift 实现

```swift
enum SBSpace {
    static let s0_5: CGFloat = 2,  s1: CGFloat = 4,  s1_5: CGFloat = 6
    static let s2: CGFloat = 8,    s2_5: CGFloat = 10, s3: CGFloat = 12
    static let s4: CGFloat = 16,   s5: CGFloat = 20,  s6: CGFloat = 24
    static let s8: CGFloat = 32,   s10: CGFloat = 40, s12: CGFloat = 48, s16: CGFloat = 64
}
enum SBRadius {
    static let xs: CGFloat = 4, sm: CGFloat = 6, md: CGFloat = 8
    static let lg: CGFloat = 12, xl: CGFloat = 16
}
extension View {
    /// 卡片：surface + 12 pt 连续圆角 + 1 pt 描边 + E1 阴影
    func sbCardSurface(padding: CGFloat = SBSpace.s4) -> some View {
        self.padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(SBColor.bg.surface, in: RoundedRectangle(cornerRadius: SBRadius.lg, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: SBRadius.lg, style: .continuous)
                .strokeBorder(SBColor.border.hairline, lineWidth: 1))
            .shadow(color: Color.black.opacity(0.05), radius: 2, x: 0, y: 1)
            .shadow(color: Color.black.opacity(0.04), radius: 6, x: 0, y: 2)
    }
    /// 键盘焦点环：2 pt 间隙 + 2.5 pt 环
    func sbFocusRing(_ focused: Bool, radius: CGFloat = SBRadius.md) -> some View {
        overlay {
            if focused {
                RoundedRectangle(cornerRadius: radius + 3, style: .continuous)
                    .strokeBorder(SBColor.accent.focusRing, lineWidth: 2.5)
                    .padding(-4.5)
            }
        }
    }
}
```

> 阴影颜色在深色模式应使用纯黑；示例中的 `Color.black.opacity` 需按 `colorScheme` 切换为 §4.5 的深浅两组值（封装为 `SBShadow`）。

---

## 5. 应用壳层：侧边栏、工具栏、内容区

### 5.1 信息架构

```
SysBox
├── 监测 MONITOR
│   ├── 总览 Overview            ⌘1   四联读数 + 系统状态 + 快捷动作 + Top 5
│   ├── 进程 Processes           ⌘2   实时表格 + 检查器（PR-01~06）
│   └── 启动项 Launch Items      ⌘3   来源分段 + 列表 + 检查器（ST-01~06）
├── 网络 NETWORK
│   ├── 代理 Proxy               ⌘4   方案 + 编辑 + 快照回滚（PX-01~07）
│   ├── Wi-Fi                    ⌘5   当前连接 + 信道拥塞 + 扫描 + 趋势（WF-01~05）
│   └── 网络 Network             ⌘6   接口 / 流量 / DNS / 路由 / 连接 / 诊断（NW-01~07）
├── 系统 SYSTEM
│   ├── 系统工具 Tools           ⌘7   分段：快捷工具 · 磁盘 · 电池 · 传感器（QT / DK / BT / SN）
│   └── 权限与审计 Access        ⌘8   权限中心 + 本地操作审计日志（GL-04）
└── 底部固定
    ├── 采样状态胶囊（● 采样中 · 2s）
    └── 设置 Settings            ⌘,   独立 Settings 场景窗口（§8.8）
```

- 壳层采用 `NavigationSplitView(sidebar:detail:)` 两栏；需要详情检查的页面（进程、启动项）在 detail 内使用 macOS 14 的 `.inspector(isPresented:)` 作为视觉第三栏。全局搜索框在工具栏右侧；`⌘K` 打开命令面板（§5.6）。
- 每页保留关键状态：筛选、排序、选中项与检查器在切换页面后不丢失（视图模型挂在 App 级 `@Observable` 容器中）。**v0.5 性能取舍**：为消除隐藏页布局风暴，只挂载当前页；滚动位置与代理编辑草稿会重置，已在设置页「页面状态与性能（DR-22）」明示。
- 页面切换只做内容区过渡，侧栏、工具栏不动（motion-spec §4.1）。

### 5.2 侧边栏规格

```
┌────────────────────────────────┐  ← 232 pt，系统侧栏材质
│  ◆ SysBox  v1.0                │  品牌头：Pulse Mark 20 pt + 词标 15 pt + 版本 Chip
│                                │
│  ─ 监测 MONITOR                 │  分组 Overline：10 pt 大写 + 0.8 字距，text.tertiary
│  ▍◉  总览                  ⌘1  │  ← 选中行：32 pt 高，radius 8，accent.selection 底，
│    ▤  进程                 ⌘2  │     Signal Rail 3×18 pt 在左，图标 accent.text，文字 bodyStrong
│    ⚙  启动项                ⌘3  │     右侧快捷键提示仅 hover 时显示（caption）
│                                │
│  ─ 网络 NETWORK                 │  分组间距：上 16 pt，组内行间距 2 pt
│    ◇  代理                 ⌘4  │  未选中：图标 text.secondary（monochrome），文字 body Medium secondary
│    ◔  Wi-Fi                ⌘5  │  hover：bg.hover 底（4%），文字升为 primary，120 ms
│    ◈  网络                 ⌘6  │  计数徽章（如失效项数）：monoS 11 pt，warning 文字 + 12% 底
│                                │
│  ─ 系统 SYSTEM                  │
│    ⚒  系统工具              ⌘7  │
│    ◫  权限与审计            ⌘8  │  右上角小圆点：有待处理权限请求时琥珀 6 pt 圆点（非纯色语义）
│                                │
│  ┌──────────────────────────┐  │  ← 采样状态胶囊：高 28，radius full，bg.sunken
│  │ ● 采样中 · 每 2 秒    ⏸  │  │     绿点（运行）+ 文字；点击暂停/恢复
│  └──────────────────────────┘  │
│    ⚙  设置                  ⌘,  │
└────────────────────────────────┘
```

| 属性 | 规格 |
| :--- | :--- |
| 宽度 | 200 / 232 / 280 pt（min / ideal / max）；随字号 +12 pt |
| 品牌头 | 高 44 pt，左右 16 pt；Pulse Mark 20 pt；词标 `SysBox` 15 pt Semibold；版本 Chip `v1.0` 10 pt 等宽、`bg.sunken`、radius 4 |
| 分组标题 | 高 28 pt，上边距 16 pt（首组 8 pt），左右 16 pt；文字 `MONITOR / NETWORK / SYSTEM` 大写 10 pt，`text.tertiary`；左侧 6 × 1 pt 刻度线 |
| 行 | 高 32 pt；左右 8 pt 外边距 + 行内 10 pt；radius 8 pt；图标 16 × 16 pt 槽位（SF Symbols `font(.system(size: 14, weight: .medium))`）；图标与文字间距 10 pt；文字 13 pt |
| 选中态 | 底 `accent.selection`；Signal Rail 3 × 18 pt 胶囊（`accent.text`）；图标 `accent.text`（`symbolVariant(.fill)`）；文字 `bodyStrong` + `text.primary`；无阴影 |
| 悬停态 | 底 `bg.hover`；文字 `text.primary`；图标 `text.secondary`；快捷键提示淡入 120 ms |
| 按下态 | 底 `bg.pressed`；不缩放（保持稳定） |
| 键盘焦点 | `focus.ring` 2.5 pt，圆角 11 pt；与选中底可同时存在 |
| 计数徽章 | 右侧，`monoS` 11 pt；普通计数 `text.tertiary` 无底；警告计数（失效项 / 待授权）用 `status.warning.text` + `status.warning.bg` 胶囊，高 18 pt，水平 6 pt |
| 底部区 | 距底 12 pt；采样状态胶囊高 28 pt，宽撑满（左右 12 pt）；设置行同普通行，位于胶囊下方 6 pt |
| 折叠 | 由工具栏 `sidebar.left` 按钮或 `⌘⌃S` 控制；折叠后内容区扩展，工具栏标题仍在 |

> **实现提示**：侧栏用 `ScrollView { VStack(spacing: 2) { ForEach } }` 自绘行（而非 `List`），确保 `matchedGeometryEffect` 稳定；整个侧栏 `.background(.thinMaterial)`，降低透明度时换成 `bg.sidebarFallback` 实色。

### 5.3 工具栏规格

```
┌────────────────────────────────────────────────────────────────────────────────────────────┐
│ [sidebar.left]  总览 · 实时                                   [⌘K 搜索进程、端口、动作…]  [↻]  [● 实时 · 2s]  [◫ 助手已连接] │
└────────────────────────────────────────────────────────────────────────────────────────────┘
   ↑ 页面标题 17 pt Semibold + 上下文标签（12 pt secondary，可省）           ↑ 右侧动作组间距 8 pt
```

| 位置 | 内容 | 规格 |
| :--- | :--- | :--- |
| 左（`.navigation`） | 侧栏切换按钮（系统提供） | 系统默认 |
| 标题（`.principal` 或 `.automatic`） | 页面标题 17 pt Semibold `text.primary`；紧随其后可选上下文 Chip（如「实时」「已暂停」「只读」）11 pt | 标题不随滚动隐藏（`toolbarBackground(.visible)`） |
| 右（`.primaryAction` 等） | ① 搜索 / ⌘K 触发框：高 28 pt，宽 220（聚焦 320），radius 8，`bg.sunken`，左放大镜 12 pt，占位文字 `搜索进程、端口、动作…  ⌘K`；② 刷新图标按钮 28 × 28；③ 采样状态胶囊：`● 实时 · 2s` / `○ 已暂停` / `◐ 降频 · 5s`；④ 权限 / 助手状态 Chip：`助手已连接`（success）/ `助手未安装`（warning）/ `需授权`（warning），点击跳转权限与审计 | 图标按钮 hover 显示 `bg.hover` 圆角 6 pt；`.help()` 必须提供 |
| 高度 | 52 pt（系统统一工具栏）；`windowToolbarStyle(.unified)` | — |
| 行为 | 页面滚动时工具栏保持可见并带 `.bar` 材质；不使用大面积透明工具栏叠在数据上 | — |

**快捷键**：`⌘F` 聚焦页内搜索（进程 / 启动项 / 日志）；`⌘K` 命令面板；`⌘R` 刷新当前页数据；`⌘,` 设置；`⌘W` 关窗；`⌘Q` 退出；`⌘1…⌘8` 切换模块；`Esc` 关闭浮层 / 取消编辑；`Space` 在列表选中项上快速查看（Quick Look 风格，可选）。

### 5.4 内容区与栅格

- 内容区背景 `bg.canvas`；页面内容 `ScrollView` 内边距 24 / 20 / 24；表格页使用「固定工具条（筛选/分段）+ 可滚动表格 + 底部状态条」三段结构，不整体滚动表头。
- 区块标题：`Section` 15 pt + 可选右侧动作（文字按钮 12 pt `accent.text`）；区块之间 24 pt；卡片之间 16 pt。
- 卡片不嵌套超过两层（卡片内不再放带阴影的卡片；用 `bg.sunken` 内嵌块或 1 pt 分割线分组）。
- 可滚动区域：竖向滚动条使用系统覆盖式；表格横向滚动时首列（名称）固定（`Table` 原生不支持固定列时用自绘 `NSTableView` 包装或接受横向滚动并保持关键列靠左）。

### 5.5 菜单栏面板（`MenuBarExtra` / `NSStatusItem`）

- 面板宽 **320 pt**，圆角 16 pt，`Material.regular` + `bg.elevated` 92%，E3 阴影，内边距 12 pt。
- 结构：顶部状态行（Pulse Mark 16 + `SysBox` 13 pt Semibold + 当前时间 `mono` 11）→ 四格迷你读数（CPU / 内存 / 网速 ↓↑ / 温度或电池，各 2×2 网格，Readout M 19 pt）→ 分隔线 → 快捷动作列表（切换代理方案子菜单、防休眠 15/30/60 分钟、刷新 DNS、打开主窗口）→ 底部「打开 SysBox ⌘O」「退出」。
- 菜单栏图标：模板图标；可选显示 `CPU 42%` 等单指标（`mono` 11 pt），由设置决定。面板内不使用 hover 抬升，只做行 hover 底色。

### 5.6 命令面板（`⌘K` 快速跳转，GL-03）

- 浮层居中偏上（距顶部 18%），宽 **560 pt**，最大高 420 pt；`Material.regular` + `bg.elevated` 92%，radius 16，E3 阴影，遮罩 `bg.scrim` 32% / 56%。
- 结构：顶部搜索输入行（高 48，放大镜 16 + 输入 15 pt + `esc` 键帽）→ 分组结果列表（模块 / 进程 / 端口 / 快捷动作 / 代理方案）→ 底部提示条（`↑↓ 选择  ↵ 执行  esc 关闭`，`caption`）。
- 行高 36 pt，选中行 `accent.selection` 底 + Signal Rail 2 × 16 pt；匹配关键字用 `accent.text` 高亮（非整行变色）；每行左侧类型图标（模块用模块符号，进程用 `app` 或通用进程符号，端口用 `number`，动作用动作符号），右侧显示类型标签 `caption`。
- 空结果：内联空状态（无插画，仅一行说明 + 建议关键词），高度 160 pt。
- 键盘：`↑↓` 循环选择，`↵` 执行并关闭，`Esc` 关闭，`⌘↵` 在进程结果上执行「终止…」需二次确认（不直接执行破坏性动作）。

---

## 6. 组件库 Components

> 每个组件给出：**解剖 / 尺寸 / 状态 / 令牌 / 可访问性 / SwiftUI 要点**。动效细节见 motion-spec.md 对应小节。所有可交互组件必须支持键盘焦点与 `.help()`（需要解释时）。

### 6.1 按钮 Button

| 变体 | 外观 | 高度 | 水平内边距 | 使用 |
| :--- | :--- | :--- | :--- | :--- |
| **Primary** | `accent.fill` 底 + `text.onAccent` 字 + 可选 14 pt 图标；hover `accent.hover`；pressed `accent.pressed`；radius 8 | 32（大 36 / 小 28） | 14（大 16 / 小 10） | 每屏至多 1 个主操作：`应用到 1 个服务`、`执行`、`开启`、`移入废纸篓…`（清理确认） |
| **Secondary** | `bg.surface` 底 + 1 pt `border.control` 描边 + `text.primary` 字；hover `bg.hover`；pressed `bg.pressed`；radius 8 | 32 / 36 / 28 | 14 | 次级动作：`取消`、`导出 plist`、`查看日志`、`仍然启用` |
| **Ghost / Toolbar** | 透明底 + `text.secondary` 图标/文字；hover `bg.hover` + `text.primary`；pressed `bg.pressed`；radius 6–8 | 28（图标 28×28） | 8 | 工具栏刷新、更多 `⋯`、行内动作、区块「查看全部 →」 |
| **Destructive** | `status.danger.fill` 底 + `text.inverse` 字（6.54:1）；hover 提亮 8%；pressed 压暗 8%；**必须**配合确认弹窗 | 32 / 36 | 14 | 强退（SIGKILL）、移入废纸篓确认、清除审计日志 |
| **Destructive Ghost** | 透明底 + `status.danger.text` 文字/图标；hover `status.danger.bg` | 28 / 32 | 10 | 表格行内「强制退出」入口（仍需确认） |
| **Link** | 无底无边 + `accent.text` 文字；hover 下划线；pressed 降不透明度到 80% | 文本行高 | 0 | 「在系统设置中打开 ↗」「查看差异」 |

- **禁用态**：整体 `opacity 0.45`（Primary 改为 `bg.sunken` + `text.disabled`），不响应 hover/press，保留 `.help()` 解释禁用原因（如「受 SIP 保护，无法修改」）。禁用按钮的图标 / 文字仍须可读（不强制 4.5:1）。
- **加载态**：按钮宽度不变；左侧图标替换为 14 pt `ProgressView().controlSize(.small)`；文字改为进行时（`正在应用…`）；禁用重复点击。
- **图标 + 文字**：图标 14 pt，间距 6 pt；仅图标按钮必须有 `.help()` 与 `accessibilityLabel`。
- **焦点环**：`sbFocusRing`，圆角 = 按钮圆角 + 3 pt。
- **按下反馈**：`scaleEffect(0.97)`，release 回弹（motion-spec §4.4）；减少动态效果时仅底色变化。

```swift
struct SBPrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        SBPrimaryButtonBody(configuration: configuration)
    }
}
private struct SBPrimaryButtonBody: View {
    let configuration: ButtonStyleConfiguration
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false
    var body: some View {
        configuration.label
            .font(SBFont.button)
            .foregroundStyle(SBColor.text.onAccent)
            .padding(.horizontal, 14)
            .frame(minHeight: 32)
            .background(fill, in: RoundedRectangle(cornerRadius: SBRadius.md, style: .continuous))
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .animation(SBMotion.press, value: configuration.isPressed)
            .onHover { hovering = $0 }
            .animation(SBMotion.hoverOut, value: hovering)
    }
    private var fill: Color {
        configuration.isPressed ? SBColor.accent.pressed : (hovering ? SBColor.accent.hover : SBColor.accent.fill)
    }
}
```

### 6.2 分段控件与筛选 Chip

**分段控件（Segmented Tabs）**

- 用于页面内同级视图切换：系统工具（快捷工具 / 磁盘 / 电池 / 传感器）、网络（接口 / 流量 / DNS / 路由 / 连接 / 诊断）、启动项来源、进程「单核 / 整机」口径。
- 规格：高 **30 pt**；容器 `bg.sunken`，radius 8，内边距 2 pt；选中项 `bg.elevated` + 1 pt `border.hairline` + E1 轻阴影 + `text.primary` Semibold 13 pt；未选中 `text.secondary` Medium；每段水平内边距 12 pt，图标可选 12 pt + 4 pt 间距。
- 选中滑块可用 `matchedGeometryEffect(id: "segment", in: ns)` 滑动（motion-spec §4.10）；减少动态效果时直接切换。
- 键盘：左右方向键切换（`Picker(.segmented)` 原生支持）；VoiceOver 读作「标签页 / 已选中」。

**筛选 Chip（Filter Chips）**

- 高 26 pt，radius full，水平内边距 10 pt；未选中：透明底 + 1 pt `border.control` + `text.secondary`；hover：`bg.hover`；选中：`accent.selection` 底 + `accent.text` 字 + 1 pt `accent.border` 描边；计数用 `monoS` 11 pt 跟在文字后，间距 4 pt。
- 用于：进程筛选（全部 / 仅我的 / 高 CPU / Rosetta）、启动项（仅第三方 / 仅失效项 / 仅运行中）、审计日志过滤。
- 选中 Chip 左侧可显示 10 pt `checkmark`；选中变化时 120 ms 底色过渡（无弹跳）。

### 6.3 卡片 Card

**通用容器**：`bg.surface`，radius 12，1 pt `border.hairline`，E1 阴影，内边距 16（英雄卡 20）；标题区：Overline 通道编号（如 `01 · CPU`）10 pt 等宽大写 `text.tertiary` + 右侧可选动作；主内容与标题间距 8–12 pt。

| 变体 | 结构 | 规格 |
| :--- | :--- | :--- |
| **MetricCard（英雄读数卡）** | Overline 编号 → Readout XL 34 pt 主值 + 单位 → 右侧/下方 delta（▲ +3.1，`status.warning.text` 或 `trace.primary`，仅带箭头形状）→ 底部 28 pt 高 sparkline（青，末端琥珀圆点）→ 底部一行 caption 口径说明（`8 核 · 负载 3.2/4.1`） | 高 148 pt（含 20 pt 内边距）；最小宽 200 pt；4 列自适应；**静态卡片**：默认无 hover 抬升，仅 hover 时描边升为 `border.strong` + sparkline 末端点放大 1.2×（150 ms） |
| **ContentCard** | 标题 15 pt + 可选副标题 12 pt → 内容（列表 / 图表 / 表单） | 内边距 16–20；内容区与标题间距 12 pt；可嵌套 `bg.sunken` 内嵌块（radius 8，内边距 12） |
| **ActionCard（快捷动作）** | 左上 32 × 32 pt 图标底座（radius 8，`bg.sunken`，图标 16 pt `accent.text`）→ 标题 13 pt Semibold → 说明 12 pt secondary 最多 2 行 → 元信息行（锁盾 `需管理员` 或 `无需权限`；上次执行结果）→ 底部按钮（Primary 或 Secondary，右对齐或通栏） | 高 152 pt（含 16 pt 内边距）；网格 `adaptive(minimum: 240)`；**可交互卡片**：hover 抬升（motion-spec §4.3） |
| **InteractiveCard** | 任意可点击卡片（方案卡、接口卡、AP 行卡） | hover：`scale 1.012` + `offset y −2` + E2 阴影 + `accent.border` 描边 + 极轻 `accent.glow`；pressed：`scale 0.995`；选中：`accent.selection` 底 + `accent.border` 描边 + 左侧 3 pt Signal Rail（可选） |

**内嵌分组块（Well）**：`bg.sunken`，radius 8，内边距 12；用于 plist 预览、代码片段、指标小网格；不加阴影与描边（在深色下靠明度差区分，可加 1 pt `border.hairline`）。

### 6.4 列表与表格（Table / Row）

**表格（进程表、启动项列表、审计日志）**

| 属性 | 规格 |
| :--- | :--- |
| 表头 | 高 28 pt；`caption` 11 pt Medium（英文大写可选）`text.secondary`；下沿 1 pt `border.strong`；可排序列右侧 10 pt 排序指示（`chevron.up/down`，未排序时 hover 显示 `arrow.up.arrow.down` 淡色） |
| 行 | 高 32 pt（紧凑 28）；背景透明；hover `bg.hover`；选中 `accent.selection` + 左侧 2 pt `accent.text` 竖条（或 Signal Rail 变体）；行间 1 pt `border.hairline`（缩进 16 pt）；最后一行无分割线 |
| 数值列 | `monoS` 11 pt，右对齐，`.monospacedDigit()`；列宽固定并右对齐表头；PID / 端口用等宽 |
| 文本列 | 名称 `body` 13 pt `text.primary`；副信息 `caption` 11 pt `text.tertiary`；路径 `.truncationMode(.middle)` + `monoS` |
| 图标列 | 应用图标 16 pt 或进程类型符号 14 pt `text.secondary` |
| 行内动作 | 默认隐藏，hover 或选中时淡入（120 ms）；危险动作使用 Destructive Ghost，且需 `.help()` |
| 排序 | 点击表头切换升 / 降序；指示箭头 180 ms 旋转（motion-spec §4.9）；数值列首次点击降序 |
| 分组行（应用组） | 高 32 pt；`bg.sunken` 底；展开箭头 10 pt `chevron.right/down` 旋转 180 ms；组名 + 子进程数 Chip；右侧汇总 CPU / 内存 / 网速（等宽） |
| 虚拟化 | > 200 行使用 `NSTableView` 包装（PRD 6.1）；SwiftUI `Table` 用于 ≤ 200 行的轻量表 |
| 底部状态条 | 高 28 pt；`caption` 11 pt `text.tertiary`：`412 个进程 · 已显示 412 · 采样 2.0 s · 上次更新 14:32:08`；右侧可放采样暂停开关 |
| 无障碍 | 表格需暴露列头；行 `accessibilityElement(children: .combine)`，label 为「Xcode，PID 4210，CPU 142.3%，内存 2.1 GB」；排序状态通过 `accessibilitySortPriority` / `accessibilityValue` 播报 |

**设置 / 详情行（Row）**

- 高 44 pt（紧凑 36）；左侧标题 13 pt `text.primary` + 可选副标题 11 pt `text.tertiary`；右侧控件（开关、下拉、值文字 `mono`、chevron）；行间分割线缩进 16 pt；整行可点击时 hover `bg.hover`。
- 分组容器：`bg.surface` + radius 12 + 1 pt `border.hairline`，行之间用内嵌分割线；分组标题在容器外上方（`Section` 13 pt Semibold 或 Overline）。

**内联 Banner（InlineBanner）**

- 高 ≤ 64 pt，通栏（内容区宽度），radius 12，内边距 12 / 14；左侧状态图标 16 pt（`exclamationmark.triangle.fill` 警告 / `info.circle.fill` 信息 / `xmark.octagon.fill` 危险 / `checkmark.circle.fill` 成功）；标题 13 pt Semibold + 说明 12 pt（同一行或两行）；右侧动作组（Secondary 小按钮 + 可选关闭 `xmark`）。
- 颜色：`status.<kind>.bg` 底 + `status.<kind>.border` 1 pt 描边 + `status.<kind>.text` 图标与标题；说明文字用 `text.secondary`（在浅色警告底上验证 ≥ 4.5:1；若不足改用 `status.<kind>.text`）。
- 用于：代理外部变更横幅、权限缺失行内引导（不阻断启动）、BTM 限制说明、DNS 被 VPN 接管提示。出现时从顶部展开（motion-spec §4.12），不遮挡工具栏。

### 6.5 开关 Toggle

- **使用原生 `Toggle` + `.toggleStyle(.switch)` + `.tint(SBColor.accent.fill)`**，不自绘轨道与滑块（保留系统键盘、VoiceOver、触控板与「减少动态效果」行为）。
- 规格（系统 macOS 开关）：轨道约 38 × 22 pt，开态琥珀 `#F2711C`，关态 `bg.sunken` / 系统灰；滑块白色带轻微投影。标签位于左侧（13 pt `text.primary`），必要时下方 11 pt 说明。
- **品牌增强层**：值变化时在开关外圈做一次「脉冲环」——`accent.fill` 35% 描边 3 pt，scale 1.0 → 1.14，opacity 0.55 → 0，320 ms ease-out，仅一次不循环；同时在关联内容上使用 `withAnimation(SBMotion.snappy)`（如启用代理后状态徽章变化）。减少动态效果时去掉脉冲环，仅保留状态切换与 Toast。
- 禁用态：`opacity 0.45`，保留 `.help()` 原因（如「系统锁定，不可修改」）。
- 危险开关（如关闭 Wi-Fi、关闭系统代理）不额外染红，但在触发前弹确认；破坏性操作不用开关表达（用 Destructive 按钮 + 确认）。
- 无障碍：`.accessibilityLabel("启用本地抓包方案")`，`.accessibilityValue(isOn ? "开" : "关")`；VoiceOver 通过 `Toggle` 原生语义播报。

### 6.6 滑杆 Slider 与步进器 Stepper

- **原生 `Slider(value:in:step:)` + `.tint(SBColor.accent.fill)`**；轨道高 4 pt，已填充部分琥珀，未填充 `bg.sunken`；滑块 16 pt 圆点，白色填充 + 1 pt `border.control` 边 + E1 阴影。hover / 拖拽时滑块 scale 1.08（motion-spec §4.4 的 `press` 曲线）。
- 刻度：可选，每 25% 一条 4 × 1 pt `text.tertiary` 刻度线，位于轨道下方 4 pt。
- 值显示：右侧 `mono` 12 pt 读数，固定宽度（避免拖动时布局抖动）；拖动中实时更新，松手时触发提交与 Toast。
- 使用场景：采样间隔（0.5–5 s，步进 0.5）、CPU 告警阈值（50–100%，步进 5）、日志保留天数（7–30 天，步进 1）。
- 步进器：`Stepper` 与滑杆二选一，用于精确整数值；按钮 24 × 24 pt。
- 无障碍：`accessibilityLabel` + `accessibilityValue`（带单位）；`accessibilityAdjustableAction` 原生支持。

### 6.7 输入框与搜索框

| 类型 | 规格 |
| :--- | :--- |
| 文本输入框 | 高 30 pt（大 32）；`bg.sunken` 底；radius 8；1 pt `border.control` 描边；内边距左右 10 pt；文字 13 pt `text.primary`；占位 13 pt `text.tertiary`；聚焦时描边 1.5 pt `accent.fill` + 外圈 2.5 pt `focus.ring`（或仅焦点环，二选一，推荐焦点环 + 描边升 `accent.fill`） |
| 错误态 | 描边 1.5 pt `status.danger.fill`；下方 11 pt `status.danger.text` 说明；图标 `exclamationmark.circle.fill` 12 pt；输入框不抖动（避免干扰输入） |
| 校验时机 | 失焦或提交时校验；端口范围 1–65535、Host 非空、PAC URL 合法；错误说明指出具体字段与原因 |
| 等宽输入 | 端口、IP、DNS、Host、路径使用 `.font(SBFont.monoM)`；端口框宽 72 pt；IP 分段可用单框等宽 |
| 搜索框 | 工具栏内：高 28，`bg.sunken`，radius 8，左 `magnifyingglass` 12 pt `text.tertiary`，占位 `搜索… ⌘K`，右清除按钮 `xmark.circle.fill`（有内容时出现）；聚焦时宽度 220 → 320（motion-spec §4.12），描边 `accent.fill` |
| 页内搜索 | 与筛选条同一行，宽 200–260；输入防抖 120 ms 后应用筛选（motion-spec §4.9） |
| 密码框 | `SecureField`；旁置 `eye` 切换按钮（28 × 28）仅在非敏感环境允许；代理密码只写 Keychain，界面永不回显明文；导出时剔除密码并提示 |
| 文本域 | 忽略列表 / 备注：多行 `TextEditor`，最小高 72，`mono` 12 pt，行距 4；每行一个条目；超出滚动 |
| 无障碍 | 每个输入框必须有可见标签或 `accessibilityLabel`；错误通过 `accessibilityValue` 与 `.accessibilityHint` 关联；必填不靠颜色单独标示 |

### 6.8 状态徽章 StatusBadge（状态三件套）

> **三件套 = 形状/图标 + 颜色 + 文字标签**，缺一不可（PRD 6.5 / AC-12）。

| 状态 | 图标 / 形状 | 文字 | 颜色 | 使用场景 |
| :--- | :--- | :--- | :--- | :--- |
| 运行中 | 实心圆 `●`（8 pt） | `运行中 · PID 812` | `status.success.text` + `success.bg` | 启动项、助手状态 |
| 已加载未运行 | 半环 `◐` | `已加载 · 未运行` | `text.secondary` + `bg.sunken` | 启动项 |
| 已禁用 | 斜杠圆 `⊘`（`slash.circle`） | `已禁用` | `text.secondary` + `bg.sunken` | 启动项 |
| 失效 / 孤儿 | 三角警告 `⚠` | `失效 · 目标不存在` | `status.warning.text` + `warning.bg` + `warning.border` | 启动项（ST-02） |
| 系统锁定 | 锁 `lock.fill` | `系统锁定 · 只读` | `text.secondary` + `bg.sunken` | SIP 保护项 |
| 需管理员 | 锁盾 `lock.shield` | `需管理员` | `status.warning.text` 无底或 `warning.bg` | 动作、设置 |
| 成功 / 已连接 | 对勾 `checkmark.circle.fill` | `已连接` / `成功` | `status.success.*` | 代理、Wi-Fi、Toast |
| 警告 / 注意 | 三角 `exclamationmark.triangle.fill` | `外部变更` / `端口不可达` | `status.warning.*` | 横幅、预检 |
| 危险 / 失败 | 八角 `xmark.octagon.fill` | `失败` / `被拦截` | `status.danger.*` | Toast、确认、护栏 |
| 进行中 | 旋转指示器（原生 `ProgressView`） | `扫描中…` / `应用中…` | `status.info.text` | 扫描、写入 |
| 只读 / 信息 | `info.circle.fill` | `由 VPN 接管` / `只读` | `status.info.*` 或 `text.secondary` + `bg.sunken` | DNS、传感器限制 |

- 尺寸：高 22 pt（小 20 / 大 24）；水平内边距 8 pt；图标 10–11 pt；文字 `badge` 11 pt Semibold；圆角 `full`（胶囊）或 `xs` 4 pt（方形标签用于表内，减少圆润感）；同一页面内徽章形状统一。
- 计数徽章：`monoS` 11 pt，无图标，高 18 pt，水平 6 pt。
- 无障碍：徽章作为单一元素播报「状态：失效，目标不存在」；不要只读颜色名。

### 6.9 Toast

```
┌────────────────────────────────────────────────────────────┐
│ ✓  已切换到「直连」                               [撤销]  ✕ │  ← 高 56–72 pt，宽 320–420 pt
│    已应用到 Wi-Fi (en0) · 耗时 0.4 s                        │
└────────────────────────────────────────────────────────────┘
```

| 属性 | 规格 |
| :--- | :--- |
| 位置 | 内容区右下角，距右 / 下 16 pt；垂直堆叠，最多 3 条，新 Toast 出现在最下方（最靠近拇指/指针），旧的上移 8 pt 间距 |
| 容器 | 宽 320–420 pt（内容自适应，最大 420）；radius 12；`Material.regular` + `bg.elevated` 92%；1 pt `border.hairline`；E3 阴影；内边距 12 / 14 |
| 结构 | 左侧状态图标 16 pt（成功 / 警告 / 危险 / 信息）→ 标题 13 pt Semibold `text.primary` → 说明 12 pt `text.secondary`（最多 2 行）→ 右侧可选动作文字按钮（`accent.text` 13 pt Medium，如「撤销」「查看差异」「仍然启用」）→ 关闭 `xmark` 图标 12 pt（`text.tertiary`，hover 升 primary） |
| 类型与时长 | 成功：自动消失 **4 s**；带动作（撤销）：**6 s**，hover 时暂停计时；信息：4 s；警告：6 s；错误 / 失败：**不自动消失**，必须手动关闭（或提供「重试」） |
| 进度条（可选） | 底部 2 pt 线性进度条 `accent.fill` 40% → 0，仅带动作的限时 Toast 显示；hover 暂停时进度冻结 |
| 行为 | 同屏最多 3 条，超出时最旧的立即退出；相同 key 的 Toast 合并更新（不堆叠重复）；不抢键盘焦点；点击 Toast 本体不触发任何动作（只有明确按钮可点） |
| 无障碍 | `accessibilityElement(children: .combine)`；出现时发送 `AccessibilityNotification.Announcement`（礼貌优先级）；错误用 `.assertive`；自动消失前留足 4 s 且 VoiceOver 聚焦时暂停消失 |
| 禁止 | 不用 Toast 承载需要用户决策的确认（用弹窗）；不在 Toast 里放超过 1 个动作；不用 Toast 显示持续状态（用内联横幅 / 徽章） |

### 6.10 弹窗、Sheet 与提权预确认

**通用确认 Sheet（破坏性 / 不可逆操作）**

```
┌──────────────────────────────────────────────────────────┐
│  ⚠  将 com.old.residue 移入废纸篓？                  ✕   │  ← 标题 17 pt Semibold；图标 status.danger
│                                                          │
│  这个启动项指向的可执行文件已不存在。删除后 plist 会进入   │  ← 正文 13 pt；最大宽 480
│  废纸篓，可从废纸篓恢复。                                  │
│                                                          │
│  ┌ 影响清单 ─────────────────────────────────────────┐  │  ← bg.sunken 内嵌块 radius 8
│  │ plist      ~/Library/LaunchAgents/com.old.residue.plist │  ← mono 12，中间截断
│  │ 目标可执行  /usr/local/bin/old-helper（不存在）       │
│  │ 可逆性      可恢复（移入废纸篓）                       │
│  └───────────────────────────────────────────────────┘  │
│                                                          │
│  ☐ 我已了解，并确认移入废纸篓                               │  ← 破坏性操作需勾选（可选策略）
│                         [取消]  [移入废纸篓…]              │  ← 右对齐；Secondary + Destructive
└──────────────────────────────────────────────────────────┘
```

| 属性 | 规格 |
| :--- | :--- |
| 尺寸 | 宽 440（简单确认）/ 520（含影响清单）；高度自适应，最大 560 后可滚动；内边距 24；radius 16；`bg.elevated` 实色；E4 阴影；遮罩 `bg.scrim` |
| 结构 | 图标 20 pt + 标题 17 pt Semibold（同排或上下）→ 正文 13 pt `text.secondary` → 影响清单（`bg.sunken`，行：标签 11 pt `text.tertiary` 宽 84 pt + 值 `mono` 12 pt 可复制）→ 可选勾选确认 → 按钮行右对齐：取消（Secondary）在左、确认（Primary 或 Destructive）在右 |
| 行为 | 打开时默认焦点在「取消」（破坏性操作）或主输入框；`Esc` 取消；`Return` 仅在非破坏性且已满足条件时触发确认；点击遮罩不关闭破坏性确认（防误触）；关闭后焦点回到触发控件 |
| 提权预确认（PRD 6.3） | 在同一 Sheet 结构上增加：顶部锁盾图标 + `需要管理员权限` 徽章；影响清单列出「待执行动作 / 受影响对象路径或服务名 / 是否可逆 / 回滚方式」；底部说明 `将调用 macOS 管理员认证（Touch ID 或密码）。SysBox 不会保存你的密码。`；确认按钮文案为动作动词（`授权并刷新 DNS`）；随后弹出系统认证窗口（`AuthorizationServices`） |
| 简单确认 | 仅一句话 + 两个按钮时用原生 `.alert`（系统样式已足够），不另造视觉 |
| 危险区样式 | 在检查器底部用 1 pt `status.danger.border` 顶部分割线 + Overline `危险操作`（`status.danger.text`），与常规动作拉开 24 pt 距离 |
| 无障碍 | Sheet 打开时 `accessibilityAddTraits(.isModal)`；标题作为 `accessibilityLabel`；影响清单逐行可读；确认按钮的 label 含对象名（「移入废纸篓 com.old.residue」） |

**进程强退二次确认**：在通用确认 Sheet 上增加输入/等待（`按住 ⌘ 确认` 或勾选），并明确标注 `SIGKILL 无法被进程捕获，未保存的数据将丢失`。系统关键进程（WindowServer / loginwindow 等）不弹确认——按钮直接禁用并附 `.help("系统关键进程，已禁止终止")`。

### 6.11 空状态 Empty State

```
        ┌ ─ ─ ─ ─ ─ ─ ─ ─ ┐
        │   ╭─╮            │      ← 线稿插画 72–96 pt：图纸点阵底 + 1.5 pt 描边图形 + 一枚琥珀端点
        │   │ ◠ 脉冲折线    │         （颜色：text.tertiary；端点 accent.fill）
        │   ╰─╯            │
        └ ─ ─ ─ ─ ─ ─ ─ ─ ┘
        未检测到活跃 Wi-Fi 接口            ← 标题 15 pt Semibold text.primary
        这台 Mac 没有可用的无线网卡，        ← 说明 12 pt text.secondary，最大宽 320，居中，最多 2 行
        或无线已关闭。
        [打开网络设置]                      ← 主操作 Primary（可选）；次要链接 Link（可选）
```

| 变体 | 插画 | 标题 / 说明 / 动作 |
| :--- | :--- | :--- |
| 无数据 | 虚线圆角框 + 脉冲线 | `还没有可显示的进程` / `采样将在 2 秒后刷新。` / `[立即刷新]` |
| 无搜索结果 | 放大镜 + 脉冲线 | `没有匹配「xyz」的结果` / `试试进程名、PID 或端口号。` / `[清除筛选]` |
| 权限缺失 | 锁盾 + 脉冲线，锁体为 `status.warning.text` | `读取 SSID 需要定位权限` / `macOS 要求授权后才能读取 Wi-Fi 名称。数据只在本机使用。` / `[去授权]` + Link `了解权限说明` |
| 硬件不可用 | 设备轮廓 + 斜线 | `这台 Mac 没有内置电池` / `当前为交流供电模式，电池信息不可用。`（无动作）或 `未检测到风扇（无风扇机型）` |
| 加载中 | 不用空状态；用骨架屏（§6.12） | — |
| 读取失败 | 断开的脉冲线 + `!` | `无法读取代理配置` / `系统调用返回：Permission denied。` / `[重试]` + `[查看日志]` |

- 布局：内容区垂直居中（或距顶 96 pt 起），水平居中；插画与标题间距 20 pt；标题与说明 6 pt；说明与动作 16 pt。
- 插画一律**线稿**（1.5 pt 描边、无填充色块、3% 点阵底），可用 SwiftUI `Shape` / `Canvas` 绘制或 PDF 矢量资源（模板渲染）；不引入位图插画，控制包体。
- 空状态背景不额外加卡片（直接位于 `bg.canvas` 或所在卡片内）。

### 6.12 加载态：骨架屏 / 进度

- **骨架屏**：仅用于首次加载且预计 > 150 ms 的区域；块高与真实内容一致（读数卡 148 pt：标题 10 pt 条 + 数值 34 pt 条 + sparkline 28 pt 条）；填充 `bg.sunken`；微光扫过 1.4 s linear 循环（motion-spec §4.13）；减少动态效果时静态。加载超过 400 ms 才显示骨架屏，避免闪烁。
- **局部刷新**：不整页骨架；已有数据保持显示，工具栏采样胶囊变为 `◐ 更新中…`；新数据到达后数值滚动更新（motion-spec §4.6）。
- **确定性进度**：线性进度条高 4 pt，radius full，`bg.sunken` 轨道 + `status.info.fill` / `accent.fill` 填充；右侧或上方显示 `42% · 已扫描 128,400 个文件`（`mono` 12 pt）。
- **不确定进度**：原生 `ProgressView().controlSize(.small)` 或 16 pt 旋转弧（1.0 s linear，减少动态效果时改为静态文字「进行中…」）。
- **按钮内加载**：见 §6.1。

### 6.13 图表组件

| 组件 | 规格 | 使用页面 |
| :--- | :--- | :--- |
| **Sparkline** | 高 28–40 pt；线宽 1.5–2 pt，`lineCap .round`，`lineJoin .round`；主色 `trace.primary`；下方面积渐变 `trace.primary` 22% → 0%；末端 4 pt 圆点 `accent.fill` + 1.5 pt `bg.surface` 描边；无坐标轴；背景可叠 3% 点阵；数据点 < 2 时显示水平基线 `border.hairline` | 总览指标卡、进程检查器、电池趋势 |
| **实时折线图（LineChart）** | 高 160–200 pt；Y 轴 4 条水平虚线网格（`trace.grid`，dash `[2,4]`）；Y 轴刻度文字 `overline` 10 pt `text.tertiary` 右对齐；X 轴仅标首尾与中间整分（`14:30`、`14:31`、`14:32`）；线宽 2 pt；面积渐变 22% → 0%；`interpolationMethod(.catmullRom)` 仅用于采样 ≥ 1 s 的平滑曲线，高频 0.5 s 数据用 `.linear` 避免过冲失真 | 网络流量、Wi-Fi 趋势、电池功耗 |
| **双序列图** | Rx `trace.primary` 实线 + 面积；Tx `trace.secondary` 虚线 `[5,3]` + 无面积或 12% 面积；图例在图表上方左侧：12 pt 色块 + 名称 + 当前值 `mono` 12 pt | 网络流量 |
| **悬浮读数** | 鼠标进入绘图区显示 1 pt `text.tertiary` 垂直十字准线 + 各序列圆点（6 pt，`bg.surface` 2 pt 描边）+ 浮层卡片（`bg.elevated`，radius 8，E3，内边距 8/10；时间 `overline` + 每序列 `名称  值` 行，值等宽）；离开后 100 ms 淡出 | 所有折线图 |
| **信道拥塞图（ChannelChart）** | 自定义 SwiftUI `Canvas` 或 `Chart` 矩形标记：X = 信道中心频率（按 2.4 / 5 / 6 GHz 分段切换，段切换用分段控件）；Y = RSSI（−90 至 −30 dBm）；每个 AP 画一条从 −90 到 RSSI 的柱，柱宽按频宽（20/40/80/160 MHz）换算为带宽包络；本机 AP：实心 `accent.fill` + 顶部向下三角标记 + 文字「本机」；邻居：`trace.primary` 空心描边或斜线纹（不同 BSSID 交替两种纹样）；hover 显示 AP 详情浮层（SSID、BSSID、信道、频宽、RSSI、安全） | Wi-Fi |
| **环形仪表（Gauge）** | 直径 96–120 pt；轨道 8 pt `bg.sunken`；进度弧 8 pt 圆头，颜色按语义（健康度 `trace.primary`；电量 < 20% `status.warning.fill`，< 10% `status.danger.fill` 并配文字「电量低」）；中心 Readout L 主值 + 单位；下方一行 caption 说明。弧从 −90° 起顺时针；无刻度时可用 270° 开口弧 | 电池健康、电量 |
| **堆叠条形（StorageBar）** | 高 12 pt，radius full，轨道 `bg.sunken`；分段：已用（`trace.primary`）、可清除（`trace.primary` 40% + 斜线纹）、可用（透明 / `bg.sunken`）；段间 2 pt 间隙；下方图例 3 项（12 pt 色块 + 名称 + `mono` 数值）；hover 某段时该段提亮并在上方显示浮层 | 系统工具 · 磁盘、总览磁盘卡 |
| **矩形树图（Treemap，P1）** | 可选：大文件扫描结果；色阶用 `trace.primary` 的单色明度阶梯（100% / 75% / 55% / 40% / 25%），文字白色/深色按对比度自动选择；最小块 < 24 × 24 pt 不显示文字，仅 hover 浮层 | 系统工具 · 磁盘 |
| **图例与轴** | 图例文字 12 pt `text.secondary`；轴标签 `overline` 10 pt；单位写在 Y 轴顶部（`MB/s`、`dBm`、`°C`、`W`）；禁止双 Y 轴（不同量纲分图） | 全部图表 |

- 所有图表必须提供 `accessibilityLabel`（标题）+ `accessibilityValue`（摘要，如「最近 60 秒下载平均 1.2 MB/s，峰值 3.4 MB/s」）；图表数据点可提供 `accessibilityChartDescriptor`（Swift Charts 原生）。
- 图表绘制动效（首次进入描线、实时滚动、悬停）见 motion-spec §4.7。

### 6.14 内联横幅 InlineBanner

见 §6.4 末尾。补充**代理外部变更横幅**专用规格：

- 通栏位于内容区顶部（工具栏下方 16 pt 处，或与页面第一行合并）；`status.warning.bg` 底 + `status.warning.border` 描边；图标 `exclamationmark.triangle.fill` + 标题 `检测到外部程序修改了代理设置` + 说明 `14:32:05 · Clash 将 Wi-Fi 的 HTTP 代理改为 127.0.0.1:7890（当前方案为「直连」）`；右侧 `[查看差异]`（Secondary 小）`[以我的方案覆盖]`（Primary 小）`[仅查看]`（Link）。
- 不可自动消失；用户处理后滑出收起；同一来源 30 s 内重复变更合并更新文案，不叠加多条横幅。

### 6.15 检查器 Inspector

- 使用 `.inspector(isPresented:)`，宽 340–380 pt（理想 360），`bg.surface` 实色，左侧 1 pt `border.hairline`，内边距 20；顶部：对象图标 28 pt + 名称 15 pt Semibold（尾部截断 2 行）+ 状态徽章 + 关闭 `xmark`（28 × 28 图标按钮）。
- 分区：`Overline` 编号标题（如 `01 · 身份`）+ 内容；分区之间 20 pt + 1 pt 分割线；键值行：标签 11 pt `text.tertiary` 宽 84 pt，值 `mono` 12 pt `text.primary` 可复制（hover 显示复制图标）；可折叠区块用 `DisclosureGroup` 自绘（箭头 180 ms 旋转）。
- 底部动作区：固定吸底（`bg.surface` + 顶部 1 pt 分割线 + 内边距 12/16）；常规动作（Secondary / Ghost）在上，危险动作区在最下（与常规动作间距 24 pt，顶部 `status.danger.border` 分割线 + Overline `危险操作`）。
- 内容超出滚动；检查器内不使用 hover 抬升卡片；内嵌块用 `bg.sunken`。

### 6.16 组件速查表

| 组件 | 关键尺寸 | 圆角 | 主要令牌 | SwiftUI 实现建议 |
| :--- | :--- | :--- | :--- | :--- |
| Primary 按钮 | 高 32 / 36 / 28 | 8 | `accent.fill`、`text.onAccent` | 自定义 `ButtonStyle` |
| Secondary 按钮 | 高 32 / 36 / 28 | 8 | `bg.surface`、`border.control` | 自定义 `ButtonStyle` |
| 图标按钮 | 28 × 28 | 6–8 | `text.secondary` | `Button` + `.buttonStyle(.plain)` + hover 状态 |
| 分段控件 | 高 30 | 8 | `bg.sunken` / `bg.elevated` | 自定义 + `matchedGeometryEffect` 或原生 `Picker(.segmented)` 着色 |
| Chip | 高 26 | full | `accent.selection`、`accent.text` | 自定义 `Toggle` 风格按钮 |
| 卡片 | padding 16 / 20 | 12 | `bg.surface`、`border.hairline`、E1 | `SBCard` 容器 + `SBInteractiveCard` 修饰器 |
| 表格行 | 高 32 / 28 | 0（行内竖条） | `bg.hover`、`accent.selection` | `NSTableView` 包装（大表）/ `Table` |
| 开关 | 38 × 22（系统） | full | `accent.fill` | 原生 `Toggle(.switch).tint(...)` |
| 滑杆 | 轨道 4，滑块 16 | full | `accent.fill`、`bg.sunken` | 原生 `Slider.tint(...)` |
| 输入框 | 高 30 | 8 | `bg.sunken`、`border.control` | `TextField` + 自定义背景 |
| 徽章 | 高 22 | full / 4 | `status.*` | `Label` + `padding` + `background` |
| Toast | 宽 320–420 | 12 | `bg.elevated`、E3 | `@Observable ToastCenter` + overlay |
| 弹窗 | 宽 440 / 520 | 16 | `bg.elevated`、E4 | `.sheet` 或自定义模态遮罩 |
| 空状态 | 插画 72–96 | — | `text.tertiary`、`accent.fill` | `SBEmptyState` 组件 |
| Sparkline | 高 28–40 | — | `trace.primary`、`accent.fill` | `Shape` + `.trim` |
| 折线图 | 高 160–200 | — | `trace.*`、`trace.grid` | Swift Charts + 自定义轴样式 |

---

## 7. 图标风格 Iconography

### 7.1 SF Symbols 使用规则（macOS 14 / SF Symbols 5）

- **体系**：全部功能图标使用系统 **SF Symbols**，不引入第三方图标库；品牌标记、空状态插画、应用图标为自绘矢量。
- **字重**：侧栏与工具栏 `.medium`（14–15 pt）；选中侧栏项 `.semibold` 并切 `.fill`；表格行内 `.regular`（12–13 pt）；按钮内 `.medium`。
- **渲染模式**：工具栏、侧栏、按钮使用 **monochrome**（单色，由 `foregroundStyle` 控制）；内容区状态图标、空状态可用 **hierarchical**（层级）；**禁止** multicolor 与 palette 彩色符号（会与状态色冲突）。
- **尺寸**：12（行内）/ 14（按钮、表格）/ 16（卡片标题、侧栏槽位）/ 18（工具栏）/ 20（检查器对象）/ 28–32（动作卡图标底座内的 16–18 pt）。所有图标放在固定方形槽位内居中，不随文字基线漂移。
- **对齐**：图标与 13 pt 文字并排时，使用 `HStack(alignment: .center, spacing: 6)`；与 17 pt 标题并排用 `.firstTextBaseline` 或 20 pt 槽位。
- **禁止**：emoji 当图标；同一含义混用多个符号；用不同符号表达同一状态；给图标加彩色渐变。

### 7.2 模块与动作符号映射

| 位置 | SF Symbol | 选中变体 | 说明 |
| :--- | :--- | :--- | :--- |
| 总览 | `gauge.with.dots.needle.33percent` | `.fill` 不适用则保持 monochrome + accent | 仪表读数 |
| 进程 | `list.bullet.rectangle` | — | 进程列表；行内进程类型：`app` / `gearshape` / `terminal` / `shippingbox` |
| 启动项 | `gearshape.2` | — | launchd 守护与代理 |
| 代理 | `arrow.triangle.swap`（不可用时回退 `arrow.left.arrow.right`） | — | 流量转发 |
| Wi-Fi | `wifi` | — | 系统标准 |
| 网络 | `network` | — | 接口 / 路由 |
| 系统工具 | `wrench.and.screwdriver` | — | 白名单动作与磁盘 / 电池 / 传感器 |
| 权限与审计 | `checkmark.shield` | — | 权限中心 + 审计 |
| 设置 | `gearshape` | — | — |
| 子标签 · 快捷工具 | `bolt` | `.fill` | 动作 |
| 子标签 · 磁盘 | `internaldrive` | — | 存储 |
| 子标签 · 电池 | `battery.75` | — | 电量 |
| 子标签 · 传感器 | `thermometer` | — | 温度 / 风扇 |
| 搜索 | `magnifyingglass` | — | 工具栏、输入框 |
| 命令面板 | `command` | — | `⌘K` |
| 刷新 | `arrow.clockwise` | — | 工具栏、扫描 |
| 暂停 / 恢复采样 | `pause.fill` / `play.fill` | — | 采样状态胶囊 |
| 侧栏折叠 | `sidebar.left` | — | 工具栏 |
| 更多 | `ellipsis` / `ellipsis.circle` | — | 行内菜单 |
| 关闭 | `xmark` / `xmark.circle.fill` | — | 弹窗、Toast、搜索清除 |
| 外部打开 | `arrow.up.right.square` | — | 系统设置深链、Finder |
| 复制 | `doc.on.doc` | — | 复制路径 / PID / 端口 |
| 在 Finder 显示 | `folder` | — | 进程、启动项 |
| 终止 SIGTERM | `stop.fill` | — | 温和终止 |
| 强退 SIGKILL | `xmark.octagon.fill` | — | 危险，配 Destructive Ghost |
| 挂起 / 恢复 | `pause.circle` / `play.circle` | — | 进程 |
| 锁 / 管理员 | `lock.fill` / `lock.shield` | — | 系统锁定 / 需管理员 |
| 警告 | `exclamationmark.triangle.fill` | — | 失效项、横幅 |
| 信息 | `info.circle.fill` | — | 提示 |
| 成功 | `checkmark.circle.fill` | — | Toast、状态 |
| 失败 | `xmark.octagon.fill` | — | 危险 / 失败 |
| 排序 | `chevron.up` / `chevron.down` / `arrow.up.arrow.down` | — | 表头 |
| 展开 / 折叠 | `chevron.right` / `chevron.down` | — | 分组、DisclosureGroup |
| 快照 / 回滚 | `camera.viewfinder` / `arrow.uturn.backward` | — | 代理快照 |
| 防休眠 | `cup.and.saucer` | — | 快捷工具 |
| 显示隐藏文件 | `eye` / `eye.slash` | — | 快捷工具 |
| 推出外置卷 | `eject` | — | 快捷工具 |
| 截图 | `camera` | — | 快捷工具 |
| 日志 | `doc.text` | — | 查看日志 |
| 定位权限 | `location` | — | Wi-Fi 权限引导 |
| 完全磁盘访问 | `externaldrive.badge.checkmark` | — | 权限中心 |
| 采样 / 实时 | `dot.radiowaves.left.and.right` | — | 采样状态（可选） |

> 所有 SF Symbol 名称需在实现时用 `NSImage(systemSymbolName:accessibilityDescription:)` 或 `Image(systemName:)` 验证在 macOS 14 可用；表中已优先选用 SF Symbols 4/5 稳定符号。

### 7.3 状态形状系统（不依赖颜色）

| 形状 | 含义 | 实现 |
| :--- | :--- | :--- |
| 实心圆 `●`（8 pt） | 运行中 / 已连接 / 实时 | `Circle().fill()` 或 SF Symbol `circle.fill` |
| 半环 `◐` | 已加载未运行 / 降频采样 | `Circle().trim(from: 0, to: 0.5).stroke()` 或 `circle.lefthalf.filled` |
| 斜杠圆 `⊘` | 已禁用 / 已暂停 | `slash.circle` |
| 实心三角 `▲` + `!` | 失效 / 警告 / 需管理员 | `exclamationmark.triangle.fill` |
| 八角 `✕` | 失败 / 被拦截 | `xmark.octagon.fill` |
| 锁 | 只读 / 系统锁定 / 需管理员 | `lock.fill` / `lock.shield` |
| 对勾 | 成功 / 已授权 | `checkmark.circle.fill` |
| 虚线圆角框 | 空 / 无数据 | 空状态插画 |
| 斜线纹填充 | 可清除空间 / 邻居 AP | `Canvas` 或自定义 `Shape` 图案 |

**规则**：状态徽章必须同时含「形状 + 文字」；纯图标的状态点（如侧栏采样胶囊的绿点、进程运行中的圆点）在其旁边必须有文字标签或 `accessibilityLabel`；图表序列必须同时有线型 / 标记差异。

### 7.4 自定义图形

1. **Pulse Mark**（品牌标记）：24 × 24 pt 圆角方框（描边 1.5 pt，圆角 6 pt）+ 内部折线 `(4,12) → (9,12) → (11,7) → (14,17) → (16,12) → (20,12)`（1.5 pt 圆角连接）+ 端点圆 `(20,12)` 半径 2.2 pt 实心 `accent.fill`。线框颜色 `text.primary`；16–20 pt 尺寸下线宽降至 1.25 pt、端点 1.8 pt。
2. **空状态线稿**：统一 72–96 pt 画框；1.5 pt 描边 `text.tertiary`；3% 点阵底（8 pt 间距，点直径 1 pt）；每幅最多一枚 `accent.fill` 元素（端点 / 指示点）；不使用填充色块与渐变。
3. **应用图标**：见 §1.6。
4. **菜单栏模板图标**：18 × 18 pt，`isTemplate = true`；只保留方框 + 脉冲线 + 端点；不填底。
5. **图表自定义形状**：Sparkline 路径、信道柱、堆叠条、环形仪表均用 SwiftUI `Shape` / `Canvas` 绘制，不导出位图。

### 7.5 尺寸与对齐

| 场景 | 图标尺寸 | 槽位 | 间距 |
| :--- | :--- | :--- | :--- |
| 侧栏行 | 14 pt `.medium` | 16 × 16 | 10 pt 到文字 |
| 工具栏图标按钮 | 15 pt `.medium` | 28 × 28 | 8 pt 按钮间距 |
| 按钮内图标 | 13–14 pt `.medium` | 16 × 16 | 6 pt 到文字 |
| 表格行内 | 12–13 pt `.regular` | 16 × 16 | 6 pt |
| 卡片标题 | 15–16 pt `.medium` | 20 × 20 | 8 pt |
| 动作卡图标底座 | 16 pt `.medium` | 32 × 32 底座（`bg.sunken`，radius 8） | — |
| 检查器对象头 | 20 pt `.medium` | 28 × 28 | 10 pt |
| 空状态插画 | 72–96 pt | — | — |

---

## 8. 页面线框 Wireframes

> **读图约定**：所有线框为内容区（不含侧栏，侧栏见 §5.2）；宽度按默认窗口 1180 × 760、内容区约 948 pt 绘制；`[ ]` 为可交互控件，`● ○ ◐ ▲ ▼ ✓ ✕` 为状态形状，`┌ ┐ └ ┘` 为卡片边界。线框表达信息层级与组件选择，不表达像素级位置——像素规格以 §4–§7 为准。

### 8.1 总览 Overview（⌘1）

**目标**：10 秒内回答「这台 Mac 现在怎么样」。四联读数（CPU / 内存 / 磁盘 / 网络）+ 系统状态清单 + 快捷动作 + 资源 Top 5 + 最近操作。

```
┌───────────────────────────────────────────────────────────────────────────────────────────────────┐
│ 总览 · 实时                                 [⌘K 搜索进程、端口、动作…]  [↻]  [● 实时 · 2s]  [助手已连接] │
├───────────────────────────────────────────────────────────────────────────────────────────────────┤
│ 早上好，WPC  ·  MacBook Pro 14" · Apple M3 Pro · macOS 14.5                       最近采样 14:32:08 │
│                                                                                                   │
│ ┌─ 01 · CPU ─────────────┐┌─ 02 · MEM ─────────────┐┌─ 03 · DISK ────────────┐┌─ 04 · NET ──────────┐ │
│ │ 42.8 %         ▲ +3.1  ││ 13.2 / 18 GB     73 %  ││ 312 / 512 GB     61 %  ││ ↓ 1.2 MB/s  ↑ 84 KB/s│ │
│ │                        ││                        ││                        ││                      │ │
│ │ ▁▂▃▅▃▂▃▄▅▆▄▃▂▃▅▆▇▅▄   ││ ▁▂▂▃▃▄▄▄▅▅▅▆▆▆▇▇▇▆   ││ ████████████░░░░░░░░░  ││ ▁▂▁▃▂▁▂▄▂▁▃▂▁▂▃▄▂▁  │ │
│ │ 8 核 · 负载 3.2/4.1    ││ 交换 0 B · 压力 正常   ││ 可清除 18.4 GB · 快照 8.2││ en0 · Wi-Fi · 1.2 MB/s│ │
│ └────────────────────────┘└────────────────────────┘└────────────────────────┘└──────────────────────┘ │
│                                                                                                   │
│ ┌─ 系统状态 ───────────────────────────────────────┐┌─ 快捷动作 ────────────────────────────────────┐ │
│ │ ● Wi-Fi   办公室-5G      RSSI −52 dBm   优秀     ││ [代理：直连 → 本地抓包]     [↻ 刷新 DNS 缓存]   │ │
│ │ ● 代理    直连（系统）· Wi-Fi (en0)               ││ [防休眠 60 分钟]            [↗ 打开 LaunchAgents]│ │
│ │ ● 电池    86% · 充电中 · 循环 142 次 · 健康 94%   ││ [显示隐藏文件]              [更多动作 →]          │ │
│ │ ▲ 权限    定位 已授权 · 完全磁盘访问 未授权  →    ││                                                │ │
│ └───────────────────────────────────────────────────┘└────────────────────────────────────────────────┘ │
│                                                                                                   │
│ ┌─ 资源占用 Top 5 ─────────────────────────────────┐┌─ 最近操作 ────────────────────────────────────┐ │
│ │ 1  [app] Xcode            CPU 142.3%  MEM 2.1 GB ││ 14:31  代理    切换「直连」→ 已生效 ✓           │ │
│ │ 2  [app] Docker Desktop   CPU  62.0%  MEM 1.4 GB ││ 14:28  启动项  禁用 com.example.helper ✓        │ │
│ │ 3  [sys] WindowServer     CPU  18.2%  MEM 612 MB ││ 14:12  工具    刷新 DNS 缓存 ✓                  │ │
│ │ 4  [app] Terminal         CPU   4.1%  MEM 88 MB  ││ 13:58  代理    快照回滚 ✓                       │ │
│ │ 5  [sys] mds_stores       CPU   6.4%  MEM 180 MB ││ [查看全部审计日志 →]                            │ │
│ │ [在进程页查看全部 →]                               ││                                                │ │
│ └───────────────────────────────────────────────────┘└────────────────────────────────────────────────┘ │
└───────────────────────────────────────────────────────────────────────────────────────────────────┘
```

**规格与状态**

- 问候行：15 pt Semibold `text.primary`；设备信息 12 pt `text.secondary`；右侧采样时间 `mono` 11 pt `text.tertiary`。问候语按时段（早上好 / 下午好 / 晚上好），不显示用户名时用「你好」。
- 四联指标卡（`MetricCard`）：`LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: 16)], spacing: 16)`；Wide 4 列、Regular 2 列、Compact 1–2 列。通道编号固定 `01 · CPU / 02 · MEM / 03 · DISK / 04 · NET`。CPU 口径显示「单核基准」；点击卡片跳转对应模块。
- 磁盘卡不画 sparkline，画 12 pt 堆叠条（已用 / 可清除 / 可用）；网络卡读数拆成 ↓ 与 ↑ 两段（主值 26 pt，单位 12 pt）。
- 系统状态卡：行高 32 pt，左侧状态形状 + 名称（13 pt）+ 值（`mono` 12 pt）+ 右侧等级文字；权限行若存在缺失显示 `status.warning` 三角 + 右侧 `去授权 →` 链接，整行可点击跳转权限与审计。
- 快捷动作卡：2 列按钮（Secondary 小，高 32），最多 4 个 + 「更多动作 →」；动作直接执行安全动作（防休眠、显示隐藏文件、打开目录），涉及管理员权限的动作（刷新 DNS）点击后进入提权预确认 Sheet；切换代理直接应用「下一个方案」并在 Toast 中提供「撤销」。
- Top 5 列表：行高 36 pt；序号 `mono` 11 pt `text.tertiary`；应用图标 16 pt；名称 13 pt；CPU / 内存 `monoS` 右对齐；整行 hover `bg.hover`，点击跳转进程页并选中该进程（`⌘2`）。空态：`暂无高占用进程`。
- 最近操作：取审计日志最近 4 条；行：时间 `mono` 11 pt + 模块 Chip + 描述 12 pt + 结果形状；失败项用 `status.danger.text`；底部 Link「查看全部审计日志 →」。
- 加载态：四联卡骨架（148 pt）+ 其余区块 4 行骨架；局部刷新不骨架，数值滚动。
- 权限缺失横幅：若定位或完全磁盘访问未授权，在问候行下方插入 `InlineBanner`（信息级，不阻断）：「部分功能需要授权才能完整工作」+ `[查看权限]`。

### 8.2 进程 Processes（⌘2）

**目标**：实时排序 / 筛选 / 搜索进程，查看详情与网络吞吐，安全地终止、挂起或定位进程（PR-01~06）。

```
┌───────────────────────────────────────────────────────────────────────────────────────────────────┐
│ 进程 · 实时                         [⌘F 搜索进程名 / PID / 端口…]  [↻]  [● 实时 · 2s]  [助手已连接]  │
├───────────────────────────────────────────────────────────────────────────────────────────────────┤
│ [全部 412] [仅我的 86] [高 CPU ≥ 20%] [Rosetta x86_64]     CPU 口径: [单核基准 800% ▾]   视图: [应用组|扁平] │
├────────────────────────────────────────────────────────────────────┬──────────────────────────────┤
│ 名称                        PID    CPU%     内存       网络          │ 进程详情 · Xcode              │
│ ▲ 名称                      ↑ 4210 ▼ 142.3%  ↑ 2.1 GB   ↓ 1.2 MB/s  │ [app] 4210 · arm64 · Apple    │
│ ──────────────────────────────────────────────────────────────────  │ ─────────────────────────────│
│ ▼ [app] Xcode (12)          4210  142.3%   2.1 GB     ↓ 1.2 MB/s    │ 01 · 身份                     │
│    [app] com.apple.dt.Xcode 4210   88.1%   1.2 GB     —             │ 父进程   launchd (1)          │
│    [app] SourceKitService   4231   31.2%   512 MB     —             │ 用户     wpc                  │
│    [app] IBDesignablesAgent 4250   12.0%   220 MB     —             │ 架构     arm64 · 签名 Apple   │
│ ▶ [app] Docker Desktop      5102   62.0%   1.4 GB     ↓ 84 KB/s     │ 启动     14:02:11             │
│   [sys] WindowServer         210   18.2%   612 MB     —             │                              │
│   [sys] mds_stores           388    6.4%   180 MB     —             │ 02 · 近 60 秒                 │
│   [app] Terminal            3301    4.1%   88 MB      —             │ ┌ CPU% ────────────────────┐  │
│   [app] sleep               9912    0.0%   1.2 MB     —             │ │ ▁▂▃▅▆▄▃▂▃▅▆▇▆▅▄▃▂▃▄▅▆▇ │  │
│   [sys] kernel_task            0    2.8%   420 MB     —             │ └──────────────────────────┘  │
│   …                                                                 │ 内存 2.1 GB · RSS 1.8 GB     │
│                                                                     │                              │
│                                                                     │ 03 · 网络与端口               │
│                                                                     │ 监听  :8080 :8443  → 网络页   │
│                                                                     │ 打开文件 128 个 [查看]        │
│                                                                     │                              │
│                                                                     │ 04 · 启动参数（12） [复制全部] │
│                                                                     │ /Applications/Xcode.app/…     │
│                                                                     │                              │
│                                                                     │ [⏸ 挂起] [↗ Finder] [复制 PID] │
│                                                                     │ ── 危险操作 ───────────────── │
│                                                                     │ [■ 终止 SIGTERM] [✕ 强制退出…] │
├────────────────────────────────────────────────────────────────────┴──────────────────────────────┤
│ 412 个进程 · 已显示 412 · 采样 2.0 s · 上次更新 14:32:08 · 需特权助手以启用全系统进程网速 ⓘ       │
└───────────────────────────────────────────────────────────────────────────────────────────────────┘
```

**规格与状态**

- **筛选条**（表格上方，高 44 pt）：左侧 Filter Chips（全部 / 仅我的 / 高 CPU ≥ 20% / Rosetta）；右侧「CPU 口径」下拉（单核基准 800% / 整机归一化 0–100%）与视图切换（应用组 / 扁平）；搜索框由 `⌘F` 聚焦，匹配进程名、PID、端口、路径；防抖 120 ms。
- **表格列**：名称（弹性，最小 220）、PID（72，右对齐）、CPU%（88，右对齐，带 mini 条形背景 12% 宽度占比）、内存（96，右对齐）、网络（120，右对齐，↓↑ 双值）、用户（可选列，80）、架构 Chip（arm64 / x86_64 Rosetta，可选列）。列头可点击排序，默认 CPU 降序；数值列首次点击降序。
- **应用组行**：展开箭头 + 应用图标 + 名称 + 子进程数 Chip `(12)`；右侧为组汇总（CPU / 内存 / 网速之和，不重复计数，PR-05）。展开状态记忆；组内子进程缩进 20 pt，名称用 `body` 13 pt，图标用类型符号 12 pt。
- **行内状态**：被挂起的进程名称后加 `status.info` 小徽章「已挂起」；`WindowServer`、`loginwindow`、`kernel_task`、`launchd (1)`、SysBox 自身：名称前加 `lock.fill` 12 pt `text.tertiary`，行内危险按钮禁用，`.help("系统关键进程，已禁止终止")`。
- **检查器**（`.inspector`，宽 360）：对象头 + 状态徽章；`01 · 身份`（父进程、用户、架构与签名、启动时间、PID 可复制）；`02 · 近 60 秒`（CPU / 内存双 sparkline）；`03 · 网络与端口`（监听端口列表，点击跳转网络页并过滤；打开文件数）；`04 · 启动参数`（等宽文本，长参数截断 + 复制全部）；环境变量（仅自有进程，敏感值默认 `••••••` + 眼睛按钮显示，PR-04）；底部动作区。
- **动作语义**：`终止 SIGTERM`（Secondary，温和）→ 发送后行状态变「正在终止…」1–2 s，成功 Toast `已终止 Xcode（PID 4210）· 0.3 s`；无响应时 Toast 提供 `强制退出…` 动作进入 Destructive 确认。`强制退出…`（Destructive Ghost）→ 二次确认 Sheet（勾选 + 明确数据丢失警告）。`挂起`（Secondary）/`恢复`（Primary 小）切换。`在 Finder 显示`、`复制 PID/路径` 为 Ghost 图标按钮。
- **未授权特权助手**：底部状态条右侧显示 `需特权助手以启用全系统进程网速 ⓘ`；网络列仅显示当前用户可见项，其余显示 `—`；`.help` 说明。不以假 0 填充。
- **权限**：终止其他用户或 root 进程 → 点击后进入提权预确认 Sheet（锁盾 + 影响清单：PID、名称、信号、是否可逆）+ 系统认证。
- **空状态**：搜索无结果 → `没有匹配「3000」的进程` + `[清除筛选]`；无权限读取 → 读取失败变体 + `[重试]`。
- **性能**：> 200 行用 `NSTableView` 包装（PRD 6.1）；行高 32（紧凑 28）；刷新时保持选中与滚动位置；暂停采样时工具栏胶囊变 `○ 已暂停`，数值停止滚动。

### 8.3 启动项 Launch Items（⌘3）

**目标**：按来源分组查看全部自启动项，识别失效 / 非苹果签名 / 最近新增，区分「临时停止 / 禁用自启动 / 移入废纸篓」三种动作，并对 SIP 保护项只读（ST-01~06）。

```
┌───────────────────────────────────────────────────────────────────────────────────────────────────┐
│ 启动项 · 86 项                      [⌘F 搜索 label / 路径…]  [↻]  [在系统设置中打开登录项 ↗]        │
├───────────────────────────────────────────────────────────────────────────────────────────────────┤
│ 来源: [全部 86] [登录项 12] [用户 Agents 24] [系统 Agents 18] [系统 Daemons 30] [系统锁定 12]      │
│ 筛选: [仅第三方] [仅失效项 3] [仅运行中] [仅最近新增]                                                │
├──────────────────────────────────────────────────────────────────┬────────────────────────────────┤
│ 第三方 · 24                                                      │ com.example.helper            │
│ ┌──────────────────────────────────────────────────────────────┐ │ ~/Library/LaunchAgents/…       │
│ │ ● com.example.helper              运行中 · PID 812           │ │ [运行中 · PID 812]  [第三方]    │
│ │   ~/Library/LaunchAgents/com.example.helper.plist            │ │                                │
│ │   KeepAlive · RunAtLoad · Apple 外签名                       │ │ 01 · 状态                      │
│ │   [开关 ●]  [⋯]                                              │ │ PID 812 · 上次退出码 0         │
│ ├──────────────────────────────────────────────────────────────┤ │ 已加载 · 自启动已启用          │
│ │ ◐ com.vendor.updater              已加载 · 未运行            │ │ BTM 状态 与 plist 一致 ✓       │
│ │   /Library/LaunchAgents/com.vendor.updater.plist             │ │                                │
│ │   RunAtLoad · Vendor Team ID: ABCDE12345                     │ │ 02 · 关键字段（plist 只读预览） │
│ │   [开关 ○]  [需管理员]  [⋯]                                   │ │ Label        com.example.…     │
│ ├──────────────────────────────────────────────────────────────┤ │ RunAtLoad    true              │
│ │ ▲ com.old.residue                失效 · 目标不存在            │ │ KeepAlive    true              │
│ │   ~/Library/LaunchAgents/com.old.residue.plist               │ │ Program      /usr/local/bin/…  │
│ │   Program 指向 /usr/local/bin/old-helper（不存在）            │ │ 标准输出     ~/Library/Logs/…  │
│ │   [开关 ○]  [导出备份]  [移入废纸篓…]                         │ │                                │
│ ├──────────────────────────────────────────────────────────────┤ │ 03 · 关联文件                  │
│ │ ▲ com.vendor.helper              签名无效 · 未签名            │ │ plist   [复制] [在 Finder 显示] │
│ │   /Library/LaunchAgents/com.vendor.helper.plist              │ │ 可执行  [在 Finder 显示]        │
│ │   [开关 ○]  [需管理员]  [⋯]                                   │ │ 日志    查看末尾 200 行 →      │
│ └──────────────────────────────────────────────────────────────┘ │                                │
│ 系统 · 12（只读）                                                 │ [导出 plist 备份]              │
│ ┌──────────────────────────────────────────────────────────────┐ │ ── 动作 ────────────────────── │
│ │ 锁 com.apple.xxx                 系统锁定 · 运行中            │ │ [临时停止（bootout）]           │
│ │   /System/Library/LaunchAgents/com.apple.xxx.plist           │ │ [禁用自启动（launchctl disable）]│
│ │   SIP 保护 · 不可修改                                         │ │ ── 危险操作 ────────────────── │
│ └──────────────────────────────────────────────────────────────┘ │ [移入废纸篓…（可恢复）]         │
├──────────────────────────────────────────────────────────────────┴────────────────────────────────┤
│ 86 项 · 第三方 24 · 失效 3 · 系统锁定 12 · 最近刷新 14:32:08 · [查看 BTM 后台项目说明 ⓘ]          │
└───────────────────────────────────────────────────────────────────────────────────────────────────┘
```

**规格与状态**

- **来源分段**（Segmented，高 30）：全部 / 登录项 / 用户 Agents（`~/Library/LaunchAgents`）/ 系统 Agents（`/Library/LaunchAgents`）/ 系统 Daemons（`/Library/LaunchDaemons`）/ 系统锁定（`/System/Library/Launch*`，只读）；每个分段带计数（`monoS`）。
- **筛选 Chips**：仅第三方（非 Apple 签名）、仅失效项（`Program` 或 `ProgramArguments[0]` 路径不存在 / 符号链接断裂）、仅运行中、仅最近新增（7 天内 mtime）。
- **列表行**（高 64–72 pt 双行卡片行，不用表格）：第一行状态形状 + Label（`bodyStrong` 13 pt，等宽 label 可用 `monoM`）+ 状态徽章（运行中 · PID / 已加载未运行 / 已禁用 / 失效 / 签名无效 / 系统锁定）；第二行路径 `monoS` 11 pt `text.tertiary` 中间截断；第三行元信息 Chip（`KeepAlive`、`RunAtLoad`、签名主体 / Team ID、来源目录）；右侧控件：开关（或只读锁）+ `⋯` 菜单。行高随内容，紧凑模式隐藏第三行。
- **开关语义**：开 = 已加载且启用；关 = 已禁用（`launchctl disable`）或临时停止。开关切换不直接静默执行——对系统级项弹确认；对用户级项直接执行并 Toast（可撤销）。`⋯` 菜单含：临时停止 / 恢复、禁用自启动 / 启用、导出 plist、在 Finder 中显示、查看日志（末尾 200 行）、移入废纸篓…（危险）。
- **系统锁定项**：整行 `opacity 0.72`（文字仍可读），无开关（显示 `lock.fill` 徽章「系统锁定 · 只读」），`⋯` 菜单仅保留「导出 plist」「在 Finder 中显示」「查看日志」。
- **签名**：有效 Apple 签名不显示徽章；第三方有效签名显示 Team ID Chip；未签名 / 签名无效显示 `status.warning` 三角 + 「签名无效」徽章，并在检查器解释原因。
- **BTM 不一致**：当 plist 状态与系统「登录项与后台项目」状态不一致，在行内追加 `status.info` 徽章「BTM 状态不同」+ 检查器中说明；仅由 `SMAppService` 注册、无独立 plist 的项单独归入「登录项」来源，行内提供 `[在系统设置中打开 ↗]` 深链与说明（ST-04 / R-02）。
- **检查器**：见线框；`01 · 状态` 含 PID、上次退出码、已加载 / 禁用、BTM 一致性；`02 · 关键字段` 为 plist 只读结构化预览（`Label / RunAtLoad / KeepAlive / StartInterval / StartCalendarInterval / Program / ProgramArguments / StandardOutPath / StandardErrorPath`），等宽 12 pt，`bg.sunken` 块；`03 · 关联文件` 可复制 / Finder 定位 / 日志预览（Sheet 或检查器内展开，最多 200 行，等宽 11 pt，自动滚动到底部）。
- **动作区分（ST-03）**：
  - `临时停止（bootout）`：仅本次会话停止，重启后恢复；Secondary；Toast「已临时停止 com.example.helper · 重启后恢复」。
  - `禁用自启动（launchctl disable）`：持久禁用；Secondary；Toast 带「撤销」。
  - `移入废纸篓…`：Destructive Ghost / 危险区；打开确认 Sheet（§6.10）：展示 plist 完整路径、关联可执行文件路径、「可从废纸篓恢复」、勾选确认；系统级项先走提权预确认；成功后 Toast「已移入废纸篓 · 可恢复」+「撤销」。
- **空状态**：来源为空 → 该分段内空状态（`此来源下没有启动项`）；筛选无结果 → `没有符合筛选条件的启动项` + `[清除筛选]`。
- **加载**：首次枚举 6 个来源可并行，列表骨架 6 行；刷新时保持滚动位置与选中项。

### 8.4 代理 Proxy（⌘4）

**目标**：一眼看清当前生效代理与范围，3 步内切换命名方案，编辑 HTTP/HTTPS/SOCKS/PAC 与忽略列表，修改前自动快照、可一键回滚，并感知外部篡改（PX-01~07）。

```
┌───────────────────────────────────────────────────────────────────────────────────────────────────┐
│ 代理 · Wi-Fi (en0)                  [↻ 刷新]  [⟲ 恢复上一快照]  [助手已连接]                       │
├───────────────────────────────────────────────────────────────────────────────────────────────────┤
│ ▲ 检测到外部程序修改了代理设置  14:32:05 · Clash 将 Wi-Fi 的 HTTP 代理改为 127.0.0.1:7890          │
│   当前方案为「直连」                                              [查看差异] [以我的方案覆盖] [仅查看] │
├───────────────────────────────────────────────────────────────────────────────────────────────────┤
│ 当前生效  Wi-Fi (en0) · 已连接                                                                     │
│ ┌ HTTP ● 127.0.0.1:8888 ┐┌ HTTPS ● 127.0.0.1:8888 ┐┌ SOCKS ○ 未启用 ┐┌ PAC ○ 未启用 ┐┌ 忽略列表 5 项 ┐ │
├───────────────────────────────────────────────────────────────────────────────────────────────────┤
│ ┌─ 方案 Profiles ──────────────────────────┐┌─ 编辑：本地抓包 ────────────────────────────────────┐ │
│ │ ◉ 直连              系统默认 · 当前生效   ││ 应用到  [✓] Wi-Fi (en0)   [ ] USB 10/100/1000 LAN    │ │
│ │ ○ 本地抓包 127.0.0.1:8888      [切换]     ││         [ ] Thunderbolt Bridge                        │ │
│ │ ○ 公司内网 proxy.corp:8080     [切换]     ││                                                       │ │
│ │                                           ││ 协议    [HTTP ●] [HTTPS ●] [SOCKS ○] [PAC ○] [WPAD ○] │ │
│ │ [＋ 新建方案]   [⋯ 导出（不含密码）]        ││ HTTP    Host [127.0.0.1        ]  Port [8888 ]        │ │
│ │                                           ││ HTTPS   ○ 与 HTTP 相同   ○ 单独设置                   │ │
│ │ 生效范围  ● 仅当前活跃服务                 ││ SOCKS   Host [                ]  Port [     ]        │ │
│ │          ○ 勾选的多个服务                  ││ PAC URL [https://…                            ]       │ │
│ │                                           ││ 忽略列表（每行一项）                                   │ │
│ │ 方案凭据  Keychain 已保存（不显示明文）     ││ ┌───────────────────────────────────────────────────┐ │ │
│ │                                           ││ │ localhost                                         │ │ │
│ │                                           ││ │ 127.0.0.1                                         │ │ │
│ │                                           ││ │ *.local                                           │ │ │
│ │                                           ││ └───────────────────────────────────────────────────┘ │ │
│ │                                           ││ [ ] 需要用户名与密码（存入钥匙串）                    │ │ │
│ │                                           ││ ⓘ 端口 8888 可达 · TCP 握手 12 ms                     │ │ │
│ │                                           ││ [取消]  [应用到 1 个服务]                              │ │ │
│ └───────────────────────────────────────────┘└───────────────────────────────────────────────────────┘ │
│ ┌─ 快照与回滚 ──────────────────────────────────────────────────────────────────────────────────────┐ │
│ │ 14:31:52  切换「直连」→「本地抓包」   修改前快照 · 可回滚                          [回滚到此]      │ │
│ │ 14:20:10  切换「公司内网」→「直连」   已回滚 ✓                                                     │ │
│ │ 13:58:03  编辑「公司内网」忽略列表     修改前快照 · 可回滚                          [回滚到此]      │ │
│ └───────────────────────────────────────────────────────────────────────────────────────────────────┘ │
└───────────────────────────────────────────────────────────────────────────────────────────────────┘
```

**规格与状态**

- **顶部生效摘要**：一行 5 个只读 Chip：HTTP / HTTPS / SOCKS / PAC / 忽略列表；启用状态用 `●`（success 或 accent）+ 值 `mono`；未启用 `○` + `未启用`。下方小字显示当前生效服务与连接状态；未连接的服务在「应用到」中置灰并标注「未连接」。
- **外部变更横幅**：`InlineBanner`（warning），不可自动消失；`查看差异` 打开 Sheet 列出外部来源、时间、字段前后值（`旧值 → 新值` 等宽）；`以我的方案覆盖` 触发写入（必要时提权）并记审计；`仅查看` 收起横幅并进入只读提示（不反复弹窗）。
- **方案列表**：每张方案行高 52 pt：单选圆点 / 选中底 `accent.selection` + 左侧 Signal Rail；名称 13 pt Semibold + 摘要 `mono` 11 pt（`127.0.0.1:8888`）；右侧 `[切换]` Secondary 小按钮（当前生效方案显示 `当前生效` 徽章而非按钮）。切换流程：先记录修改前快照 → 写入系统配置 → 更新摘要 → Toast「已切换到「本地抓包」· 0.4 s」带「撤销」→ 快照列表顶部插入一行。切换失败：Toast 错误（不自动消失）+ 保留原状态。
- **新建 / 编辑**：右侧为编辑卡（选中方案即进入编辑态；未选中时显示「选择一个方案或新建」空状态）。字段校验：Host 非空、端口 1–65535 整数、PAC URL 为 `http/https/file` 合法 URL；错误在字段下方 11 pt 红色说明。保存按钮文案 `应用到 N 个服务`，未选择服务时禁用并 `.help("至少选择一个网络服务")`。带认证时用户名 / 密码写入 Keychain，密码框永不回显，导出时剔除密码并提示。
- **端口预检（PX-06）**：启用 HTTP/SOCKS 前非阻塞 TCP 握手（超时 ≤ 300 ms）；不可达时显示 `status.warning` 行内提示「端口 8888 无响应（超时 300 ms）」+ `[仍然启用]`，不阻断。可达时显示 `status.success` 小字「端口 8888 可达 · TCP 握手 12 ms」。
- **快照与回滚**：时间线列表，行高 44 pt；时间 `mono` 11 pt；操作描述 12 pt；右侧 `[回滚到此]` Secondary 小按钮（已回滚的行显示对勾，不提供按钮）。`恢复上一快照` 工具栏按钮直接回滚最近一次未回滚快照（需确认 Sheet）；回滚同样记入快照与审计。
- **提权**：写入系统配置需要授权时，先显示提权预确认 Sheet（动作：应用代理方案到 Wi-Fi (en0)；影响：HTTP/HTTPS 代理地址、端口；可逆：是，已保存修改前快照），再弹系统认证。
- **空状态**：无方案 → `还没有代理方案` / `新建一个方案来快速切换系统代理。` / `[新建方案]`；未选择服务 → 编辑卡内空状态；无快照 → 时间线内一行 `暂无快照。首次切换或编辑后将自动保存修改前状态。`
- **不做的**：不提供 VPN/隧道客户端能力（PRD 3.2）；不在界面显示明文密码；不自动轮询外部工具。

### 8.5 Wi-Fi（⌘5）

**目标**：展示当前连接的关键指标（SSID / BSSID / 安全 / 频段 / 信道 / RSSI / Noise / SNR / Tx Rate），可视化信道拥塞，扫描并切换附近网络，处理定位权限边界（WF-01~05）。

```
┌───────────────────────────────────────────────────────────────────────────────────────────────────┐
│ Wi-Fi · 办公室-5G                    [↻ 重新扫描]  [断开]  [关闭 Wi-Fi]  [● 实时 · 2s]            │
├───────────────────────────────────────────────────────────────────────────────────────────────────┤
│ ┌─ 当前连接 ─────────────────────────────────────┐┌─ 信号质量 ────────────────────────────────────┐ │
│ │ 办公室-5G                     [WPA3 个人]       ││  −52 dBm          Noise −90 dBm   SNR 38 dB   │ │
│ │ BSSID  a4:83:e7:1c:2f:90                       ││  ████████████████░░░░  优秀（≥ 30 dB）         │ │
│ │ 频段   5 GHz      信道 149      频宽 80 MHz     ││  Tx Rate 1,200 Mbps · PHY 802.11ax            │ │
│ │ 国家码 CN         PHY  802.11ax                ││  近 60 秒趋势  ▁▂▃▄▅▆▅▄▃▂▃▄▅▆▇▆▅▄▃▂▃▄▅         │ │
│ │ 私有地址 已启用 ⓘ（当前展示为随机化地址）        ││  [RSSI ─── 青] [Noise ─ ─ 灰] [Tx Rate · · · 琥珀]│ │
│ └─────────────────────────────────────────────────┘└───────────────────────────────────────────────┘ │
│ ┌─ 信道拥塞分布 ────────────────────────────────────────────────────────────────────────────────────┐ │
│ │ 频段 [2.4 GHz] [5 GHz ●] [6 GHz]                        图例: ▲ 本机(实心琥珀)   ▨ 邻居 AP      │ │
│ │  dBm                                                                                             │ │
│ │  −30                                                                                             │ │
│ │  −40          ▲ 本机                                                                             │ │
│ │  −50   ██     ██             ██                                                                  │ │
│ │  −60   ██     ██      ██     ██        ██              ██                                        │ │
│ │  −70   ██     ██      ██     ██   ██   ██        ██    ██       ██                               │ │
│ │  −80   ██     ██      ██     ██   ██   ██        ██    ██       ██    ██                         │ │
│ │       ─┴──────┴───────┴──────┴────┴────┴─────────┴─────┴────────┴─────┴────→ 信道                  │ │
│ │         36    40      44     48   52   60        100   149      153   157                        │ │
│ └───────────────────────────────────────────────────────────────────────────────────────────────────┘ │
│ ┌─ 附近网络 (14)  [⌘F 搜索名称]  [仅 5 GHz ▾]  [仅开放/加密 ▾] ──────────────────────────────────────┐ │
│ │ 名称                     信号        频段 / 信道 / 频宽       安全            操作                │ │
│ │ 办公室-5G                ▂▄▆█ 优秀   5 GHz · 149 · 80 MHz     WPA3 个人       已连接              │ │
│ │ 办公室-Guest             ▂▄▆  良好   2.4 GHz · 6 · 20 MHz     WPA2 个人       [连接]              │ │
│ │ 会议室-AP-03             ▂▄   一般   5 GHz · 44 · 40 MHz      WPA2 企业       [连接]              │ │
│ │ …                                                                                                │ │
│ └───────────────────────────────────────────────────────────────────────────────────────────────────┘ │
└───────────────────────────────────────────────────────────────────────────────────────────────────┘
```

**规格与状态**

- **当前连接卡**：SSID 17 pt Semibold；安全协议 Chip；BSSID 用 `monoM`（定位未授权时显示 `已隐藏（需定位权限）` + 锁图标，不显示 `<redacted>` 原始字符串）；频段 / 信道 / 频宽 / 国家码 / PHY 为键值行（标签 11 pt tertiary，值 `mono` 12 pt）；启用私有 Wi-Fi 地址时显示 `status.info` 提示「当前展示为随机化地址」+ `.help` 解释（WF-05）。
- **信号质量卡**：RSSI 主读数 `Readout XL` 34 pt `−52 dBm`；Noise / SNR 次级 `Readout M`；信号等级用 4 格柱状 + 文字（优秀 ≥ 30 dB / 良好 20–29 / 一般 10–19 / 较弱 < 10，依据 SNR 与 RSSI 综合），**不用红绿**；趋势 sparkline 三序列（RSSI 青实线、Noise 灰虚线、Tx Rate 琥珀点线，或分图避免量纲混用——推荐 RSSI/Noise 同图，Tx Rate 单独 mini 读数）。无定位权限时 RSSI / Noise / SNR / Tx Rate 仍正常展示（WF-01）。
- **定位权限未授权状态**（关键边界）：页面顶部插入 `InlineBanner`（warning）：「读取 Wi-Fi 名称与 BSSID 需要定位权限」说明 `macOS 14 起要求定位授权。仅用于读取 SSID/BSSID，数据不离开本机。` `[去授权]`（打开系统设置 → 隐私与安全性 → 定位服务）+ Link `稍后再说`；当前连接卡 SSID/BSSID 显示占位 `已隐藏`；附近网络列表 SSID 显示 `网络 1（已隐藏）`，扫描结果顶部提示「未授权定位，网络名称受限」；其余指标保留。
- **信道拥塞图**：分段切换 2.4 / 5 / 6 GHz（硬件不支持 6 GHz 时该段禁用 + `.help("此 Mac 不支持 6 GHz")`）；柱宽按频宽换算；本机 AP 实心琥珀 + 顶部向下三角 + 「本机」文字；邻居用青灰斜线纹 / 空心描边两种纹样区分相邻 BSSID；hover 浮层显示 SSID、BSSID、信道、频宽、RSSI、安全；空态「未扫描到该频段的 AP」。图表可访问性摘要：「5 GHz 共 9 个 AP，信道 149 最拥挤（4 个），本机位于信道 149，RSSI −52 dBm」。
- **附近网络表**：行高 36 pt；信号列 = 4 格柱 + 等级文字；安全类型文字；操作列 `[连接]` Secondary 小（当前连接显示 `已连接` 徽章）；点击行选中，Enter 连接。连接流程：若为已保存网络直接切换（系统 Keychain 凭据）；新网络弹出 Sheet 输入密码（`SecureField` + 眼睛按钮），密码仅传系统，不落盘；失败 Toast 明确原因（密码错误 / 超时 / 被企业认证拦截）。
- **断开 / 关闭 Wi-Fi**：`断开` Secondary；`关闭 Wi-Fi` 为危险语义但用 Secondary + 确认 Sheet（会中断所有网络连接）。关闭后页面进入「Wi-Fi 已关闭」空状态 + `[打开 Wi-Fi]`。
- **无 Wi-Fi 硬件**：整页空状态（硬件不可用变体）「未检测到活跃 Wi-Fi 接口」+ 说明「这台 Mac 没有可用的无线网卡，或无线已关闭。」+ `[打开网络设置]`（WF-04）。
- **扫描中**：`重新扫描` 按钮进入加载态；列表保留旧结果并叠加顶部 2 pt 不确定进度条；扫描完成 Toast `找到 14 个网络 · 1.2 s`。

### 8.6 网络 Network（⌘6）

**目标**：接口、流量、DNS、路由、连接与诊断六位一体；读准确、写透明（NW-01~07）。

```
┌───────────────────────────────────────────────────────────────────────────────────────────────────┐
│ 网络 · en0                          [↻]  [显示全部接口 ○]  [● 实时 · 2s]  [助手已连接]            │
├───────────────────────────────────────────────────────────────────────────────────────────────────┤
│ 分段: [接口 ●] [流量] [DNS] [路由] [连接] [诊断]                                                    │
├───────────────────────────────────────────────────────────────────────────────────────────────────┤
│ 接口（3 个活跃 · 2 个系统内部已折叠）                                                                │
│ ┌─ en0 · Wi-Fi ─────────────────────┐┌─ en5 · USB LAN ──────────────────┐┌─ utun4 · VPN ─────────┐ │
│ │ ● 已连接    10.0.12.34/24         ││ ● 已连接   192.168.1.20/24        ││ ● 已连接   10.8.0.2   │ │
│ │ 网关 10.0.12.1 · MTU 1500         ││ 网关 192.168.1.1 · MTU 1500       ││ 网关 10.8.0.1          │ │
│ │ MAC a4:83:e7:… · 1000 Mb/s        ││ MAC 00:1b:44:… · 1000 Mb/s        ││ MTU 1380               │ │
│ │ IPv6 fe80::… / 2001:db8::…        ││ IPv6 —                            ││ [VPN 隧道]             │ │
│ │ [复制 IP] [复制 JSON]             ││ [复制 IP] [复制 JSON]             ││ [复制 IP]              │ │
│ └───────────────────────────────────┘└───────────────────────────────────┘└────────────────────────┘ │
│                                                                                                   │
│ ┌─ 实时流量 · en0 ─────────────────────────────────────────────────────────────────────────────────┐ │
│ │ ↓ Rx 1.2 MB/s    ↑ Tx 84 KB/s      累计 ↓ 4.2 GB · ↑ 318 MB      包 ↓ 3.1M · ↑ 420K   [60 s ▾] │ │
│ │  3 MB/s ┤                                                                                        │ │
│ │  2 MB/s ┤        ╭─╮                      ╭──╮                                                   │ │
│ │  1 MB/s ┤──╮ ╭───╯ ╰──╮      ╭───────────╯  ╰────╮                                                │ │
│ │      0  └──┴─┴────────┴──────┴──────────────────┴────────→ 14:31:08 … 14:32:08                    │ │
│ │          图例  ── Rx 下载（青 · 实线）   ┄┄ Tx 上传（琥珀 · 虚线）                                  │ │
│ └──────────────────────────────────────────────────────────────────────────────────────────────────┘ │
└───────────────────────────────────────────────────────────────────────────────────────────────────┘
```

**其他标签页布局（同一页内切换）**

```
DNS
┌─ 系统 DNS 服务器 ───────────────────────────┐┌─ 分域解析器（scutil --dns）────────────────────┐
│ 1.1.1.1    8.8.8.8       [编辑 DNS…]        ││ *.corp.internal   → 10.8.0.53   [VPN 接管]      │
│ 预设: [自动 DHCP] [Cloudflare] [Google] [自定义]││ 说明：企业 VPN 分域解析优先，修改全局 DNS 不影响 │
│ 来源: DHCP（自动）· 最近修改 13:58           ││ [查看全部 Resolver]                             │
└─────────────────────────────────────────────┘└────────────────────────────────────────────────┘

路由
┌ 路由表 (IPv4) [搜索目标网段 / 网关 / 接口]  [IPv4|IPv6] ───────────────────────────────────────────┐
│ 目标网段            网关            接口    标志    说明                                          │
│ default             10.0.12.1       en0     UG      ● 默认路由（高亮行，左侧 3 pt 琥珀竖条）        │
│ 10.8.0.0/24         10.8.0.1        utun4   UGSc    [VPN 隧道] 徽章                                │
│ 192.168.1.0/24      link#5          en5     UC                                                      │
└───────────────────────────────────────────────────────────────────────────────────────────────────┘

连接
┌ 活跃连接 [仅监听] [仅外连] [端口: ____] [搜索进程] ───────────────────────────────────────────────┐
│ 协议  本地地址:端口        远端地址:端口        状态       进程 (PID)                 操作        │
│ TCP   0.0.0.0:8080         *:*                  LISTEN     node (8421)                 [跳转进程] │
│ TCP   10.0.12.34:51234     93.184.216.34:443    ESTABLISHED  Safari (2210)             [跳转进程] │
└───────────────────────────────────────────────────────────────────────────────────────────────────┘

诊断
┌ [Ping] [DNS 查询] [刷新 DNS 缓存（需管理员）] ───────────────────────────────────────────────────┐
│ Ping   Host [example.com          ]  次数 [5 ▾]  [开始]  [取消]                                 │
│ 结果   ▁▂▃▄▅  最小 12 ms · 平均 14 ms · 最大 21 ms · 抖动 2.1 ms · 丢包 0%                       │
│ DNS    Name [example.com        ] 类型 [A ▾] [查询]                                              │
│ 结果   A 93.184.216.34  TTL 3600 · 耗时 24 ms                                                    │
│ ⓘ 仅在你点击「开始 / 查询」时发起网络请求。目标格式会校验，命令以参数数组执行，不经过 Shell。         │
└───────────────────────────────────────────────────────────────────────────────────────────────────┘
```

**规格与状态**

- **接口卡**：网格 `adaptive(minimum: 260)`；卡内字段：状态（● 已连接 / ○ 未连接 / ◐ 无 IP）、接口名 13 pt Semibold + 类型（Wi-Fi / USB LAN / VPN 隧道 / 网桥）、IPv4（`monoM` 主值）、子网前缀、网关、MAC、MTU、协商速率、IPv6；底部 `[复制 IP]` `[复制 JSON]` Ghost 小按钮。VPN / 隧道接口（`utun*`）显示 `VPN 隧道` 徽章；默认折叠 `awdl0 / llw0 / anpi*` 等系统内部接口，右上角开关「显示全部接口」展开（NW-01）。未连接接口降为次级卡（`opacity 0.8`，无琥珀元素）。
- **流量**：主读数区两列（↓ Rx / ↑ Tx，Readout L 26 pt），累计字节与包数 `mono` 12 pt；时间窗下拉 60 s / 5 min（历史来自本地 SQLite 7 天保留）；双序列折线（Rx 青实线 + 面积，Tx 琥珀虚线）；计数溢出与接口热插拔重置时曲线**断点**而非产生负值尖峰（NW-02）。
- **DNS**：服务器列表 + 预设模板（自动 DHCP / Cloudflare / Google / 自定义）；`[编辑 DNS…]` 打开提权预确认 Sheet（影响：网络服务 Wi-Fi (en0) 的 DNS 服务器列表；可逆：是，已保存快照）→ 系统认证；分域解析器只读展示，被 VPN 接管的域标注 `status.info` 徽章「VPN 接管」+ 说明（NW-03）。
- **路由**：表格行高 32；默认路由行高亮（`accent.selection` 底 + 左侧 3 pt Signal Rail）；`utun*` 出口行加 `VPN 隧道` 徽章；表头可排序（目标 / 网关 / 接口）；空态「未找到匹配的路由」（NW-04）。
- **连接**：表格列：协议、本地地址:端口、远端地址:端口、状态、进程（PID）、操作 `[跳转进程]`（跳转 ⌘2 并选中该进程，若被过滤则清除过滤）；过滤 Chips：仅监听 / 仅外连 / 端口输入框；状态 `LISTEN` 用 `status.info` 徽章，`ESTABLISHED` 用 `text.secondary` 文字；行内 `[终止进程…]` 可选，走进程页同一确认（NW-05）。
- **诊断**：分段或子 Tab：Ping / DNS 查询 / 刷新 DNS 缓存；输入框实时校验（主机名 / IP 正则），非法输入立即显示 `status.danger` 说明并禁用 `[开始]`；执行中显示 `[取消]` 与不确定进度；结果区：Ping 显示 RTT 统计 + 每次回包 mini 柱；DNS 显示记录表（类型 / 值 / TTL / 耗时）；`刷新 DNS 缓存` 为提权动作（锁盾），走预确认 + 系统认证；页面底部固定提示「仅在你点击时发起网络请求」（NW-06 / 6.6）。公网 IP 查询为 P2，仅在用户点击时出现并明确提示将连接外部接口（NW-07）。
- **空状态 / 失败**：无接口 → 「未检测到网络接口」；DNS 读取失败 → 失败空状态 + `[重试]`；Ping 超时 → 结果区 `status.warning`「请求超时 · 丢包 100%」不弹错误 Toast。

### 8.7 系统工具 Tools（⌘7）

**目标**：一个页面承载「快捷工具（QT-01~03）/ 磁盘（DK）/ 电池（BT）/ 传感器（SN）」四个子模块，用分段控件切换；快捷动作以白名单卡片呈现，每张卡明示效果、权限、底层操作摘要。

```
┌───────────────────────────────────────────────────────────────────────────────────────────────────┐
│ 系统工具 · 快捷工具                 [⌘K 搜索动作…]  [↻]  [助手已连接]                              │
├───────────────────────────────────────────────────────────────────────────────────────────────────┤
│ 分段: [快捷工具 ●] [磁盘] [电池] [传感器]                                                            │
├───────────────────────────────────────────────────────────────────────────────────────────────────┤
│ 快捷工具 · 8 个白名单动作 · 每个动作执行后写入审计日志                                              │
│ ┌─ [icon] 刷新 DNS 缓存 ──────────────┐┌─ [icon] 重启 Finder ───────────────┐┌─ [icon] 防休眠 ─────────────┐ │
│ │ 清空系统 DNS 缓存并重启 mDNSResponder ││ 重启 Finder；窗口会短暂闪烁，未保存的  ││ 时长 [60 分钟 ▾]  [ ] 仅插电  │ │
│ │ [锁盾] 需管理员 · 上次 14:12 ✓        ││ 视图状态可能丢失                      ││ 保持系统与网络唤醒            │ │
│ │                                     ││ 无需权限 · 上次 13:40 ✓               ││ 无需权限 · 当前 未启用         │ │
│ │ [执行]                              ││ [执行]                               ││ [开启]                       │ │
│ └─────────────────────────────────────┘└──────────────────────────────────────┘└─────────────────────────────┘ │
│ ┌─ [icon] 显示隐藏文件 ────────────────┐┌─ [icon] 截图格式与保存位置 ──────────┐┌─ [icon] 推出外置卷 ──────────┐ │
│ │ 当前：隐藏文件不可见                  ││ 格式 [PNG ▾]  位置 [~/Desktop ▾]     ││ 2 个可弹出卷 · 均无占用       │ │
│ │ 无需权限 · 切换后立即生效              ││ 无需权限 · 影响后续截图               ││ 无需权限                      │ │
│ │ [切换为显示]                         ││ [应用]                               ││ [全部推出…]                  │ │
│ └─────────────────────────────────────┘└──────────────────────────────────────┘└─────────────────────────────┘ │
│ ┌─ [icon] 重置 QuickLook 缩略图缓存 ───┐┌─ [icon] 打开常用目录 ────────────────┐                            │ │
│ │ 重建缩略图缓存（qlmanage -r）          ││ [~/Library/LaunchAgents] [/Library/LaunchDaemons]             │ │
│ │ 无需权限 · 下次预览时重建              ││ [/etc/hosts] [~/Library/Logs]                                  │ │
│ │ [重置]                               ││ [在 Finder 中打开]                                             │ │
│ └─────────────────────────────────────┘└───────────────────────────────────────────────────────────────┘ │
│                                                                                                   │
│ ── 其他分段（示意）─────────────────────────────────────────────────────────────────────────────── │
│ 磁盘：[存储概览 堆叠条 + 可清除/快照]   [清理建议 勾选列表 + 预计释放 15.5 GB → 移入废纸篓…]   [扫描大文件…]  │
│ 电池：[健康度环形 94% · 循环 142 · 功率 −8.4 W · 2h 趋势图 · [查看高能耗进程 →]]  （无电池 → 空状态）     │
│ 传感器：[SoC 52°C] [GPU 48°C] [SSD 41°C] [电池 33°C] [风扇 1200 RPM] [整机功耗 14.2 W]  只读 · 可用性说明   │
└───────────────────────────────────────────────────────────────────────────────────────────────────┘
```

**规格与状态**

- **分段控件**：快捷工具 / 磁盘 / 电池 / 传感器；每段带 12 pt 图标；切换用 `matchedGeometryEffect` 滑块（motion-spec §4.10）；每段内容状态（滚动位置、勾选）保留。
- **快捷工具**：`LazyVGrid(columns: [GridItem(.adaptive(minimum: 260), spacing: 16)], spacing: 16)`；`ActionCard` 高 152 pt（§6.3）；卡片头部图标底座 32 pt；元信息行：权限（`lock.shield` 需管理员 / 无图标「无需权限」）+ 上次结果（`✓ 14:12` / `✕ 14:12`）；主按钮：无需权限动作用 Primary 或 Secondary，需管理员动作用 Secondary + 锁盾（点击后走提权预确认 Sheet，不直接弹系统框）；执行中按钮变加载态；成功 Toast 带耗时，失败 Toast 不自动消失并给原因。`防休眠` 卡片含时长下拉（15 / 30 / 60 分钟 / 2 小时 / 不限）与「仅插电生效」复选框；启用后按钮变 `[结束防休眠]`（Secondary）并显示剩余时间 `mono` 读数，卡片描边升 `accent.border`（当前激活）。`重启 Finder / Dock` 类动作在按钮旁注明「窗口会短暂闪烁」；`显示隐藏文件` 显示当前状态并在切换后立即更新按钮文案。`打开常用目录` 卡片内为 Ghost 路径 Chip（`mono` 11 pt），点击在 Finder 打开。
- **磁盘**：存储概览卡：`StorageBar`（已用青实心 / 可清除 40% 青 + 斜线纹 / 可用轨道）+ 图例（已用 312 GB / 可清除 18.4 GB / 可用 182 GB / 总容量 512 GB / APFS 快照 8.2 GB）+ 说明「系统显示的可用空间包含可清除空间」；`[扫描大文件…]` 打开目标目录选择与扫描进度（确定性进度条 + 已扫描文件数），结果 Treemap 或 Top 100 列表。清理建议列表：每行复选框 + 名称 + 体积 `mono` + 安全等级徽章（安全 / 建议复核）；「Downloads 旧安装包」等默认不勾选；底部汇总条吸底：`已选 3 项 · 预计释放 15.5 GB` + `[移入废纸篓…]`（Destructive，打开确认 Sheet，列出全部路径与体积）；执行后 Toast 带「撤销」；被运行中进程锁定的缓存跳过并在结果中说明原因；无 FDA 权限时标注「已跳过 N 个受保护目录」+ `[去授权]`。
- **电池**：环形仪表（健康度 94%）+ 状态行（电源来源：电池 / AC 适配器 67 W）；指标网格（当前电量 86%、设计容量 5,200 mAh、最大容量 4,888 mAh、循环 142、健康度 94%、温度 31.5 °C、功率 −8.4 W）；2 小时电量与功耗双图（不同量纲分图）；异常高功耗时内联提示 + `[查看高能耗进程 →]`（跳转 ⌘2 按 CPU 排序）。无内置电池 → 空状态「未检测到内置电池」+ 说明「当前为交流供电模式」。
- **传感器**：网格 `adaptive(minimum: 180)` 读数卡（Readout M + 单位 + 名称 + 来源说明 tooltip）：SoC 平均 / 热点、GPU、SSD、电池、主板 / 机壳、风扇 RPM（实际 / 最大）、整机功耗；**不可用指标直接隐藏**，不显示 0 或假数据；页面底部固定「可用性说明」`InlineBanner`（info，可折叠）：列出本机芯片、已识别传感器数量、因机型 / 系统限制不可用的项（如「无风扇机型」「Apple Silicon 未公开功率拆分」）；只读，无写入控件。单位切换 °C / °F（分段小控件）。
- **空状态**：某动作不适用（如「推出外置卷」无外置卷）→ 按钮禁用 + `.help("当前没有可弹出的外置卷")`；磁盘扫描无结果 → 空状态；电池 / 传感器不可用 → 硬件不可用变体。

### 8.8 设置 Settings（⌘,）

**目标**：独立的原生 `Settings` 场景窗口（约 720 × 560 pt，最小 640 × 480），左侧 8 个标签，右侧分组表单；所有偏好即时生效并写入本地。

```
┌ ● ● ●   设置                                                                                      ┐
├──────────────┬────────────────────────────────────────────────────────────────────────────────────┤
│ 通用 ●        │ 通用                                                                               │
│ 外观          │ ┌────────────────────────────────────────────────────────────────────────────────┐ │
│ 菜单栏        │ │ 启动时            ○ 恢复上次页面    ● 打开总览                                    │ │
│ 采样与性能    │ │ 关闭主窗口        ● 保留菜单栏运行   ○ 退出应用                                   │ │
│ 权限          │ │ 全局快捷键        [⌘K 命令面板 ●]   [⌘F 页内搜索 ●]   [ ] 自定义全局热键（留空）    │ │
│ 通知          │ │ 语言              [简体中文 ▾]（English 预留）                                     │ │
│ 数据与隐私    │ └────────────────────────────────────────────────────────────────────────────────┘ │
│ 关于          │                                                                                    │
│              │ 外观                                                                               │
│              │ ┌────────────────────────────────────────────────────────────────────────────────┐ │
│              │ │ 主题              [跟随系统 ▾]   （浅色 / 深色 / 跟随系统）                        │ │
│              │ │ 强调色            ● 校准琥珀（SysBox）   ○ 跟随系统强调色                         │ │
│              │ │ 界面字号          [标准 100% ▾]   （115% / 130% / 150% / 180% / 200%）             │ │
│              │ │ 列表密度          ○ 标准 32 pt    ● 紧凑 28 pt                                    │ │
│              │ │ 代码与路径字体     [SF Mono ▾]（只读说明：系统等宽字体）                            │ │
│              │ └────────────────────────────────────────────────────────────────────────────────┘ │
│              │                                                                                    │
│              │ 菜单栏                                                                             │
│              │ ┌────────────────────────────────────────────────────────────────────────────────┐ │
│              │ │ 常驻菜单栏        [开关 ●]                                                       │ │
│              │ │ 显示指标          [CPU 使用率 ▾]   （纯图标 / CPU / 内存 / 网速 / 温度 / 电池）     │ │
│              │ │ 菜单栏面板快捷动作  [☑ 切换代理方案] [☑ 防休眠] [☑ 刷新 DNS] [☐ 显示隐藏文件]       │ │
│              │ └────────────────────────────────────────────────────────────────────────────────┘ │
└──────────────┴────────────────────────────────────────────────────────────────────────────────────┘
```

**各标签内容**

| 标签 | 分组与项 |
| :--- | :--- |
| **通用** | 启动行为（恢复上次页面 / 打开总览）；关闭主窗口行为（保留菜单栏 / 退出）；全局快捷键（`⌘K`、`⌘F` 开关；自定义全局热键默认留空，不劫持系统快捷键）；语言（简体中文 / English 预留）；默认采样口径 |
| **外观** | 主题（跟随系统 / 浅色 / 深色）；强调色（校准琥珀默认 / 跟随系统）；界面字号（六档）；列表密度（标准 / 紧凑）；图表动画（跟随减少动态效果 / 始终开启 / 始终关闭） |
| **菜单栏** | 常驻开关；显示指标（纯图标 / CPU / 内存 / 网速 / 温度 / 电池）；面板快捷动作勾选；后台采样频率（5 s 默认，PRD 6.2 驻留 ≤ 60 MB 的对应设置） |
| **采样与性能** | 进程采样间隔（0.5 / 1 / 2 s，默认 2 s）；图表时间窗（60 s / 5 min）；窗口遮挡 / 最小化时降频（开，默认）；低电量模式暂停高频采样（开，默认）；历史保留天数（7 / 14 / 30 天）；「调试模式 0.5 s」需二次确认 |
| **权限** | 管理员助手（状态 + 安装 / 重装 / 卸载）；定位服务（状态 + 打开系统设置）；完全磁盘访问（状态 + 打开系统设置）；通知权限；每项附「为什么需要」一行说明与 `[打开系统设置 ↗]` 深链（与权限与审计页共用组件） |
| **通知** | 高资源阈值通知（默认关）；CPU 阈值滑杆（50–100%，步进 5）；持续时长（30 / 60 / 120 s）；冷却时间（默认 10 分钟）；代理外部变更通知；通知权限状态 |
| **数据与隐私** | 本地数据位置 `~/Library/Application Support/SysBox/`（只读 + `[在 Finder 中显示]`）；历史数据库大小与记录数；`[清除历史趋势…]`；`[导出诊断报告…]`（脱敏预览，QT-02）；`[清除审计日志…]`；遥测：`0 个外部上报`（只读事实陈述）；`[重置所有设置…]`（Destructive Ghost + 确认） |
| **关于** | 128 pt 应用图标、`SysBox v1.0`、口号、构建号（`mono`）、版权与许可、`[检查更新…]`（仅手动触发，明确提示将连接外部接口）、`[打开开源许可]`、`[发送反馈]`（可选，明确外发） |

**规格**

- 左侧标签栏宽 176 pt，`bg.sidebarFallback` / 材质，行高 30 pt，radius 8；选中 `accent.selection` + Signal Rail 3 × 16 pt；标签 13 pt Medium；图标 14 pt。
- 右侧 `ScrollView` + 分组表单：分组标题 13 pt Semibold `text.secondary`（上方 20 pt）；组内行高 44 pt（紧凑 36）；容器 `bg.surface`，radius 12，1 pt `border.hairline`；行内左侧标题 13 pt + 可选说明 11 pt tertiary；右侧控件对齐（开关、下拉、滑杆、值）；分割线缩进 16 pt。
- 修改即时生效并写入 `UserDefaults` / 配置文件；需要重启的项（无）避免出现；危险项（清除历史、清除审计、重置设置）用 Destructive Ghost + 确认 Sheet。
- 键盘：`⌘,` 打开；`⌘W` 关闭；Tab 在控件间移动；所有行可键盘操作；VoiceOver 读标签 + 当前值 + 说明。

### 8.9 权限与审计 Access & Audit（⌘8，补充页）

**目标**：集中展示三类系统权限状态与引导，以及本地操作审计日志（GL-04）。

```
┌───────────────────────────────────────────────────────────────────────────────────────────────────┐
│ 权限与审计                          [⌘F 搜索模块 / 对象]  [导出审计日志]  [清除日志…]              │
├───────────────────────────────────────────────────────────────────────────────────────────────────┤
│ ┌─ 管理员助手（SMAppService）──────┐┌─ 定位服务 ──────────────────┐┌─ 完全磁盘访问 ────────────────┐ │
│ │ ● 已连接 · 版本 1.0.0 · XPC 校验 ✓ ││ ● 已授权（仅 Wi-Fi 模块使用）││ ▲ 未授权 · 部分目录已跳过 3 个 │ │
│ │ 用于：代理写入 / DNS / 启动项 / 强退 ││ 用于：读取 SSID / BSSID      ││ 用于：扫描 ~/Library/Mail 等   │ │
│ │ [重新安装助手]                     ││ [打开系统设置 ↗]            ││ [打开系统设置 ↗]               │ │
│ └────────────────────────────────────┘└────────────────────────────┘└────────────────────────────────┘ │
│                                                                                                   │
│ 本地操作审计日志  [全部模块 ▾] [全部结果 ▾] [最近 7 天 ▾]                                           │
│ ┌───────────────────────────────────────────────────────────────────────────────────────────────┐ │
│ │ 时间       模块    操作             目标对象                         结果     回滚              │ │
│ │ 14:31:02   代理    切换方案           Wi-Fi (en0) · 直连 → 本地抓包   成功     [回滚]            │ │
│ │ 14:28:44   启动项  禁用自启动         com.example.helper              成功     [恢复]            │ │
│ │ 14:12:10   工具    刷新 DNS 缓存      mDNSResponder                   失败     —                 │ │
│ │ 13:58:03   代理    编辑方案           公司内网 · 忽略列表              成功     [查看快照]        │ │
│ └───────────────────────────────────────────────────────────────────────────────────────────────┘ │
│ 共 128 条 · 仅保存在本机 · 追加写入 · 支持导出 Markdown / JSON（脱敏）                               │
└───────────────────────────────────────────────────────────────────────────────────────────────────┘
```

**规格与状态**

- **权限卡**（3 列 `adaptive(minimum: 240)`）：状态徽章三件套（已授权 / 未授权 / 未安装 / 版本过旧 / 需更新）；标题 + 一行「用于：…」说明；主操作按钮（安装 / 重新安装 / 打开系统设置 ↗ / 查看详情）；未授权卡描边用 `status.warning.border` 可选，不用红色（非错误）。
- **审计日志表**：列：时间（`mono` 11 pt）、模块 Chip、操作（13 pt）、目标对象（`mono` 11 pt 中间截断 + 可复制）、结果徽章（成功 / 失败 / 已回滚）、回滚动作（Link 或 Secondary 小按钮，仅可回滚项显示）。行高 36；默认按时间降序；支持搜索与过滤；空态「还没有操作记录」；底部说明条。
- **导出**：弹出 Sheet 预览 Markdown / JSON（脱敏：用户名、序列号、SSID、凭据），确认后 `NSSavePanel`。
- **清除日志**：Destructive Ghost → 确认 Sheet（不可恢复）→ 清空并 Toast。
- 权限状态变化（用户从系统设置返回）通过 `NSApplication.didBecomeActiveNotification` 刷新，不轮询。

---

## 9. 可访问性 Accessibility

> 目标：WCAG 2.2 AA；PRD 6.5 与 AC-12（键盘 + VoiceOver 走通「切代理 → 查进程 → 刷 DNS」闭环）。设计阶段即内建，不做事后补丁。

### 9.1 对比度实测表（WCAG 2.1 相对亮度公式）

**正文文字（要求 ≥ 4.5:1）**

| 前景 / 背景 | Light 比值 | Dark 比值 |
| :--- | :--- | :--- |
| `text.primary` / `bg.surface` | 16.55 ✓ | 14.85 ✓ |
| `text.primary` / `bg.canvas` | 15.15 ✓ | 16.20 ✓ |
| `text.primary` / `bg.sunken` | 13.84 ✓ | 16.97 ✓ |
| `text.secondary` / `bg.surface` | 7.25 ✓ | 7.70 ✓ |
| `text.secondary` / `bg.canvas` | 6.64 ✓ | 8.40 ✓ |
| `text.secondary` / `bg.sunken` | 6.06 ✓ | 8.79 ✓ |
| `text.tertiary` / `bg.surface` | 5.43 ✓ | 5.42 ✓ |
| `text.tertiary` / `bg.canvas` | 4.97 ✓ | 5.91 ✓ |
| `text.tertiary` / `bg.sunken` | 4.54 ✓ | 6.19 ✓ |
| `text.tertiary` / `bg.elevated` | 5.67 ✓ | 4.87 ✓ |
| `accent.text` / `bg.surface` | 5.20 ✓ | 9.04 ✓ |
| `text.onAccent` / `accent.fill` | 6.31 ✓ | 6.31 ✓ |
| `text.inverse` / `status.danger.fill` | 6.54 ✓ | — |
| 状态文字 / 对应 `status.*.bg` | 4.66–6.54 ✓ | 6.25–7.74 ✓ |

**非文本（要求 ≥ 3:1）：控件轮廓、焦点环、图表、状态点**

| 元素 | Light 比值 | Dark 比值 |
| :--- | :--- | :--- |
| `border.control` / `bg.surface` | 3.71 ✓ | 3.67 ✓ |
| `border.control` / `bg.canvas` | 3.40 ✓ | 4.00 ✓ |
| `border.control` / `bg.sunken` | 3.11 ✓ | — |
| `border.control` / `bg.elevated` | — | 3.30 ✓ |
| `focus.ring` / `bg.surface` | 5.20 ✓ | 9.04 ✓ |
| 图表序列 1–5 / `bg.surface` | 4.33–5.59 ✓ | 6.89–8.33 ✓ |
| `accent.fill`（开关开态轨道）/ `bg.surface` | 2.81（琥珀填充不作为唯一识别依据：开关另有滑块位置 + 无障碍值「开/关」；滑杆另有滑块位置 + 数值读数；聚焦环使用 5.20:1 的 `focus.ring`） | 5.77 ✓ |

> `border.hairline` 仅用于装饰性卡片描边（不承担控件识别），不要求 3:1；表单控件一律使用 `border.control`。`text.disabled` 与禁用控件不受对比度约束，但必须与可用态可辨（opacity 0.45 + 禁用光标/无 hover）。

**验证方法**：设计 QA 使用对比度计算器（或本文档数值复算）对实现中实际取色（含 `.opacity()` 叠加后的合成色）逐项复核；材质上的文字以最不利背景（材质背后最亮/最暗内容）估算。

### 9.2 不以颜色单独传达（Color independence）

- 状态徽章 = 形状/图标 + 文字 + 颜色（§7.3）；表格中的状态列不只有色点。
- 图表序列 = 颜色 + 线型（实/虚/点划）+ 标记形状；信道图 = 颜色 + 填充纹样 + 「本机」三角标记 + 文字。
- 信号等级 = 4 格柱 + 文字（优秀 / 良好 / 一般 / 较弱），不使用红绿。
- 增量 = ▲ / ▼ 箭头 + 符号（+ / −）+ 颜色。
- 选中行 = `accent.selection` 底 + Signal Rail + 文字 Semibold（三重）。
- 错误 = 图标 + 文字说明 + 边框/底色，不只染红。
- 遵循系统「区分而不依赖颜色」（`accessibilityDifferentiateWithoutColor`）：开启时在状态点/图例上额外加形状或下划线，Chip 选中加对勾（已默认内置）。

### 9.3 键盘与焦点

| 快捷键 | 动作 |
| :--- | :--- |
| `⌘1`–`⌘8` | 切换模块（总览 / 进程 / 启动项 / 代理 / Wi-Fi / 网络 / 系统工具 / 权限与审计） |
| `⌘K` | 打开命令面板；`↑↓` 选择、`↵` 执行、`Esc` 关闭 |
| `⌘F` | 聚焦页内搜索（进程 / 启动项 / 附近网络 / 审计日志） |
| `⌘R` | 刷新当前页数据 |
| `⌘,` | 打开设置；`⌘W` 关闭窗口；`⌘Q` 退出 |
| `Esc` | 关闭浮层 / 取消编辑 / 退出搜索 |
| `Tab` / `Shift+Tab` | 焦点在控件间移动（完整键盘可达，不启用全键盘控制时也要能 Tab 到所有可交互控件） |
| `Space` / `Return` | 激活聚焦控件；列表中 `Space` 快速查看（可选）；`Return` 在搜索框提交 |
| `⌘C` | 复制选中对象的关键值（PID / 路径 / IP / 地址） |

- **焦点环**：`focus.ring` 2.5 pt + 2 pt 间隙，圆角 = 控件圆角 + 3；始终可见（`focusEffectDisabled(false)` 或自绘 `sbFocusRing`），不得用 `outline: none` 式隐藏。焦点环颜色对表面 ≥ 5:1。
- **焦点顺序**：侧栏 → 工具栏 → 筛选条 → 主内容（表格行 / 卡片）→ 检查器 → 底部动作；模态打开时焦点困在模态内，`Esc` 取消后回到触发控件。
- **表格键盘**：`↑↓` 移动选中行，`Home/End` 首尾，`PageUp/PageDown` 翻页；`⌘F` 搜索后焦点在搜索框，`↓` 进入结果列表。
- **不抢焦点**：Toast 出现不夺焦点；后台数据刷新不移动焦点与滚动位置。

### 9.4 VoiceOver 标注规范

| 组件 | `accessibilityLabel` | `accessibilityValue` | `accessibilityHint` |
| :--- | :--- | :--- | :--- |
| 侧栏行 | 「总览」 | 「已选中」/「未选中」 | 「切换到总览，快捷键 ⌘1」 |
| 指标卡 | 「CPU 使用率」 | 「42.8%，较上次上升 3.1，8 核，单核基准」 | 「按下查看进程」 |
| 进程行 | 「Xcode，PID 4210」 | 「CPU 142.3%，内存 2.1 GB，网络下载 1.2 MB/s，arm64」 | 「按下查看详情」 |
| 终止按钮 | 「终止进程 Xcode」 | 「需要确认」 | 「发送 SIGTERM，允许进程保存数据」 |
| 强退按钮 | 「强制退出 Xcode」 | 「需要二次确认」 | 「发送 SIGKILL，未保存的数据将丢失」 |
| 开关 | 「启用本地抓包方案」 | 「开」/「关」 | 「切换后立即应用到 Wi-Fi 与有线网卡」 |
| 状态徽章 | 「状态：失效」 | 「目标可执行文件不存在」 | — |
| 图表 | 「最近 60 秒网络下载速率」 | 「平均 1.2 MB/s，峰值 3.4 MB/s」 | 「使用旋转转子查看数据点」（Swift Charts 自动） |
| Toast | 合并标题 + 说明 | — | 出现时播报（成功礼貌、错误 assertive） |
| 权限卡 | 「定位服务」 | 「已授权，仅 Wi-Fi 模块使用」 | — |
| 图标按钮 | 动作名称（如「刷新」） | — | 结果说明（如「重新读取当前页数据」） |

- 装饰性图标 / 分割线 / 点阵：`.accessibilityHidden(true)`。
- 表格：列头可读；行合并为单一元素；排序状态通过 `accessibilityValue`（「按 CPU 降序」）播报。
- 自定义控件（Chip、Signal Rail 行）必须带 `.accessibilityAddTraits(.isButton / .isSelected)`。
- 错误与 Toast：`AccessibilityNotification.Announcement`（`.assertive` 用于失败 / 危险，`.polite` 用于成功 / 信息）。

### 9.5 文本缩放与布局回流

- 支持 100% → 200%（六档，§3.4）；不截断关键操作文案；按钮可换行改为纵向堆叠或收进 `⋯`。
- 卡片网格自适应列数；表格行高随字号增长；侧栏宽度 +12 pt；工具栏标题过长时尾部截断，动作组优先保留主操作。
- 200% 下：检查器可改为全宽覆盖层；设置行由左右布局改为上下布局（标题在上、控件在下）；空状态文字最大宽放宽到 420 pt。
- 不使用固定 `frame(width:height:)` 包裹文字；用 `minWidth / idealWidth / maxWidth` 与 `fixedSize(horizontal: false, vertical: true)`。

### 9.6 系统辅助功能偏好

| 偏好 | SwiftUI / AppKit 读取 | 设计响应 |
| :--- | :--- | :--- |
| 减少动态效果 | `@Environment(\.accessibilityReduceMotion)` / `NSWorkspace.shared.accessibilityDisplayShouldReduceMotion` | 全部降级见 motion-spec §6：弹簧 → 交叉淡入（≤ 120 ms）；位移 / 缩放 / 视差 / 循环脉冲 / 数字滚动 / 图表描线全部移除或改为瞬时；悬停只变描边与阴影；骨架屏静态 |
| 降低透明度 | `@Environment(\.accessibilityReduceTransparency)` | 侧栏、工具栏、Toast、Popover、⌘K 面板全部改用实色回退（§4.4）；不失去层级 |
| 增强对比度 | `@Environment(\.colorSchemeContrast)` | 描边加粗、边框加深、tertiary 提升为 secondary（§2.2）；图表网格线加深到 16% |
| 区分而不依赖颜色 | `@Environment(\.accessibilityDifferentiateWithoutColor)` | Chip 选中加对勾；状态点加形状差异；图例加线型说明（默认已内置） |
| 减弱闪烁 | `accessibilityDisplayShouldReduceFlash`（如可用） | 禁止闪烁；Toast / 脉冲环不闪 |
| 低电量模式 / 窗口遮挡 | `ProcessInfo.processInfo.isLowPowerModeEnabled`、`NSWindow.occlusionState` | 暂停装饰性循环动画（采样胶囊呼吸、骨架屏微光）；采样降频（PRD 6.2） |

### 9.7 本地化与文案长度

- 首版简体中文；所有文案走 `LocalizedStringKey` / String Catalog，预留英文。英文长度按中文的 1.4 倍预留按钮与标签宽度；不把中文硬编码进图片。
- 数字、单位、时间格式使用 `FormatStyle`（`Date.FormatStyle`、`.number.precision`），不手拼字符串；单位与数值间使用不换行空格（`\u{00A0}`）。
- 文案避免缩写歧义：`CPU%` 列头在 `.help` 中说明口径；`BTM` 首次出现写全称「后台任务管理（BTM）」。

### 9.8 设计验收清单（Design QA Checklist）

> 功能验证 / 设计评审逐项打勾；任一项不通过记为设计缺陷并回写本文档或实现。

**颜色与主题**
- [ ] 全应用无紫色渐变、无彩色渐变文字、无大面积玻璃拟态；琥珀只出现在选中 / 主操作 / 开态 / 当前点。
- [ ] 浅色与深色逐页截图对照：背景、卡片、描边、文字、状态色、图表全部取自 §2 令牌，无游离 hex。
- [ ] 主按钮为琥珀底 + 墨色字（非白字）；危险实心按钮为 `#B3261E` + 白字。
- [ ] 表单控件轮廓在浅 / 深模式下均 ≥ 3:1（`border.control`）。
- [ ] 增强对比度开启后描边加粗、tertiary 提升生效。

**字体与排版**
- [ ] 所有实时数字等宽且不抖动；数值右对齐；单位比主值小 2 级且为 tertiary。
- [ ] 字号层级不超过 4 级；无 Light / Thin 字重；无小于 10 pt 的文字。
- [ ] 长路径中间截断、长名称尾部截断、按钮标签不换行；200% 字号下无裁切重叠。

**空间与组件**
- [ ] 间距全部落在 4 pt 标尺（仅允许标注的光学 ±1）；卡片圆角 12、弹窗 16、按钮 8、胶囊 full。
- [ ] 卡片 hover 仅可交互卡片有抬升 + 光晕；同屏最多 1 张处于 E2；静态指标卡不抬升。
- [ ] 按钮 press 缩放 0.97；开关为原生 `.switch` + 琥珀 tint；滑杆为原生 + 琥珀 tint。
- [ ] Toast 位置右下、最多 3 条、错误不自动消失、带动作的 hover 暂停计时。
- [ ] 破坏性确认含影响清单、目标对象、可逆性；系统关键进程终止按钮禁用并 `.help`。
- [ ] 空状态区分无数据 / 无搜索结果 / 权限缺失 / 硬件不可用 / 读取失败五类，且都有下一步。

**页面**
- [ ] 8 个页面（+ 权限与审计）线框中的区块、通道编号、状态与交互均实现；无未定义组件。
- [ ] 代理外部变更横幅、Wi-Fi 定位未授权占位、进程网速降级、无电池 / 无风扇 / 无 Wi-Fi 硬件空状态均按规格呈现。
- [ ] 启动项三种动作（临时停止 / 禁用自启动 / 移入废纸篓）文案与后果区分清晰；SIP 项只读。

**可访问性**
- [ ] 对比度：§9.1 表逐项实测通过（含材质上文字与 hover 态合成色）。
- [ ] 纯键盘走通「切代理 → 查进程 → 刷 DNS」；焦点环全程可见且顺序合理。
- [ ] VoiceOver 走通同一闭环；图标按钮、状态徽章、图表、表格行均有 label / value / hint。
- [ ] 减少动态效果：无弹簧、无位移缩放、无数字滚动、无图表描线、无循环动画（见 motion-spec §6）。
- [ ] 降低透明度：无材质残留，全部实色回退。
- [ ] 不依赖颜色：灰度截图下仍能区分运行中 / 已禁用 / 失效 / 系统锁定 / 选中 / 警告 / 失败。

**性能相关视觉**
- [ ] 进程表 > 200 行滚动 60 fps；无逐行 `.shadow()`；图表在窗口不可见时停止刷新。
- [ ] 冷启动首帧不出现骨架屏闪烁（< 400 ms 完成则不显示骨架）。

---

## 10. 交付与实现约定

### 10.1 建议文件结构

```
SysBox/
├── DesignSystem/
│   ├── DesignTokens.swift        // SBColor / SBFont / SBSpace / SBRadius / SBShadow / SBMotion 引用
│   ├── SBTypography.swift        // SBFont、SBReadout、sbOverline、文本缩放环境值
│   ├── SBTheme.swift             // 动态色、材质回退、辅助功能环境适配
│   └── Assets.xcassets/
│       ├── AppIcon.appiconset/   // 16–1024（@1x/@2x）
│       ├── AccentSelection.colorset/   // 浅/深两套选中叠加色
│       └── MenuBarIcon.imageset/ // 模板图标
├── Components/
│   ├── Buttons/                  // SBPrimaryButtonStyle / SBSecondaryButtonStyle / SBDestructiveButtonStyle / SBGhostButtonStyle / SBLinkButton
│   ├── Cards/                    // SBCard / SBMetricCard / SBActionCard / SBInteractiveCard
│   ├── Controls/                 // SBToggle（原生包装 + 脉冲环）/ SBSlider / SBSegmentedTabs / SBChip / SBTextField / SBFilterBar
│   ├── DataDisplay/              // SBTable / SBRow / SBStatusBadge / SBKeyValueRow / SBInspector
│   ├── Feedback/                 // SBToastCenter / SBToastHost / SBToastView / SBConfirmSheet / SBPrivilegeSheet / SBInlineBanner / SBEmptyState / SBSkeleton
│   └── Charts/                   // SBSparkline / SBLineChart / SBChannelChart / SBGauge / SBStorageBar
├── Shell/
│   ├── RootSplitView.swift       // NavigationSplitView + 侧栏 + 工具栏
│   ├── SidebarView.swift         // Signal Rail + matchedGeometryEffect
│   ├── ToolbarView.swift
│   ├── CommandPalette.swift      // ⌘K
│   └── MenuBarPanel.swift        // MenuBarExtra 内容
└── Features/
    ├── Overview/ Processes/ LaunchItems/ Proxy/ WiFi/ Network/ Tools/ AccessAudit/ Settings/
```

### 10.2 令牌命名对照（设计 ↔ 代码）

| 设计令牌 | Swift 符号 | 类型 |
| :--- | :--- | :--- |
| `bg.canvas` … | `SBColor.bg.canvas` … | `Color`（动态） |
| `accent.fill` / `hover` / `pressed` / `text` / `focusRing` | `SBColor.accent.*` | `Color` |
| `accent.selection` | `SBColor.accent.selection(for: colorScheme)` | `Color` |
| `status.<kind>.text / bg / border / fill` | `SBColor.status.<kind>.*` | `Color` |
| `trace.primary` … | `SBColor.trace.*` | `Color` |
| `SBFont.*` | `SBFont.*` | `Font` |
| `space.4` … | `SBSpace.s4` … | `CGFloat` |
| `radius.lg` … | `SBRadius.lg` … | `CGFloat` |
| `shadow.l1` … | `SBShadow.l1` / `.l2` / `.l3` / `.l4` / `.glow` | `[SBShadowLayer]` |
| 动效令牌 | `SBMotion.*`（见 motion-spec §2） | `Animation` / `TimeInterval` |

**SBShadow 结构建议**

```swift
struct SBShadowLayer { let color: Color; let radius: CGFloat; let x: CGFloat; let y: CGFloat }
enum SBShadow {
    static func l1(_ scheme: ColorScheme) -> [SBShadowLayer] {
        scheme == .dark
        ? [.init(color: .black.opacity(0.28), radius: 4, x: 0, y: 2)]
        : [.init(color: Color(red: 0.10, green: 0.11, blue: 0.12).opacity(0.05), radius: 2, x: 0, y: 1),
           .init(color: Color(red: 0.10, green: 0.11, blue: 0.12).opacity(0.04), radius: 6, x: 0, y: 2)]
    }
    // l2 / l3 / l4 / glow 同理，数值见 §4.5
}
extension View {
    func sbShadow(_ layers: [SBShadowLayer]) -> some View {
        layers.reduce(AnyView(self)) { view, l in
            AnyView(view.shadow(color: l.color, radius: l.radius, x: l.x, y: l.y))
        }
    }
}
```

> 性能提示：多层 `.shadow` 会触发离屏渲染；仅对卡片、浮层使用，列表行禁止。hover 动画不要对多层阴影同时插值——直接切换两套预定义阴影并配合 `scaleEffect` / `offset`（motion-spec §4.3）。

### 10.3 设计决策记录（ADR-lite）

| # | 决策 | 理由 | 放弃的方案 |
| :--- | :--- | :--- | :--- |
| D-01 | 品牌名为 **SysBox**（沿用 PRD 工作代号），中文名「系统匣」 | 团队与 PRD 已统一；词标短、可读、有「盒子/工具匣」意象 | 另起新名导致文档、Bundle ID、路径不一致 |
| D-02 | 视觉母题「精密仪表台」，暖纸白 / 石墨 + 单一校准琥珀 + 磷光青 | 面向工程师，与「系统管家」式紫蓝渐变、玻璃拟态明显区隔；暖纸 + 琥珀在浅色下温润、深色下如仪表台 | 深色霓虹、蓝色系（与系统默认蓝混同）、多色渐变 |
| D-03 | 主按钮琥珀底配**墨色字**而非白字 | 白字在 `#F2711C` 上仅 2.94:1；墨字 6.31:1，且像校准标签，形成识别特征 | 白字主按钮（对比度不达标）或加深到 `#B5470B`（失去明快感） |
| D-04 | 内容卡片用实色，不用材质 | 数据读数可读性优先；材质叠在图表上对比度不可控；材质仅留给壳层 | 全玻璃拟态卡片 |
| D-05 | 控件轮廓单独设 `border.control`（≥ 3:1），卡片描边保留 hairline | WCAG 1.4.11 要求控件边界可识别；卡片描边是装饰性分组 | 全部用 hairline（输入框边界不可辨） |
| D-06 | 开关 / 滑杆 / 分段使用原生控件 + tint，不自绘 | 保留系统键盘、VoiceOver、减少动态效果行为；降低维护成本 | 全自绘开关（动效可炫但可访问性与系统行为风险高） |
| D-07 | 功能图标全用 SF Symbols，仅品牌标 / 空状态 / 图表自绘 | 与 macOS 原生一致、包体小、自动适配粗细与无障碍 | 引入第三方图标库或位图图标 |
| D-08 | 空状态用线稿 + 点阵，不用位图插画 | 控制 DMG ≤ 25 MB；模板渲染自动适配深浅色 | 位图 / 3D 插画 |
| D-09 | 表格数值右对齐等宽，列头可排序；大表用 `NSTableView` 包装 | 符合 PRD 6.1 与活动监视器心智；性能达标 | 全部 SwiftUI `Table`（>500 行性能风险） |
| D-10 | 深色模式用暖白字 `#F2F0EA` 与石墨底，不用纯黑纯白 | 长时间盯读舒适；与浅色暖纸形成同一「纸/石墨」家族 | 纯黑 OLED 风 |
| D-11 | 动效克制：仅状态因果，无装饰循环；弹簧只用于指示器、开关脉冲、Toast | 工具类应用效率优先；PRD 性能与减少动态效果要求 | 大量弹跳、视差、滚动触发动画 |

### 10.4 与其他文档 / 角色的衔接与待确认项

| 事项 | 对接方 | 说明 |
| :--- | :--- | :--- |
| 模块命名与路由（总览 / 进程 / 启动项 / 代理 / Wi-Fi / 网络 / 系统工具 / 权限与审计 / 设置） | 架构师 | 本文档 §5.1 的 8 个侧栏项 + 设置窗口；若架构调整命名，保留 `SBModule` 枚举与图标映射 |
| 设置窗口为独立 `Settings` 场景 vs 内容区页面 | 架构师 / 开发 | 本文档按 macOS 惯例设计为独立 Settings 窗口（⌘,）；若实现为内容区页面，沿用同一左侧标签 + 右侧分组布局 |
| 强调色是否允许「跟随系统强调色」 | 产品经理 | 默认校准琥珀（品牌识别）；设置中预留「跟随系统强调色」开关，需产品确认是否保留 |
| 英文界面 | 产品经理（PRD 未决问题 7） | 本文档所有布局按 1.4× 文本膨胀预留；若首版仅中文，仍使用 String Catalog |
| AppIcon / 空状态线稿 / 菜单栏模板图标资源 | 美工 | 按 §1.6、§6.11、§7.4 规格产出；本文档只定义规格，不产出位图 |
| 动效实现与验收 | 开发 / 功能验证 | 见 [motion-spec.md](motion-spec.md) |

---

**UI Designer** · SysBox 设计系统 v1.0 · 2026-12-19 · 状态：可直接落地（Ready for developer handoff）
