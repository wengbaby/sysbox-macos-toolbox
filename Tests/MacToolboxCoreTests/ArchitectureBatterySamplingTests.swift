import XCTest
@testable import MacToolboxCore

// MARK: - Mach-O / 架构读取

final class MachOArchitectureParserTests: XCTestCase {

    private func u32le(_ value: UInt32) -> [UInt8] {
        [UInt8(value & 0xFF), UInt8((value >> 8) & 0xFF), UInt8((value >> 16) & 0xFF), UInt8((value >> 24) & 0xFF)]
    }

    private func u32be(_ value: UInt32) -> [UInt8] {
        [UInt8((value >> 24) & 0xFF), UInt8((value >> 16) & 0xFF), UInt8((value >> 8) & 0xFF), UInt8(value & 0xFF)]
    }

    private func thin64(cpuType: UInt32) -> Data {
        var bytes = u32le(0xFEED_FACF) + u32le(cpuType)
        bytes += [UInt8](repeating: 0, count: 24)
        return Data(bytes)
    }

    private func fat32(cpuTypes: [UInt32]) -> Data {
        var bytes = u32be(0xCAFE_BABE) + u32be(UInt32(cpuTypes.count))
        for cpuType in cpuTypes {
            bytes += u32be(cpuType)
            bytes += [UInt8](repeating: 0, count: 16)
        }
        return Data(bytes)
    }

    private func fat64(cpuTypes: [UInt32]) -> Data {
        var bytes = u32be(0xCAFE_BABF) + u32be(UInt32(cpuTypes.count))
        for cpuType in cpuTypes {
            bytes += u32be(cpuType)
            bytes += [UInt8](repeating: 0, count: 28)
        }
        return Data(bytes)
    }

    func testThinHeaders() {
        XCTAssertEqual(MachOHeaderParser.parse(thin64(cpuType: 0x0100_000C))?.architectures, [.arm64])
        XCTAssertEqual(MachOHeaderParser.parse(thin64(cpuType: 0x0100_0007))?.architectures, [.x86_64])
        XCTAssertEqual(MachOHeaderParser.parse(thin64(cpuType: 0x0100_000C))?.isUniversal, false)
    }

    func testFatHeaders() {
        let universal = MachOHeaderParser.parse(fat32(cpuTypes: [0x0100_0007, 0x0100_000C]))
        XCTAssertEqual(universal?.architectures, [.x86_64, .arm64])
        XCTAssertTrue(universal?.isUniversal ?? false)
        XCTAssertEqual(universal?.primary(for: .arm64), .arm64)
        XCTAssertEqual(universal?.primary(for: .x86_64), .x86_64)
        XCTAssertEqual(universal?.primary(for: .unknown), .arm64)

        let fat64 = MachOHeaderParser.parse(fat64(cpuTypes: [0x0100_000C, 0x0100_0007]))
        XCTAssertEqual(fat64?.architectures, [.arm64, .x86_64])
        XCTAssertEqual(fat64?.primary(for: .arm64), .arm64)
    }

    func testMalformedAndUnknownHeaders() {
        XCTAssertNil(MachOHeaderParser.parse(Data()))
        XCTAssertNil(MachOHeaderParser.parse(Data([0x00, 0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07])))
        XCTAssertEqual(MachOHeaderParser.architecture(forCPUTType: 12), .unknown)
        XCTAssertEqual(MachOHeaderParser.architecture(forCPUTType: 0x0100_0007), .x86_64)
        XCTAssertEqual(MachOHeaderParser.architecture(forCPUTType: 0x0100_000C), .arm64)
        XCTAssertEqual(MachOHeaderParser.architecture(forCPUTType: 0x0200_000C), .arm64)
    }

