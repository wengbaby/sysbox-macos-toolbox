# SysBox v0.8.2 发布说明（质量加固 Batch 2）

- 发布日期：2026-12-21
- 构建：0.8.2 / Build 6
- 基线：v0.8.1 Build 5
- 范围：PRD AU-11~AU-18（8 项 P1）；AU-19/AU-20 留 v0.9.0。

## 修复

1. **AU-11 权限结论统一**：新增 `PermissionSummary` 单一判定；侧边栏徽章、页头胶囊、总览横幅/系统状态行在 `.unknown` 下统一为「待确认」，不再一边红点一边「权限正常」。
2. **AU-12 已退出 PID 清理**：进程刷新后 `suspendedPIDs` 与当前 PID 求交；退出进程不再残留「恢复」按钮，避免 PID 复用误判。
3. **AU-13 诊断会话复用**：公网 IP / HTTPS 连通性改单一 static ephemeral `URLSession`，逐次超时走 `URLRequest.timeoutInterval`；连续 50 次无会话堆积。
4. **AU-14 刷新语义**：⌘R 只递增当前页 token，⇧⌘R 才全局刷新；`refreshAll()` 9 个域改 `async let` 并发，实测 ps/lsof 区间重叠、墙钟低于串行下限 75%。
5. **AU-15 代理回滚**：回滚审计只写 1 条；快照按 `id` 从当前栈移除，不再用旧数组覆盖，保留并发新增快照。
6. **AU-16 审计裁剪**：追加 O(1)；600 条触发一次压缩回 500；压缩用 0600 临时文件 + rename 原子替换；追加前 `fchmod 0600`；写盘移到串行 ioQueue。
7. **AU-17 测试补齐**：QuickAction 13、WiFiNaming/WiFi 失败分支 7、PublicIP 9，共 32 例新增。
8. **AU-18 死代码清理**：删除 `togglePrivilegedItem`、`deletePrivilegedItem`、`deletionNotAvailableInTransitionState`、`setStateCommand`、`defaultRouteIPv6`，零引用、零新增 warning。

## 验证

- `swift build` / release / build-tests：0 warning / 0 error
- `swift test`：**258/258**（v0.8.1 222 + 36 新增）
- QA：G1–G5 PASS；AU-11~18 全部 PASS（AU-14 ⌘R 行为、AU-17 WiFi 覆盖有附注）
- `SysBox-0.8.2.dmg`：5.3 MB，CRC32 VALID；ad-hoc 签名通过

## 已知限制

- AU-11 的 `.unknown` 真机不可构造，证据为 15 组真值表 + debug assert，无 UI 截图。
- AU-14 的 ⌘R 本身无自动化行为测试（菜单/AX 证据）；`refreshAll` 并发有区间重叠测试。
- AU-17 WiFi join/disconnect/setPower 未做真实网络测试（会断开发机 Wi-Fi），只覆盖 Naming/授权/CWError 映射。
- AU-19 三大视图拆分、AU-20 磁盘 4 根并发扫描留 v0.9.0。
