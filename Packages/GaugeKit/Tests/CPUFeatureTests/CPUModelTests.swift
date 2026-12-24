import GaugeCore
import GaugeTestSupport
import SystemKit
import Testing

@testable import CPUFeature

@Suite @MainActor struct CPUModelTests {
    @Test func firstSampleIsBaselineSecondProducesLoad() async {
        let model = CPUModel(
            reader: FakeCPUReader([
                .success(snapshot(busy: 0, idle: 0, at: 0)), .success(snapshot(busy: 10, idle: 30, at: 1)),
            ]))
        await model.sample()
        #expect(model.load == nil)
        #expect(model.history.count == 0)
        #expect(model.status == .ok)

        await model.sample()
        #expect(model.load?.total == 0.25)
        #expect(model.history.count == 1)
        #expect(model.history.last == 0.25)
        #expect(model.status == .ok)
    }

    @Test func readerFailureMarksStaleThenUnavailable() async {
        let model = CPUModel(
            reader: FakeCPUReader([
                .success(snapshot(busy: 0, idle: 0, at: 0)), .success(snapshot(busy: 10, idle: 10, at: 1)),
                .failure(ReadFailure()), .failure(ReadFailure()), .failure(ReadFailure()),
            ]))
        await model.sample()
        await model.sample()
        let good = model.load

        await model.sample()
        #expect(model.status == .stale)
        #expect(model.load == good)
        #expect(model.displayedLoad == good)

        await model.sample()
        #expect(model.status == .stale)
        await model.sample()
        #expect(model.status == .unavailable)
        #expect(model.displayedLoad == nil)
    }

    @Test func failureBeforeAnySuccessIsUnavailable() async {
        let model = CPUModel(reader: FakeCPUReader([.failure(ReadFailure())]))
        await model.sample()
        #expect(model.status == .unavailable)
        #expect(model.load == nil)
    }

    @Test func successAfterFailuresRecovers() async {
        let model = CPUModel(
            reader: FakeCPUReader([
                .success(snapshot(busy: 0, idle: 0, at: 0)), .failure(ReadFailure()),
                .success(snapshot(busy: 5, idle: 5, at: 2)),
            ]))
        await model.sample()
        await model.sample()
        await model.sample()
        #expect(model.status == .ok)
        #expect(model.load?.total == 0.5)
    }

    @Test func historyIsBoundedByCapacity() async {
        let results = (0..<5).map {
            Result<CPUSnapshot, any Error>.success(snapshot(busy: UInt32($0), idle: 0, at: $0))
        }
        let model = CPUModel(reader: FakeCPUReader(results), historyCapacity: 2)
        for _ in results { await model.sample() }
        #expect(model.history.count == 2)
    }

    @Test func outOfOrderSnapshotIsIgnored() async {
        let model = CPUModel(
            reader: FakeCPUReader([
                .success(snapshot(busy: 0, idle: 0, at: 0)), .success(snapshot(busy: 10, idle: 10, at: 2)),
                // Older than the previous snapshot: comparing would yield huge wrapped deltas.
                .success(snapshot(busy: 5, idle: 5, at: 1)),
                // Same instant as the previous snapshot: no interval to measure.
                .success(snapshot(busy: 20, idle: 20, at: 2)),
            ]))
        await model.sample()
        await model.sample()
        let good = model.load
        await model.sample()
        await model.sample()
        #expect(model.load == good)
        #expect(model.history.elements == [0.5])
        #expect(model.status == .ok)
    }

    @Test func includeProcessesIsPassedToReaderAndRanksProcesses() async {
        let before = [ProcessCPUTime(pid: 7, startedAt: 1, name: "busy", cpuTimeNanos: 0)]
        let after = [ProcessCPUTime(pid: 7, startedAt: 1, name: "busy", cpuTimeNanos: 1_000_000_000)]
        let reader = FakeCPUReader([
            .success(snapshot(busy: 0, idle: 0, processes: before, at: 0)),
            .success(snapshot(busy: 1, idle: 1, processes: after, at: 2)),
        ])
        let model = CPUModel(reader: reader)
        model.includeProcesses = true
        await model.sample()
        await model.sample()
        #expect(reader.includeProcessesRequests == [true, true])
        #expect(model.topProcesses == [ProcessListRow(subject: ProcessSubject(pid: 7, name: "busy"), value: 0.5)])
    }

