# 滚动 commit（Hitches updates，8.33 ms 预算）

方法：9 s xctrace Hitches + axv8 scrollsteps（AXScrollBar 步进）；bad=Brown+Red 帧；bad ratio 仅记录不设门禁。

| 场景 | commit 帧 | P50 | P95 | P99 | max | bad(Brown+Red) | commit HTR | 总hitch | ≥100ms |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
{"label": "进程", "hitches_process_filter_fallback": true, "window_s": 9.0, "hitch": {"n": 43, "p50": 8.33, "p95": 25.0, "p99": 125.0, "max": 125.0, "over_100": 1, "sum_ms": 541.7}, "commit": {"n": 969, "p50": 2.65, "p95": 8.32, "p99": 10.59, "max": 99.25, "colors": {"Green": 328, "Red": 20, "Brown": 314, "Purple": 307}, "bad": 334, "bad_ratio": 0.345, "commit_htr_ms_per_s": 13.41}, "frames": {"n": 1005, "p50": 23.89, "p95": 29.76, "p99": 40.18, "max": 158.46}}
| 进程 | 969 | 2.65 | 8.32 | 10.59 | 99.25 | 334 (34%) | 13.4 | 43 | 1 |
{"label": "启动项", "hitches_process_filter_fallback": true, "window_s": 9.0, "hitch": {"n": 67, "p50": 16.67, "p95": 91.67, "p99": 108.33, "max": 108.34, "over_100": 3, "sum_ms": 1508.3}, "commit": {"n": 870, "p50": 0.87, "p95": 13.5, "p99": 30.02, "max": 39.49, "colors": {"Brown": 281, "Green": 279, "Purple": 268, "Red": 42}, "bad": 323, "bad_ratio": 0.371, "commit_htr_ms_per_s": 59.91}, "frames": {"n": 991, "p50": 24.31, "p95": 34.09, "p99": 56.35, "max": 147.08}}
| 启动项 | 870 | 0.87 | 13.5 | 30.02 | 39.49 | 323 (37%) | 59.9 | 67 | 3 |
{"label": "网络", "hitches_process_filter_fallback": true, "window_s": 9.0, "hitch": {"n": 52, "p50": 8.33, "p95": 33.33, "p99": 41.67, "max": 125.0, "over_100": 1, "sum_ms": 741.7}, "commit": {"n": 654, "p50": 0.05, "p95": 6.34, "p99": 11.58, "max": 107.94, "colors": {"Brown": 226, "Purple": 213, "Green": 210, "Red": 5}, "bad": 231, "bad_ratio": 0.353, "commit_htr_ms_per_s": 14.09}, "frames": {"n": 1013, "p50": 18.7, "p95": 30.71, "p99": 40.93, "max": 144.49}}
| 网络 | 654 | 0.05 | 6.34 | 11.58 | 107.94 | 231 (35%) | 14.1 | 52 | 1 |
{"label": "权限与审计", "hitches_process_filter_fallback": true, "window_s": 9.0, "hitch": {"n": 28, "p50": 8.33, "p95": 83.33, "p99": 91.67, "max": 91.67, "over_100": 0, "sum_ms": 466.7}, "commit": {"n": 845, "p50": 0.86, "p95": 6.78, "p99": 17.12, "max": 25.56, "colors": {"Purple": 294, "Green": 266, "Brown": 280, "Red": 5}, "bad": 285, "bad_ratio": 0.337, "commit_htr_ms_per_s": 7.41}, "frames": {"n": 952, "p50": 24.53, "p95": 29.42, "p99": 41.37, "max": 150.36}}
| 权限与审计 | 845 | 0.86 | 6.78 | 17.12 | 25.56 | 285 (34%) | 7.4 | 28 | 0 |
{"label": "t29-ifaces", "hitches_process_filter_fallback": true, "window_s": 9.0, "hitch": {"n": 26, "p50": 8.33, "p95": 33.33, "p99": 33.34, "max": 33.34, "over_100": 0, "sum_ms": 308.3}, "commit": {"n": 751, "p50": 0.06, "p95": 5.0, "p99": 9.77, "max": 71.51, "colors": {"Purple": 244, "Brown": 255, "Green": 248, "Red": 4}, "bad": 259, "bad_ratio": 0.345, "commit_htr_ms_per_s": 8.62}, "frames": {"n": 1082, "p50": 18.45, "p95": 27.33, "p99": 31.8, "max": 143.13}}
| t29-ifaces | 751 | 0.06 | 5.0 | 9.77 | 71.51 | 259 (34%) | 8.6 | 26 | 0 |
{"label": "t29-ifaces2", "hitches_process_filter_fallback": true, "window_s": 9.0, "hitch": {"n": 24, "p50": 8.33, "p95": 25.0, "p99": 41.67, "max": 41.67, "over_100": 0, "sum_ms": 283.3}, "commit": {"n": 766, "p50": 0.06, "p95": 4.4, "p99": 5.49, "max": 23.88, "colors": {"Purple": 258, "Green": 262, "Brown": 243, "Red": 3}, "bad": 246, "bad_ratio": 0.321, "commit_htr_ms_per_s": 1.73}, "frames": {"n": 1082, "p50": 18.17, "p95": 27.51, "p99": 31.8, "max": 152.11}}
| t29-ifaces2 | 766 | 0.06 | 4.4 | 5.49 | 23.88 | 246 (32%) | 1.7 | 24 | 0 |
