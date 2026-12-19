# QA v0.8 证据包（t8）· 复跑手册

> 状态：**工具与复跑清单就绪，待实现落地**（captain 2026-12-20 指示：实现未完成前不跑最终门禁、不写
> `docs/qa-v08-report.md`）。本目录只含 QA 工具与判据，无产品代码改动。
>
> 判据来源：[v0.8 验收矩阵](../../2026-12-20-sysbox-v08-acceptance.md)（US-01…US-11 + P2-1…P2-6 + G1–G6）；
> 需求原文 [v0.8 PRD](../../2026-12-20-sysbox-v08-prd.md)。
> 基线：v0.7.0（`Resources/Info.plist` = 0.7.0 / build 3）→ 复跑必须确认版本已到 **0.8.0**。

## 后台纪律（用户 2026-12-20 约束，不可违背）

- ❌ 不 raise / 不 `set frontmost` / 不 `osascript` 激活 / 不给系统鼠标键盘发 CGEvent / 不用 cliclick。
- ✅ `open -g` 启动、`AXUIElementPerformAction(AXPress)`、AX 属性读写、`screencapture -l <CGWindowID>`。
- ✅ `CGEvent.postToPid`（定向投递，系统光标不动）**可以尝试**，但 **v0.7 已实证对本应用无效**
  （`docs/qa/v07/data/r3-key-attempts.txt`：scrollpid/keypid/clickpid 前后均 0 变化，AXPress 有效）。
  因此依赖真实滚轮/悬停/键盘/IME 的判据在后台**只能记「未验证」并给代码审查替代证据**，禁止伪造。
- 截图必须过 `shotcheck.py`；空白/黑图 → 该判据记「未验证」，**禁止前台补拍**。

## 目录

```
docs/qa/v08/
  README.md                 本文件：纪律、工具、执行顺序、命名
  checklist.md              判据复跑清单（I/A/B/C/D/E/F/G/H/J/K + P2 + G1–G6）
  harness/
    axv8/main.swift         后台 AX 工具（v07 全量 + 新增 rows/findtext/scrollpos/offset/hoverpid）
    gate.sh                 G1/G2：干净构建 → 测试 → .app → 签名 → DMG；logs/{build,test,...}.log + grep-*.txt
    shots.sh / plate.sh     `screencapture -l` 截图 + 同名 .txt 铭牌（acceptance §6.2 命名）
    shotcheck.py            截图有效性（空白/黑图 → 未验证）
    dump-pages.sh           8 页 dump + 截图（K.1/K.6 取证基底）
    timed.sh                AXPress → AX 可见变化耗时（上界，翻页/筛选）
    memcheck.sh/.py         I.1：vm_stat 同口径对照（Δ≤0.2 GB）
    amcmp.py                I.1：活动监视器同秒对照（AX 文本解析，写 data/memory-am-compare.md）
    scrollcheck.sh          A.1：进程点击 20 次 Δy=0；`axv8 offset` 给滚动值 + 首行双重佐证
    rowdiff.py              行 y 快照比对（A.1 / H.1 复用）
    hovercheck.py           B.1/B.2/B.3：hover 注入 + 10 s 采样（注入无效则判未验证）
    pagecheck.sh            C.1/E.1：每页条数断言（rows/countmatch 双口径）
    geom8.py                C.2/G.1–G.4/G.6：列数与容器内包含性
    palettetest.sh          H.1/H.2/H.4：面板滚轮/键盘（含正负对照与截图像素差旁证）
    pixdiff.py              截图区域像素差（H.4 旁证）
    diskfix.sh              J.3/J.12：挂载 DMG、符号链接、废纸篓夹具 create/verify/clean
    diskprobe/main.swift    J.3/J.4/J.5/J.12/J.13 **注入根探针**：`DiskCleanupService(roots:)` 指向 /tmp 夹具，
                            跑同一份生产代码（真实 find/du、hdiutil、trashItem）；本机 ~/Downloads readdir 阻塞时的主证据
    smoke.sh                8 页冒烟 + 进程存活 + 崩溃报告扫描
    perf4.sh                F.1/F.2：xctrace **Hitches 单仪器**（9 s）+ `axv8 scrollsteps` 滚动驱动 + PageChange signpost
    hitch.py                F：导出 `hitches` 表 → 本进程 P50/P95/P99/≥100ms/HTR（frame-lifetimes 仅参考）
    signpost.py             F/E.2/E.3：os_signpost PageChange 区间 → P95
    icons.py / headerline.py / cardpix.py / cardedges.py   v0.7 像素工具原样复用（P2-2、页头、卡边）
    selfcheck.sh            工具链自检（编译 axv8 / bash -n / py_compile / 解析器夹具 / 依赖），不构建产品
    fixtures/               解析器合成夹具（vm_stat / SysBox AX / 活动监视器 AX / rows），非产品值
  data/                     原始数据（acceptance §6.2 冻结名：memory-am-compare.md、hitch.md、
                            pagination-displayall.md、audit-500.md、disk-negative.md、frames-*.csv）
  shots/                    截图（US01-overview-1440x900-light.png 等）
  logs/                     build.log/test.log/gate-summary.txt/grep-*.txt
```