    @Test func processesLoadStateFollowsTheSamples() async {
        let reader = FakeCPUReader([
            .success(snapshot(busy: 0, idle: 0, processes: [], at: 0)),
            .success(snapshot(busy: 1, idle: 1, processes: [], at: 2)),
            .success(snapshot(busy: 2, idle: 2, processes: [], at: 4)),
        ])
        let model = CPUModel(reader: reader)
        model.includeProcesses = true
        await model.sample()
        #expect(model.processesLoadState == .loading)
        await model.sample()
        // Ready with an empty list: the tile shows "No processes to show", not a spinner.
        #expect(model.processesLoadState == .ready)
        #expect(model.topProcesses.isEmpty)
        model.reset()
        #expect(model.processesLoadState == .loading)
        model.includeProcesses = false
        model.includeProcesses = true
        await model.sample()
        #expect(model.processesLoadState == .loading)
    }

    /// Regression: ticks while the popover is closed leave a baseline without processes.
    /// Comparing the first process sample with it lists nothing, which must not count as
    /// "No processes to show".
    @Test func processesAreNotReadyUntilTheBaselineAlsoHadProcesses() async {
        let busy = [ProcessCPUTime(pid: 7, startedAt: 1, name: "busy", cpuTimeNanos: 0)]
        let busier = [ProcessCPUTime(pid: 7, startedAt: 1, name: "busy", cpuTimeNanos: 1_000_000_000)]
        let reader = FakeCPUReader([
            .success(snapshot(busy: 0, idle: 0, at: 0)),
            .success(snapshot(busy: 1, idle: 1, at: 2)),
            .success(snapshot(busy: 2, idle: 2, processes: busy, at: 4)),
            .success(snapshot(busy: 3, idle: 3, processes: busier, at: 6)),
        ])
        let model = CPUModel(reader: reader)
        await model.sample()
        await model.sample()
        model.includeProcesses = true
        await model.sample()
        #expect(model.processesLoadState == .loading)
        await model.sample()
        #expect(model.processesLoadState == .ready)
        #expect(model.topProcesses == [ProcessListRow(subject: ProcessSubject(pid: 7, name: "busy"), value: 0.5)])
    }

    /// The popover's immediate sample can land within the minimum interval of the last
    /// closed tick. It is too soon to measure, but it still becomes the process baseline,
    /// so the next tick lists processes rather than waiting one more interval.
    @Test func processSampleTooSoonAfterATickStillBecomesTheProcessBaseline() async {
        let busy = [ProcessCPUTime(pid: 7, startedAt: 1, name: "busy", cpuTimeNanos: 0)]
        let busier = [ProcessCPUTime(pid: 7, startedAt: 1, name: "busy", cpuTimeNanos: 1_000_000_000)]
        let reader = FakeCPUReader([
            .success(snapshot(busy: 0, idle: 0, at: .zero)),
            .success(snapshot(busy: 1, idle: 1, at: .seconds(2))),
            .success(snapshot(busy: 1, idle: 1, processes: busy, at: .milliseconds(2_100))),
            .success(snapshot(busy: 2, idle: 3, processes: busier, at: .milliseconds(4_100))),
        ])
        let model = CPUModel(reader: reader)
        await model.sample()
        await model.sample()
        model.includeProcesses = true
        await model.sample()
        #expect(model.processesLoadState == .loading)
        #expect(model.history.count == 1)
        await model.sample()
        #expect(model.processesLoadState == .ready)
        #expect(model.topProcesses == [ProcessListRow(subject: ProcessSubject(pid: 7, name: "busy"), value: 0.5)])
        #expect(model.load?.total == 1.0 / 3.0)
    }

