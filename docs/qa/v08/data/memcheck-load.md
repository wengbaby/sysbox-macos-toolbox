
## 第 1 轮（08:01:01）
# 内存口径对照 · load-r1

- page size: 16384 B（PRD 要求动态取，M2 Max 应为 16384）
- vm_stat 页数: anonymous=3,455,126 · purgeable=32,286 · wired=255,599 · compressor=190,710
- 包围采样：7 份 vm_stat（覆盖 ~2.4 s 刷新窗口），取「四项同时最小」的快照；应用 2 s 采样与捕获时刻的偏差由此吸收
- 公式: App=(anonymous−purgeable)×ps · 主值=App+wired+compressor

| 项目 | 界面显示 (GB) | vm_stat 同口径 (GB) | Δ (GB) | 判定 |
| --- | ---: | ---: | ---: | --- |
| 已使用（主值） | 59.0 | 59.04 | 0.04 | PASS |
| App 内存 | 52.2 | 52.23 | 0.03 | PASS |
| 联动内存（Wired） | 3.9 | 3.90 | 0.00 | PASS |
| 被压缩（Compressed） | 2.9 | 2.91 | 0.01 | PASS |

- 界面总量：96.0 GB（应为 hw.memsize/1024³）

结论：**PASS** —— 四项均 ≤ 0.2 GB

## 第 2 轮（08:01:04）
# 内存口径对照 · load-r2

- page size: 16384 B（PRD 要求动态取，M2 Max 应为 16384）
- vm_stat 页数: anonymous=3,441,386 · purgeable=33,901 · wired=304,427 · compressor=190,710
- 包围采样：7 份 vm_stat（覆盖 ~2.4 s 刷新窗口），取「四项同时最小」的快照；应用 2 s 采样与捕获时刻的偏差由此吸收
- 公式: App=(anonymous−purgeable)×ps · 主值=App+wired+compressor

| 项目 | 界面显示 (GB) | vm_stat 同口径 (GB) | Δ (GB) | 判定 |
| --- | ---: | ---: | ---: | --- |
| 已使用（主值） | 59.6 | 59.57 | 0.03 | PASS |
| App 内存 | 52.0 | 51.99 | 0.01 | PASS |
| 联动内存（Wired） | 4.7 | 4.67 | 0.03 | PASS |
| 被压缩（Compressed） | 2.9 | 2.91 | 0.01 | PASS |

- 界面总量：96.0 GB（应为 hw.memsize/1024³）

结论：**PASS** —— 四项均 ≤ 0.2 GB

## 第 3 轮（08:01:07）
# 内存口径对照 · load-r3

- page size: 16384 B（PRD 要求动态取，M2 Max 应为 16384）
- vm_stat 页数: anonymous=3,444,717 · purgeable=32,701 · wired=301,057 · compressor=190,710
- 包围采样：7 份 vm_stat（覆盖 ~2.4 s 刷新窗口），取「四项同时最小」的快照；应用 2 s 采样与捕获时刻的偏差由此吸收
- 公式: App=(anonymous−purgeable)×ps · 主值=App+wired+compressor

| 项目 | 界面显示 (GB) | vm_stat 同口径 (GB) | Δ (GB) | 判定 |
| --- | ---: | ---: | ---: | --- |
| 已使用（主值） | 59.6 | 59.57 | 0.03 | PASS |
| App 内存 | 52.1 | 52.06 | 0.04 | PASS |
| 联动内存（Wired） | 4.6 | 4.59 | 0.01 | PASS |
| 被压缩（Compressed） | 2.9 | 2.91 | 0.01 | PASS |

- 界面总量：96.0 GB（应为 hw.memsize/1024³）

结论：**PASS** —— 四项均 ≤ 0.2 GB

## 第 4 轮（08:01:10）
# 内存口径对照 · load-r4

- page size: 16384 B（PRD 要求动态取，M2 Max 应为 16384）
- vm_stat 页数: anonymous=3,441,122 · purgeable=33,857 · wired=304,045 · compressor=190,710
- 包围采样：7 份 vm_stat（覆盖 ~2.4 s 刷新窗口），取「四项同时最小」的快照；应用 2 s 采样与捕获时刻的偏差由此吸收
- 公式: App=(anonymous−purgeable)×ps · 主值=App+wired+compressor

