import Dispatch
import GaugeCore
import SystemKit
import Testing

@testable import DiskFeature

private let idle = [drive(1, read: 0, written: 0)]
private let busy = [drive(1, read: 6_000_000, written: 1_000_000)]

@Suite @MainActor struct DiskModelTests {
    private let clock = TestClock()

    private func model(_ reader: FakeDiskReader, patience: Duration = .seconds(30)) -> DiskModel {
        DiskModel(reader: reader, now: { [clock] in clock.now }, patience: patience)
    }

    @Test func firstActivitySampleIsBaselineSecondProducesRates() async {
        let model = model(FakeDiskReader(activity: [.success(activity(idle, at: 0)), .success(activity(busy, at: 2))]))
        await model.sample()
        #expect(model.rates == nil)
        await model.sample()
        #expect(model.rates == DiskRates(readBytesPerSecond: 3_000_000, writeBytesPerSecond: 500_000))
        #expect(model.rateHistory.count == 1)
        #expect(model.activityStatus == .ok)
    }

    @Test func closedReadsOnlyTheStartupVolumeEvery30Seconds() async {
        let reader = FakeDiskReader(
            startup: [.success(volumes([startup()], at: 0)), .success(volumes([startup()], at: 31))])
        let model = model(reader)
        await model.sample()
        clock.advance(by: .seconds(2))
        await model.sample()
        #expect(reader.startupReadCount == 1)
        clock.advance(by: .seconds(29))
        await model.sample()
        #expect(reader.startupReadCount == 2)
        #expect(reader.volumesReadCount == 0)
        #expect(model.displayedStartupVolume == startup())
        #expect(model.volumes.isEmpty)
    }

    @Test func openReadsTheFullListAtOnceThenEvery30Seconds() async {
        let list = [startup(), volume("USB", kind: .external)]
        let reader = FakeDiskReader(
            volumes: [.success(volumes(list, at: 0)), .success(volumes(list, at: 31))],
            startup: [.success(volumes([startup()], at: 0))])
        let model = model(reader)
        await model.sample()
        #expect(reader.startupReadCount == 1)

        model.isDetailOpen = true
        await model.sample()
        #expect(reader.volumesReadCount == 1)
        #expect(model.volumes == list && model.volumesLoadState == .ready)
        clock.advance(by: .seconds(2))
        await model.sample()
        #expect(reader.volumesReadCount == 1)
        clock.advance(by: .seconds(29))
        await model.sample()
        #expect(reader.volumesReadCount == 2)
        #expect(reader.startupReadCount == 1)
    }

    @Test func volumesAreDueRules() {
        let t0 = origin
        #expect(DiskModel.volumesAreDue(lastRead: nil, now: t0, invalidated: false))
        #expect(!DiskModel.volumesAreDue(lastRead: t0, now: t0 + .seconds(29), invalidated: false))
        #expect(DiskModel.volumesAreDue(lastRead: t0, now: t0 + .seconds(30), invalidated: false))
        #expect(DiskModel.volumesAreDue(lastRead: t0, now: t0 + .seconds(1), invalidated: true))
    }

    @Test func volumeChangeWhileOpenRereadsTheList() async {
        let list = [startup()]
        let reader = FakeDiskReader(volumes: [.success(volumes(list, at: 0)), .success(volumes(list, at: 2))])
        let model = model(reader)
        model.isDetailOpen = true
        await model.sample()
        model.volumesDidChange()
        clock.advance(by: .seconds(2))
        await model.sample()
        #expect(reader.volumesReadCount == 2)
        clock.advance(by: .seconds(2))
        await model.sample()
        #expect(reader.volumesReadCount == 2)
    }

    @Test func volumeChangeWhileClosedOnlyMarksTheListStale() async {
        let list = [startup(), volume("USB", kind: .external)]
        let reader = FakeDiskReader(
            volumes: [.success(volumes(list, at: 0)), .success(volumes([startup()], at: 4))],
            startup: [.success(volumes([startup()], at: 2))])
        let model = model(reader)
        model.isDetailOpen = true
        await model.sample()
        model.isDetailOpen = false

        model.volumesDidChange()
        clock.advance(by: .seconds(2))
        await model.sample()
        #expect(reader.volumesReadCount == 1 && reader.startupReadCount == 0)
        // The old list (with a volume that may be gone) is not shown as current on the next open.
        model.isDetailOpen = true
        #expect(model.volumesLoadState == .loading)
        clock.advance(by: .seconds(2))
        await model.sample()
        #expect(reader.volumesReadCount == 2 && model.volumes == [startup()])
        #expect(model.volumesLoadState == .ready)
    }