    @Test func samplesWithoutProcessesNeverMakeProcessesReady() async {
        let reader = FakeCPUReader([
            .success(snapshot(busy: 0, idle: 0, at: 0)),
            .success(snapshot(busy: 1, idle: 1, at: 2)),
        ])
        let model = CPUModel(reader: reader)
        await model.sample()
        await model.sample()
        #expect(model.processesLoadState == .loading)
    }

    @Test func resetMakesTheNextSampleOnlyABaseline() async {
        let model = CPUModel(
            reader: FakeCPUReader([
                .success(snapshot(busy: 0, idle: 0, at: 0)), .success(snapshot(busy: 10, idle: 10, at: 1)),
                // After a pause: comparing with the snapshot at 1 s would average over the pause.
                .success(snapshot(busy: 110, idle: 10, at: 100)), .success(snapshot(busy: 110, idle: 20, at: 101)),
            ]))
        await model.sample()
        await model.sample()
        #expect(model.load?.total == 0.5)

        model.reset()
        #expect(!model.hasBaseline)
        await model.sample()
        #expect(model.load?.total == 0.5)
        #expect(model.history.elements == [0.5])

        await model.sample()
        #expect(model.load?.total == 0)
        #expect(model.history.elements == [0.5, 0])
    }

    @Test func snapshotCloserThanTheMinimumIntervalIsIgnored() async {
        let model = CPUModel(
            reader: FakeCPUReader([
                .success(snapshot(busy: 0, idle: 0, at: .zero)),
                // Too close to measure: tick counters have a coarse resolution.
                .success(snapshot(busy: 10, idle: 0, at: .milliseconds(50))),
                .success(snapshot(busy: 10, idle: 30, at: .seconds(1))),
            ]))
        await model.sample()
        await model.sample()
        #expect(model.load == nil)
        await model.sample()
        #expect(model.load?.total == 0.25)
    }
}

@Suite @MainActor struct CPUModelLoadHistoryTests {
    @Test func loadHistoryKeepsUserAndSystem() async {
        let model = CPUModel(
            reader: FakeCPUReader([
                .success(snapshot(busy: 0, idle: 0, at: 0)), .success(snapshot(busy: 10, idle: 30, at: 1)),
            ]),
            topology: CPUTopology(chipName: "Test", kinds: [(.unknown, 1)]),
            historyCapacity: 5)
        await model.sample()
        #expect(model.loadHistory.count == 0)
        await model.sample()
        #expect(model.loadHistory.count == 1)
        #expect(model.loadHistory.last == model.load)
        #expect(model.loadHistory.last?.user == 0.25)
        #expect(model.loadHistory.last?.system == 0)
        #expect(model.loadHistory.capacity == 5)
        #expect(model.topology.chipName == "Test")
    }

    /// As in every module. The pause only takes away what the next reading is compared with.
    @Test func afterAPauseTheLastLoadStaysForTwoFailedReads() async {
        let model = CPUModel(
            reader: FakeCPUReader([
                .success(snapshot(busy: 0, idle: 0, at: 0)), .success(snapshot(busy: 1, idle: 1, at: 2)),
            ]))
        for _ in 0..<2 { await model.sample() }
        model.reset()
        // The reader has nothing more: every read fails.
        for _ in 0..<2 {
            await model.sample()
            #expect(model.status == .stale && model.displayedLoad?.total == 0.5)
        }
        await model.sample()
        #expect(model.status == .unavailable && model.displayedLoad == nil)
    }

    /// The first good read after a pause is only a baseline. Nothing from before the failure may show then.
    @Test func noOldValueComesBackAfterADash() async {
        let model = CPUModel(
            reader: FakeCPUReader(
                [.success(snapshot(busy: 0, idle: 0, at: 0)), .success(snapshot(busy: 1, idle: 1, at: 2))]
                    + Array(repeating: .failure(ReadFailure()), count: 3)
                    + [.success(snapshot(busy: 2, idle: 2, at: 20))]))
        for _ in 0..<5 { await model.sample() }
        #expect(model.status == .unavailable)
        model.reset()
        await model.sample()
        #expect(model.status == .ok && model.displayedLoad == nil && model.loadState == .loading)
    }
}
