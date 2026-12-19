// accuracy/main.swift — v0.6 CPU / 内存 / 传感器探针（QA 只读，不属于产品代码）
//
// 目的：连续 N 点（默认 10、间隔 2s）采集「应用显示口径」并与系统工具**同窗口**对照：
//   CPU 真值①= 与采样窗口重叠的 `top -l 3 -s 1` 最近两个 1s 区间均值（top 在 sleep 前启动，窗口对齐）
//   CPU 真值②= 进程内 host_statistics(HOST_CPU_LOAD_INFO) tick 增量（与产品同源）
//   内存真值 = `vm_stat` 的 active + wired + compressor（× page size），采样前后各读一次取均值
// 传感器：打印 store.sensors 的真实读数与不可用原因（C 段证据）。
//
// 编译（先 `swift build -c release --target MacToolboxCore`，再）：
//   swiftc -O -swift-version 5 -I .build/release/Modules -o /tmp/sbv6acc \
//     docs/qa/v07/harness/accuracy/main.swift .build/release/MacToolboxCore.build/*.o
// 运行：
//   /tmp/sbv6acc 10 | tee docs/qa/v07/data/accuracy-10pt.md

import Foundation
import Darwin
import MacToolboxCore

func shell(_ path: String, _ args: [String]) -> String {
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

/// 整机 CPU tick（与产品同源：HOST_CPU_LOAD_INFO）。
func hostCPUTicks() -> (busy: UInt64, total: UInt64)? {
    var info = host_cpu_load_info()
    var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.size / MemoryLayout<integer_t>.size)
    let kr = withUnsafeMutablePointer(to: &info) { ptr in
        ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
            host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
        }
    }
    guard kr == KERN_SUCCESS else { return nil }
    let user = UInt64(info.cpu_ticks.0)
    let system = UInt64(info.cpu_ticks.1)
    let idle = UInt64(info.cpu_ticks.2)
    let nice = UInt64(info.cpu_ticks.3)
    return (user + system + nice, user + system + nice + idle)
}

/// 启动 top（C8 冻结口径：`top -l 2 -n 0 -s 1`，取第二段 1s 区间），返回进程句柄。
func startTop() -> (Process, Pipe) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/top")
    p.arguments = ["-l", "2", "-n", "0", "-s", "1"]
    let pipe = Pipe()
    p.standardOutput = pipe
    p.standardError = FileHandle.nullDevice
    try? p.run()
    return (p, pipe)
}

/// 取 top 第二段的忙碌值（user+sys）。首行是自开机均值，必须丢弃。
func collectTop(_ job: (Process, Pipe)) -> (mean: Double, samples: [Double])? {
    let data = job.1.fileHandleForReading.readDataToEndOfFile()
    job.0.waitUntilExit()
    let out = String(data: data, encoding: .utf8) ?? ""
    var samples: [Double] = []
    for line in out.split(separator: "\n") where line.hasPrefix("CPU usage:") {
        func pct(_ label: String) -> Double {
            guard let r = line.range(of: label) else { return 0 }
            return Double(line[line.startIndex..<r.lowerBound].split(separator: " ").last?.replacingOccurrences(of: "%", with: "") ?? "") ?? 0
        }
        // 第一个 CPU usage 行是自开机以来的均值，丢弃；保留后两个 1s 区间。
        samples.append(pct("user") + pct("sys"))
    }
    guard samples.count >= 2, let seg = samples.last else { return nil }
    return (seg, [seg])
}

