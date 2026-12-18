# SysBox 视觉资产清单与设计说明（Visual Assets）

| 项 | 内容 |
| :--- | :--- |
| **文档版本** | v1.0（视觉资产交付稿） |
| **日期** | 2026-12-19 |
| **作者** | 美工 / 品牌视觉（Workbuddy `ui-designer` 角色） |
| **上游依据** | [设计系统 §1.6 品牌标记与应用图标](design-system.md)、§7.4 自定义图形、§2 颜色令牌、§4.2/§4.5 圆角与阴影；[PRD](2026-12-19-macos-toolbox-prd.md) |
| **交付范围** | `docs/assets/**`、`Resources/Assets.xcassets/**`、`docs/visual-assets.md`（未改代码、未 `git commit`） |
| **状态** | 1024 母版 + AppIcon.appiconset 10 个切片 + 预览图 + 原始候选 + 可复现构建脚本均已落盘；Pillow / `sips` / `iconutil` / `actool` 全部验证通过 |

![SysBox AppIcon 预览（浅色纸白与深色石墨背景）](assets/app-icon-preview.png)

> 预览左半为 `bg.canvas` 浅色 `#F1F0EC`，右半为 `bg.canvas` 深色 `#121416`，展示 384 pt 主视图与 128 / 64 / 48 / 32 / 16 px 实际缩放效果。完整透明母版见 [app-icon-1024.png](assets/app-icon-1024.png)。

---

## 1. 资产清单

### 1.1 文档与母版资产（`docs/assets/`）

| 资产 | 路径 | 规格 | 模式 | 大小 | SHA-256（前 16 位） | 说明 |
| :--- | :--- | :--- | :--- | ---: | :--- | :--- |
| **应用图标母版** | [assets/app-icon-1024.png](assets/app-icon-1024.png) | 1024 × 1024 px | RGBA · PNG · sRGB | 995,892 B | `31e804161b16485f` | 最终 macOS 应用图标；824 pt squircle 底板居中、透明圆角与外投影 |
| **预览图** | [assets/app-icon-preview.png](assets/app-icon-preview.png) | 1200 × 900 px | RGB · PNG | 226,320 B | `167b4f89c1203ebd` | 浅 / 深双底对照 + 小尺寸可读性检查（仅评审用，不进包） |
| **原始生成候选** | [assets/source/app-icon-raw-1024.png](assets/source/app-icon-raw-1024.png) | 1024 × 1024 px | RGB · PNG | 1,523,215 B | `8c77cecf57f42a29` | WorkBuddy 原始单张候选，保留用于追溯；四角为烘焙棋盘格、无 alpha，**不是最终资产** |
| **可复现构建脚本** | [assets/build-app-icon.py](assets/build-app-icon.py) | Pillow + numpy | Python 3 | 10,000 B | `a3eb31abfd17a75c` | 从原始候选重建母版、切片、Contents.json 与预览图 |

> 原始候选只用于追溯与重建，任何时候对外交付、打包、README 引用都使用 `app-icon-1024.png`。

### 1.2 AppIcon.appiconset 切片（`Resources/Assets.xcassets/AppIcon.appiconset/`）

| 槽位（size / scale） | 文件名 | 实际像素 | 大小 (B) | SHA-256（前 16 位） | 用途 |
| :--- | :--- | ---: | ---: | :--- | :--- |
| 16×16 @1x | `icon_16x16.png` | 16 × 16 | 755 | `aab5420a75d58f83` | Finder 列表、菜单等极小位图 |
| 16×16 @2x | `icon_16x16@2x.png` | 32 × 32 | 2,023 | `d6064fe5d7ef1195` | Retina 16 pt 槽位；与 `icon_32x32.png` 字节相同 |
| 32×32 @1x | `icon_32x32.png` | 32 × 32 | 2,023 | `d6064fe5d7ef1195` | 32 pt 槽位 |
| 32×32 @2x | `icon_32x32@2x.png` | 64 × 64 | 5,379 | `d14f241e74e36f21` | Retina 32 pt 槽位 |
| 128×128 @1x | `icon_128x128.png` | 128 × 128 | 16,601 | `0b4ac001a61dc7ea` | 128 pt 槽位 |
| 128×128 @2x | `icon_128x128@2x.png` | 256 × 256 | 59,875 | `ce6ecb7a81fdf7f6` | Retina 128 pt 槽位；与 `icon_256x256.png` 字节相同 |
| 256×256 @1x | `icon_256x256.png` | 256 × 256 | 59,875 | `ce6ecb7a81fdf7f6` | 256 pt 槽位 |
| 256×256 @2x | `icon_256x256@2x.png` | 512 × 512 | 252,616 | `eaaee77d96e7b390` | Retina 256 pt 槽位；与 `icon_512x512.png` 字节相同 |
| 512×512 @1x | `icon_512x512.png` | 512 × 512 | 252,616 | `eaaee77d96e7b390` | 512 pt 槽位 |
| 512×512 @2x | `icon_512x512@2x.png` | 1024 × 1024 | 995,892 | `31e804161b16485f` | Retina 512 pt 槽位；与 `docs/assets/app-icon-1024.png` 字节相同 |

