import Foundation
import GaugeCore
import GaugeTestSupport
import GaugeUI
import Testing

@testable import CPUFeature

/// Counts sampler ticks so tests can wait for whole passes instead of fixed sleeps.
@MainActor private final class TickCounter {
    var ticks = 0
}

@Suite @MainActor final class CPUMonitorTests {
    private let store = TestDefaults()

    @Test func detailVisibilityTogglesProcessSampling() {
        let monitor = CPUMonitor(reader: FakeCPUReader([]))
        #expect(monitor.model.includeProcesses == false)
        monitor.detailDidOpen()
        #expect(monitor.model.includeProcesses == true)
        monitor.detailDidClose()
        #expect(monitor.model.includeProcesses == false)
    }

    @Test func contributesACPUItemInEveryStyleAndALoadItem() {
        let monitor = CPUMonitor(reader: FakeCPUReader([]))
        #expect(CPUMonitor.id == "cpu")
        #expect(CPUMonitor.symbolName == "gauge.cpu")
        // Resolved from the module's string catalog, not the app's.
        #expect(String(localized: CPUMonitor.displayName) == "CPU")
        #expect(monitor.menuBarItems.map(\.id) == ["cpu", "cpu.load"])
        let item = monitor.menuBarItems.first
        // Also its name in alerts, menus and Combined, so it stays 1.7.0's.
        #expect(item.map { String(localized: $0.title) } == "CPU")
        #expect(item?.supportedStyles == MenuBarStyle.standard)
        #expect(
            item?.warningRule
                == WarningRule(
                    comparison: .above, range: 0.5...1, step: 0.05, defaultThreshold: 0.9, defaultEnabled: false,
                    margin: 0.05))
    }

    @Test func itemDescribesItselfAndFormatsThresholdsAsPercent() throws {
        let item = try #require(CPUMonitor(reader: FakeCPUReader([])).menuBarItems.first)
        // Resolved from the module's string catalog, not the app's.
        #expect(String(localized: item.summary) == "Total processor load across all cores.")
        #expect(item.formatThreshold(0.75) == Formatters.percent(0.75))
    }

    @Test func menuBarReadingIsUnavailableUntilLoadIsKnown() async throws {
        let monitor = CPUMonitor(
            reader: FakeCPUReader([
                .success(snapshot(busy: 0, idle: 0, at: 0)), .success(snapshot(busy: 10, idle: 30, at: 1)),
            ]))
        let item = try #require(monitor.menuBarItems.first)
        #expect(
            item.reading()
                == MenuBarReading(
                    valueText: nil, fraction: nil, history: [], warningValue: nil,
                    reservedValueTexts: [Formatters.percent(1)]))

        await monitor.model.sample()
        await monitor.model.sample()
        #expect(
            item.reading()
                == MenuBarReading(
                    valueText: Formatters.percent(0.25), fraction: 0.25, history: [0.25], historyRange: 0...1,
                    warningValue: 0.25, reservedValueTexts: [Formatters.percent(1)]))
    }

    @Test func startSamplesOnTicksAndStopUnsubscribes() async {
        let reader = FakeCPUReader([])
        let monitor = CPUMonitor(reader: reader)
        let sampler = Sampler(interval: .milliseconds(10))
        let counter = TickCounter()
        let probe = sampler.subscribe { counter.ticks += 1 }

        monitor.start(sampler: sampler)
        sampler.start()
        #expect(await waitUntil { reader.readCount >= 1 })

        monitor.stop()
        // A read started before `stop()` may still land; let a few passes drain it.
        var ticks = counter.ticks
        #expect(await waitUntil { counter.ticks >= ticks + 3 })
        let reads = reader.readCount
        ticks = counter.ticks
        #expect(await waitUntil { counter.ticks >= ticks + 3 })
        sampler.stop()
        #expect(reader.readCount == reads)
        probe.cancel()
    }

    @Test func startSamplesImmediatelyAndDropsTheBaselineFromBeforeStop() async {
        let reader = FakeCPUReader([
            .success(snapshot(busy: 0, idle: 0, at: 0)), .success(snapshot(busy: 0, idle: 0, at: 1)),
        ])
        let monitor = CPUMonitor(reader: reader)
        // Never started: any read comes from `start(sampler:)` itself, not from a tick.
        let sampler = Sampler(interval: .seconds(60))

        monitor.start(sampler: sampler)
        #expect(await waitUntil { monitor.model.hasBaseline })
        #expect(reader.readCount == 1)

        monitor.stop()
        monitor.start(sampler: sampler)
        #expect(!monitor.model.hasBaseline)
        #expect(await waitUntil { reader.readCount == 2 })
        monitor.stop()
    }

    /// After a pause the next load is measured afresh, not over the pause; the last load stays.
    @Test func resetBaselineDropsTheBaselineKeepingTheLoad() async {
        let reader = FakeCPUReader([
            .success(snapshot(busy: 0, idle: 0, at: 0)), .success(snapshot(busy: 50, idle: 50, at: 1)),
        ])
        let monitor = CPUMonitor(reader: reader)
        await monitor.model.sample()
        await monitor.model.sample()
        let load = monitor.model.load
        #expect(load != nil)
        monitor.resetBaseline()
        #expect(!monitor.model.hasBaseline)
        #expect(monitor.model.load == load)
    }

    @Test func openingTheDetailSamplesProcessesImmediately() async {
        let reader = FakeCPUReader([])
        let monitor = CPUMonitor(reader: reader)
        monitor.detailDidOpen()
        #expect(await waitUntil { reader.includeProcessesRequests == [true] })
        monitor.detailDidClose()
    }

    private func preferences(topProcessCount: Int) -> CPUPreferences {
        let preferences = CPUPreferences(defaults: store.defaults)
        preferences.processes.topProcessCount = topProcessCount
        return preferences
    }

    /// The dropdown and a preview of it can be open at once: closing one keeps the other going.
    @Test func theDetailStaysOnUntilItsLastViewCloses() {
        let monitor = CPUMonitor(reader: FakeCPUReader([]), preferences: preferences(topProcessCount: 5))
        monitor.detailDidOpen()
        monitor.detailDidOpen()
        monitor.detailDidClose()
        #expect(monitor.model.includeProcesses)
        monitor.detailDidClose()
        #expect(!monitor.model.includeProcesses)
        // A close without an open doesn't swallow the next open.
        monitor.detailDidClose()
        monitor.detailDidOpen()
        #expect(monitor.model.includeProcesses)
        monitor.detailDidClose()
    }

    @Test func noProcessSamplingWhenTileHidden() async {
        let reader = FakeCPUReader([])
        let monitor = CPUMonitor(reader: reader, preferences: preferences(topProcessCount: 0))
        monitor.detailDidOpen()
        #expect(monitor.model.includeProcesses == false)
        #expect(await waitUntil { reader.readCount >= 1 })
        #expect(reader.includeProcessesRequests.allSatisfy { !$0 })
    }

    @Test func hidingTheProcessesTileWhileOpenStopsProcessSampling() async {
        let preferences = preferences(topProcessCount: 5)
        let monitor = CPUMonitor(reader: FakeCPUReader([]), preferences: preferences)
        monitor.detailDidOpen()
        #expect(monitor.model.includeProcesses)

        preferences.processes.topProcessCount = 0
        #expect(await waitUntil { !monitor.model.includeProcesses })

        preferences.processes.topProcessCount = 3
        #expect(await waitUntil { monitor.model.includeProcesses })
        monitor.detailDidClose()
        #expect(!monitor.model.includeProcesses)
    }

    /// Reading every process costs the most of all, so it is done only while the list is on screen.
    @Test func hidingTheSectionStopsProcessSampling() async {
        let reader = FakeCPUReader([])
        let monitor = CPUMonitor(
            reader: reader, preferences: preferences(topProcessCount: 5),
            settings: SettingsStore(defaults: store.defaults))
        monitor.dropdownCustomization?.setShown(false, sectionID: "processes")
        monitor.detailDidOpen()
        #expect(!monitor.model.includeProcesses)
        #expect(await waitUntil { reader.readCount == 1 })
        // Shown again while the dropdown is open, it fills at once.
        monitor.dropdownCustomization?.setShown(true, sectionID: "processes")
        #expect(monitor.model.includeProcesses)
        #expect(await waitUntil { reader.includeProcessesRequests == [false, true] })
        monitor.dropdownCustomization?.setShown(false, sectionID: "processes")
        #expect(!monitor.model.includeProcesses)
        monitor.detailDidClose()
    }

    /// The Combined dropdown lists no processes until CPU's block is opened.
    @Test func aSummaryReadsNoProcesses() async {
        let reader = FakeCPUReader([])
        let monitor = CPUMonitor(reader: reader, preferences: preferences(topProcessCount: 5))
        // As the app asks, which knows it only as a feature.
        let feature: any Feature = monitor
        feature.summaryDidOpen()
        #expect(await waitUntil { reader.readCount == 1 })
        #expect(reader.includeProcessesRequests == [false])
        monitor.detailDidOpen()
        #expect(monitor.model.includeProcesses)
        monitor.detailDidClose()
        #expect(!monitor.model.includeProcesses)
        feature.summaryDidClose()
    }

    @Test func processLimitFollowsTheTopProcessCount() async {
        let preferences = preferences(topProcessCount: 10)
        let monitor = CPUMonitor(reader: FakeCPUReader([]), preferences: preferences)
        #expect(monitor.model.processLimit == 10)
        preferences.processes.topProcessCount = 3
        #expect(await waitUntil { monitor.model.processLimit == 3 })
    }

    @Test func turningProcessesOnWhileOpenSamplesRightAway() async {
        let reader = FakeCPUReader([])
        let preferences = preferences(topProcessCount: 0)
        let monitor = CPUMonitor(reader: reader, preferences: preferences)
        monitor.detailDidOpen()
        #expect(await waitUntil { reader.readCount == 1 })

        preferences.processes.topProcessCount = 5
        #expect(await waitUntil { reader.includeProcessesRequests == [false, true] })
        monitor.detailDidClose()
    }

    @Test func growingTheLimitWhileOpenSamplesRightAway() async throws {
        let reader = FakeCPUReader([])
        let preferences = preferences(topProcessCount: 3)
        let monitor = CPUMonitor(reader: reader, preferences: preferences)
        monitor.detailDidOpen()
        #expect(await waitUntil { reader.readCount == 1 })

        preferences.processes.topProcessCount = 10
        #expect(await waitUntil { reader.readCount == 2 })
        // Shrinking the list needs no new sample: the view shows fewer rows.
        preferences.processes.topProcessCount = 5
        try await Task.sleep(for: .milliseconds(50))
        #expect(reader.readCount == 2)
        monitor.detailDidClose()
    }

    @Test func changingProcessesWhileClosedDoesNotSample() async throws {
        let reader = FakeCPUReader([])
        let preferences = preferences(topProcessCount: 0)
        // Kept alive to the end: a released monitor never sees the change.
        let monitor = CPUMonitor(reader: reader, preferences: preferences)
        preferences.processes.topProcessCount = 10
        try await Task.sleep(for: .milliseconds(50))
        #expect(reader.readCount == 0)
        withExtendedLifetime(monitor) {}
    }

    @Test func offersActivityMonitorMenuItem() {
        let monitor = CPUMonitor(reader: FakeCPUReader([]), preferences: preferences(topProcessCount: 5))
        #expect(monitor.menuItems.map(\.id) == ["activityMonitor"])
    }
}
