import AppKit
import Foundation
import GaugeCore
import GaugeUI
import Testing

@testable import DiskFeature

/// Counts sampler ticks so tests can wait for whole passes instead of fixed sleeps.
@MainActor private final class TickCounter {
    var ticks = 0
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

/// A reader whose volume and startup reads always succeed, each one timestamped after the last.
private func succeedingVolumes(_ count: Int = 20) -> FakeDiskReader {
    FakeDiskReader(
        volumes: (0..<count).map { .success(volumes([startup()], at: $0)) },
        startup: (0..<count).map { .success(volumes([startup()], at: $0)) })
}

@Suite @MainActor struct DiskMonitorTests {
    @Test func contributesOneDiskItemOffByDefault() throws {
        let m = try diskMonitor(reader: FakeDiskReader())
        #expect(DiskMonitor.id == "disk" && DiskMonitor.symbolName == "gauge.disk")
        #expect(String(localized: DiskMonitor.displayName) == "Disk")
        #expect(m.isAvailable)
        let item = try #require(m.menuBarItems.first)
        #expect(m.menuBarItems.map(\.id) == ["disk", "disk.activity", "disk.activityDots"])
        #expect(item.defaultEnabled == false)
        #expect(item.supportedStyles == MenuBarStyle.standard)
        #expect(
            item.warningRule
                == WarningRule(
                    comparison: .above, range: 0.5...1, step: 0.05, defaultThreshold: 0.9, defaultEnabled: false,
                    margin: 0.01))
        #expect(String(localized: item.summary) == "How full the startup disk is.")
        #expect(item.formatThreshold(0.75) == Formatters.percent(0.75))
    }

