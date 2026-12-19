import XCTest
import Combine
@testable import MacToolboxCore

/// 2s tick 发布去重回归（t9 / 性能报告 R2）。
///
/// 口径：`objectWillChange` 每次发射都会让所有观察 `ToolboxStore` 的视图重建 body；
/// 空闲时摘要/CPU/内存/吞吐都只是「采样时刻变了」，可见值没变 → 应当 0 次发射。
@MainActor
final class StorePublishThrottlingTests: XCTestCase {

    private let megabyte: Int64 = 1_048_576

    private func makeStore() -> ToolboxStore {
        let name = "sysbox.t9.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return ToolboxStore(
            settingsStore: SettingsStore(defaults: defaults),
            auditLogger: AuditLogger(fileURL: nil, maxEntries: 20),
            executor: ThrowingExecutor(),
            startProxyMonitor: false
        )
    }

    private func makeSamples(cpu: [Double], memory: [UInt64]) -> [ProcessSample] {
        zip(cpu, memory).enumerated().map { index, pair in
            ProcessSample(
                pid: Int32(1_000 + index),
                name: "proc-\(index)",
                cpuPercent: pair.0,
                memoryBytes: pair.1,
                isOwnedByCurrentUser: index % 2 == 0,
                architecture: index % 3 == 0 ? .x86_64 : .arm64
            )
        }
    }

    private func makeSummary(cpu: [Double], memory: [UInt64], sampledAt: Date) -> ProcessSummary {
        ProcessSummary(samples: makeSamples(cpu: cpu, memory: memory), sampledAt: sampledAt)
    }

    private func makeMemory(appMB: Int64, sampledAt: Date, jitterBytes: Int64 = 0) -> SystemMemorySample {
        SystemMemorySample(
            totalBytes: 96 * 1_024 * megabyte,
            appBytes: appMB * megabyte + jitterBytes,
            wiredBytes: 20 * megabyte,
            compressedBytes: 5 * megabyte,
            cachedFilesBytes: 8 * megabyte,
            freeBytes: 4 * megabyte,
            activeBytes: 30 * megabyte,
            inactiveBytes: 2 * megabyte,
            swapUsedBytes: 0,
            pageSize: 16_384,
            sampledAt: sampledAt
        )
    }

    private func makeThroughput(rx: Double, tx: Double, totalRx: UInt64, totalTx: UInt64, at date: Date) -> ThroughputSample {
        ThroughputSample(
            timestamp: date,
            rxBytesPerSecond: rx,
            txBytesPerSecond: tx,
            totalRxBytes: totalRx,
            totalTxBytes: totalTx,
            interfaceCount: 4
        )
    }

    // MARK: - 摘要

    func testProcessSummaryPublishesOnlyWhenVisibleSliceChanges() {
        let store = makeStore()
        var events = 0
        let cancellable = store.objectWillChange.sink { _ in events += 1 }
        defer { cancellable.cancel() }

        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        let base = makeSummary(cpu: [10, 5, 1], memory: [100 * UInt64(megabyte), 50 * UInt64(megabyte), 10 * UInt64(megabyte)], sampledAt: t0)
        XCTAssertTrue(store.applyProcessSummary(base))
        XCTAssertEqual(events, 1)
        XCTAssertEqual(store.processSummary.sampledAt, t0)

        // 2 s 后：只有采样时刻、0.04pp CPU、0.5MB 内存的抖动 → 不发布，界面保持上一帧。
        let jittered = makeSummary(
            cpu: [10.04, 5, 1],
            memory: [100 * UInt64(megabyte) + 512 * 1_024, 50 * UInt64(megabyte), 10 * UInt64(megabyte)],
            sampledAt: t0.addingTimeInterval(2)
        )
        XCTAssertFalse(store.applyProcessSummary(jittered), "显示精度内的抖动不应触发整树刷新")
        XCTAssertEqual(events, 1)
        XCTAssertEqual(store.processSummary.sampledAt, t0, "未发布时摘要保持上一帧")

        // 超过 0.1pp → 发布。
        let changed = makeSummary(cpu: [10.5, 5, 1], memory: [100 * UInt64(megabyte), 50 * UInt64(megabyte), 10 * UInt64(megabyte)], sampledAt: t0.addingTimeInterval(4))
        XCTAssertTrue(store.applyProcessSummary(changed))
        XCTAssertEqual(events, 2)
    }

    func testProcessSummaryPublishesOnCountAndTopEntryChange() {
        let store = makeStore()
        var events = 0
        let cancellable = store.objectWillChange.sink { _ in events += 1 }
        defer { cancellable.cancel() }

        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        XCTAssertTrue(store.applyProcessSummary(makeSummary(cpu: [1, 2], memory: [1, 2], sampledAt: t0)))
        XCTAssertEqual(events, 1)

        // 进程数变化 → 必须发布（状态栏「共 N 个进程」）。
        XCTAssertTrue(store.applyProcessSummary(makeSummary(cpu: [1, 2, 3], memory: [1, 2, 3], sampledAt: t0.addingTimeInterval(2))))
        XCTAssertEqual(events, 2)

        // top 列表顺序变化（PID 变化）→ 必须发布（菜单栏 Top 进程可见）。
        XCTAssertTrue(store.applyProcessSummary(makeSummary(cpu: [1, 9, 3], memory: [1, 2, 3], sampledAt: t0.addingTimeInterval(4))))
        XCTAssertEqual(events, 3)
    }

    // MARK: - 整机 CPU / 内存

    func testSystemCPUOnlyPublishesBeyondDisplayedPrecision() {
        let store = makeStore()
        var events = 0
        let cancellable = store.objectWillChange.sink { _ in events += 1 }
        defer { cancellable.cancel() }

        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        XCTAssertTrue(store.applySystemCPU(percent: 21.0, sampledAt: t0))
        // 一次发布写 percent + sampledAt 两个 @Published，发射次数按 2 计；这里只关心「有没有发射」。
        let afterFirst = events
        XCTAssertGreaterThan(afterFirst, 0)

        XCTAssertFalse(store.applySystemCPU(percent: 21.04, sampledAt: t0.addingTimeInterval(2)))
        XCTAssertEqual(events, afterFirst, "0.1pp 内的抖动不发射 objectWillChange")
        XCTAssertEqual(store.systemCPUSampledAt, t0, "未发布时不推进采样时刻")

        XCTAssertTrue(store.applySystemCPU(percent: 21.2, sampledAt: t0.addingTimeInterval(4)))
        XCTAssertGreaterThan(events, afterFirst)
        XCTAssertEqual(store.systemCPUPercent, 21.2)
        XCTAssertEqual(store.systemCPUSampledAt, t0.addingTimeInterval(4))
    }

    func testSystemMemoryOnlyPublishesBeyondOneMegabyte() {
        let store = makeStore()
        var events = 0
        let cancellable = store.objectWillChange.sink { _ in events += 1 }
        defer { cancellable.cancel() }

        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        XCTAssertTrue(store.applySystemMemory(makeMemory(appMB: 48, sampledAt: t0)))
        XCTAssertEqual(events, 1)

        // +512 KB：主值与三项小字都看不出变化。
        XCTAssertFalse(store.applySystemMemory(makeMemory(appMB: 48, sampledAt: t0.addingTimeInterval(2), jitterBytes: 512 * 1_024)))
        XCTAssertEqual(events, 1)

        // +2 MB：超过 1MB 容差。
        XCTAssertTrue(store.applySystemMemory(makeMemory(appMB: 50, sampledAt: t0.addingTimeInterval(4))))
        XCTAssertEqual(events, 2)
        XCTAssertEqual(store.systemMemory?.appBytes, 50 * megabyte)
    }

    // MARK: - 吞吐

    func testThroughputSkipsPublishingWhenVisibleValuesAreIdentical() {
        let store = makeStore()
        var events = 0
        let cancellable = store.objectWillChange.sink { _ in events += 1 }
        defer { cancellable.cancel() }

        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        // 填满窗口（窗口长度在变，这段会发布）。
        for index in 0..<ToolboxStore.throughputHistoryLimit {
            _ = store.applyThroughput(makeThroughput(rx: 0, tx: 0, totalRx: 0, totalTx: 0, at: t0.addingTimeInterval(Double(index) * 2)))
        }
        let afterSaturated = events

        // 同值不同时刻：画面完全一致（速率/累计/接口数），不发布。
        XCTAssertFalse(store.applyThroughput(makeThroughput(rx: 0, tx: 0, totalRx: 0, totalTx: 0, at: t0.addingTimeInterval(500))))
        XCTAssertEqual(events, afterSaturated)

        // 真实流量：累计值变化 → 发布。
        XCTAssertTrue(store.applyThroughput(makeThroughput(rx: 4_096, tx: 512, totalRx: 4_096, totalTx: 512, at: t0.addingTimeInterval(502))))
        XCTAssertGreaterThan(events, afterSaturated)
    }

    func testIdleThroughputStopsPublishingOnceWindowIsSaturated() {
        let store = makeStore()
        var events = 0
        let cancellable = store.objectWillChange.sink { _ in events += 1 }
        defer { cancellable.cancel() }

        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        // 填满 120 点窗口（窗口长度本身在变，前 120 次会发布）。
        for index in 0..<ToolboxStore.throughputHistoryLimit {
            _ = store.applyThroughput(makeThroughput(rx: 0, tx: 0, totalRx: 0, totalTx: 0, at: t0.addingTimeInterval(Double(index) * 2)))
        }
        XCTAssertEqual(store.throughputHistory.count, ToolboxStore.throughputHistoryLimit)
        let saturated = events

        // 饱和后全零空闲：窗口按可见字段逐点相同 → 0 次发布。
        for index in 0..<10 {
            _ = store.applyThroughput(makeThroughput(rx: 0, tx: 0, totalRx: 0, totalTx: 0, at: t0.addingTimeInterval(Double(1_000 + index) * 2)))
        }
        XCTAssertEqual(events, saturated, "全零空闲窗口不应继续刷新整树")
    }

    // MARK: - tick 收尾

    func testRefreshTimestampAdvancesOnlyWhenSomethingWasPublished() {
        let store = makeStore()
        store.finishPeriodicTick()
        XCTAssertNil(store.lastRefreshAt, "没有任何可见变化的 tick 不写 lastRefreshAt")

        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        _ = store.applySystemCPU(percent: 12, sampledAt: t0)
        store.finishPeriodicTick()
        let firstTick = store.lastRefreshAt
        XCTAssertNotNil(firstTick)

        store.finishPeriodicTick()
        XCTAssertEqual(store.lastRefreshAt, firstTick, "后续空 tick 不再推进（避免每 2 s 空转重绘）")
    }

    // MARK: - 回归基准（R2）

    func testFiftyIdleTicksProduceZeroObjectWillChange() {
        let store = makeStore()
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        let megabyteU = UInt64(megabyte)

        // 建立基线（首批发布）。
        _ = store.applyProcessSummary(makeSummary(cpu: [10, 5, 1], memory: [100 * megabyteU, 50 * megabyteU, 10 * megabyteU], sampledAt: t0))
        _ = store.applySystemCPU(percent: 21.0, sampledAt: t0)
        _ = store.applySystemMemory(makeMemory(appMB: 48, sampledAt: t0))
        for index in 0..<ToolboxStore.throughputHistoryLimit {
            _ = store.applyThroughput(makeThroughput(rx: 0, tx: 0, totalRx: 0, totalTx: 0, at: t0.addingTimeInterval(Double(index) * 2)))
        }
        store.finishPeriodicTick()
        let baselineTick = store.lastRefreshAt

        var events = 0
        let cancellable = store.objectWillChange.sink { _ in events += 1 }
        defer { cancellable.cancel() }

        let started = DispatchTime.now().uptimeNanoseconds
        for tick in 1...50 {
            let at = t0.addingTimeInterval(Double(1_000 + tick) * 2)
            // 与 R2 场景一致：只有采样时刻和显示精度以下的抖动。
            _ = store.applyProcessSummary(makeSummary(
                cpu: [10 + Double(tick % 3) * 0.02, 5, 1],
                memory: [100 * megabyteU + UInt64(tick % 3) * 400 * 1_024, 50 * megabyteU, 10 * megabyteU],
                sampledAt: at
            ))
            _ = store.applySystemCPU(percent: 21.0 + Double(tick % 3) * 0.02, sampledAt: at)
            _ = store.applySystemMemory(makeMemory(appMB: 48, sampledAt: at, jitterBytes: Int64(tick % 3) * 400 * 1_024))
            _ = store.applyThroughput(makeThroughput(rx: 0, tx: 0, totalRx: 0, totalTx: 0, at: at))
            store.finishPeriodicTick()
        }
        let elapsedMs = Double(DispatchTime.now().uptimeNanoseconds - started) / 1_000_000

        XCTAssertEqual(events, 0, "50 个空闲 tick 必须 0 次 objectWillChange（R2 回归门）")
        XCTAssertEqual(store.lastRefreshAt, baselineTick, "空闲 tick 不推进 lastRefreshAt")
        XCTAssertLessThan(elapsedMs, 500, "50 次 tick 的去重比较应远低于 0.5 s（debug 构建宽预算，防 O(n²)）")
    }
}