| 项目 | 界面显示 (GB) | vm_stat 同口径 (GB) | Δ (GB) | 判定 |
| --- | ---: | ---: | ---: | --- |
| 已使用（主值） | 59.5 | 59.54 | 0.04 | PASS |
| App 内存 | 52.0 | 51.99 | 0.01 | PASS |
| 联动内存（Wired） | 4.6 | 4.64 | 0.04 | PASS |
| 被压缩（Compressed） | 2.9 | 2.91 | 0.01 | PASS |

- 界面总量：96.0 GB（应为 hw.memsize/1024³）

结论：**PASS** —— 四项均 ≤ 0.2 GB

## 第 5 轮（08:01:13）
# 内存口径对照 · load-r5

- page size: 16384 B（PRD 要求动态取，M2 Max 应为 16384）
- vm_stat 页数: anonymous=3,423,220 · purgeable=32,621 · wired=251,923 · compressor=190,710
- 包围采样：7 份 vm_stat（覆盖 ~2.4 s 刷新窗口），取「四项同时最小」的快照；应用 2 s 采样与捕获时刻的偏差由此吸收
- 公式: App=(anonymous−purgeable)×ps · 主值=App+wired+compressor

| 项目 | 界面显示 (GB) | vm_stat 同口径 (GB) | Δ (GB) | 判定 |
| --- | ---: | ---: | ---: | --- |
| 已使用（主值） | 58.6 | 58.61 | 0.01 | PASS |
| App 内存 | 51.8 | 51.81 | 0.01 | PASS |
| 联动内存（Wired） | 3.9 | 3.89 | 0.01 | PASS |
| 被压缩（Compressed） | 2.9 | 2.91 | 0.01 | PASS |

- 界面总量：96.0 GB（应为 hw.memsize/1024³）

结论：**PASS** —— 四项均 ≤ 0.2 GB

## 第 6 轮（08:01:16）
# 内存口径对照 · load-r6

- page size: 16384 B（PRD 要求动态取，M2 Max 应为 16384）
- vm_stat 页数: anonymous=3,412,816 · purgeable=32,295 · wired=257,086 · compressor=190,710
- 包围采样：7 份 vm_stat（覆盖 ~2.4 s 刷新窗口），取「四项同时最小」的快照；应用 2 s 采样与捕获时刻的偏差由此吸收
- 公式: App=(anonymous−purgeable)×ps · 主值=App+wired+compressor

| 项目 | 界面显示 (GB) | vm_stat 同口径 (GB) | Δ (GB) | 判定 |
| --- | ---: | ---: | ---: | --- |
| 已使用（主值） | 58.4 | 58.42 | 0.02 | PASS |
| App 内存 | 51.6 | 51.58 | 0.02 | PASS |
| 联动内存（Wired） | 3.9 | 3.92 | 0.02 | PASS |
| 被压缩（Compressed） | 2.9 | 2.91 | 0.01 | PASS |

- 界面总量：96.0 GB（应为 hw.memsize/1024³）

结论：**PASS** —— 四项均 ≤ 0.2 GB

## 第 7 轮（08:01:19）
# 内存口径对照 · load-r7

- page size: 16384 B（PRD 要求动态取，M2 Max 应为 16384）
- vm_stat 页数: anonymous=3,416,080 · purgeable=33,310 · wired=260,103 · compressor=190,710
- 包围采样：7 份 vm_stat（覆盖 ~2.4 s 刷新窗口），取「四项同时最小」的快照；应用 2 s 采样与捕获时刻的偏差由此吸收
- 公式: App=(anonymous−purgeable)×ps · 主值=App+wired+compressor