    @Test func menuBarReadingShowsStartupUsedPercent() async throws {
        let m = try diskMonitor(reader: FakeDiskReader(startup: [.success(volumes([startup(used: 0.75)], at: 0))]))
        let item = try #require(m.menuBarItems.first)
        #expect(
            item.reading()
                == MenuBarReading(
                    valueText: nil, fraction: nil, history: [], warningValue: nil,
                    reservedValueTexts: [Formatters.percent(1)]))
        await m.model.sample()
        #expect(
            item.reading()
                == MenuBarReading(
                    valueText: Formatters.percent(0.75), fraction: 0.75, history: [0.75], warningValue: 0.75,
                    reservedValueTexts: [Formatters.percent(1)]))
    }

    /// After a pause the next rates are measured afresh, not over the pause; the last rates stay.
    @Test func resetBaselineDropsTheBaselineKeepingTheRates() async throws {
        let m = try diskMonitor(
            reader: FakeDiskReader(activity: [
                .success(activity([drive(1, read: 0, written: 0)], at: 0)),
                .success(activity([drive(1, read: 2_000, written: 0)], at: 2)),
                .success(activity([drive(1, read: 9_000_000_000, written: 0)], at: 600)),
            ]))
        await m.model.sample()
        await m.model.sample()
        let rates = try #require(m.model.rates)
        m.resetBaseline()
        #expect(m.model.rates == rates)
        await m.model.sample()
        #expect(m.model.rates == rates)
    }

    @Test func menuItemsOfferDiskUtility() throws {
        let m = try diskMonitor(reader: FakeDiskReader())
        #expect(m.menuItems.map(\.id) == ["diskUtility"])
        #expect(String(localized: try #require(m.menuItems.first).title) == "Open Disk Utility")
        #expect(DiskMonitor.diskUtilityBundleID == "com.apple.DiskUtility")
    }

    @Test func detailOpenReadsTheVolumeListAtOnce() async throws {
        let reader = succeedingVolumes()
        let m = try diskMonitor(reader: reader)
        await m.model.sample()
        #expect(reader.startupReadCount == 1 && reader.volumesReadCount == 0)
        m.detailDidOpen()
        #expect(m.model.isDetailOpen)
        #expect(await waitUntil { reader.volumesReadCount == 1 })
        m.detailDidClose()
        #expect(!m.model.isDetailOpen)
    }

    /// The dropdown and a preview of it can be open at once: closing one keeps the other going.
    @Test func theDetailStaysOnUntilItsLastViewCloses() throws {
        let m = try diskMonitor(reader: succeedingVolumes())
        m.detailDidOpen()
        m.detailDidOpen()
        m.detailDidClose()
        #expect(m.model.isDetailOpen)
        m.detailDidClose()
        #expect(!m.model.isDetailOpen)
        // A close without an open doesn't swallow the next open.
        m.detailDidClose()
        m.detailDidOpen()
        #expect(m.model.isDetailOpen)
        m.detailDidClose()
    }

    /// Every volume is an item, so the running feature lists them: once, and after each mount.
    @Test func aMountWhileClosedListsTheVolumesAgain() async throws {
        let reader = succeedingVolumes()
        let center = NotificationCenter()
        let m = try diskMonitor(reader: reader, notificationCenter: center)
        m.start(sampler: Sampler(interval: .seconds(10)))
        #expect(await waitUntil { reader.volumesReadCount == 1 && m.model.volumesStatus == .ok })
        center.post(name: NSWorkspace.didMountNotification, object: nil)
        #expect(await waitUntil { reader.volumesReadCount == 2 && !m.model.isReadingVolumes })
        #expect(reader.startupReadCount == 0)
        m.stop()
    }

    @Test func mountNotificationWhileOpenRereadsVolumes() async throws {
        let reader = succeedingVolumes()
        let center = NotificationCenter()
        let m = try diskMonitor(reader: reader, notificationCenter: center)
        m.start(sampler: Sampler(interval: .seconds(10)))
        #expect(await waitUntil { reader.volumesReadCount == 1 && m.model.volumesStatus == .ok })
        m.detailDidOpen()
        #expect(await waitUntil { reader.volumesReadCount == 2 && !m.model.isReadingVolumes })
        for (index, name) in [
            NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification,
            NSWorkspace.didRenameVolumeNotification,
        ].enumerated() {
            center.post(name: name, object: nil)
            #expect(await waitUntil { reader.volumesReadCount == index + 3 && !m.model.isReadingVolumes })
        }
        m.stop()
    }

    @Test func startingTwiceDoesNotStackObservers() async throws {
        let reader = succeedingVolumes()
        let center = NotificationCenter()
        let m = try diskMonitor(reader: reader, notificationCenter: center)
        let sampler = Sampler(interval: .seconds(10))
        m.start(sampler: sampler)
        m.start(sampler: sampler)
        #expect(await waitUntil { reader.activityReadCount == 2 && !m.model.isReadingVolumes })
        m.detailDidOpen()
        #expect(await waitUntil { reader.activityReadCount == 3 && reader.volumesReadCount == 2 })
        #expect(await waitUntil { !m.model.isReadingVolumes })
        center.post(name: NSWorkspace.didMountNotification, object: nil)
        #expect(await waitUntil { reader.activityReadCount == 4 })
        try await Task.sleep(for: .milliseconds(50))
        #expect(reader.activityReadCount == 4 && reader.volumesReadCount == 3)
        m.stop()
    }

    @Test func stopRemovesMountObserversAndUnsubscribes() async throws {
        let reader = succeedingVolumes()
        let center = NotificationCenter()
        let m = try diskMonitor(reader: reader, notificationCenter: center)
        let sampler = Sampler(interval: .milliseconds(10))
        let counter = TickCounter()
        let probe = sampler.subscribe { counter.ticks += 1 }
        m.start(sampler: sampler)
        sampler.start()
        #expect(await waitUntil { reader.activityReadCount >= 1 })

        m.stop()
        // A read started before `stop()` may still land; let a few passes drain it.
        var ticks = counter.ticks
        #expect(await waitUntil { counter.ticks >= ticks + 3 })
        let reads = (reader.activityReadCount, reader.volumesReadCount)
        // Open, so a live mount observer would read the list.
        m.model.isDetailOpen = true
        center.post(name: NSWorkspace.didMountNotification, object: nil)
        ticks = counter.ticks
        #expect(await waitUntil { counter.ticks >= ticks + 3 })
        sampler.stop()
        #expect(reader.activityReadCount == reads.0 && reader.volumesReadCount == reads.1)
        probe.cancel()
    }

    @Test func startSamplesOnTicksFromAFreshBaseline() async throws {
        let reader = FakeDiskReader(activity: [
            .success(activity([drive(1, read: 0, written: 0)], at: 0)),
            .success(activity([drive(1, read: 0, written: 0)], at: 1)),
        ])
        let m = try diskMonitor(reader: reader, notificationCenter: NotificationCenter())
        // Never started: any read comes from `start(sampler:)` itself, not from a tick.
        let sampler = Sampler(interval: .seconds(60))
        m.start(sampler: sampler)
        #expect(await waitUntil { m.model.activityStatus == .ok })
        #expect(reader.activityReadCount == 1)

        m.stop()
        m.start(sampler: sampler)
        #expect(await waitUntil { reader.activityReadCount == 2 && m.model.activityStatus == .ok })
        // The second read followed a reset, so it is a new baseline rather than a rate.
        #expect(m.model.rates == nil)
        m.stop()
    }
}

@Suite @MainActor struct DiskMonitorOptionsTests {
    @Test func purgeableOptionReachesTheModel() throws {
        let m = try diskMonitor(reader: FakeDiskReader())
        #expect(m.model.countsPurgeableAsFree)
        m.preferences.countsPurgeableAsFree = false
        #expect(!m.model.countsPurgeableAsFree)
    }

    @Test func aSummaryListsNoVolumes() async throws {
        let reader = FakeDiskReader()
        let m = try diskMonitor(reader: reader)
        m.summaryDidOpen()
        #expect(await waitUntil { reader.startupReadCount == 1 && reader.activityReadCount == 1 })
        #expect(reader.volumesReadCount == 0)
        m.summaryDidClose()
    }
}
