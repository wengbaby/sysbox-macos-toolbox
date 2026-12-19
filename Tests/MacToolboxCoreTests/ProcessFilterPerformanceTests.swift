import XCTest
@testable import MacToolboxCore

/// 进程/启动项列表卡顿回归基准（t7）。
///
/// 口径：`swift test` 跑 debug（-Onone）构建，绝对耗时约为 release 的 2–3 倍（本机实测
/// CPU 排序 6ms vs release 2.2ms）。因此这里的预算只拦「数量级退化 / 意外 O(n²)」，
/// release 目标（单次 filter+sort ≤4ms）由 `scripts` 外的 /tmp 基准另行记录在 t7 报告中。
final class ProcessFilterPerformanceTests: XCTestCase {

    /// 1,200 行合成进程：名称/路径/用户/CPU/内存/架构都有差异，避免全等值让排序走最优路径。
    private func makeSamples(_ count: Int) -> [ProcessSample] {
        var out: [ProcessSample] = []
        out.reserveCapacity(count)
        for i in 0..<count {
            let pid = Int32(1000 + i)
            let name: String = (i % 7 == 0) ? "com.apple.WebKit.GPU\(i)" : "worker_\(i)"
            let path = "/Applications/App\(i % 120).app/Contents/MacOS/App\(i % 120)"
            let user: String = (i % 5 == 0) ? "root" : "wpc"
            let uid: UInt32 = (i % 5 == 0) ? 0 : 501
            let cpu = Double((i * 37) % 400) / 4.0
            let memory = UInt64(i % 800) * 1024 * 1024
            let architecture: ProcessArchitecture = (i % 9 == 0) ? .x86_64 : .arm64
            out.append(ProcessSample(
                pid: pid, parentPID: 1, name: name, commandPath: path,
                user: user, uid: uid, cpuPercent: cpu, memoryBytes: memory,
                isOwnedByCurrentUser: i % 5 != 0,
                architecture: architecture, isTranslated: i % 9 == 0,
                appName: "App\(i % 120)", appBundlePath: "/Applications/App\(i % 120).app"
            ))
        }
        return out
    }

    private func timed(iterations: Int = 10, _ body: () -> Void) -> (mean: Double, p95: Double) {
        var times: [Double] = []
        times.reserveCapacity(iterations)
        for _ in 0..<iterations {
            let start = DispatchTime.now().uptimeNanoseconds
            body()
            let elapsed = DispatchTime.now().uptimeNanoseconds - start
            times.append(Double(elapsed) / 1_000_000.0)
        }
        times.sort()
        let mean = times.reduce(0, +) / Double(times.count)
        let p95 = times[max(0, Int(Double(times.count) * 0.95) - 1)]
        return (mean, p95)
    }

    /// 默认刷新路径（CPU 排序 + 高 CPU 计数）与各列排序的预算。
    func testRefreshBudgetFor1200Processes() {
        let samples = makeSamples(1_200)
        let defaultFilter = ProcessFilter(sortKey: .cpu, ascending: false)

        let refresh = timed {
            let base = defaultFilter.apply(to: samples)
            var high = 0
            for sample in base where sample.cpuPercent >= 20 { high += 1 }
            XCTAssertEqual(base.count, samples.count)
            XCTAssertGreaterThanOrEqual(high, 0)
        }
        print(String(format: "[perf] 刷新（CPU 排序+高 CPU 计数）: mean=%.2fms p95=%.2fms", refresh.mean, refresh.p95))
        XCTAssertLessThan(refresh.p95, 50, "1,200 行默认刷新出现数量级退化")

        let cases: [(String, ProcessFilter, Double)] = [
            ("名称排序", ProcessFilter(sortKey: .name, ascending: true), 60),
            ("PID 排序", ProcessFilter(sortKey: .pid, ascending: true), 15),
            ("搜索 webkit + CPU 排序", ProcessFilter(searchText: "webkit", sortKey: .cpu, ascending: false), 40),
            ("仅我的 + CPU 排序", ProcessFilter(sortKey: .cpu, ascending: false, onlyOwnedByCurrentUser: true), 60)
        ]
        for (label, filter, budget) in cases {
            let result = timed { _ = filter.apply(to: samples) }
            print(String(format: "[perf] %@: mean=%.2fms p95=%.2fms（预算 %.0fms）", label, result.mean, result.p95, budget))
            XCTAssertLessThan(result.p95, budget, "\(label) 出现数量级退化")
        }
    }

    /// 语义自检：基准样本上的过滤结果必须与直觉一致（避免基准测的是被优化掉的空路径）。
    func testBenchmarkFixtureFilterSemantics() {
        let samples = makeSamples(1_200)
        XCTAssertEqual(ProcessFilter(user: "root").apply(to: samples).count, 240)
        XCTAssertEqual(ProcessFilter(searchText: "webkit").apply(to: samples).count, 172)
        XCTAssertEqual(ProcessFilter(sortKey: .pid, ascending: true).apply(to: samples).first?.pid, 1000)
        XCTAssertEqual(ProcessFilter(sortKey: .pid, ascending: false).apply(to: samples).first?.pid, 2199)
    }
}