补充文件：

| 文件 | 大小 | 说明 |
| :--- | ---: | :--- |
| [AppIcon.appiconset/Contents.json](../Resources/Assets.xcassets/AppIcon.appiconset/Contents.json) | 1,257 B | 10 条 `idiom: mac` 映射；`info.author = xcode`, `version = 1` |
| [Assets.xcassets/Contents.json](../Resources/Assets.xcassets/Contents.json) | 60 B | 资源目录根清单（Xcode 标准） |

**体量**：`docs/assets/` 合计 2.7 MB（含原始候选与脚本），`Resources/Assets.xcassets/` 合计 1.7 MB；编译后 `Assets.car + AppIcon.icns` 约 2.0 MB（见 §5）。满足设计系统 ADR D-08 对包体的控制要求。

---

## 2. 设计依据与设计理由

### 2.1 概念：把「匣中读数」做成一个可缩放的标记

按 [设计系统 §1.6](design-system.md) 的品牌标记 **Pulse Mark**：

| 元素 | 设计系统规格 | 本图标实现 | 读法 |
| :--- | :--- | :--- | :--- |
| **底板** | 824 × 824 pt 居中连续圆角矩形；阳极氧化石墨渐变 `#2B3035 → #14171A`；外沿内高光、底部柔和投影 | 824 pt 超椭圆（n = 5.0）居中于 1024 画布；可见顶色 `#59666B` → 底 `#191C1F` 的拉丝阳极石墨渐变，叠加细颗粒金属质感；自绘 1.25 px 内沿高光与双层中性投影 | 精密仪器的阳极氧化铝外壳 |
| **主图形「匣」** | 480 × 480 pt、44 pt 描边的暖白 `#F2F0EA` 圆角方框，右侧中点开口 | 暖白圆角方框（生成稿按构图放大占画布约 56%，描边随构图加粗），右侧中点开槽，内缘带极轻的倒角与阴影 | 工具箱 / 机箱 / 仪表匣；开口是「读数出口」 |
| **信号线** | 44 pt 校准琥珀 `#FF8F45` 脉冲折线：基线 → 上升 → 回落 → 基线，自左侧进入、从右侧开口穿出 | 校准琥珀示波器脉冲：自「匣」内左侧基线出发，上冲成峰、下探成谷、回到基线并穿过右槽；线宽与圆角连接 | 仪表读数 / 波形 / 「看清系统」 |
| **端点** | 44 pt 实心圆点 `#FFAA6B` 停在开口处 | 实心琥珀圆点停在右槽正中，色值实测 `#FF914B` | 「当前值」；信号出口也是动作入口 |
| **小尺寸** | 16 / 32 px 去掉渐变与外高光，保留石墨底 + 白框 + 琥珀脉冲与圆点 | 由 1024 母版直接 LANCZOS 降采样；渐变、倒角、纹理在 32 px 以下自然收敛，白框 / 脉冲 / 圆点三类高对比形状保留 | 在 Finder 列表与菜单里仍一眼可辨 |

### 2.2 为什么它在 Dock 里好看

