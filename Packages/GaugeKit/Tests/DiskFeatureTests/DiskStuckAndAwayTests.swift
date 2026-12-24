import GaugeCore
import GaugeTestSupport
import GaugeUI
import SwiftUI
import SystemKit
import Testing
import os

@testable import DiskFeature

/// What the second review found: a paused dropdown, disks that are away or don't answer.
@Suite(.serialized, .survivesRunLoopStops) @MainActor struct DiskStuckAndAwayTests {
    /// Monitoring is paused: nothing tells the feature that its dropdown opened.
    @Test func aPausedDropdownReadsWhatWasNeverRead() async throws {
        let named = volume("Stick", kind: .external, total: 0, free: 0, uuid: "U-STICK", measured: false)
        let stick = volume("Stick", kind: .external, total: 1000, free: 250, uuid: "U-STICK")
        let reader = FakeDiskReader(
            volumes: [
                .success(volumes([boardStartup, named], at: 0)), .success(volumes([boardStartup, stick], at: 1)),
            ])
        let store = TestDefaults()
        let monitor = DiskMonitor(
            reader: reader, volumeActions: FakeVolumeActions(), notificationCenter: NotificationCenter(),
            settings: SettingsStore(defaults: store.defaults),
            preferences: DiskPreferences(defaults: store.defaults))
        await monitor.model.listVolumes(measuringAll: false)
        let view = HostedView(monitor.detailView)
        let found = try await view.elements(until: { $0.contains { $0.spoken.contains("250 bytes free") } })
        #expect(found.contains { $0.spoken.contains("250 bytes free") }, "\(found.map(\.spoken))")
        #expect(reader.volumesReadCount == 2)
    }

    /// The summary shows the startup volume alone, so it touches no other disk.
    @Test func combinedsSummaryLeavesOtherDisksAlone() async throws {
        let named = volume("Stick", kind: .external, total: 0, free: 0, uuid: "U-STICK", measured: false)
        let reader = FakeDiskReader(volumes: [.success(volumes([boardStartup, named], at: 0))])
        let store = TestDefaults()
        let monitor = DiskMonitor(
            reader: reader, volumeActions: FakeVolumeActions(), notificationCenter: NotificationCenter(),
            settings: SettingsStore(defaults: store.defaults),
            preferences: DiskPreferences(defaults: store.defaults))
        await monitor.model.listVolumes(measuringAll: false)
        let view = HostedView(monitor.combinedSummary)
        _ = try await view.elements()
        try await Task.sleep(for: .milliseconds(100))
        #expect(reader.volumesReadCount == 1)
    }

    @Test func anImageThatIsAwayStillHasNoLimit() async {
        let fixture = DiskFixture([boardStartup, volume("Image", kind: .diskImage, uuid: "U-IMAGE")])
        fixture.settings.setEnabled(true, itemID: "disk.volume.U-IMAGE")
        await fixture.read()
        let later = DiskMonitor(
            reader: FakeDiskReader(), volumeActions: FakeVolumeActions(), notificationCenter: NotificationCenter(),
            settings: fixture.settings, preferences: DiskPreferences(defaults: fixture.store.defaults))
        let item = later.menuBarItems.first { $0.id == "disk.volume.U-IMAGE" }
        #expect(item != nil && item?.warningRule == nil && item?.isPresent == false)
    }

    /// The list hangs on another disk from the first read after the eject.
    @Test func aStuckDiskDoesNotKeepAnotherEjectSpinning() async throws {
        let release = DispatchSemaphore(value: 0)
        let calls = OSAllocatedUnfairLock(initialState: 0)
        let reader = FakeDiskReader(
            volumes: (0..<4).map { .success(volumes([boardStartup, boardBackup, boardNAS], at: $0)) },
            listGate: {
                let call = calls.withLock {
                    $0 += 1
                    return $0
                }
                if call > 1 { release.wait() }
            })
        let model = DiskModel(reader: reader, patience: .milliseconds(20))
        model.isDetailOpen = true
        await model.sample()
        let actions = DiskActions(model: model, system: FakeVolumeActions(), settleDelay: .zero)
        let eject = try #require(actions.eject(boardBackup.id))
        let finished = OSAllocatedUnfairLock(initialState: false)
        Task {
            await eject.value
            finished.withLock { $0 = true }
        }
        #expect(await waitUntil(timeout: .seconds(5)) { finished.withLock { $0 } })
        #expect(actions.states.isEmpty)
        #expect(model.volumes.map(\.name) == ["Macintosh HD", "Studio NAS"])
        for _ in 0..<4 { release.signal() }
    }