    func testArchitectureDisplayAndSortRank() {
        XCTAssertEqual(ProcessArchitecture.arm64.displayName, "arm64")
        XCTAssertEqual(ProcessArchitecture.x86_64.displayName, "x86_64")
        XCTAssertEqual(ProcessArchitecture.unknown.displayName, "—")
        XCTAssertLessThan(ProcessArchitecture.arm64.sortRank, ProcessArchitecture.x86_64.sortRank)
        XCTAssertLessThan(ProcessArchitecture.x86_64.sortRank, ProcessArchitecture.unknown.sortRank)

        let sample = ProcessSample(pid: 42, name: "legacy", architecture: .x86_64, isTranslated: true)
        XCTAssertEqual(sample.architectureSummary, "x86_64 (Rosetta 2)")
        let native = ProcessSample(pid: 43, name: "native", architecture: .x86_64, isTranslated: false)
        XCTAssertEqual(native.architectureSummary, "x86_64")
    }

    func testCPUBasisNormalization() {
        let sample = ProcessSample(pid: 1, name: "busy", cpuPercent: 200)
        XCTAssertEqual(sample.cpuPercent(basis: .perCore, logicalCPUCount: 8), 200, accuracy: 0.001)
        XCTAssertEqual(sample.cpuPercent(basis: .systemNormalized, logicalCPUCount: 8), 25, accuracy: 0.001)
        XCTAssertEqual(sample.cpuPercent(basis: .systemNormalized, logicalCPUCount: 0), 0, accuracy: 0.001)
        XCTAssertEqual(CPUBasis.perCore.displayName, "单核基准")
        XCTAssertEqual(CPUBasis.systemNormalized.displayName, "整机归一化")
    }

    @MainActor
    func testProcessFilterArchitectureAndSearch() {
        let samples = [
            ProcessSample(pid: 1, name: "armNative", user: "dev", uid: 501, architecture: .arm64),
            ProcessSample(pid: 2, name: "intelApp", user: "dev", uid: 501, architecture: .x86_64, isTranslated: true),
            ProcessSample(pid: 3, name: "unknownApp", user: "root", uid: 0, architecture: .unknown)
        ]
        XCTAssertEqual(ProcessFilter(architecture: .arm64).apply(to: samples).map { $0.pid }, [1])
        XCTAssertEqual(ProcessFilter(architecture: .x86_64).apply(to: samples).map { $0.pid }, [2])
        XCTAssertEqual(ProcessFilter(searchText: "Rosetta").apply(to: samples).map { $0.pid }, [2])
        XCTAssertEqual(ProcessFilter(searchText: "x86_64").apply(to: samples).map { $0.pid }, [2])
        XCTAssertEqual(ProcessFilter(searchText: "—").apply(to: samples).map { $0.pid }, [3])
        XCTAssertEqual(ProcessFilter(sortKey: .architecture, ascending: true).apply(to: samples).map { $0.pid }, [1, 2, 3])
        XCTAssertEqual(ProcessFilter(sortKey: .architecture, ascending: false).apply(to: samples).map { $0.pid }, [3, 2, 1])
    }
}

final class ProcessArchitectureReaderLiveTests: XCTestCase {

    func testLiveSamplerReadsOwnArchitecture() async {
        let sampler = ProcessSampler()
        let samples = await sampler.sample()
        guard let own = samples.first(where: { $0.pid == getpid() }) else {
            return XCTFail("应采集到测试进程自身")
        }
        XCTAssertNotEqual(own.architecture, .unknown, "自有进程必须能读取运行架构")
        #if arch(arm64)
        XCTAssertEqual(own.architecture, .arm64)
        XCTAssertEqual(own.architectureSummary, "arm64")
        #elseif arch(x86_64)
        XCTAssertEqual(own.architecture, .x86_64)
        #endif
        XCTAssertFalse(own.isTranslated, "测试进程为原生架构，不应标记 Rosetta")
        // 关键系统进程（root）也应能通过 sysctl/Mach-O 回退得到架构，而不是全部 unknown
        let known = samples.filter { $0.architecture != .unknown }.count
        XCTAssertGreaterThan(known, samples.count / 2, "多数进程应能解析架构（实际 \(known)/\(samples.count)）")
    }