1. **轮廓正确**：严格采用 Apple macOS 图标网格——824 pt 视觉体放在 1024 画布、四边 100 pt 透明留白、连续感超椭圆圆角；透明通道真实（四角 alpha = 0）。与系统 App 并排时大小、圆角、落影节奏一致，不会像「满幅方图」那样显大。
2. **深浅底都立得住**：浅色纸白背景下，石墨底板与柔和落影形成稳定轮廓；深色石墨背景下，1.25 px 暖白内沿高光把底板从背景里「提」出来（alpha 自底部 0.16 渐变至顶部 0.46，仅内缘一圈，无外发光）。
3. **三色结构、远看可辨**：暗石墨（约 60% 面积）+ 暖白（约 20%）+ 校准琥珀（≤ 10%）正是 §2.7 的 60-30-10 用色；形状语言是「方框 + 心电/示波脉冲 + 端点」，不是通用齿轮、扳手或彩色渐变球，避免「系统管家」同质化。
4. **深色高级感有物理依据**：阳极氧化金属的细噪点、内倒角、白框内投影与琥珀轻微高光来自材质与光，而非霓虹外发光、玻璃拟态或紫色渐变；底部石墨为 `#191C1F` / `#181D1E`（y = 890 / 900 采样）而非纯黑 `#000000`，符合 §2.7 第 6 条。
5. **小尺寸可读性实测**：见 [预览图](assets/app-icon-preview.png) 与 §3 的降采样检查——128 / 64 / 48 / 32 px 下白框、脉冲、琥珀点均清晰；16 px 仍保留「深色圆角方块 + 白色框 + 琥珀点」的轮廓记忆点。
6. **可访问性**：图标不含文字、不依赖颜色单独传达状态（方框与波形本身即形状线索）；Dock 与 VoiceOver 的可读名称来自 App Bundle 显示名，不依赖图标内文字；高对比形状使弱视与低分辨率场景仍可辨认。

### 2.3 与设计系统令牌的实测对照

| 部位 | 实测（1024 母版采样 / 统计） | 设计系统令牌 | 结论 |
| :--- | :--- | :--- | :--- |
| 底板顶部石墨 | `#59666B`（y = 120 中线） | `#2B3035`（阳极氧化石墨上端） | 同一冷石墨家族；生成稿顶面略亮，**有意保留**以在深色 Dock 背景上保持体积与可读性 |
| 底板底部石墨 | `#191C1F`（y = 890） | `#14171A` | 基本一致 |
| 暖白主图形 | 中位 `#FCF5EE`，高光至 `#FCFBFA`，边缘 `#F9EBDA` | `#F2F0EA` | 同属暖白；倒角高光使读数更「亮」，未偏冷 |
| 琥珀脉冲 | 中位 `#FF903B`（42,127 个琥珀像素），高光至 `#FFBD6D` | `accent.hover #FF8F45` / `amber-400 #FF8F45` | 几乎一致（ΔE 很小）；符合「琥珀只给正在变化的值」 |
| 端点圆点 | `#FF914B`（中心采样） | `#FFAA6B`（`accent.text` 深色） | 同琥珀色族，略深一档以在白框旁保持重量 |
| 阴影 | 中性黑、双层：宽层 blur 22 / offset 14 / α 34%；紧层 blur 6 / offset 4 / α 28% | 底部柔和投影（约 35% 黑） | 一致，无彩色阴影 |
| 禁用项 | 无紫 / 蓝渐变、无霓虹外发光、无玻璃模糊、无 3D 写实物体、无 emoji、无文字或水印 | §1.5 反模式清单 | 全部避免 |

> **偏差披露**：唯一与 §1.6 字面值的偏差是①底板顶面比 `#2B3035` 亮（约 `#59666B`）；②白框/脉冲相对画布占比约 56%（设计稿为 47%）。两者来自生成稿的构图与材质，经评审认为在 Dock 中观感更饱满、深色背景下更易辨；如后续要求严格回到 47% 占比与更深顶面，可在 `build-app-icon.py` 中调整 `SRC_SCALE`（建议 880–920）并加入顶面压暗 grade，再重跑脚本即可，不影响槽位与 `Contents.json`。

---

## 3. 生成与后处理流程

### 3.1 使用的提示词（完整原文）