    @Test func activityFailureMarksStaleThenUnavailableWhileVolumesStayOK() async {
        let reader = FakeDiskReader(
            activity: [.success(activity(idle, at: 0)), .failure(ReadFailure())],
            startup: [.success(volumes([startup()], at: 0))])
        let model = model(reader)
        await model.sample()
        await model.sample()
        #expect(model.activityStatus == .stale)
        await model.sample()
        #expect(model.activityStatus == .stale)
        await model.sample()
        #expect(model.activityStatus == .unavailable)
        #expect(model.displayedRates == nil)
        #expect(model.volumesStatus == .ok)
        #expect(model.displayedStartupVolume == startup())
    }

    @Test func volumeFailureKeepsTheLastStartupVolumeAsStale() async {
        let model = model(FakeDiskReader(startup: [.success(volumes([startup()], at: 0))]))
        await model.sample()
        clock.advance(by: .seconds(30))
        await model.sample()
        #expect(model.volumesStatus == .stale)
        #expect(model.displayedStartupVolume == startup())
        clock.advance(by: .seconds(30))
        await model.sample()
        clock.advance(by: .seconds(30))
        await model.sample()
        #expect(model.volumesStatus == .unavailable)
        #expect(model.displayedStartupVolume == nil)
    }

    @Test func failedVolumeReadBacksOffInsteadOfRetryingEveryTick() async {
        let reader = FakeDiskReader()
        let model = model(reader)
        model.isDetailOpen = true
        await model.sample()
        for _ in 0..<5 {
            clock.advance(by: .seconds(2))
            await model.sample()
        }
        #expect(reader.volumesReadCount == 1)
        clock.advance(by: .seconds(20))
        await model.sample()
        #expect(reader.volumesReadCount == 2)
    }

    @Test func noVolumeReadStartsWhileOneIsInFlight() async {
        let release = DispatchSemaphore(value: 0)
        let reader = FakeDiskReader(
            startup: [.success(volumes([startup()], at: 0))], volumeGate: { release.wait() })
        let model = model(reader)
        let first = Task { await model.sample() }
        #expect(await waitUntil { reader.startupReadCount == 1 })
        await model.sample()
        #expect(reader.startupReadCount == 1 && reader.volumesReadCount == 0)
        #expect(await waitUntil { reader.activityReadCount == 2 })
        release.signal()
        await first.value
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

    @Test func failureBeforeAnySuccessIsUnavailable() async {
        let model = model(FakeDiskReader())
        await model.sample()
        #expect(model.activityStatus == .unavailable)
        #expect(model.volumesStatus == .unavailable)
    }

    @Test func outOfOrderVolumesSnapshotIsIgnored() async {
        let newer = [startup(used: 0.5)]
        let reader = FakeDiskReader(
            volumes: [.success(volumes(newer, at: 5)), .success(volumes([startup(used: 0.9)], at: 1))])
        let model = model(reader)
        model.isDetailOpen = true
        await model.sample()
        clock.advance(by: .seconds(30))
        await model.sample()
        #expect(reader.volumesReadCount == 2)
        #expect(model.volumes == newer)
    }

    @Test func activityCloserThanMinimumIntervalIsIgnored() async {
        let model = model(
            FakeDiskReader(activity: [
                .success(activity(idle, at: 0)), .success(activity(busy, at: .milliseconds(100))),
            ]))
        await model.sample()
        await model.sample()
        #expect(model.rates == nil)
    }

    @Test func goodReadRightAfterAFailureRecoversEvenWhenTooSoonToMeasure() async {
        let model = model(
            FakeDiskReader(activity: [
                .success(activity(idle, at: 0)), .failure(ReadFailure()),
                .success(activity(busy, at: .milliseconds(100))),
            ]))
        await model.sample()
        await model.sample()
        #expect(model.activityStatus == .stale)
        await model.sample()
        #expect(model.activityStatus == .ok)
    }

    @Test func usedHistoryFollowsTheStartupVolume() async {
        let model = model(FakeDiskReader(startup: [.success(volumes([startup(used: 0.75)], at: 0))]))
        await model.sample()
        await model.sample()
        #expect(model.usedHistory.elements == [0.75, 0.75])
    }

    @Test func resetMakesTheNextActivitySampleABaselineAndRereadsVolumes() async {
        let reader = FakeDiskReader(
            activity: [
                .success(activity(idle, at: 0)), .success(activity(busy, at: 2)), .success(activity(idle, at: 4)),
            ],
            startup: [.success(volumes([startup()], at: 0)), .success(volumes([startup()], at: 4))])
        let model = model(reader)
        await model.sample()
        await model.sample()
        #expect(model.rateHistory.count == 1)
        model.reset()
        #expect(model.rates == nil)
        await model.sample()
        #expect(model.rateHistory.count == 1)
        #expect(model.rates == nil)
        #expect(reader.startupReadCount == 2)
    }

    @Test func loadStatesDistinguishLoadingFromUnavailable() async {
        let loading = model(FakeDiskReader())
        #expect(loading.activityLoadState == .loading && loading.startupLoadState == .loading)
        await loading.sample()
        #expect(loading.activityLoadState == .unavailable && loading.startupLoadState == .unavailable)

        let ready = model(
            FakeDiskReader(
                activity: [.success(activity(idle, at: 0)), .success(activity(busy, at: 2))],
                startup: [.success(volumes([startup()], at: 0))]))
        await ready.sample()
        #expect(ready.activityLoadState == .loading && ready.startupLoadState == .ready)
        // Closed: only the startup volume was read, so the list is still loading.
        #expect(ready.volumesLoadState == .loading)
        await ready.sample()
        #expect(ready.activityLoadState == .ready)
    }
}

/// Polls `condition` on the main actor until it holds or `timeout` passes.
@MainActor private func waitUntil(
    timeout: Duration = .seconds(10), _ condition: @MainActor () -> Bool
) async -> Bool {
    let deadline = ContinuousClock.now + timeout
    while !condition() {
        guard ContinuousClock.now < deadline else { return false }
        try? await Task.sleep(for: .milliseconds(5))
    }
    return true
}

@Suite @MainActor struct DiskModelOptionsTests {
    @Test func purgeableSpaceCountsAsFreeUnlessTurnedOff() async {
        let disk = volume("Macintosh HD", id: "/", startup: true, total: 1000, free: 400, purgeable: 200)
        let model = DiskModel(reader: FakeDiskReader(volumes: [.success(volumes([disk], at: 0))]))
        model.isDetailOpen = true
        await model.sample()
        #expect(model.volumes.first?.availableBytes == 400 && model.startupVolume?.usedFraction == 0.6)
        model.countsPurgeableAsFree = false
        #expect(model.volumes.first?.availableBytes == 200 && model.startupVolume?.usedFraction == 0.8)
    }