    func testPIDReuseProtectionWithSpawnedProcess() async throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sleep")
        process.arguments = ["30"]
        try process.run()
        defer {
            if process.isRunning { process.terminate() }
        }
        let sampler = ProcessSampler()
        guard var sample = await sampler.sampleSingle(pid: process.processIdentifier) else {
            return XCTFail("应采集到 sleep 进程")
        }
        XCTAssertFalse(sample.isProtected)
        XCTAssertNotEqual(sample.architecture, .unknown, "spawn 的 /bin/sleep 应能读取架构")
        // 模拟 PID 复用：启动时间与当前进程不一致，信号必须在发送前被拒绝
        sample.startTime = (sample.startTime ?? Date()).addingTimeInterval(-120)
        let controller = ProcessController(sampler: sampler)
        let outcome = await controller.sendSignal(to: sample, signal: .stop)
        guard case .failed(let message) = outcome else {
            return XCTFail("PID 复用必须中止，实际：\(outcome)")
        }
        XCTAssertTrue(message.contains("启动时间"), "错误应说明启动时间变化：\(message)")
        XCTAssertTrue(ProcessController.isAlive(pid: process.processIdentifier), "进程不应被挂起")
    }
}

// MARK: - 摘要 / 采样模式 / 发布门控

@MainActor
final class ProcessSummaryAndSamplingTests: XCTestCase {

    private func makeDefaults() -> UserDefaults {
        let name = "sysbox.sampling.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    func testSamplingModeIntervals() {
        XCTAssertEqual(SamplingMode.foreground.interval(foregroundInterval: 2) ?? -1, 2, accuracy: 0.001)
        XCTAssertEqual(SamplingMode.foreground.interval(foregroundInterval: 0.1) ?? -1, 0.5, accuracy: 0.001)
        XCTAssertEqual(SamplingMode.foreground.interval(foregroundInterval: 100) ?? -1, 30, accuracy: 0.001)
        XCTAssertEqual(SamplingMode.background.interval(foregroundInterval: 2) ?? -1, 10, accuracy: 0.001)
        XCTAssertEqual(SamplingMode.background.interval(foregroundInterval: 10) ?? -1, 30, accuracy: 0.001)
        XCTAssertNil(SamplingMode.paused.interval(foregroundInterval: 2))
        XCTAssertFalse(SamplingMode.paused.isSampling)
        XCTAssertTrue(SamplingMode.background.isSampling)
        XCTAssertEqual(SamplingMode.foreground.displayName, "采样中")
    }

    func testProcessSummaryFromSamples() {
        let samples = [
            ProcessSample(pid: 1, name: "big", user: "dev", cpuPercent: 200, memoryBytes: 3_000, footprintBytes: 4_000, isOwnedByCurrentUser: true, isProtected: true, architecture: .arm64),
            ProcessSample(pid: 2, name: "small", user: "root", cpuPercent: 5, memoryBytes: 1_000, isOwnedByCurrentUser: false, architecture: .x86_64, isTranslated: true),
            ProcessSample(pid: 3, name: "unknown", user: "dev", cpuPercent: 10, memoryBytes: 2_000, isOwnedByCurrentUser: true, architecture: .unknown)
        ]
        let summary = ProcessSummary(samples: samples, topLimit: 2)
        XCTAssertEqual(summary.totalCount, 3)
        XCTAssertEqual(summary.currentUserCount, 2)
        XCTAssertEqual(summary.protectedCount, 1)
        XCTAssertEqual(summary.totalCPUPercent, 215, accuracy: 0.001)
        // 口径：footprint ?? RSS；pid1 有 footprint 4_000，pid2/pid3 回落 RSS。
        XCTAssertEqual(summary.totalMemoryBytes, 7_000)
        XCTAssertEqual(summary.totalFootprintBytes, 4_000)
        XCTAssertEqual(summary.architectureCounts["arm64"], 1)
        XCTAssertEqual(summary.architectureCounts["x86_64"], 1)
        XCTAssertEqual(summary.architectureCounts["unknown"], 1)
        XCTAssertEqual(summary.topCPU.map { $0.pid }, [1, 3])
        XCTAssertEqual(summary.topMemory.map { $0.pid }, [1, 3])
        XCTAssertEqual(summary.topCPU.first?.architectureSummary, "arm64")
        XCTAssertEqual(ProcessSummary.empty.totalCount, 0)
        XCTAssertEqual(ProcessSummary.empty.totalCPUPercent, 0)
    }

