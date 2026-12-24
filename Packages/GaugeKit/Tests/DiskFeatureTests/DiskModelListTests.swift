import Dispatch
import GaugeTestSupport
import SystemKit
import Testing
import os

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
        let other = volume("Other", total: 0, free: 0, uuid: "U-2", measured: false)
        let reader = FakeDiskReader(
            volumes: (0..<3).map { .success(volumes([startup(), other], at: $0)) })
        let model = model(reader)
        model.trackedVolumeIDs = ["U-1"]
        await model.sample()
        // The list is shown; the volume never measured is the one that is still loading.
        #expect(model.volumesLoadState == .ready && model.volumes.last?.isMeasured == false)
        model.isDetailOpen = true
        await model.sample()
        await model.refreshVolumeList()
        #expect(reader.measured == [["U-1"], nil, nil])
        #expect(model.volumesLoadState == .ready)
    }

    /// One chosen volume, and another that was seen when the dropdown was last open.
    @Test func aListOfNamesKeepsTheFiguresReadBefore() async {
        let chosen = volume("Chosen", uuid: "U-1")
        let other = volume("Other", kind: .external, total: 500, free: 100, uuid: "U-2")
        let named = volume("Other", total: 0, free: 0, uuid: "U-2", measured: false)
        let reader = FakeDiskReader(
            volumes: [
                .success(volumes([startup(), chosen, other], at: 0)),
                .success(volumes([startup(), chosen, named], at: 31)),
            ])
        let model = model(reader)
        model.trackedVolumeIDs = ["U-1"]
        model.isDetailOpen = true
        await model.sample()
        model.isDetailOpen = false
        clock.advance(by: .seconds(31))
        await model.sample()
        #expect(reader.volumesReadCount == 2)
        #expect(model.volumes == [startup(), chosen, other])
        #expect(model.volumesLoadState == .ready)
    }

    @Test func theRatesDoNotWaitForTheVolumes() async {
        let release = DispatchSemaphore(value: 0)
        let calls = OSAllocatedUnfairLock(initialState: 0)
        let reader = FakeDiskReader(
            activity: [
                .success(activity([drive(1, read: 0, written: 0)], at: 0)),
                .success(activity([drive(1, read: 4_000, written: 2_000)], at: 2)),
            ],
            startup: [.success(volumes([startup()], at: 0)), .success(volumes([startup()], at: 31))],
            volumeGate: {
                let call = calls.withLock {
                    $0 += 1
                    return $0
                }
                if call > 1 { release.wait() }
            })
        let model = model(reader)
        await model.sample()
        clock.advance(by: .seconds(31))
        let second = Task { await model.sample() }
        #expect(await waitUntil { reader.startupReadCount == 2 })
        #expect(await waitUntil(timeout: .seconds(2)) { model.rates != nil })
        release.signal()
        await second.value
    }
}
