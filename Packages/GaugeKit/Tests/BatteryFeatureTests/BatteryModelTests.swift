import GaugeCore
import GaugeTestSupport
import Testing

@testable import BatteryFeature

@Suite @MainActor struct BatteryModelTests {
    @Test func startsStaleWithNoData() {
        let model = BatteryModel(reader: FakeBatteryReader([]))
        #expect(model.status == .stale)
        #expect(model.snapshot == nil)
        #expect(model.history.count == 0)
    }

    @Test func firstSuccessfulSampleIsImmediatelyReady() async {
        let model = BatteryModel(reader: FakeBatteryReader([.success(batterySnapshot(charge: 0.8))]))
        await model.sample()
        #expect(model.snapshot != nil)
        #expect(model.history.last == 0.8)
        #expect(model.status == .ok)
    }

    @Test func overlappingSamplesRunOneAfterTheOther() async {
        let model = BatteryModel(
            reader: FakeBatteryReader([
                .success(batterySnapshot(charge: 0.8)), .success(batterySnapshot(charge: 0.6)),
            ]))
        async let first: Void = model.sample()
        async let second: Void = model.sample()
        _ = await (first, second)
        #expect(model.history.elements == [0.8, 0.6])
        #expect(model.snapshot?.charge == 0.6)
    }

    @Test func readerFailureMarksStaleThenUnavailable() async {
        let good = batterySnapshot(charge: 0.8)
        let model = BatteryModel(
            reader: FakeBatteryReader([
                .success(good), .failure(ReadFailure()), .failure(ReadFailure()), .failure(ReadFailure()),
            ]))
        await model.sample()
        await model.sample()
        #expect(model.status == .stale)
        #expect(model.displayedSnapshot == good)

        await model.sample()
        #expect(model.status == .stale)
        await model.sample()
        #expect(model.status == .unavailable)
        #expect(model.displayedSnapshot == nil)
    }

    @Test func firstReadFailingIsUnavailable() async {
        let model = BatteryModel(reader: FakeBatteryReader([.failure(ReadFailure())]))
        await model.sample()
        #expect(model.status == .unavailable)
        #expect(model.displayedSnapshot == nil)
    }

    @Test func successAfterFailuresRecovers() async {
        let model = BatteryModel(
            reader: FakeBatteryReader([.failure(ReadFailure()), .success(batterySnapshot(charge: 0.5))]))
        await model.sample()
        await model.sample()
        #expect(model.status == .ok)
        #expect(model.displayedSnapshot?.charge == 0.5)
    }

    @Test func historyKeepsCapacity() async {
        let results = (0..<5).map {
            Result<BatterySnapshot, any Error>.success(batterySnapshot(charge: Double($0) / 10))
        }
        let model = BatteryModel(reader: FakeBatteryReader(results), historyCapacity: 3)
        for _ in results { await model.sample() }
        #expect(model.history.count == 3)
        #expect(model.history.elements == [0.2, 0.3, 0.4])
    }
}

/// What the whole Mac draws, as the Power tile shows it.
@Suite @MainActor struct BatterySystemWattsTests {
    @Test func theLastFiveSecondsAreAveraged() async {
        var time = ContinuousClock.now
        let watts: [Double] = [60, 10, 12, 14, 16, 18]
        let model = BatteryModel(
            reader: FakeBatteryReader(watts.map { .success(batterySnapshot(systemWatts: $0)) }), now: { time })
        #expect(model.displayedSystemWatts == nil)
        await model.sample()
        #expect(model.displayedSystemWatts == 60)
        for _ in watts.dropFirst() {
            time += .seconds(1)
            await model.sample()
        }
        #expect(model.displayedSystemWatts == 14)
        #expect(model.snapshot?.systemWatts == 18)
    }

    @Test func aSampleWithoutAFigureHidesIt() async {
        let model = BatteryModel(
            reader: FakeBatteryReader([.success(batterySnapshot(systemWatts: 10)), .success(batterySnapshot())]))
        await model.sample()
        await model.sample()
        #expect(model.status == .ok)
        #expect(model.displayedSystemWatts == nil)
    }

    @Test func itStaysWhileStaleAndGoesWhenUnavailable() async {
        let model = BatteryModel(reader: FakeBatteryReader([.success(batterySnapshot(systemWatts: 10))]))
        await model.sample()
        await model.sample()
        #expect(model.status == .stale)
        #expect(model.displayedSystemWatts == 10)
        await model.sample()
        await model.sample()
        #expect(model.status == .unavailable)
        #expect(model.displayedSystemWatts == nil)
    }
}

/// macOS's own maximum capacity, which replaces the one worked out from the battery (0.89 in
/// the fake's snapshots).
@Suite @MainActor struct BatteryMaximumCapacityTests {
    @Test func macOSFigureReplacesTheWorkedOutOne() async {
        let model = BatteryModel(
            reader: FakeBatteryReader([.success(batterySnapshot())], maximumCapacities: [0.91]))
        #expect(model.displayedMaximumCapacity == nil)
        await model.sample()
        #expect(model.displayedMaximumCapacity == 0.89)
        await model.refreshMaximumCapacity()
        #expect(model.displayedMaximumCapacity == 0.91)
    }

    @Test func aFailedReadKeepsTheLastFigure() async {
        var time = ContinuousClock.now
        let reader = FakeBatteryReader([.success(batterySnapshot())], maximumCapacities: [0.91, nil])
        let model = BatteryModel(reader: reader, now: { time })
        await model.sample()
        await model.refreshMaximumCapacity()
        time += BatteryModel.maximumCapacityInterval
        await model.refreshMaximumCapacity()
        #expect(reader.maximumCapacityReadCount == 2)
        #expect(model.displayedMaximumCapacity == 0.91)
    }

    @Test func itIsAskedForAtMostOnceAnHour() async {
        var time = ContinuousClock.now
        let reader = FakeBatteryReader([], maximumCapacities: [0.91, 0.9])
        let model = BatteryModel(reader: reader, now: { time })
        await model.refreshMaximumCapacity()
        time += .seconds(3599)
        await model.refreshMaximumCapacity()
        #expect(reader.maximumCapacityReadCount == 1)
        time += .seconds(1)
        await model.refreshMaximumCapacity()
        #expect(reader.maximumCapacityReadCount == 2 && model.reportedMaximumCapacity == 0.9)
    }

    @Test func unavailableDataShowsNoFigure() async {
        let model = BatteryModel(reader: FakeBatteryReader([.failure(ReadFailure())], maximumCapacities: [0.91]))
        await model.sample()
        await model.refreshMaximumCapacity()
        #expect(model.displayedMaximumCapacity == nil)
    }
}
