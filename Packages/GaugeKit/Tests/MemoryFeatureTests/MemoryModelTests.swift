import GaugeCore
import SystemKit
import Testing

@testable import MemoryFeature

@Suite @MainActor struct MemoryModelTests {
    @Test func firstSuccessfulSampleIsShownRightAway() async {
        let model = MemoryModel(reader: FakeMemoryReader([.success(memorySnapshot(at: 0))]))
        #expect(model.status == .stale)
        await model.sample()
        #expect(model.status == .ok)
        #expect(model.usage?.usedFraction == 0.4375)
        #expect(model.history.elements == [0.4375])
        #expect(model.pressure == .normal)
        #expect(model.swap == SwapUsage(totalBytes: 2 << 30, usedBytes: 1 << 30))
    }

    @Test func failedReadKeepsLastValueAsStale() async {
        let model = MemoryModel(reader: FakeMemoryReader([.success(memorySnapshot(at: 0)), .failure(ReadFailure())]))
        await model.sample()
        let first = model.usage
        await model.sample()
        #expect(model.status == .stale)
        #expect(model.usage == first)
        #expect(model.displayedUsage == first)

        await model.sample()
        await model.sample()
        #expect(model.status == .unavailable)
        #expect(model.displayedUsage == nil)
    }

    @Test func swapAndPressureShowADashWhenUnavailable() async {
        let model = MemoryModel(reader: FakeMemoryReader([.success(memorySnapshot(at: 0))]))
        await model.sample()
        #expect(model.displayedSwap == SwapUsage(totalBytes: 2 << 30, usedBytes: 1 << 30))
        #expect(model.displayedPressure == .normal)

        for _ in 0..<MemoryModel.failuresUntilUnavailable { await model.sample() }
        #expect(model.status == .unavailable)
        #expect(model.swap != nil)
        #expect(model.displayedSwap == nil)
        #expect(model.displayedPressure == nil)
        #expect(MemoryBreakdownTile.swapText(model.displayedSwap) == "—")
    }

    @Test func firstReadFailureIsUnavailable() async {
        let model = MemoryModel(reader: FakeMemoryReader([.failure(ReadFailure())]))
        await model.sample()
        #expect(model.status == .unavailable)
        #expect(model.usage == nil)
    }

    @Test func recoveryAfterUnavailableReturnsToOk() async {
        let model = MemoryModel(
            reader: FakeMemoryReader([.failure(ReadFailure()), .success(memorySnapshot(at: 1))]))
        await model.sample()
        #expect(model.status == .unavailable)
        await model.sample()
        #expect(model.status == .ok)
        #expect(model.displayedUsage?.usedFraction == 0.4375)
    }

    @Test func outOfOrderSnapshotIsIgnored() async {
        let model = MemoryModel(
            reader: FakeMemoryReader([
                .success(memorySnapshot(at: 5)), .success(memorySnapshot(wiredPages: 0, at: 3)),
            ]))
        await model.sample()
        let first = model.usage
        await model.sample()
        #expect(model.history.count == 1)
        #expect(model.usage == first)
    }

    @Test func missingSwapAndPressureDoNotFailTheSample() async {
        let model = MemoryModel(reader: FakeMemoryReader([.success(memorySnapshot(swap: nil, pressure: nil, at: 0))]))
        await model.sample()
        #expect(model.status == .ok)
        #expect(model.swap == nil)
        #expect(model.pressure == nil)
    }

    @Test func processesSampledOnlyWhenRequested() async {
        let footprints = (1...8).map { ProcessMemoryFootprint(pid: Int32($0), name: "p\($0)", bytes: UInt64($0)) }
        let reader = FakeMemoryReader([
            .success(memorySnapshot(at: 0)), .success(memorySnapshot(processes: footprints, at: 1)),
        ])
        let model = MemoryModel(reader: reader)
        model.processLimit = 3
        await model.sample()
        #expect(!model.hasProcessSample)
        model.includeProcesses = true
        await model.sample()
        #expect(reader.includeProcessesRequests == [false, true])
        #expect(model.topProcesses.map(\.subject.name) == ["p8", "p7", "p6"])
        #expect(model.hasProcessSample)
    }

    @Test func turningProcessesOnClearsHasProcessSample() async {
        let reader = FakeMemoryReader([.success(memorySnapshot(at: 0)), .success(memorySnapshot(at: 1))])
        let model = MemoryModel(reader: reader)
        model.includeProcesses = true
        #expect(model.processesLoadState == .loading)
        await model.sample()
        #expect(model.hasProcessSample)
        #expect(model.processesLoadState == .ready)

        model.includeProcesses = false
        model.includeProcesses = true
        #expect(!model.hasProcessSample)
        #expect(model.processesLoadState == .loading)
        await model.sample()
        #expect(model.processesLoadState == .ready)
    }
}
