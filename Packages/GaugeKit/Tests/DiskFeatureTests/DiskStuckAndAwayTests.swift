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
        let monitor = DiskMonitor(
            reader: reader, volumeActions: FakeVolumeActions(), notificationCenter: NotificationCenter(),
            settings: SettingsStore(defaults: store.defaults),
            preferences: DiskPreferences(defaults: store.defaults))
        monitor.model.isDetailOpen = true
        let clock = ContinuousClock()
        // The model waits a second for a list before it goes on without it.
        let taken = await clock.measure { await monitor.tick() }
        #expect(taken < .milliseconds(900), "\(taken)")
        release.signal()
        #expect(await waitUntil { !monitor.model.volumes.isEmpty })
    }
}
