// accuracy10s/main.swift — v0.7 QA：**10s 对齐平均** CPU 口径复核（不属产品代码）。
//
// 背景：C8 的 `top -l 2` 第二段是 1s 区间，与应用 2s 采样窗口错位，单点会抖动
//       （F-01 两轮 mean 5.88/6.49pp，而同窗口 host tick 仅 ≈2.1pp）。领队裁定改用 10s 对齐平均：
//         应用侧：连续 5 个 2s 样本（refreshSystemCPU 每 2s 一次）取均值
//         top 侧 ：`top -l 11 -s 1`，丢弃首帧（开机以来均值），取后 10 点均值
//         host  ：同窗口 tick 增量（交叉验证公式，非完全独立）
//       判据：|应用均值 − top 均值| ≤ 5pp（单点抖动不再作为 FAIL）。
//
// 编译：
//   swift build -c release --target MacToolboxCore
//   swiftc -O -swift-version 5 -I .build/release/Modules -o /tmp/sbv7avg10 \
//     docs/qa/v07/harness/accuracy10s/main.swift .build/release/MacToolboxCore.build/*.o
// 运行：
//   /tmp/sbv7avg10 idle 2      # 空载 2 轮
//   /tmp/sbv7avg10 medium 2    # 中载 2 轮（脚本外加 6×yes 负载）

import Foundation
import Darwin
import MacToolboxCore

func shellOut(_ path: String, _ args: [String]) -> String {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: path)
    p.arguments = args
    let pipe = Pipe()
    p.standardOutput = pipe
    p.standardError = FileHandle.nullDevice
    do { try p.run() } catch { return "" }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return String(data: data, encoding: .utf8) ?? ""
}

func hostTicks() -> (busy: UInt64, total: UInt64)? {
    var info = host_cpu_load_info()
    var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.size / MemoryLayout<integer_t>.size)
    let kr = withUnsafeMutablePointer(to: &info) { ptr in
        ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
            host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
        }
    }
    guard kr == KERN_SUCCESS else { return nil }
    let busy = UInt64(info.cpu_ticks.0) + UInt64(info.cpu_ticks.1) + UInt64(info.cpu_ticks.3)
    let idle = UInt64(info.cpu_ticks.2)
    return (busy, busy + idle)
}

/// 启动 `top -l 11 -s 1`（约 10s），返回句柄。
func startTop10() -> (Process, Pipe) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/top")
    p.arguments = ["-l", "11", "-n", "0", "-s", "1"]
    let pipe = Pipe()
    p.standardOutput = pipe
    p.standardError = FileHandle.nullDevice
    try? p.run()
    return (p, pipe)
}

/// 取 top 后 10 点的忙碌均值（丢弃首帧 = 开机以来均值）。
func collectTop10(_ job: (Process, Pipe)) -> (mean: Double, samples: [Double])? {
    let data = job.1.fileHandleForReading.readDataToEndOfFile()
    job.0.waitUntilExit()
    let out = String(data: data, encoding: .utf8) ?? ""
    var samples: [Double] = []
    for line in out.split(separator: "\n") where line.hasPrefix("CPU usage:") {
        func pct(_ label: String) -> Double {
            guard let r = line.range(of: label) else { return 0 }
            return Double(line[line.startIndex..<r.lowerBound].split(separator: " ").last?.replacingOccurrences(of: "%", with: "") ?? "") ?? 0
        }
        samples.append(pct("user") + pct("sys"))
    }
    guard samples.count >= 2 else { return nil }
    let window = Array(samples.dropFirst())   // 去掉首帧
    return (window.reduce(0, +) / Double(window.count), window)
}

func fmt(_ v: Double) -> String { String(format: "%.2f", v) }

@MainActor
func run() async {
    let label = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "idle"
    let rounds = CommandLine.arguments.count > 2 ? (Int(CommandLine.arguments[2]) ?? 2) : 2
    let store = ToolboxStore.shared

    store.refreshSystemCPU()   // 预热：建立 tick 基线
    try? await Task.sleep(nanoseconds: 2_200_000_000)

    var lines = ["# CPU 10s 对齐平均复核（v0.7 QA；领队 F-01 判定方法）",
                 "",
                 "- 负载场景：**\(label)**，轮数 \(rounds)",
                 "- 应用侧：连续 5 个 2s 样本（`refreshSystemCPU()`）取均值 = 10s 平均",
                 "- top 侧：`top -l 11 -n 0 -s 1` 丢弃首帧，后 10 点均值（10s 平均）",
                 "- host：同窗口 tick 增量（公式交叉验证，与 app 同源、非完全独立）",
                 "- 判据：|应用均值 − top 均值| ≤ 5pp",
                 "",
                 "| 轮 | 应用 5 样本（%，2s/点） | 应用 10s 均值 | top 10 点均值 | Δ(top) pp | host tick 10s | Δ(tick) pp |",
                 "| ---: | --- | ---: | ---: | ---: | ---: | ---: |"]

    var deltas: [Double] = []
    for r in 1...rounds {
        let t0 = hostTicks()
        let topJob = startTop10()
        var samples: [Double] = []
        for _ in 1...5 {
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            store.refreshSystemCPU()
            store.refreshSystemMemory()
            samples.append(store.systemCPUPercent ?? .nan)
        }
        let t1 = hostTicks()
        let appMean = samples.reduce(0, +) / Double(samples.count)
        let top = collectTop10(topJob)
        var tickMean = Double.nan
        if let a = t0, let b = t1 {
            let db = Double(b.busy &- a.busy), dt = Double(b.total &- a.total)
            tickMean = dt > 0 ? db / dt * 100 : .nan
        }
        let topMean = top?.mean ?? .nan
        let dTop = abs(appMean - topMean)
        let dTick = abs(appMean - tickMean)
        deltas.append(dTop)
        let detail = samples.map { fmt($0) }.joined(separator: " / ")
        let topDetail = (top?.samples ?? []).map { fmt($0) }.joined(separator: " / ")
        lines.append("| \(r) | \(detail) | \(fmt(appMean)) | \(fmt(topMean)) | **\(fmt(dTop))** | \(fmt(tickMean)) | \(fmt(dTick)) |")
        lines.append("")
        lines.append("  第 \(r) 轮 top 10 点明细：\(topDetail)")
        lines.append("")
    }

    let mean = deltas.reduce(0, +) / Double(max(1, deltas.count))
    lines.append("## 汇总")
    lines.append("")
    lines.append("- Δ(top) 10s 平均：mean = **\(fmt(mean)) pp**，max = \(fmt(deltas.max() ?? .nan)) pp")
    lines.append("- 判据（|Δ| ≤5pp）：**\(mean <= 5 ? "PASS" : "FAIL")**")
    let text = lines.joined(separator: "\n")
    print(text)
    try? text.write(toFile: "/tmp/sbv7avg10-\(label).md", atomically: true, encoding: .utf8)
}

await run()
