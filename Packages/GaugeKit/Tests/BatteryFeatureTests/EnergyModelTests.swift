import Foundation
import GaugeCore
import Testing

@testable import BatteryFeature
@testable import SystemKit

/// Polls `condition` on the main actor until it holds or ten seconds pass.
@MainActor func eventually(_ condition: @MainActor () -> Bool) async -> Bool {
    let deadline = ContinuousClock.now + .seconds(10)
    while !condition() {
        guard ContinuousClock.now < deadline else { return false }
        try? await Task.sleep(for: .milliseconds(2))
    }
    return true
}

@Suite @MainActor struct EnergyModelTests {
    /// Long enough that only the test's own calls take readings after the first.
    private static let never: Duration = .seconds(600)

    /// An open model that has taken the script's first reading.
    private func opened(_ script: [EnergySnapshot?]) async -> (EnergyModel, FakeEnergyReader) {
        let reader = FakeEnergyReader(script)
        let model = EnergyModel(reader: reader, firstInterval: Self.never)
        model.open()
        #expect(await eventually { reader.readCount == 1 && model.status != .stale })
        return (model, reader)
    }

    @Test func openingTakesTwoReadingsAndListsThePowerBetweenThem() async {
        let reader = FakeEnergyReader([
            energySnapshot(at: 0, [1: 100, 2: 10]), energySnapshot(at: 1, [1: 101, 2: 15]),
        ])
        let model = EnergyModel(reader: reader, firstInterval: .milliseconds(1))
        model.open()
        #expect(model.loadState == .loading)
        #expect(await eventually { model.loadState == .ready })
        #expect(model.rows.map(\.subject.name) == ["p2", "p1"])
        #expect(model.rows.map(\.value) == [5, 1])
        #expect(reader.readCount == 2)
        model.close()
    }

    /// Counters since the processes started are no power: the list waits for the second reading.
    @Test func theFirstReadingListsNothing() async {
        let (model, _) = await opened([energySnapshot(at: 0, [1: 5_000])])
        #expect(model.loadState == .loading)
        #expect(model.rows.isEmpty)
        model.close()
    }

    @Test func eachReadingIsComparedWithTheOneBefore() async {
        let (model, _) = await opened([
            energySnapshot(at: 0, [1: 0]), energySnapshot(at: 2, [1: 10]), energySnapshot(at: 4, [1: 12]),
        ])
        await model.sample()
        #expect(model.rows.map(\.value) == [5])
        await model.sample()
        #expect(model.rows.map(\.value) == [1])
        model.close()
    }

    /// A tick right after opening: too short to measure, and the first reading stays the baseline.
    @Test func aReadingTooSoonAfterTheOneBeforeIsDropped() async {
        let (model, _) = await opened([
            energySnapshot(at: 0, [1: 0]), energySnapshot(at: 0.1, [1: 9]), energySnapshot(at: 1, [1: 10]),
        ])
        await model.sample()
        #expect(model.loadState == .loading)
        await model.sample()
        #expect(model.rows.map(\.value) == [10])
        model.close()
    }

    /// Reopened an hour later, the old reading would average over that hour.
    @Test func reopeningStartsAfresh() async {
        let (model, reader) = await opened([
            energySnapshot(at: 0, [1: 0]), energySnapshot(at: 1, [1: 3]), energySnapshot(at: 3_600, [1: 7_200]),
            energySnapshot(at: 3_601, [1: 7_201]),
        ])
        await model.sample()
        #expect(model.rows.map(\.value) == [3])
        model.close()
        #expect(model.rows.map(\.value) == [3])
        model.open()
        #expect(model.loadState == .loading)
        #expect(await eventually { reader.readCount == 3 && model.status == .ok })
        #expect(model.loadState == .loading)
        await model.sample()
        #expect(model.rows.map(\.value) == [1])
        model.close()
    }

    @Test func resumingMeasuresFromTheNextReading() async {
        let (model, _) = await opened([
            energySnapshot(at: 0, [1: 0]), energySnapshot(at: 100, [1: 500]), energySnapshot(at: 101, [1: 502]),
        ])
        model.resetBaseline()
        await model.sample()
        #expect(model.loadState == .loading)
        await model.sample()
        #expect(model.rows.map(\.value) == [2])
        model.close()
    }

    @Test func nothingIsReadWhileClosed() async {
        let reader = FakeEnergyReader([energySnapshot(at: 0, [1: 0])])
        let model = EnergyModel(reader: reader)
        await model.sample()
        #expect(reader.readCount == 0)
        #expect(!model.isOpen)
    }

    @Test func aReadingThatEndsAfterClosingIsDropped() async {
        let (model, reader) = await opened([energySnapshot(at: 0, [1: 0]), energySnapshot(at: 1, [1: 5])])
        reader.isHeld = true
        let sample = Task { await model.sample() }
        #expect(await eventually { reader.readCount == 2 })
        model.close()
        reader.isHeld = false
        await sample.value
        #expect(!model.hasSample && model.rows.isEmpty)
        #expect(reader.readCount == 2)
    }

    @Test func aFailedFirstReadingIsUnavailable() async {
        let (model, _) = await opened([nil])
        #expect(model.loadState == .unavailable)
        model.close()
    }

    @Test func theListOutlastsAFailureButNotThree() async {
        let (model, _) = await opened([
            energySnapshot(at: 0, [1: 0]), energySnapshot(at: 1, [1: 5]), nil, nil, nil,
            energySnapshot(at: 5, [1: 9]),
        ])
        for _ in 0..<3 { await model.sample() }
        #expect(model.loadState == .ready && model.status == .stale)
        #expect(model.rows.map(\.value) == [5])
        await model.sample()
        #expect(model.loadState == .unavailable)
        // Back again: averaged over all the time since the last good reading.
        await model.sample()
        #expect(model.loadState == .ready)
        #expect(model.rows.map(\.value) == [1])
        model.close()
    }

    /// Two helpers that together outrank a bigger process, and options applied without a new reading.
    @Test func anAppIsAddedUpBeforeTheListIsCut() async {
        let app = "/Applications/App.app"
        func process(_ pid: Int32) -> ProcessOwners.Process {
            .init(identity: ProcessIdentity(pid: pid, startedAt: 1), executablePath: nil, appPath: app, mayQuit: true)
        }
        let owners = ProcessOwners(
            processes: [1: process(1), 2: process(2)],
            apps: [app: .init(name: "App", mainPIDs: [1], showTargets: [], quitTargets: [])])
        let (model, reader) = await opened([
            energySnapshot(at: 0, [1: 0, 2: 0, 3: 0]),
            energySnapshot(at: 1, [1: 3, 2: 3, 3: 4], owners: owners),
        ])
        model.limit = 1
        await model.sample()
        #expect(model.rows.map(\.subject.name) == ["App"])
        #expect(model.rows.map(\.value) == [6])
        model.groupsProcesses = false
        #expect(model.rows.map(\.subject.name) == ["p3"])
        model.limit = 3
        #expect(model.rows.map(\.value) == [4, 3, 3])
        #expect(reader.readCount == 2)
        model.close()
    }
}