/// vm_stat：active + wired + compressor（字节）。
func vmStatUsed() -> (used: UInt64, detail: String)? {
    let out = shell("/usr/bin/vm_stat", [])
    var pageSize: UInt64 = 0
    if let r = out.range(of: "page size of ") {
        pageSize = UInt64(out[r.upperBound...].prefix { $0.isNumber }) ?? 0
    }
    func pages(_ key: String) -> UInt64 {
        for line in out.split(separator: "\n") where line.hasPrefix(key) {
            return UInt64(line.filter { $0.isNumber }) ?? 0
        }
        return 0
    }
    guard pageSize > 0 else { return nil }
    let active = pages("Pages active:")
    let wired = pages("Pages wired down:")
    let compressor = pages("Pages occupied by compressor:")
    return (pageSize * (active + wired + compressor),
            "active=\(active) wired=\(wired) compressor=\(compressor) page=\(pageSize)")
}

func gb(_ bytes: UInt64) -> String { String(format: "%.2f", Double(bytes) / 1_073_741_824) }
func rel(_ a: Double, _ b: Double) -> Double { b == 0 ? 0 : (a - b) / b * 100 }

func sysctl(_ key: String) -> String {
    shell("/usr/sbin/sysctl", ["-n", key]).trimmingCharacters(in: .whitespacesAndNewlines)
}