    @Test func fullListKeepsUnmountedVolumesAndDriveRatesFollowActivity() async {
        let spare = UnmountedVolume(id: "disk6s1", name: "Spare", sizeBytes: 10, fileSystemKind: "exfat")
        let reader = FakeDiskReader(
            activity: [
                .success(activity([drive(1, read: 0, written: 0)], at: 0)),
                .success(activity([drive(1, read: 2_000, written: 4_000)], at: 2)),
            ],
            volumes: [.success(VolumesSnapshot(volumes: [startup()], unmounted: [spare], timestamp: origin))])
        let model = DiskModel(reader: reader)
        model.isDetailOpen = true
        await model.sample()
        #expect(model.unmountedVolumes == [spare] && model.driveRates.isEmpty)
        await model.sample()
        #expect(model.driveRates.map(\.rates) == [DiskRates(readBytesPerSecond: 1_000, writeBytesPerSecond: 2_000)])
    }

    @Test func trackedVolumesReadTheFullListWhileClosedAndKeepHistory() async {
        let backup = volume("Backup", kind: .external, total: 100, free: 25, uuid: "U-1")
        let reader = FakeDiskReader(volumes: [.success(volumes([startup(), backup], at: 0))])
        let model = DiskModel(reader: reader)
        var listed: [[Volume]] = []
        model.onVolumeList = { listed.append($0) }
        model.trackedVolumeIDs = ["U-1"]
        await model.sample()
        #expect(reader.volumesReadCount == 1 && reader.startupReadCount == 0)
        #expect(model.volume(uuid: "U-1") == backup && model.volumeHistory(uuid: "U-1") == [0.75])
        #expect(model.volume(uuid: "U-2") == nil && model.volumeHistory(uuid: "U-2").isEmpty)
        #expect(listed == [[startup(), backup]])
    }

    @Test func refreshVolumeListReadsTheFullListOnce() async {
        let reader = FakeDiskReader(volumes: [.success(volumes([startup()], at: 0))])
        let model = DiskModel(reader: reader)
        await model.refreshVolumeList()
        #expect(reader.volumesReadCount == 1 && reader.activityReadCount == 0 && model.volumes == [startup()])
    }
}