    @Test func aTickDoesNotWaitForAVolumeList() async {
        let release = DispatchSemaphore(value: 0)
        let reader = FakeDiskReader(
            volumes: [.success(volumes([boardStartup], at: 0))], listGate: { release.wait() })
        let store = TestDefaults()
        // Longer than any test: a tick that waited for the list would not come back.
        let monitor = DiskMonitor(
            reader: reader, volumeActions: FakeVolumeActions(), notificationCenter: NotificationCenter(),
            settings: SettingsStore(defaults: store.defaults),
            preferences: DiskPreferences(defaults: store.defaults), patience: .seconds(600))
        monitor.model.isDetailOpen = true
        let isDone = OSAllocatedUnfairLock(initialState: false)
        Task {
            await monitor.tick()
            isDone.withLock { $0 = true }
        }
        #expect(await waitUntil { isDone.withLock { $0 } })
        #expect(monitor.model.volumes.isEmpty)
        release.signal()
        #expect(await waitUntil { !monitor.model.volumes.isEmpty })
    }

    /// Paused, the block opened in Combined is told to nobody, like the dropdown.
    @Test func combinedsOpenBlockReadsWhatWasNeverRead() async throws {
        let named = volume("Stick", kind: .external, total: 0, free: 0, uuid: "U-STICK", measured: false)
        let stick = volume("Stick", kind: .external, total: 1000, free: 250, uuid: "U-STICK")
        let reader = FakeDiskReader(
            volumes: [
                .success(volumes([boardStartup, named], at: 0)), .success(volumes([boardStartup, stick], at: 1)),
            ])
        let store = TestDefaults()
        let monitor = DiskMonitor(
            reader: reader, volumeActions: FakeVolumeActions(), notificationCenter: NotificationCenter(),
            settings: SettingsStore(defaults: store.defaults),
            preferences: DiskPreferences(defaults: store.defaults))
        await monitor.model.listVolumes(measuringAll: false)
        let view = HostedView(try #require(monitor.combinedDetail))
        #expect(await waitUntil { reader.volumesReadCount == 2 })
        _ = try await view.elements()
    }

    /// The list that was being read when the disk went still has it.
    @Test func anEjectedVolumeDoesNotComeBackFromAnOlderList() async throws {
        let first = DispatchSemaphore(value: 0)
        let later = DispatchSemaphore(value: 0)
        let calls = OSAllocatedUnfairLock(initialState: 0)
        let reader = FakeDiskReader(
            volumes: (0..<4).map { .success(volumes([boardStartup, boardBackup, boardNAS], at: $0)) },
            listGate: {
                let call = calls.withLock {
                    $0 += 1
                    return $0
                }
                if call == 2 { first.wait() }
                if call > 2 { later.wait() }
            })
        let model = DiskModel(reader: reader, patience: .milliseconds(20))
        model.isDetailOpen = true
        await model.sample()
        let older = Task { await model.refreshVolumeList() }
        #expect(await waitUntil { reader.volumesReadCount == 2 })
        let actions = DiskActions(model: model, system: FakeVolumeActions(), settleDelay: .zero)
        await actions.eject(boardBackup.id)?.value
        #expect(model.volumes.map(\.name) == ["Macintosh HD", "Studio NAS"])
        first.signal()
        // The next list is under way, so the older one has been taken in.
        #expect(await waitUntil { reader.volumesReadCount == 3 })
        #expect(model.volumes.map(\.name) == ["Macintosh HD", "Studio NAS"])
        // A list read since shows what is there, such as the disk plugged in again.
        for _ in 0..<4 { later.signal() }
        await older.value
        #expect(model.volumes.map(\.name) == ["Macintosh HD", "Backup", "Studio NAS"])
    }

    /// Nothing reads a volume nobody looks at, so its figures age.
    @Test func aVolumeNotReadForAWhileShowsNoValueUnlessItIsShown() async {
        let clock = TestClock()
        let stick = volume("Stick", kind: .external, total: 1000, free: 250, uuid: "U-STICK")
        let reader = FakeDiskReader(volumes: [.success(volumes([boardStartup, stick], at: 0))])
        let model = DiskModel(reader: reader, now: { clock.now })
        await model.refreshVolumeList()
        #expect(DiskMonitor.volumeReading(model, uuid: "U-STICK").valueText != nil)
        clock.advance(by: .seconds(91))
        #expect(DiskMonitor.volumeReading(model, uuid: "U-STICK").valueText == nil)
        #expect(DiskMonitor.volumeReading(model, uuid: "U-STICK", isWatched: true).valueText != nil)
    }

    /// The list hangs from the second one on, as with a server that is gone, while samples go on.
    @Test func aWatchedVolumeThatNoLongerAnswersHasNoValue() async {
        let release = DispatchSemaphore(value: 0)
        let calls = OSAllocatedUnfairLock(initialState: 0)
        let clock = TestClock()
        let stick = volume("Stick", kind: .external, total: 1000, free: 250, uuid: "U-STICK")
        let reader = FakeDiskReader(
            volumes: (0..<4).map { .success(volumes([boardStartup, stick], at: $0)) },
            startup: (0..<4).map { .success(volumes([boardStartup], at: $0)) },
            listGate: {
                let call = calls.withLock {
                    $0 += 1
                    return $0
                }
                if call > 1 { release.wait() }
            })
        let model = DiskModel(reader: reader, now: { clock.now }, patience: .milliseconds(20))
        model.trackedVolumeIDs = ["U-STICK"]
        let value = { DiskMonitor.volumeReading(model, uuid: "U-STICK", isWatched: true).valueText }
        await model.sample()
        // The first list may take longer than a sample waits for it.
        #expect(await waitUntil { value() != nil })
        for _ in 0..<2 {
            clock.advance(by: .seconds(31))
            await model.sample()
            #expect(value() != nil)
        }
        clock.advance(by: .seconds(31))
        await model.sample()
        #expect(value() == nil)
        // It answers again.
        for _ in 0..<4 { release.signal() }
        #expect(await waitUntil { !model.isReadingVolumes })
        #expect(value() != nil)
    }

    /// The second list fails and the third takes its time.
    @Test func oneFailedListLeavesAWatchedVolumeItsValue() async {
        let release = DispatchSemaphore(value: 0)
        let calls = OSAllocatedUnfairLock(initialState: 0)
        let clock = TestClock()
        let stick = volume("Stick", kind: .external, total: 1000, free: 250, uuid: "U-STICK")
        let reader = FakeDiskReader(
            volumes: [
                .success(volumes([boardStartup, stick], at: 0)), .failure(ReadFailure()),
                .success(volumes([boardStartup, stick], at: 62)),
            ],
            startup: (0..<3).map { .success(volumes([boardStartup], at: $0)) },
            listGate: {
                let call = calls.withLock {
                    $0 += 1
                    return $0
                }
                if call > 2 { release.wait() }
            })
        let model = DiskModel(reader: reader, now: { clock.now }, patience: .milliseconds(20))
        model.trackedVolumeIDs = ["U-STICK"]
        for step in 0..<3 {
            await model.sample()
            // The first two lists come back, perhaps later than a sample waits for them.
            if step < 2 { #expect(await waitUntil { !model.isReadingVolumes }) }
            #expect(DiskMonitor.volumeReading(model, uuid: "U-STICK", isWatched: true).valueText != nil)
            clock.advance(by: .seconds(31))
        }
        #expect(calls.withLock { $0 } == 3)
        release.signal()
        #expect(await waitUntil { !model.isReadingVolumes })
    }

    @Test func aVolumeJustChosenGetsNoOldSample() async {
        let clock = TestClock()
        let stick = volume("Stick", kind: .external, total: 1000, free: 250, uuid: "U-STICK")
        let named = volume("Stick", kind: .external, total: 0, free: 0, uuid: "U-STICK", measured: false)
        let reader = FakeDiskReader(
            volumes: [
                .success(volumes([boardStartup, stick], at: 0)), .success(volumes([boardStartup, named], at: 31)),
                .success(volumes([boardStartup, stick], at: 62)),
            ])
        let model = DiskModel(reader: reader, now: { clock.now })
        model.isDetailOpen = true
        await model.sample()
        model.isDetailOpen = false
        clock.advance(by: .seconds(31))
        await model.listVolumes(measuringAll: false)
        model.trackedVolumeIDs = ["U-STICK"]
        model.recordHistories()
        #expect(model.volumeHistory(uuid: "U-STICK").isEmpty)
        await model.listVolumes(measuringAll: false)
        model.recordHistories()
        #expect(model.volumeHistory(uuid: "U-STICK").count == 1)
    }
}
