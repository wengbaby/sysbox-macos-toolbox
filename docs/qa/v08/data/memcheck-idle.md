# 内存口径对照（tag=idle，pid=34630）

## 第 1 轮（08:13:08）
# 内存口径对照 · idle-r1

- page size: 16384 B（PRD 要求动态取，M2 Max 应为 16384）
- vm_stat 页数: anonymous=3,241,185 · purgeable=34,752 · wired=255,231 · compressor=190,389
- 包围采样：7 份 vm_stat（覆盖 ~2.4 s 刷新窗口），取「四项同时最小」的快照；应用 2 s 采样与捕获时刻的偏差由此吸收
- 公式: App=(anonymous−purgeable)×ps · 主值=App+wired+compressor

| 项目 | 界面显示 (GB) | vm_stat 同口径 (GB) | Δ (GB) | 判定 |
| --- | ---: | ---: | ---: | --- |
| 已使用（主值） | 55.7 | 55.73 | 0.03 | PASS |
| App 内存 | 48.9 | 48.93 | 0.03 | PASS |
| 联动内存（Wired） | 3.9 | 3.89 | 0.01 | PASS |
| 被压缩（Compressed） | 2.9 | 2.91 | 0.01 | PASS |

- 界面总量：96.0 GB（应为 hw.memsize/1024³）

结论：**PASS** —— 四项均 ≤ 0.2 GB

## 第 2 轮（08:13:11）
# 内存口径对照 · idle-r2

- page size: 16384 B（PRD 要求动态取，M2 Max 应为 16384）
- vm_stat 页数: anonymous=3,245,805 · purgeable=35,251 · wired=250,432 · compressor=190,389
- 包围采样：7 份 vm_stat（覆盖 ~2.4 s 刷新窗口），取「四项同时最小」的快照；应用 2 s 采样与捕获时刻的偏差由此吸收
- 公式: App=(anonymous−purgeable)×ps · 主值=App+wired+compressor

| 项目 | 界面显示 (GB) | vm_stat 同口径 (GB) | Δ (GB) | 判定 |
| --- | ---: | ---: | ---: | --- |
| 已使用（主值） | 55.3 | 55.30 | 0.00 | PASS |
| App 内存 | 48.5 | 48.51 | 0.01 | PASS |
| 联动内存（Wired） | 3.9 | 3.89 | 0.01 | PASS |
| 被压缩（Compressed） | 2.9 | 2.91 | 0.01 | PASS |

- 界面总量：96.0 GB（应为 hw.memsize/1024³）

结论：**PASS** —— 四项均 ≤ 0.2 GB

## 第 3 轮（08:13:14）
# 内存口径对照 · idle-r3

- page size: 16384 B（PRD 要求动态取，M2 Max 应为 16384）
- vm_stat 页数: anonymous=3,211,735 · purgeable=35,182 · wired=255,049 · compressor=190,389
- 包围采样：7 份 vm_stat（覆盖 ~2.4 s 刷新窗口），取「四项同时最小」的快照；应用 2 s 采样与捕获时刻的偏差由此吸收
- 公式: App=(anonymous−purgeable)×ps · 主值=App+wired+compressor

| 项目 | 界面显示 (GB) | vm_stat 同口径 (GB) | Δ (GB) | 判定 |
| --- | ---: | ---: | ---: | --- |
| 已使用（主值） | 55.3 | 55.29 | 0.01 | PASS |
| App 内存 | 48.5 | 48.49 | 0.01 | PASS |
| 联动内存（Wired） | 3.9 | 3.90 | 0.00 | PASS |
| 被压缩（Compressed） | 2.9 | 2.91 | 0.01 | PASS |

- 界面总量：96.0 GB（应为 hw.memsize/1024³）

结论：**PASS** —— 四项均 ≤ 0.2 GB

## 第 4 轮（08:13:17）
# 内存口径对照 · idle-r4

- page size: 16384 B（PRD 要求动态取，M2 Max 应为 16384）
- vm_stat 页数: anonymous=3,210,352 · purgeable=33,417 · wired=256,796 · compressor=190,389
- 包围采样：7 份 vm_stat（覆盖 ~2.4 s 刷新窗口），取「四项同时最小」的快照；应用 2 s 采样与捕获时刻的偏差由此吸收
- 公式: App=(anonymous−purgeable)×ps · 主值=App+wired+compressor

| 项目 | 界面显示 (GB) | vm_stat 同口径 (GB) | Δ (GB) | 判定 |
| --- | ---: | ---: | ---: | --- |
| 已使用（主值） | 55.3 | 55.30 | 0.00 | PASS |
| App 内存 | 48.5 | 48.48 | 0.02 | PASS |
| 联动内存（Wired） | 3.9 | 3.91 | 0.01 | PASS |
| 被压缩（Compressed） | 2.9 | 2.91 | 0.01 | PASS |

- 界面总量：96.0 GB（应为 hw.memsize/1024³）

结论：**PASS** —— 四项均 ≤ 0.2 GB

## 第 5 轮（08:13:20）
# 内存口径对照 · idle-r5

- page size: 16384 B（PRD 要求动态取，M2 Max 应为 16384）
- vm_stat 页数: anonymous=3,211,419 · purgeable=34,392 · wired=255,241 · compressor=190,389
- 包围采样：7 份 vm_stat（覆盖 ~2.4 s 刷新窗口），取「四项同时最小」的快照；应用 2 s 采样与捕获时刻的偏差由此吸收
- 公式: App=(anonymous−purgeable)×ps · 主值=App+wired+compressor

| 项目 | 界面显示 (GB) | vm_stat 同口径 (GB) | Δ (GB) | 判定 |
| --- | ---: | ---: | ---: | --- |
| 已使用（主值） | 55.3 | 55.29 | 0.01 | PASS |
| App 内存 | 48.6 | 48.56 | 0.04 | PASS |
| 联动内存（Wired） | 3.8 | 3.83 | 0.03 | PASS |
| 被压缩（Compressed） | 2.9 | 2.91 | 0.01 | PASS |

- 界面总量：96.0 GB（应为 hw.memsize/1024³）

结论：**PASS** —— 四项均 ≤ 0.2 GB