| 项目 | 界面显示 (GB) | vm_stat 同口径 (GB) | Δ (GB) | 判定 |
| --- | ---: | ---: | ---: | --- |
| 已使用（主值） | 58.3 | 58.29 | 0.01 | PASS |
| App 内存 | 51.4 | 51.45 | 0.05 | PASS |
| 联动内存（Wired） | 4.0 | 3.93 | 0.07 | PASS |
| 被压缩（Compressed） | 2.9 | 2.91 | 0.01 | PASS |

- 界面总量：96.0 GB（应为 hw.memsize/1024³）

结论：**PASS** —— 四项均 ≤ 0.2 GB

## 第 8 轮（08:01:22）
# 内存口径对照 · load-r8

- page size: 16384 B（PRD 要求动态取，M2 Max 应为 16384）
- vm_stat 页数: anonymous=3,403,518 · purgeable=33,322 · wired=255,136 · compressor=190,710
- 包围采样：7 份 vm_stat（覆盖 ~2.4 s 刷新窗口），取「四项同时最小」的快照；应用 2 s 采样与捕获时刻的偏差由此吸收
- 公式: App=(anonymous−purgeable)×ps · 主值=App+wired+compressor

| 项目 | 界面显示 (GB) | vm_stat 同口径 (GB) | Δ (GB) | 判定 |
| --- | ---: | ---: | ---: | --- |
| 已使用（主值） | 58.2 | 58.23 | 0.03 | PASS |
| App 内存 | 51.4 | 51.43 | 0.03 | PASS |
| 联动内存（Wired） | 3.9 | 3.89 | 0.01 | PASS |
| 被压缩（Compressed） | 2.9 | 2.91 | 0.01 | PASS |

- 界面总量：96.0 GB（应为 hw.memsize/1024³）

结论：**PASS** —— 四项均 ≤ 0.2 GB

## 第 9 轮（08:01:25）
# 内存口径对照 · load-r9

- page size: 16384 B（PRD 要求动态取，M2 Max 应为 16384）
- vm_stat 页数: anonymous=3,415,435 · purgeable=32,640 · wired=252,951 · compressor=190,709
- 包围采样：7 份 vm_stat（覆盖 ~2.4 s 刷新窗口），取「四项同时最小」的快照；应用 2 s 采样与捕获时刻的偏差由此吸收
- 公式: App=(anonymous−purgeable)×ps · 主值=App+wired+compressor

| 项目 | 界面显示 (GB) | vm_stat 同口径 (GB) | Δ (GB) | 判定 |
| --- | ---: | ---: | ---: | --- |
| 已使用（主值） | 58.3 | 58.34 | 0.04 | PASS |
| App 内存 | 51.5 | 51.53 | 0.03 | PASS |
| 联动内存（Wired） | 3.9 | 3.90 | 0.00 | PASS |
| 被压缩（Compressed） | 2.9 | 2.91 | 0.01 | PASS |

- 界面总量：96.0 GB（应为 hw.memsize/1024³）

结论：**PASS** —— 四项均 ≤ 0.2 GB

## 第 10 轮（08:01:28）
# 内存口径对照 · load-r10

- page size: 16384 B（PRD 要求动态取，M2 Max 应为 16384）
- vm_stat 页数: anonymous=3,409,228 · purgeable=31,697 · wired=258,002 · compressor=190,709
- 包围采样：7 份 vm_stat（覆盖 ~2.4 s 刷新窗口），取「四项同时最小」的快照；应用 2 s 采样与捕获时刻的偏差由此吸收
- 公式: App=(anonymous−purgeable)×ps · 主值=App+wired+compressor

| 项目 | 界面显示 (GB) | vm_stat 同口径 (GB) | Δ (GB) | 判定 |
| --- | ---: | ---: | ---: | --- |
| 已使用（主值） | 58.4 | 58.38 | 0.02 | PASS |
| App 内存 | 51.6 | 51.62 | 0.02 | PASS |
| 联动内存（Wired） | 3.8 | 3.85 | 0.05 | PASS |
| 被压缩（Compressed） | 2.9 | 2.91 | 0.01 | PASS |

- 界面总量：96.0 GB（应为 hw.memsize/1024³）

结论：**PASS** —— 四项均 ≤ 0.2 GB