    func testProcessListPublishingGateAndArchitectureFilter() async throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("sysbox-arch-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let armPath = tempDir.appendingPathComponent("arm64-bin").path
        let intelPath = tempDir.appendingPathComponent("x86_64-bin").path
        func writeThin(_ path: String, cpuType: UInt32) throws {
            var bytes: [UInt8] = [0xCF, 0xFA, 0xED, 0xFE]
            bytes += [UInt8(cpuType & 0xFF), UInt8((cpuType >> 8) & 0xFF), UInt8((cpuType >> 16) & 0xFF), UInt8((cpuType >> 24) & 0xFF)]
            bytes += [UInt8](repeating: 0, count: 24)
            try Data(bytes).write(to: URL(fileURLWithPath: path))
        }
        try writeThin(armPath, cpuType: 0x0100_000C)
        try writeThin(intelPath, cpuType: 0x0100_0007)
        let psOutput = """
          900001     1   501 dev               12.5  2048    10:00 \(armPath)
          900002     1   501 dev                3.0  1024    10:00 \(intelPath)
        """
        let executor = FakeCommandExecutor { tool, arguments, _ in
            if tool == .ps {
                return CommandResult(executable: tool.rawValue, arguments: arguments, exitCode: 0, stdout: psOutput, stderr: "")
            }
            return CommandResult(executable: tool.rawValue, arguments: arguments, exitCode: 1, stdout: "", stderr: "unexpected")
        }
        let settingsStore = SettingsStore(defaults: makeDefaults())
        let store = ToolboxStore(
            settingsStore: settingsStore,
            auditLogger: AuditLogger(fileURL: nil, maxEntries: 10),
            executor: executor,
            proxyRepository: ProxyRepository(directory: tempDir.appendingPathComponent("repo", isDirectory: true)),
            startProxyMonitor: false
        )
        store.setProcessListPublishingEnabled(false)
        await store.refreshProcesses()
        XCTAssertTrue(store.processes.isEmpty, "进程页不可见时不应发布全量数组")
        XCTAssertEqual(store.processSummary.totalCount, 2)
        XCTAssertEqual(store.processSummary.topCPU.first?.name, "arm64-bin")

        store.setProcessListPublishingEnabled(true)
        XCTAssertEqual(store.processes.count, 2, "重新可见时应立即发布最近一次采集结果")
        XCTAssertEqual(store.processes.first(where: { $0.pid == 900001 })?.architecture, .arm64)
        XCTAssertEqual(store.processes.first(where: { $0.pid == 900002 })?.architecture, .x86_64)
        #if arch(arm64)
        XCTAssertTrue(store.processes.first(where: { $0.pid == 900002 })?.isTranslated ?? false)
        #endif

        store.processArchitectureFilter = .x86_64
        XCTAssertEqual(store.visibleProcesses.map { $0.pid }, [900002])
        store.processArchitectureFilter = nil
        store.processSearchText = "Rosetta"
        #if arch(arm64)
        XCTAssertEqual(store.visibleProcesses.map { $0.pid }, [900002])
        #endif
        store.processSearchText = ""

        // 采样模式 API：暂停/后台/恢复不破坏现有状态
        store.setSamplingMode(.background)
        XCTAssertEqual(store.samplingMode, .background)
        XCTAssertEqual(store.effectiveRefreshInterval ?? -1, max(10, settingsStore.settings.refreshInterval * 5), accuracy: 0.001)
        store.pauseSampling()
        XCTAssertNil(store.effectiveRefreshInterval)
        XCTAssertEqual(store.samplingIntervalDescription, "已暂停")
        store.resumeSampling()
        XCTAssertEqual(store.samplingMode, .foreground)
        XCTAssertEqual(store.effectiveRefreshInterval ?? -1, settingsStore.settings.refreshInterval, accuracy: 0.001)
        store.setWindowVisible(false)
        XCTAssertEqual(store.samplingMode, .background)
        store.setWindowVisible(true)
        XCTAssertEqual(store.samplingMode, .foreground)
    }
}

