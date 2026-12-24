import Dispatch
import SystemKit
import Testing

@testable import DiskFeature

/// Volume lists that take long, or that are wanted again while one is being read.
@Suite @MainActor struct DiskModelListTests {
    private let clock = TestClock()

    private func model(_ reader: FakeDiskReader, patience: Duration = .seconds(30)) -> DiskModel {
        DiskModel(reader: reader, now: { [clock] in clock.now }, patience: patience)
    }

    /// A disk that stopped answering holds the list up for good.
    @Test func aStuckListNeverHoldsBackTheStartupDisk() async {
        let release = DispatchSemaphore(value: 0)
        let reader = FakeDiskReader(
            volumes: [.success(volumes([startup(used: 0.9)], at: 90))],
            startup: [.success(volumes([startup(used: 0.5)], at: 0)), .success(volumes([startup()], at: 30))],
            listGate: { release.wait() })
        let model = model(reader, patience: .milliseconds(20))
        model.isDetailOpen = true
        await model.sample()
        #expect(model.startupVolume == startup(used: 0.5))
        clock.advance(by: .seconds(30))
        await model.sample()
        #expect(model.startupVolume == startup())
        #expect(reader.volumesReadCount == 1 && reader.startupReadCount == 2)
        release.signal()
        #expect(await waitUntil { model.volumes == [startup(used: 0.9)] })
    }

    /// Two partitions of one disk mount one after the other.
    @Test func aListAskedForDuringAReadGetsAReadOfItsOwn() async {
        let release = DispatchSemaphore(value: 0)
        let first = [startup()]
        let second = [startup(), volume("Second")]
        let reader = FakeDiskReader(
            volumes: [.success(volumes(first, at: 0)), .success(volumes(second, at: 1))],
            listGate: { release.wait() })
        let model = model(reader)
        let one = Task { await model.listVolumes(measuringAll: false) }
        #expect(await waitUntil { reader.volumesReadCount == 1 })
        let two = Task { await model.listVolumes(measuringAll: false) }
        try? await Task.sleep(for: .milliseconds(20))
        release.signal()
        release.signal()
        await one.value
        await two.value
        #expect(reader.volumesReadCount == 2 && model.volumes == second)
    }

    @Test func onlyWatchedVolumesAreMeasuredUntilTheyAreLookedAt() async {
        let other = volume("Other", total: 0, free: 0, uuid: "U-2")
        let reader = FakeDiskReader(
            volumes: (0..<3).map { .success(volumes([startup(), other], at: $0)) })
        let model = model(reader)
        model.trackedVolumeIDs = ["U-1"]
        await model.sample()
        #expect(model.volumesLoadState == .loading)
        model.isDetailOpen = true
        await model.sample()
        await model.refreshVolumeList()
        #expect(reader.measured == [["U-1"], nil, nil])
        #expect(model.volumesLoadState == .ready)
    }
}
