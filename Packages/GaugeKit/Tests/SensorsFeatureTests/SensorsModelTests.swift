import GaugeCore
import GaugeTestSupport
import Testing

@testable import SensorsFeature

@Suite @MainActor struct SensorsModelTests {
    @Test func firstSampleProducesValues() async {
        let model = SensorsModel(
            reader: FakeSensorReader([.success(snapshot(sensors: [cpuSensor(52)], fans: [fan(0, rpm: 2000)], at: 0))]))
        #expect(model.loadState == .loading)
        await model.sample()
        #expect(model.hottest?.celsius == 52)
        #expect(model.history.elements == [52])
        #expect(model.fanHistory.elements == [2000])
        #expect(model.status == .ok)
        #expect(model.loadState == .ready)
        #expect(model.displayedFastestFan == fan(0, rpm: 2000))
    }

    @Test func failureMarksStaleThenUnavailable() async {
        let model = SensorsModel(
            reader: FakeSensorReader([
                .success(snapshot(sensors: [cpuSensor(52)], at: 0)), .failure(ReadFailure()),
                .failure(ReadFailure()), .failure(ReadFailure()),
            ]))
        await model.sample()
        await model.sample()
        #expect(model.status == .stale)
        #expect(model.displayedHottest?.celsius == 52)
        await model.sample()
        #expect(model.status == .stale)
        await model.sample()
        #expect(model.status == .unavailable)
        #expect(model.displayedHottest == nil)
        #expect(model.displayedFastestFan == nil)
        #expect(model.loadState == .unavailable)
    }

    @Test func failureBeforeAnySuccessIsUnavailable() async {
        let model = SensorsModel(reader: FakeSensorReader([.failure(ReadFailure())]))
        await model.sample()
        #expect(model.status == .unavailable)
        #expect(model.hottest == nil)
    }

    @Test func recoversAfterFailures() async {
        let model = SensorsModel(
            reader: FakeSensorReader([
                .success(snapshot(sensors: [cpuSensor(50)], at: 0)), .failure(ReadFailure()),
                .failure(ReadFailure()), .failure(ReadFailure()), .success(snapshot(sensors: [cpuSensor(60)], at: 4)),
            ]))
        for _ in 0..<5 { await model.sample() }
        #expect(model.status == .ok)
        #expect(model.displayedHottest?.celsius == 60)
        #expect(model.history.elements == [50, 60])
    }

    @Test func outOfOrderSnapshotIsIgnored() async {
        let model = SensorsModel(
            reader: FakeSensorReader([
                .success(snapshot(sensors: [cpuSensor(50)], at: 2)),
                .success(snapshot(sensors: [cpuSensor(70)], at: 1)),
                .success(snapshot(sensors: [cpuSensor(80)], at: 2)),
            ]))
        for _ in 0..<3 { await model.sample() }
        #expect(model.hottest?.celsius == 50)
        #expect(model.history.elements == [50])
        #expect(model.status == .ok)
    }

    @Test func historyIsBoundedByCapacity() async {
        let results = (0..<5).map {
            Result<SensorSnapshot, any Error>.success(snapshot(sensors: [cpuSensor(Double(40 + $0))], at: $0))
        }
        let model = SensorsModel(reader: FakeSensorReader(results), historyCapacity: 3)
        for _ in results { await model.sample() }
        #expect(model.history.elements == [42, 43, 44])
    }

    @Test func includeAllReachesTheReader() async {
        let reader = FakeSensorReader([.success(snapshot(sensors: [cpuSensor(50)], at: 0))])
        let model = SensorsModel(reader: reader)
        model.includeAll = true
        await model.sample()
        #expect(reader.includeAllRequests == [true])
    }

    @Test func sensorsWithoutAHottestCategoryAddNoHistory() async {
        let battery = Sensor(
            id: "hid:gas gauge battery", rawKey: "gas gauge battery", source: .hid, label: "Battery",
            category: .battery, celsius: 34)
        let model = SensorsModel(reader: FakeSensorReader([.success(snapshot(sensors: [battery], at: 0))]))
        await model.sample()
        #expect(model.sensors == [battery])
        #expect(model.hottest == nil)
        #expect(model.history.elements.isEmpty)
        // Data arrived, so the dropdown shows it (and "—" for the hottest) instead of spinning.
        #expect(model.loadState == .ready)
    }

    /// The Fans dropdown's graph draws one line per fan, so each fan keeps its own samples.
    @Test func eachFanKeepsItsOwnBoundedHistory() async {
        let results = (0..<4).map { second in
            Result<SensorSnapshot, any Error>.success(
                snapshot(fans: [fan(0, rpm: Double(1_000 + second)), fan(1, rpm: Double(2_000 + second))], at: second))
        }
        let model = SensorsModel(reader: FakeSensorReader(results), historyCapacity: 3)
        for _ in results { await model.sample() }
        #expect(model.fanSamples(index: 0) == [1_001, 1_002, 1_003])
        #expect(model.fanSamples(index: 1) == [2_001, 2_002, 2_003])
        #expect(model.fanSamples(index: 2).isEmpty)
        #expect(model.fanHistory.elements == [2_001, 2_002, 2_003])
    }

    /// A fan that is no longer reported loses its samples, so its line doesn't linger.
    @Test func fansNoLongerReportedDropTheirHistory() async {
        let model = SensorsModel(
            reader: FakeSensorReader([
                .success(snapshot(fans: [fan(0, rpm: 1_000), fan(1, rpm: 2_000)], at: 0)),
                .success(snapshot(fans: [fan(0, rpm: 1_100)], at: 1)),
            ]))
        await model.sample()
        await model.sample()
        #expect(model.fanSamples(index: 0) == [1_000, 1_100])
        #expect(model.fanSamples(index: 1).isEmpty)
    }
}