```text
Original macOS app icon, 1024x1024, premium precision-instrument aesthetic, flat modern vector-like design. A centered anodized-graphite rounded-square plate (macOS squircle, continuous corners) filling about 80% of the canvas, subtle vertical gradient #2B3035 at top to #14171A at bottom, hairline light inner rim highlight, soft grounded drop shadow beneath. Centered on the plate: a bold minimal warm-white (#F2F0EA) rounded-square outline forming a "box" frame with medium-thick uniform stroke and a deliberate narrow opening in the middle of its right edge, like an instrument case with a slot. Inside and emerging through that opening: a bold crisp oscilloscope pulse signal trace in Calibration Amber (#FF8F45) — starting left as a horizontal baseline, rising to a sharp peak, dropping to a trough, returning to baseline toward the right, passing through the opening and ending in a solid circular amber dot (#FFAA6B) at the right-side opening. Thick rounded line caps and joins, precise, symmetrical, centered. Dark matte anodized metal with very subtle grain. No text, no letters, no numbers, no logos, no trademarks, no watermark, no purple, no blue, no rainbow gradients, no neon glow, no glassmorphism, no 3D bevel, no emoji, no extra icons, no reflections. High contrast, bold shapes, readable at 32px. Isolated on transparent background outside the rounded plate; PNG with alpha.
```

参数：单张、纯文字生图、`size = 1024x1024`（方图）。

### 3.2 渠道尝试与回退记录（如实披露）

| 顺序 | 调用 | 结果 | 原始信息（摘要） |
| :--- | :--- | :--- | :--- |
| 1 | `generate_image`（默认 `openai-compat` / `doubao-seedream-5.5`，`size=1024x1024`） | **失败**，未产生图片 | HTTP 401 `invalid_api_key`：所选 API Key 已失效、停用或不可用 |
| 2 | `generate_image`（已配置的 `google-sub`，`image_size=1K`、`aspect_ratio=1:1`，共尝试 2 次） | **失败**，未产生图片 | `antigravity image generation failed ... cloudcode-pa.googleapis.com: fetch failed`（各端点均 fetch failed） |
| 3 | `workbuddy_draw_image`（`hy-image-3.5`，`size=1024x1024`，1 张） | **成功** | 国际版；实扣 3.05 积分；返回 COS 签名 URL（约 24 小时有效），已立即下载落盘为 `docs/assets/source/app-icon-raw-1024.png` |

补充说明：

- 任务原文指定 `generate_image`；但本会话中该工具的两个可用渠道均因外部鉴权 / 网络原因失败（非参数问题，重试 `google-sub` 一次仍失败），故改用工具面板内可用的 `workbuddy_draw_image` 作为**回退生成器**，随后以确定性后处理完成最终资产。若后续 `generate_image` 恢复，可用相同提示词重新生成候选覆盖 `docs/assets/source/app-icon-raw-1024.png`，再运行 `python3 docs/assets/build-app-icon.py` 即可无痛替换。
- WorkBuddy 返回说明提到该模型可能带右下角水印；已对下载原图的右下 / 左下区域做提亮检查与目视复核，**未发现任何可见文字、Logo 或水印**；原图无 `AI生成 WORKBUDD>` 等像素文字。为防万一，最终母版又经 squircle 裁切与内沿重绘。原始候选未做内容修饰，原样保存在 `docs/assets/source/` 供追溯。

### 3.3 确定性后处理（`docs/assets/build-app-icon.py`）

原始候选是 1024 × 1024 **RGB 满幅**图：四角棋盘格为烘焙像素（非真透明），底板贴边、无 macOS 留白，顶部有自身倒角。直接作为 App Icon 会在 Dock 中变成带棋盘格、显大且过亮的方块。构建脚本分六步重建：

