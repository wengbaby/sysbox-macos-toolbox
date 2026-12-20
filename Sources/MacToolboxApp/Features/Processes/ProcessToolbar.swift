// ProcessToolbar.swift — 进程列表壳：二级头筛选 chips / CPU 口径 / 搜索 / 刷新。
// AU-19.1 纯结构移动：代码逐字来自 ProcessesView.swift，行为/视觉/文案未改。

import SwiftUI
import MacToolboxCore

extension ProcessesView {
    // MARK: - 筛选条

    /// 二级头（44 pt）：左侧筛选 chips，右侧 CPU 口径 + 搜索 + 刷新（统一组件 SBPageSubheader）。
    /// 960 窗 chips 区只有约 350 pt（右侧口径选择器 + 搜索 + 刷新占 ~322 pt）：窄表隐藏计数，
    /// 保住「全部 / 仅我的 / 高 CPU / Rosetta」标题不被截成「…」（P2-3 的连带清账）。
    private func chipCount(_ value: Int) -> Int? { tableWidth >= 800 ? value : nil }

    func subheader(ownedCount: Int, highCount: Int) -> some View {
        SBPageSubheader {
            SBChip(title: "全部", count: chipCount(store.processSummary.totalCount), isSelected: !store.processOnlyOwned && !highCPUOnly && store.processArchitectureFilter == nil) {
                store.processOnlyOwned = false
                highCPUOnly = false
                store.processArchitectureFilter = nil
            }
            SBChip(title: "仅我的", count: chipCount(ownedCount), isSelected: store.processOnlyOwned) {
                store.processOnlyOwned.toggle()
                if store.processOnlyOwned && highCPUOnly { highCPUOnly = false }
            }
            SBChip(title: "高 CPU", count: chipCount(highCount), isSelected: highCPUOnly,
                   help: "\(highCPUChipTitle)：阈值按当前 CPU 口径换算，单核基准 20% = 整机 \(String(format: "%.1f", 20.0 / Double(max(1, store.logicalCPUCount))))%") {
                highCPUOnly.toggle()
                if highCPUOnly { store.processOnlyOwned = false }
            }
            SBChip(title: "Rosetta", count: chipCount(rosettaCount), isSelected: store.processArchitectureFilter == .x86_64,
                   help: "仅显示在 Apple Silicon 上以 Rosetta 2 运行的 x86_64 进程（核心层按实际运行架构识别）") {
                store.processArchitectureFilter = (store.processArchitectureFilter == .x86_64) ? nil : .x86_64
            }
        } right: {
            Picker("CPU 口径", selection: Binding(get: { store.cpuBasis }, set: { store.cpuBasis = $0 })) {
                ForEach(CPUBasis.allCases, id: \.self) { Text($0.displayName).tag($0) }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .frame(width: 104)
            .help("CPU 口径：单核基准 100% = 占满 1 个核心（可超 100%）；整机归一化 0–100%（除以 \(max(1, store.logicalCPUCount)) 个逻辑核心）")
            SBSearchField(placeholder: "搜索名称 / PID / 用户", text: searchBinding, width: 190, focusTrigger: focusSearchFlag) {
                focusSearchFlag = false
            }
            networkSamplingStatus
            SBIconButton(systemImage: "arrow.clockwise", label: "刷新进程", help: "重新采样进程列表（⌘R）") {
                sbRun {
                    await store.refreshProcesses()
                }
                samplePerProcessNetwork()
            }
        }
    }
}