## 编译与自检

```bash
swiftc -O -o /tmp/sbaxv8 docs/qa/v08/harness/axv8/main.swift
bash docs/qa/v08/harness/selfcheck.sh          # 工具自检（不构建/不运行产品）

# J 注入根探针（编译需核心库；只构建库，不是发布门禁）
swift build -c release --target MacToolboxCore
swiftc -O -swift-version 5 -I .build/release/Modules -o /tmp/sbv08disk \
  docs/qa/v08/harness/diskprobe/main.swift .build/release/MacToolboxCore.build/*.o
/tmp/sbv08disk docs/qa/v08/data/disk-negative.md   # 夹具/挂载自动清理
```

## 工具自检记录

- `selfcheck.sh`：全部脚本 `bash -n`、Python `py_compile`、`axv8` 编译、Pillow/`xctrace`/`hdiutil` 依赖 → PASS。
- 解析器夹具：`memcheck.py` / `amcmp.py` 在合成数据上 Δ=0 PASS；`rowdiff.py` 检出 40 pt 位移。
- `axv8` 只读冒烟（对当时运行中的 **v0.7 构建**，pid=16391）：`windows / getframe / offset / rows /
  findtext / scrollpos` 全部可用，`offset` 返回 `scroll_value=0` + 首行 `-zsh，PID 27378`。
  记录见 `data/tool-smoke.txt`（**非 v0.8 证据**）。
- `hitch.py` 用真实 xctrace 导出验证（4 s 样本）：schema/`ref` 解析、ns→ms、本进程过滤、HTR/max/≥100ms 均正确。
- `axv8 scrollsteps` 实机验证：40 步 80/80 成功；`scroll_value` 0→0.975，首行 y 位移 11k pt（可驱动 F.1）。
- `diskprobe` 工具冒烟（输出到 /tmp，**非 v0.8 证据**）：对当前未提交实现 **18 条断言全 PASS**
  （挂载 DMG 命中/不可选/强行删除仍跳过、符号链接文件+目录、TOCTOU、真实 `trashItem`、白名单外真实文件、
  Deny-List 常量 8+16、不存在越界路径仍 outsideWhitelist、废纸篓不可勾选），扫描 0.84 s，夹具/挂载/废纸篓样本全部自动清理。

## 本机环境异常（必须写进报告）

- `~/Downloads` 的 **readdir 本身阻塞**：`ls -f` >8 s、`du -sh` >60 s、`python os.listdir` >60 s（2026-12-20 实测）。
  这是系统/卷层问题，不是应用代码；t12 已用 `find`/`du` 子进程硬超时兜底。
- 后果：UI 扫描的 `installers` 类别在本机**必然**「扫描超时 · 已跳过」（2.5 s 预算），
  因此 J.3/J.4/J.5/J.12 的 UI 点击路径无法取证，主证据改用 `diskprobe` 注入根探针（见 checklist US-10）。
- **裁决（captain 2026-12-20）**：接受注入根探针作为 G5/J.12 证据，报告须标注「非 UI 点击，同一生产代码 /
  真实子进程 / 真实 trashItem」；UI 显示「扫描超时已跳过」即视为正确降级。
  P2-6 四个 `--qa-*` 参数**可降级为代码审查**（未实现时按 acceptance §5 记录，K.6 矩阵以实机现状取证）。

## 复跑顺序（实现就绪后）

0. **前置**：`git log -1`、`Resources/Info.plist` 版本 = 0.8.0、工作树干净；`bash scripts/build_app.sh` 产物时间晚于最后一次实现提交；`open -g build/MacToolbox.app`；窗口 1440×900。
1. **G1/G2**：`bash docs/qa/v08/harness/gate.sh`（干净构建/测试/打包/DMG；warning=0）。
2. **证据基底**：`bash docs/qa/v08/harness/dump-pages.sh`（8 页 dump+截图）→ `smoke.sh`（冒烟/崩溃）。
3. **按页测量**（顺序见 checklist）：内存 I → 进程 A → 流量 B → 接口 C → 权限 D → 审计 E → 性能 F → 代理 G → 面板 H → 磁盘 J → 清账 K/P2。
4. **磁盘夹具**：`diskfix.sh create` → App 内扫描/删除 → `diskfix.sh verify` → `diskfix.sh clean`（**必须 clean**）。
5. **复核**：`selfcheck` 已过；`git status` 只应有 `docs/qa/v08/**` 与最终报告；写 `docs/qa-v08-report.md`（仅此一次，captain 放行后）。