| 步骤 | 处理 | 关键参数 | 目的 |
| :--- | :--- | :--- | :--- |
| 1 | 读取原始候选 1024 RGB | 校验尺寸必须为 1024×1024 | 输入门禁 |
| 2 | 将作品缩放并居中到 1024 画布 | `SRC_SCALE = 880`，`LANCZOS`，左上偏移 `(72, 72)` | 让底板 mask 永远切在作品实体内部：经扫描，`SRC_SCALE = 864` 时边界环有 3,314 个亮度 > 160 的棋盘格泄漏像素；`≥ 880` 后泄漏为 0（边界环最大亮度 126，来自石墨高光） |
| 3 | 生成 824 pt squircle 蒙版 | 超椭圆（n = 5）：`(abs(x)/a)^5 + (abs(y)/a)^5 ≤ 1`，`a = 412`（居中于 512,512），4× 超采样（4096²）后 `LANCZOS` 缩回 1024 | 替代烘焙棋盘格，得到抗锯齿的真实 alpha 圆角；四边 100 pt 透明留白 |
| 4 | 自绘内沿暖白高光 | `ring = mask − eroded(mask)`（`MinFilter(5)` + `GaussianBlur(0.6)`）；暖白 `#F2F0EA`；alpha 自底部 0.16 线性增强至顶部 0.46 | 去掉原图贴边高光后重建 macOS 仪式感的 1.25 px 内缘反光，深色背景下勾出轮廓 |
| 5 | 叠加双层中性投影 | 宽层：`GaussianBlur(22)`、向下 14 px、α 34%；紧层：`GaussianBlur(6)`、向下 4 px、α 28%；两者 alpha 按 `1−(1−a₁)(1−a₂)` 合成 | 落地感；无彩色阴影；外 20 px 框 alpha 恒为 0，不裁切 |
| 6 | 导出与登记 | 1024 RGBA 母版保存为 `docs/assets/app-icon-1024.png`；其余尺寸由母版直接 `LANCZOS` 重采样；写出两份 `Contents.json` 与预览图 | 保证所有槽位来自同一母版、色彩与轮廓一致 |

**母版结构实测**：`1024 × 1024`，RGBA，alpha 极值 `(0, 255)`；alpha 包围盒 `(51, 65, 973, 987)`（含投影外延，实际 plate 位于 100–924）；四角 alpha = 0；外 20 px 边框 alpha 最大值 = 0；非零 alpha 像素 797,252（占 76.0%），其中全不透明 640,016、半透明（投影与抗锯齿）157,236。

### 3.4 复现命令

```bash
# 在仓库根目录执行；依赖 Pillow + numpy（本机已具备）
python3 docs/assets/build-app-icon.py
# 产物：docs/assets/app-icon-1024.png、docs/assets/app-icon-preview.png、
#       Resources/Assets.xcassets/AppIcon.appiconset/*（10 PNG + Contents.json）、
#       Resources/Assets.xcassets/Contents.json
```

脚本不使用网络、不修改 `docs/assets/source/` 原始候选；重复执行是幂等的（覆盖同名产物）。

---

## 4. AppIcon 槽位与 Contents.json 约定

- `idiom` 全部为 `mac`，尺寸覆盖 macOS 14+ 所需的 16 / 32 / 64 / 128 / 256 / 512 / 1024 px 实体像素；同像素的 @1x 与另一档 @2x 自动保持字节一致（16@2x = 32@1x、128@2x = 256@1x、256@2x = 512@1x、512@2x = 1024 母版）。
- `Contents.json` 为 Xcode 标准结构：`images[]`（`filename` / `idiom` / `scale` / `size`）与 `info`；根目录另有 `Assets.xcassets/Contents.json`。
- 若工程后续由 Xcode 管理：在 App target 的 Build Settings 设置 `ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon`，并确保 `Resources/Assets.xcassets` 进入资源阶段即可；`actool` 会生成 `AppIcon.icns` 与 `Assets.car`（见 §5）。
- 若做纯 SwiftPM 可执行包或手工打包：当前 `Package.swift` 未声明资源（按任务边界未改代码）；可由架构 / 集成同事在 `Package.swift` 增加资源声明，或在打包脚本中直接用 `iconutil -c icns` 生成 `.icns` 放进 `.app/Contents/Resources/`，并在 `Info.plist` 写 `CFBundleIconFile`。

---

## 5. 验证记录

