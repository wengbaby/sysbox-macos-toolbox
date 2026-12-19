# FeatureComponents 受控文件访问探针

- 时间（UTC）：`2026-12-19T11:07:20Z`
- 实现：`open(O_RDONLY|O_NOFOLLOW|O_NONBLOCK|O_CLOEXEC)` + `fstat` 校验 `S_IFREG`；软链 / FIFO / 设备 / 目录 / 超限均返回 nil。

| 场景 | 结果 | 判定 |
| --- | --- | :---: |
| 普通文本文件（正对照） | 读取 12 字符 | ✓ 通过 |
| 符号链接 → 普通文件 | nil（拒绝） | ✓ 通过 |
| FIFO（命名管道） | nil（拒绝） | ✓ 通过 |
| 字符设备 /dev/null | nil（拒绝） | ✓ 通过 |
| 目录 | nil（拒绝） | ✓ 通过 |
| 超过 maxBytes 限制 | nil（拒绝） | ✓ 通过 |
| 日志尾部：符号链接 | nil（拒绝） | ✓ 通过 |
| 日志尾部：FIFO | nil（拒绝） | ✓ 通过 |
| 日志尾部：普通文件（正对照） | 读取 12 字符 | ✓ 通过 |