// MARK: - 电池口径

final class BatteryHealthAndConditionTests: XCTestCase {

    func testMaxCapacityPrefersNominalCapacity() {
        XCTAssertEqual(BatteryHealthCalculator.maxCapacitymAh(nominal: 6980, rawMax: 6736, maxCapacity: 100), 6980)
        XCTAssertEqual(BatteryHealthCalculator.maxCapacitymAh(nominal: nil, rawMax: 6736, maxCapacity: 100), 6736)
        XCTAssertNil(BatteryHealthCalculator.maxCapacitymAh(nominal: nil, rawMax: nil, maxCapacity: 100))
        XCTAssertNil(BatteryHealthCalculator.maxCapacitymAh(nominal: 0, rawMax: 0, maxCapacity: 0))
        // MaxCapacity 在 AppleSmartBattery 中可能是百分比；只有 mAh 量级才回退
        XCTAssertEqual(BatteryHealthCalculator.maxCapacitymAh(nominal: nil, rawMax: nil, maxCapacity: 6800), 6800)
    }

    func testHealthPercentUsesCapacityPair() {
        let health = BatteryHealthCalculator.healthPercent(maxCapacitymAh: 6980, designCapacitymAh: 8694)
        XCTAssertNotNil(health)
        XCTAssertEqual(health ?? 0, 80.28, accuracy: 0.01)
        XCTAssertNotEqual(health ?? 0, 77.5, accuracy: 0.1, "不应使用 AppleRawMaxCapacity/DesignCapacity 口径")
        XCTAssertNil(BatteryHealthCalculator.healthPercent(maxCapacitymAh: nil, designCapacitymAh: 8694))
        XCTAssertNil(BatteryHealthCalculator.healthPercent(maxCapacitymAh: 6980, designCapacitymAh: 0))
    }

    func testConditionMapperUsesSystemValueOnly() {
        XCTAssertEqual(BatteryConditionMapper.displayName(forSystemCondition: "Normal"), "正常")
        XCTAssertEqual(BatteryConditionMapper.displayName(forSystemCondition: "Good"), "正常")
        XCTAssertEqual(BatteryConditionMapper.displayName(forSystemCondition: "ServiceRecommended"), "建议维修")
        XCTAssertEqual(BatteryConditionMapper.displayName(forSystemCondition: "Service Recommended"), "建议维修")
        XCTAssertEqual(BatteryConditionMapper.displayName(forSystemCondition: "Fair"), "一般")
        XCTAssertEqual(BatteryConditionMapper.displayName(forSystemCondition: "Poor"), "建议维修")
        XCTAssertEqual(BatteryConditionMapper.displayName(forSystemCondition: ""), "未知")
        XCTAssertEqual(BatteryConditionMapper.displayName(forSystemCondition: nil), "未知")
        XCTAssertEqual(BatteryConditionMapper.displayName(forSystemCondition: "CustomVendorState"), "CustomVendorState")
        // 健康度 70% 但系统未提供 Condition 时，不得自造「建议维修」
        XCTAssertEqual(BatteryConditionMapper.displayName(forSystemCondition: nil), "未知")
    }

    func testLiveBatteryUsesSystemConditionAndNoFabricatedThreshold() {
        let info = BatteryReader.read()
        guard info.hasBattery else {
            XCTAssertEqual(info.condition, "未知")
            return
        }
        XCTAssertNotEqual(info.condition, "建议维修（健康度低于 80%）", "不得再用 80% 阈值自造状态")
        if let health = info.healthPercent {
            XCTAssertGreaterThan(health, 0)
            XCTAssertLessThanOrEqual(health, 100)
        }
        if let systemCondition = info.systemCondition {
            XCTAssertFalse(systemCondition.isEmpty)
        }
        XCTAssertTrue(info.note?.contains("最大容量") ?? false)
    }
}