## 后台不可验证项（报告必须固定标注，不得折算为 PASS）

> **裁决（captain 2026-12-20，t8 attempt 1）**：hover / 滚轮 / IME / ↑↓ / 滚动 hitch / 真实拖拽
> 若无后台行为证据，明确写「未验证（后台不可触发）」并给替代证据；**不折算 PASS，也不前台取证**。
> 其余判据照常实测。

| 判据 | 原因 | 替代证据 |
| --- | --- | --- |
| B.1/B.2/B.4/B.7 真实鼠标悬停 | 后台不能移动系统光标；postToPid 无效（v0.7 实证） | 代码审查（overlay 独立层、`allowsHitTesting(false)`、边缘钳制）+ 设计走查；`hovercheck.py` 尝试注入并如实记未验证 |
| A.5 键盘 ↑↓ 移动 | 同上（keypid 无效） | `scrollcheck.sh` 用 AXPress 覆盖点击路径；键盘逻辑代码审查（`onKeyPress` + 越界才滚动） |
| A.3/A.4 跨页跳转 | 需要命令面板执行/总览点击；AXPress 可点，但“自动翻页 + 居中滚动”依赖真实选中路径 | AXPress 执行命令项 + `axv8 offset` 前后对比（能验多少验多少） |
| F.1 真实触控板滚动 | 后台不能产生真实触控板输入 | **可测替代**：`axv8 scrollsteps` 写 AXScrollBar AXValue 步进驱动滚动（性能基线同法），报告须标注「注入滚动，非真实触控板」 |
| H.1/H.2 滚轮吞掉 | 注入无效 → 「位移=0」不可证伪 | 代码审查（NSEvent local monitor 仅面板可见时注册、`scrollIndicators(.hidden)`）+ 面板无 AXScrollBar 证据 |
| H.4/H.6 IME 候选态 | 需真实输入法前台 | 代码审查 `hasMarkedText()` 防护；H.4 用截图像素差旁证 |
| G.5 连续拖拉 | 无真实拖拽（AX 改尺寸只能跳变） | 三档 + 1920 静态几何 + 列数决策单测 |
| B.8 悬停主线程阻塞 | 依赖真实悬停 | `perf4.sh` trace 的通用阻塞统计 + 代码审查 |

## 命名规范（acceptance §6.2）

- 截图：`<项>-<页>-<WxH>-<appearance>-<state>.png`，例 `US01-overview-1440x900-light.png`、`P21-launchitems-960x700-light.png`；每张配同名 `.txt` 铭牌。
- 数据：`memory-am-compare.md`、`hitch.md`、`pagination-displayall.md`、`audit-500.md`、`disk-negative.md`、`frames-*.csv`。
- 日志：`build.log`、`test.log`、`gate-summary.txt`、`grep-*.txt`。
- 缺铭牌的截图不计入证据（K.7）。

## 已知限制

- `xctrace`：必须用 `--instrument 'Hitches'`（Blank 模板在本机 Xcode 不存在；`Animation Hitches` 模板 10 s 会写 ~10 GB）。
  导出 `/trace-toc/run[@number="1"]/data/table[@schema="hitches"]`（本进程门禁）与 `hitches-frame-lifetimes`（参考）。
- 滚动驱动实测：AXScrollBar AXValue 步进有效（`scroll_value` 0→0.975、首行 y 位移 ~11k pt）；
  `AXScrollByPage` 与 `CGEvent.postToPid` 均无效（v0.7/v0.8 两次实测）。
- 活动监视器文案随语言变化：`amcmp.py` 同时匹配中英文；仍缺项时以 `vm_stat`（同公式）为准并明示。
- `timed.sh` 是「AXPress → AX 可见变化」**上界**（含整树轮询）；内环时延以 signpost 为准（acceptance §6.4）。
- `pagecheck.sh` 的 needle 需在实现落地后按实际 AX 文案确定（首次用 `axv8 dump` 校准，见 checklist）。
- `diskfix.sh` 会在 `~/Downloads`、`~/.Trash` 制造 `qa-v08-*` 测试文件并挂载一个 8 MB DMG；验证后必须 `clean`。