@MainActor
func run() async {
    let points = Int(CommandLine.arguments.dropFirst().first ?? "10") ?? 10
    let store = ToolboxStore.shared

    // 预热：SystemCPUReader 首次调用只建立 tick 基线；ProcessSampler 也需要上一轮基线。
    store.refreshSystemCPU()
    store.refreshSystemMemory()
    await store.refreshProcesses()
    await store.refreshSensors()
    try? await Task.sleep(nanoseconds: 1_500_000_000)

    var lines: [String] = []
    lines.append("# CPU / 内存 / 传感器 10 点对照（v0.7 QA，C8 口径）")
    lines.append("")
    lines.append("- 时间：`\(ISO8601DateFormatter().string(from: Date()))`")
    lines.append("- 宿主：\(sysctl("hw.model"))（\(sysctl("machdep.cpu.brand_string"))），逻辑核 \(store.logicalCPUCount)，物理内存 \(gb(ProcessInfo.processInfo.physicalMemory)) GB")
    lines.append("- 采样：\(points) 点 × 2s；每点 `refreshSystemCPU()` + `refreshSystemMemory()` + `refreshProcesses()`")
    lines.append("- 窗口对齐：top 在 sleep 前启动（冻结口径 `top -l 2 -n 0 -s 1`，取第二段 1s 区间，即 C8），与宿主 2s 采样窗口重叠；vm_stat 采样前后各读一次取均值；host tick 增量与产品同源、作独立交叉核对")
    lines.append("")
    lines.append("| # | 应用 CPU% | top 第二段% | host tick% | Δ(top) pp | 应用 used GB | vm_stat 均值 GB | Δ% | 旧口径 CPU% / 内存 GB |")
    lines.append("| ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | --- |")

    var cpuErrTop: [Double] = []
    var cpuAbsTop: [Double] = []
    var cpuErrTick: [Double] = []
    var memErrs: [Double] = []

    for i in 1...points {
        let t0 = hostCPUTicks()
        let topJob = startTop()
        let vm0 = vmStatUsed()

        try? await Task.sleep(nanoseconds: 2_000_000_000)

        store.refreshSystemCPU()
        store.refreshSystemMemory()
        let top = collectTop(topJob)
        let vm1 = vmStatUsed()
        await store.refreshProcesses()
        let t1 = hostCPUTicks()

        let appCPU = store.systemCPUPercent ?? .nan
        let appMemUsed = UInt64(max(0, store.systemMemoryUsedBytes ?? 0))
        let legacyCPU = store.processSummary.totalCPUPercent / Double(max(1, store.logicalCPUCount))
        let legacyMem = store.processSummary.totalMemoryBytes

        var tickCPU = Double.nan
        if let t0, let t1 {
            let db = Double(t1.busy &- t0.busy), dt = Double(t1.total &- t0.total)
            tickCPU = dt > 0 ? db / dt * 100 : .nan
        }
        let vmMean: UInt64? = {
            switch (vm0, vm1) {
            case let (a?, b?): return (a.used + b.used) / 2
            case let (a?, nil): return a.used
            case let (nil, b?): return b.used
            default: return nil
            }
        }()

        if let top, appCPU.isFinite {
            cpuErrTop.append(abs(rel(appCPU, top.mean)))
            cpuAbsTop.append(abs(appCPU - top.mean))
        }
        if tickCPU.isFinite, appCPU.isFinite { cpuErrTick.append(abs(rel(appCPU, tickCPU))) }
        let memErr = vmMean.map { abs(rel(Double(appMemUsed), Double($0))) } ?? .nan
        if memErr.isFinite { memErrs.append(memErr) }

        lines.append("| \(i) | \(String(format: "%.2f", appCPU)) | \(top.map { String(format: "%.2f", $0.mean) } ?? "-") | \(String(format: "%.2f", tickCPU)) | \(String(format: "%.2f", top.map { abs(appCPU - $0.mean) } ?? .nan)) | \(gb(appMemUsed)) | \(vmMean.map(gb) ?? "-") | \(String(format: "%.2f", memErr)) | \(String(format: "%.2f", legacyCPU)) / \(gb(legacyMem)) |")
    }

    let sensor = store.sensors
    lines.append("")
    lines.append("## 传感器快照（store.sensors）")
    lines.append("")
    for (name, reading) in [("CPU 温度", sensor.cpuTemperature), ("GPU 温度", sensor.gpuTemperature), ("电池温度", sensor.batteryTemperature), ("风扇", sensor.fanRPM)] {
        lines.append("- \(name)：`\(reading.displayText)`；状态=\(reading.availability.displayName)；来源数=\(reading.sourceCount)；原因=\(reading.reason ?? "-")")
    }
    lines.append("- fanCount=\(sensor.fanCount)，min=\(sensor.fanMinimumRPM.map { String(format: "%.0f", $0) } ?? "-")，max=\(sensor.fanMaximumRPM.map { String(format: "%.0f", $0) } ?? "-")，note=\(sensor.note ?? "-")")

    lines.append("")
    lines.append("## 汇总")
    lines.append("")
    func stat(_ v: [Double], _ name: String) -> String {
        guard !v.isEmpty else { return "- \(name)：无有效样本" }
        let mean = v.reduce(0, +) / Double(v.count)
        return "- \(name)：mean = \(String(format: "%.2f", mean))，max = \(String(format: "%.2f", v.max() ?? 0))"
    }
    lines.append(stat(cpuErrTop, "CPU 相对误差 |Δ|（对 top 第二段，%）"))
    lines.append(stat(cpuAbsTop, "CPU 绝对误差 |Δ|（对 top 第二段，百分点）"))
    let within8 = cpuAbsTop.filter { $0 <= 8 }.count
    lines.append("- C8 判据：mean ≤5pp 且 \(within8)/\(cpuAbsTop.count) 组 ≤8pp → \(cpuAbsTop.reduce(0,+)/Double(max(1,cpuAbsTop.count)) <= 5 && within8 >= cpuAbsTop.count - 1 ? "PASS" : "FAIL")")
    lines.append(stat(cpuErrTick, "CPU 相对误差 |Δ|（对 host tick，%）"))
    lines.append(stat(memErrs, "内存相对误差 |Δ|（对 vm_stat 均值，%）"))
    lines.append("")
    lines.append("判据（acceptance §3 R4.5 / C8）：CPU 对 top 第二段 |Δ| mean ≤5pp，且 ≥9/10 组 ≤8pp；host tick 为独立交叉核对；内存 |Δ| ≤ 3%。")
    lines.append("旧口径：CPU = per-process 求和 / 核数，内存 = RSS 求和；与首列新口径的差距即 t1 收益。")

    let text = lines.joined(separator: "\n")
    print(text)
    try? text.write(toFile: "/tmp/sbv7acc-out.md", atomically: true, encoding: .utf8)
}

await run()
