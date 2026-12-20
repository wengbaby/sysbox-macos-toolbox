# SysBox v0.8.1 发布说明（质量加固 Batch 1）

- 发布日期：2026-12-20
- 构建：0.8.1 / Build 5
- 基线：v0.8.0 Build 4
- 范围：PRD `docs/2026-12-20-sysbox-v081-prd.md` 的 AU-01~AU-10（全部 P0）；AU-11~AU-20 延后到 v0.8.2/v0.9。

## 修复

1. **AU-01 审计截断**：>4MB 日志从 UTF-8 字符中间切断时不再静默清空；只丢弃真正不完整的首行，保留尾部有效记录。
2. **AU-02 提权 mv 边界**：目标父目录必须是规范化后的当前用户 `~/.Trash` 根；拒绝他人废纸篓、子目录、软链、`..`。
3. **AU-03 超时回滚**：代理/DNS 批处理超时先尝试恢复写前快照；错误文案与审计记录回滚结果。
4. **AU-04 同名 plist**：批量删除 `/Library` 同名 Agents/Daemons 时生成唯一废纸篓目标名（时间戳 + 短 UUID）；移除共享 DateFormatter。
5. **AU-05 扫描取消**：取消信号通过 Core `DiskScanControl` 桥接到 detached 枚举；跳过计数覆盖 errorHandler 与 resourceValues 异常；取消后 ≤100ms 停止遍历。
6. **AU-06 软链 du**：`du` 输出路径先规范化再匹配，软链 DerivedData/Caches 不再显示 0。
7. **AU-07 WiFi 主线程**：join/disconnect/setPower 判定全部进入 CoreWLANSession；授权状态读缓存，避免 @MainActor 同步 XPC。
8. **AU-08 假设置/温度**：移除菜单栏 CPU、菜单栏吞吐、历史保留天数 3 个无效控件与字段（旧 JSON 仍可解码）；传感器/电池统一 `SensorFormatting`，随设置显示 °C/°F。
9. **AU-09 批量代理**：多服务异构配置改为一次提权批处理；取消零变更、失败统一回滚、批量结果单条 Toast。
10. **AU-10 子进程执行器**：去掉 10ms 忙等与 25ms 固定等待；terminationHandler + 管道排空；>2MB 输出不再静默截断，`outputTruncated` 可观测。

## 验证

- `swift build` / `swift build --build-tests`：0 warning / 0 error
- `swift test`：**222/222**（188 基线 + 34 新增）
- `SysBox-0.8.1.dmg`：5.3 MB，`hdiutil verify` VALID；ad-hoc 签名通过
- QA：G1/G2/G3/G4/G5 PASS，89 条判据 **72 通过 / 11 部分 / 6 未取证**
- 设计复核：**pass（P0=0 / P1=0）**，P2=3 / P3=2

## 未取证 / 已知口径

- AU05.2/.7/.9 扫描取消的后台停止/进度观测、AU07.5/.7/.8 真机主线程/TSan、AU10.6 200 次计时：后台环境无法完整取证，未折算 PASS。
- AU08.5 电池页温度来自 IOKit（87.1°F）与传感器页 SMC（89.6°F）数据源不同，格式一致但数值不必相同。
- AU05.6 文案保持「跳过 N 个无权限目录」（captain 裁决），Core 注释写「条目」，语义以 UI 文案为准。
- AU-11~AU-20（权限徽章、PID 缓存、URLSession、⌘R 并发、审计裁剪、死代码、视图拆分、磁盘并发扫描）延后。
