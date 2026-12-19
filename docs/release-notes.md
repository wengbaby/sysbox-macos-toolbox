# SysBox v0.6.0 发布说明

- 发布日期：2026-12-19
- 构建：`build/MacToolbox.app` / `dist/SysBox-0.6.0.dmg`
- 签名：ad-hoc（本地运行）；正式分发需 Developer ID + 公证
- 最低系统：macOS 14.0

## 亮点

1. **原生 SwiftUI 系统工具箱**：总览、进程、启动项、系统代理、Wi-Fi、网络、系统工具、权限与审计 8 个模块。
2. **真实数据、明确降级**：1,000+ 进程与架构；947+ 启动项逐条状态；代理与 `scutil` 对账；Wi-Fi 指标与系统一致；每进程网速不可用显示「—」。
3. **性能重构**：前台 CPU 从 29–44% 降至总览 2.65% / 进程 4.83%；遮挡 0.03%；Footprint 111MB。
4. **设计和动效**：精密仪表台视觉、Signal Rail、⌘K 命令面板、Toast 堆叠、减少动态效果降级。
5. **安全基线**：命令参数数组、白名单、注入拒绝、无静默提权、写操作回读/回滚、审计日志。

## 验证

- `swift build`：0 warning
- `swift test`：71/71
- `scripts/build_app.sh`：0，签名校验通过
- QA 复验：Release Gate 解除（D-01/D-02/D-03/D-04/D-05/D-06/D-07 关闭）
- 设计复核：见 `docs/design-review-rerun.md`

## 已知限制

见 README「已知限制（v0.6.0）」与 `docs/qa-rerun-report.md` 遗留项。
