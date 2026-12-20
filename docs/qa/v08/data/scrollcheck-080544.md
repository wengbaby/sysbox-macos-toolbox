# 进程点击不跳滚（P0-2）· pid=22877 runs=20 2026-12-20 08:05:46

| # | 行 | y_before | y_after | Δy | 检查器 |
| ---: | --- | ---: | ---: | ---: | --- |
| 1 | launchd，PID 1 | 402 | 402 | 0 | 1 |
| 2 | logd，PID 329 | 434 | 434 | 0 | 1 |
| 3 | smd，PID 330 | 466 | 466 | 0 | 1 |
| 4 | UserEventAgent，PID 331 | 498 | 498 | 0 | 1 |
| 5 | fseventsd，PID 333 | 530 | 530 | 0 | 1 |
| 6 | mediaremoted，PID 334 | 562 | 562 | 0 | 1 |
| 7 | systemstats，PID 337 | 594 | 594 | 0 | 1 |
| 8 | accessoryupdaterd，PID 339 | 626 | 626 | 0 | 1 |
| 9 | uarpassetmanagerd，PID 340 | 658 | 658 | 0 | 1 |
| 10 | configd，PID 341 | 690 | 690 | 0 | 1 |
| 11 | endpointsecurityd，PID 342 | 722 | 722 | 0 | 1 |
| 12 | powerd，PID 343 | 754 | 754 | 0 | 1 |
| 13 | IOMFB_bics_daemon，PID 344 | 786 | 786 | 0 | 1 |
| 14 | amfid，PID 346 | 818 | 818 | 0 | 1 |
| 15 | remoted，PID 348 | 850 | 850 | 0 | 1 |
| 16 | keybagd，PID 350 | 882 | 882 | 0 | 1 |
| 17 | softwareupdated，PID 351 | 914 | 914 | 0 | 1 |
| 18 | corespeechd_system，PID 352 | 946 | 946 | 0 | 1 |
| 19 | watchdogd，PID 354 | 978 | 978 | 0 | 1 |
| 20 | mds，PID 358 | 1010 | 1010 | 0 | 1 |

## 汇总

- 点击次数：20（不同行，含检查器打开/切换）
- max |Δy| = **0 pt**（判据 = 0 pt）
- 检查器打开证据（「关闭检查器」命中次数累计）：20
- 判定：**PASS**

> 真实鼠标点按在后台不可触达（v0.7 已证 postToPid 无效）；AXPress 走同一 select() 路径，作为等价证据。
