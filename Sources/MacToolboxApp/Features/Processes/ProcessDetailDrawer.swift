// ProcessDetailDrawer.swift — 进程检查器（右侧 344 pt 抽屉：身份 / 历史 / 网络 / 路径 / 动作）。
// AU-19a 纯结构拆分：代码逐字来自 ProcessesView.swift，行为/视觉/文案未改。

import SwiftUI
import MacToolboxCore

extension ProcessesView {
    // MARK: - 检查器

    var inspectorColumn: some View {
        inspector
            .frame(width: 344)
            .frame(maxHeight: .infinity, alignment: .top)
            .background(SBColor.bg.surface)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(SBColor.border.hairline, lineWidth: 1))
            .shadow(color: Color.black.opacity(0.18), radius: 24, x: -6, y: 0)
    }

    @ViewBuilder private var inspector: some View {
        VStack(spacing: 0) {
            if let sample = inspectorSample {
                inspectorHeader(sample, exited: isStaleSelection)
                Rectangle().fill(SBColor.border.hairline).frame(height: 1)
                ScrollView {
                    VStack(alignment: .leading, spacing: SBSpace.s4) {
                        identitySection(sample)
                        Rectangle().fill(SBColor.border.hairline).frame(height: 1)
                        historySection(sample)
                        Rectangle().fill(SBColor.border.hairline).frame(height: 1)
                        networkSection(sample)
                        Rectangle().fill(SBColor.border.hairline).frame(height: 1)
                        pathSection(sample)
                    }
                    .padding(SBSpace.s5)
                }
                Rectangle().fill(SBColor.border.hairline).frame(height: 1)
                actionsSection(sample, exited: isStaleSelection)
            } else {
                SBEmptyState(kind: .noData, title: "选择一个进程查看详情",
                             message: selectedPID != nil ? "该进程已退出，列表会在下次采样时更新。" : "点击左侧任意行，查看身份、启动路径、端口与可执行的处置动作。")
                    .frame(maxHeight: .infinity)
            }
        }
        .background(SBColor.bg.surface)
    }

    /// 选中进程已退出时保留最后一次快照只读展示（A.7）：列表不跳，处置按钮禁用。
    private var inspectorSample: ProcessSample? {
        if let selected { return selected }
        return selectedPID == nil ? nil : lastSelectedSnapshot
    }

    private var isStaleSelection: Bool { selectedPID != nil && selected == nil }

    private func inspectorHeader(_ sample: ProcessSample, exited: Bool) -> some View {
        HStack(alignment: .top, spacing: SBSpace.s2_5) {
            Image(systemName: sbProcessSymbol(for: sample.name, hasBundle: sample.appBundlePath != nil))
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(SBColor.text.secondary)
                .frame(width: 28, height: 28)
                .background(SBColor.bg.sunken, in: RoundedRectangle(cornerRadius: SBRadius.sm, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(sample.name)
                    .font(SBFont.section)
                    .foregroundStyle(SBColor.text.primary)
                    .lineLimit(2)
                    .truncationMode(.tail)
                HStack(spacing: SBSpace.s1_5) {
                    Text(verbatim: "PID \(sample.pid)")
                        .font(SBFont.monoS)
                        .foregroundStyle(SBColor.text.secondary)
                    if exited {
                        SBStatusBadge(text: "进程已退出（PID \(sample.pid)）", kind: .warning,
                                      systemImage: "exclamationmark.triangle.fill", compact: true)
                        Text("以下为最后一次快照，只读")
                            .font(SBFont.caption)
                            .foregroundStyle(SBColor.text.tertiary)
                    }
                    if store.suspendedPIDs.contains(sample.pid) {
                        SBStatusBadge(text: "已挂起", kind: .info, systemImage: "pause.fill", compact: true)
                    }
                    if sample.isProtected {
                        SBStatusBadge(text: "受保护", kind: .neutral, systemImage: "lock.fill", compact: true)
                    } else if !sample.isOwnedByCurrentUser {
                        SBStatusBadge(text: "他用户 / root", kind: .warning, systemImage: "exclamationmark.triangle.fill", compact: true)
                    }
                }
            }
            Spacer(minLength: SBSpace.s2)
            Button {
                inspectorShown = false
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(SBColor.text.secondary)
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.cancelAction)   // Esc 关闭（与启动项抽屉一致）
            .help("关闭（Esc）")
            .accessibilityLabel("关闭检查器")
        }
        .padding(SBSpace.s5)
    }

    private func sectionTitle(_ index: String, _ title: String) -> some View {
        SBOverlineText(text: "\(index) · \(title)")
    }

    private func identitySection(_ sample: ProcessSample) -> some View {
        VStack(alignment: .leading, spacing: SBSpace.s2_5) {
            sectionTitle("01", "身份")
            SBKVRow(label: "父进程", value: "PID \(sample.parentPID)")
            SBKVRow(label: "用户", value: "\(sample.user)（UID \(sample.uid)）")
            SBKVRow(label: "属主", value: sample.isOwnedByCurrentUser ? "当前用户" : "其他用户 / root")
            SBKVRow(label: "架构", value: sample.architectureSummary)
            SBKVRow(label: "CPU 口径", value: "\(store.cpuBasis.displayName)：\(SBFormat.percent(displayedCPU(sample)))")
            SBKVRow(label: "线程数", value: sample.threadCount.map { "\($0)" } ?? "—（无权限读取）")
            SBKVRow(label: "启动时间", value: sample.startTime.map { SBFormat.time($0) } ?? "—（无权限读取）")
            SBKVRow(label: "常驻内存", value: SBFormat.bytes(Double(sample.memoryBytes)))
            SBKVRow(label: "Footprint", value: sample.footprintBytes.map { SBFormat.bytes(Double($0)) } ?? "—（不可读）")
            if sample.isProtected, let reason = sample.protectionReason {
                Label(reason, systemImage: "lock.fill")
                    .font(SBFont.caption)
                    .foregroundStyle(SBColor.text.tertiary)
                    .padding(.top, 2)
            }
        }
    }

    private func historySection(_ sample: ProcessSample) -> some View {
        let history = cpuHistory[sample.pid] ?? []
        return VStack(alignment: .leading, spacing: SBSpace.s2_5) {
            sectionTitle("02", "近 60 秒")
            if history.count >= 2 {
                // 固定纵轴（0 到至少 100%）并保留 30 个采样槽：少量点靠右排列，避免 min-max 拉伸成断崖。
                SBSparkline(values: history, height: 36, valueRange: 0...historyCeiling(history), capacity: 30)
            } else {
                Text("等待至少 2 次采样后绘制曲线。")
                    .font(SBFont.caption)
                    .foregroundStyle(SBColor.text.tertiary)
                    .frame(height: 36, alignment: .center)
            }
            HStack {
                Text("CPU \(SBFormat.percent(displayedCPU(sample))) · 采样 \(history.count) 点" + (history.count < 4 ? " · 采样不足，暂不判断趋势" : ""))
                    .font(SBFont.caption)
                    .foregroundStyle(SBColor.text.tertiary)
                    .monospacedDigit()
                Spacer()
                Text("内存 \(SBFormat.bytes(Double(sample.memoryBytes)))")
                    .font(SBFont.caption)
                    .foregroundStyle(SBColor.text.tertiary)
                    .monospacedDigit()
            }
        }
    }

    private func historyCeiling(_ history: [Double]) -> Double {
        let peak = history.max() ?? 0
        guard peak > 100 else { return 100 }
        return ceil(peak / 10) * 10
    }

    private func networkSection(_ sample: ProcessSample) -> some View {
        let ports = store.portBindings.filter { $0.pid == sample.pid }
        return VStack(alignment: .leading, spacing: SBSpace.s2_5) {
            sectionTitle("03", "网络与端口")
            if let rate = store.processNetworkRates[sample.pid] {
                SBKVRow(label: "实时吞吐", value: "↓ \(SBFormat.rate(rate.bytesInPerSecond)) · ↑ \(SBFormat.rate(rate.bytesOutPerSecond))")
            } else if let reason = store.perProcessNetwork.unavailableReason {
                SBKVRow(label: "实时吞吐", value: "—（\(reason)）", valueColor: SBColor.text.tertiary)
            } else {
                SBKVRow(label: "实时吞吐", value: "—（当前用户不可见或暂无活动）", valueColor: SBColor.text.tertiary)
            }
            if ports.isEmpty {
                Text("未发现该进程的监听端口（lsof 仅当前可见范围）。")
                    .font(SBFont.caption)
                    .foregroundStyle(SBColor.text.tertiary)
            } else {
                ForEach(ports) { port in
                    HStack(spacing: SBSpace.s2) {
                        Text(verbatim: "\(port.protocolName) :\(port.port)")
                            .font(SBFont.monoM)
                            .foregroundStyle(SBColor.text.primary)
                        Text(port.address)
                            .font(SBFont.caption)
                            .foregroundStyle(SBColor.text.tertiary)
                            .lineLimit(1)
                        Spacer()
                        SBLinkButton(title: "网络页 →") {
                            app.openNetwork(tab: .connections, portFilter: "\(port.port)")
                        }
                    }
                    .frame(height: 24)
                }
            }
        }
    }

    private func pathSection(_ sample: ProcessSample) -> some View {
        VStack(alignment: .leading, spacing: SBSpace.s2_5) {
            HStack {
                sectionTitle("04", "可执行文件")
                Spacer()
                SBLinkButton(title: "复制路径") { copyWithToast(sample.commandPath, what: "路径") }
            }
            SBWell {
                Text(sample.commandPath.isEmpty ? "—" : sample.commandPath)
                    .font(SBFont.monoM)
                    .foregroundStyle(SBColor.text.primary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Text("核心层仅提供可执行文件路径；不读取环境变量明文。")
                .font(SBFont.caption)
                .foregroundStyle(SBColor.text.tertiary)
        }
    }

    private func actionsSection(_ sample: ProcessSample, exited: Bool) -> some View {
        let protected = sample.isProtected || exited
        let helpText = exited ? "进程已退出（PID \(sample.pid)），以下快照只读" : (sample.protectionReason ?? "受系统保护，无法终止或挂起")
        let suspended = store.suspendedPIDs.contains(sample.pid)
        return VStack(alignment: .leading, spacing: SBSpace.s2_5) {
            HStack(spacing: SBSpace.s2) {
                SBButton(title: suspended ? "恢复" : "挂起",
                         systemImage: suspended ? "play.fill" : "pause.fill",
                         kind: .secondary, size: .small,
                         isEnabled: !protected,
                         help: protected ? helpText : (suspended ? "发送 SIGCONT 恢复进程（可逆）" : "发送 SIGSTOP 暂停进程（可恢复）")) {
                    if suspended {
                        sbRun { _ = await store.resumeProcess(sample) }
                    } else {
                        askSuspend(sample)
                    }
                }
                SBButton(title: "在 Finder 中显示", systemImage: "folder", kind: .ghost, size: .small) {
                    store.revealProcessInFinder(sample)
                }
                SBButton(title: "复制 PID", systemImage: "doc.on.doc", kind: .ghost, size: .small) {
                    copyWithToast("\(sample.pid)", what: "PID")
                }
            }
            Rectangle().fill(SBColor.status.danger.border).frame(height: 1).padding(.top, SBSpace.s1)
            SBOverlineText(text: "危险操作", color: SBColor.status.danger.text)
            HStack(spacing: SBSpace.s2) {
                SBButton(title: "终止（SIGTERM）", systemImage: "stop.fill", kind: .secondary, size: .small,
                         isEnabled: !protected, help: protected ? helpText : "发送 SIGTERM，允许进程保存数据后退出") {
                    askTerminate(sample, force: false)
                }
                SBButton(title: "强制退出…", systemImage: "xmark.octagon.fill", kind: .destructiveGhost, size: .small,
                         isEnabled: !protected, help: protected ? helpText : "发送 SIGKILL，未保存的数据将丢失（需二次确认）") {
                    askTerminate(sample, force: true)
                }
                Spacer(minLength: 0)
            }
            if protected {
                Text("\(helpText)。仅允许查看与复制信息。")
                    .font(SBFont.caption)
                    .foregroundStyle(SBColor.text.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            } else if !sample.isOwnedByCurrentUser {
                Text("该进程属于其他用户 / root：执行前将调用系统授权，每次授权，不缓存凭据。")
                    .font(SBFont.caption)
                    .foregroundStyle(SBColor.text.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(SBSpace.s5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(SBColor.bg.surface)
    }
}