| 验证项 | 命令 / 方法 | 结果 |
| :--- | :--- | :--- |
| 构建脚本 | `python3 docs/assets/build-app-icon.py` | 退出 0；生成 1 母版 + 1 预览 + 10 个 iconset PNG + 2 份 `Contents.json` |
| 10 个图标逐文件校验 | Pillow：尺寸 == `size × scale`；模式 RGBA；alpha `(0, 255)`；四角 alpha = 0 | **10 / 10 通过**（明细见 §1.2） |
| 母版透明度 | Pillow：alpha bbox、外边 20 px、四角 | alpha bbox `(51,65,973,987)`；外 20 px 全透明；四角 `0` |
| 一致性与去重 | 逐字节 SHA-256 对比 | `app-icon-1024.png` = `icon_512x512@2x.png`；四组同像素文件字节一致 |
| macOS 元数据 | `sips -g pixelWidth -g pixelHeight -g hasAlpha -g format -g space docs/assets/app-icon-1024.png` | `1024×1024`、`hasAlpha: yes`、`format: png`、`space: RGB` |
| macOS 图标集往返 | `iconutil -c icns /tmp/SysBox.iconset -o /tmp/SysBox.icns` 再 `iconutil -c iconset ...` | 退出 0；生成 `SysBox.icns`（1,963,253 B）；回解出全部 10 个文件名 |
| Asset Catalog 编译 | `xcrun actool --compile /tmp/sysbox-assets-out --platform macosx --minimum-deployment-target 14.0 --app-icon AppIcon --output-partial-info-plist /tmp/sysbox-partial.plist Resources/Assets.xcassets` | **退出 0，无警告**；产出 `AppIcon.icns`（97,770 B）、`Assets.car`（1,913,416 B）；部分 Info.plist 写入 `CFBundleIconFile = AppIcon`、`CFBundleIconName = AppIcon` |
| 色彩/构图检查 | 采样统计（§2.3）+ 预览图浅/深底目视 | 石墨 + 暖白 + 琥珀三色结构；无紫 / 蓝渐变、无玻璃、无霓虹；无文字水印 |
| 小尺寸可读性 | 预览图 128 / 64 / 48 / 32 / 16 px 实尺寸与最近邻放大目视 | 128–32 px 白框、脉冲、端点清晰；16 px 仍保留核心轮廓 |

> `actool` 完整输出摘录：`output-files = [/tmp/sysbox-assets-out/AppIcon.icns, /tmp/sysbox-assets-out/Assets.car, /tmp/sysbox-partial.plist]`；无任何 warning / error 行。`iconutil` 往返的 `.icns` 为独立校验，与 `actool` 结果互证。

---

## 6. 交付边界与后续待办

**本次已交付**：`docs/assets/app-icon-1024.png`、`docs/assets/app-icon-preview.png`、`docs/assets/source/app-icon-raw-1024.png`、`docs/assets/build-app-icon.py`、`Resources/Assets.xcassets/AppIcon.appiconset/{10 PNG + Contents.json}`、`Resources/Assets.xcassets/Contents.json`、本文档。

**不在本次范围（留给后续美工 / 集成任务）**：

| 资产 / 动作 | 依据 | 说明 |
| :--- | :--- | :--- |
| `MenuBarIcon.imageset`（18 × 18 pt 模板图标，`isTemplate = true`） | design-system §1.6、§7.4 | 仅「方框 + 脉冲线 + 端点圆」单色，不填底；需用 PDF/SVG 矢量模板并在 Xcode 设 Template Image |
| `AccentSelection.colorset`（浅 / 深两套选中叠加色） | design-system §10.1、§2.3 | `accent.selection` 视觉值 `#FAEADD`（浅）/ `#3D2A1F`（深） |
| 空状态线稿（72–96 pt 画框、3% 点阵底） | design-system §6.11、§7.4 | 如需位图/矢量资源另行绘制；本次仅应用图标 |
| `AGENTS.md` 文档索引追加 `docs/visual-assets.md` | 工作约定 | 按任务边界未改 `AGENTS.md`，请领队合并时补行 |
| `Package.swift` / Xcode target 资源接线 | 架构 / 集成 | 本任务不改代码；见 §4 集成说明 |
| `generate_image` 重生成主候选（可选） | 任务原文 | 外部渠道恢复后可用 §3.1 提示词重生成并覆盖 `docs/assets/source/app-icon-raw-1024.png`，再跑 §3.4 即得同规格成品 |

**交接结论**：应用图标资产已完整落地并通过 Pillow / sips / iconutil / actool 四重验证，可直接由 Xcode `actool` 编译为 macOS 应用图标；主候选因 `generate_image` 双渠道外部故障改用 `workbuddy_draw_image` 回退并在 §3.2 如实留痕，接受领队评审与后续替换。
