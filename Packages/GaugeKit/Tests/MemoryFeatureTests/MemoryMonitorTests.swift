import Foundation
import GaugeCore
import GaugeUI
import Testing

@testable import MemoryFeature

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

@Suite @MainActor final class MemoryMonitorTests {

    private func preferences(topProcessCount: Int, _ test: String = #function) throws -> MemoryPreferences {
        let (defaults, _) = try testDefaults(test)
        let preferences = MemoryPreferences(defaults: defaults)
        preferences.processes.topProcessCount = topProcessCount
        return preferences
    }

    @Test func contributesOneMemoryItemInEveryStyle() throws {
        let monitor = MemoryMonitor(reader: FakeMemoryReader([]))
        #expect(MemoryMonitor.id == "memory")
        #expect(MemoryMonitor.symbolName == "gauge.memory")
        // Resolved from the module's string catalog, not the app's.
        #expect(String(localized: MemoryMonitor.displayName) == "Memory")
        #expect(monitor.menuBarItems.map(\.id) == ["memory", "memory.pages", "memory.usedFree"])
        let item = try #require(monitor.menuBarItems.first)
        #expect(item.supportedStyles == MenuBarStyle.standard)
        #expect(item.warningRule == .onOff(defaultEnabled: true))
        #expect(item.defaultEnabled)
        let switchTitle = try #require(item.warningSwitchTitle)
        #expect(String(localized: switchTitle) == "Turn red when pressure is high")
        #expect(String(localized: item.summary) == "Memory in use. Turns red when memory pressure is high.")
        #expect(monitor.isAvailable)
    }

    @Test func menuBarReadingIsUnavailableUntilFirstSample() throws {
        let monitor = MemoryMonitor(reader: FakeMemoryReader([]))
        let reading = try #require(monitor.menuBarItems.first).reading()
        #expect(reading.valueText == nil)
        #expect(reading.warningValue == nil)
    }

    @Test func menuBarReadingShowsUsedPercent() async throws {
        let monitor = MemoryMonitor(reader: FakeMemoryReader([.success(memorySnapshot(at: 0))]))
        await monitor.model.sample()
        let reading = try #require(monitor.menuBarItems.first).reading()
        #expect(reading.valueText == Formatters.percent(0.4375))
        #expect(reading.reservedValueTexts == [Formatters.percent(1)])
        #expect(reading.fraction == 0.4375)
        #expect(reading.history == [0.4375])
        #expect(reading.historyRange == 0...1)
    }

    /// After a pause the page rates are measured afresh, not over the pause.
    @Test func resetBaselineDropsThePageBaseline() async {
        let monitor = MemoryMonitor(reader: FakeMemoryReader([.success(memorySnapshot(at: 0))]))
        await monitor.model.sample()
        #expect(monitor.model.hasBaseline)
        monitor.resetBaseline()
        #expect(!monitor.model.hasBaseline)
        #expect(monitor.model.usage != nil)
    }

    @Test func warningTriggersOnlyAtCriticalPressure() async throws {
        var triggered: [Bool] = []
        for pressure: MemoryPressure? in [.normal, .warning, .critical, nil] {
            let monitor = MemoryMonitor(reader: FakeMemoryReader([.success(memorySnapshot(pressure: pressure, at: 0))]))
            await monitor.model.sample()
            let item = try #require(monitor.menuBarItems.first)
            let rule = try #require(item.warningRule)
            triggered.append(
                rule.isTriggered(value: item.reading().warningValue, threshold: rule.defaultThreshold, enabled: true))
        }
        #expect(triggered == [false, false, true, false])
    }

    @Test func warningValueIsNilWhenUnavailable() async throws {
        let monitor = MemoryMonitor(reader: FakeMemoryReader([.success(memorySnapshot(pressure: .critical, at: 0))]))
        for _ in 0...MemoryModel.failuresUntilUnavailable {
            await monitor.model.sample()
        }
        #expect(monitor.model.status == .unavailable)
        #expect(MemoryMonitor.menuBarReading(monitor.model).warningValue == nil)
    }

    @Test func detailVisibilityTogglesProcessSampling() throws {
        let monitor = MemoryMonitor(reader: FakeMemoryReader([]), preferences: try preferences(topProcessCount: 5))
        #expect(monitor.model.includeProcesses == false)
        monitor.detailDidOpen()
        #expect(monitor.model.includeProcesses == true)
        monitor.detailDidClose()
        #expect(monitor.model.includeProcesses == false)
    }

    /// The Combined dropdown lists no processes until Memory's block is opened.
    @Test func aSummaryReadsNoProcesses() async throws {
        let reader = FakeMemoryReader([])
        let monitor = MemoryMonitor(reader: reader, preferences: try preferences(topProcessCount: 5))
        monitor.summaryDidOpen()
        #expect(await waitUntil { reader.readCount == 1 })
        #expect(reader.includeProcessesRequests == [false])
        monitor.detailDidOpen()
        #expect(monitor.model.includeProcesses)
        monitor.detailDidClose()
        #expect(!monitor.model.includeProcesses)
        monitor.summaryDidClose()
    }

    /// Reading every process costs the most of all, so it is done only while the list is on screen.
    @Test func hidingTheSectionStopsProcessSampling() async throws {
        let reader = FakeMemoryReader([])
        let monitor = MemoryMonitor(
            reader: reader, preferences: try preferences(topProcessCount: 5),
            settings: SettingsStore(defaults: try testDefaults().0))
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

    /// The dropdown and a preview of it can be open at once: closing one keeps the other going.
    @Test func theDetailStaysOnUntilItsLastViewCloses() throws {
        let monitor = MemoryMonitor(reader: FakeMemoryReader([]), preferences: try preferences(topProcessCount: 5))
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

    /// The live buffers keep 600 samples for the dropdown; the menu bar draws the last 300.
    @Test func theMenuBarDrawsTheLast300OfTheLiveSamples() async {
        let model = MemoryModel(reader: FakeMemoryReader((0..<700).map { .success(memorySnapshot(at: $0)) }))
        for _ in 0..<700 { await model.sample() }
        #expect(model.history.count == 600 && model.usageHistory.count == 600)
        #expect(MemoryMonitor.menuBarReading(model).history.count == 300)
        #expect(MemoryMonitor.usedFreeReading(model).history.count == 300)
    }

    @Test func zeroTopProcessesNeverSamplesProcesses() async throws {
        let reader = FakeMemoryReader([])
        let monitor = MemoryMonitor(reader: reader, preferences: try preferences(topProcessCount: 0))
        monitor.detailDidOpen()
        #expect(monitor.model.includeProcesses == false)
        #expect(await waitUntil { reader.readCount >= 1 })
        #expect(reader.includeProcessesRequests.allSatisfy { !$0 })
        monitor.detailDidClose()
    }

    @Test func raisingTheProcessCountWhileOpenSamplesNow() async throws {
        let reader = FakeMemoryReader([])
        let preferences = try preferences(topProcessCount: 0)
        let monitor = MemoryMonitor(reader: reader, preferences: preferences)
        monitor.detailDidOpen()
        #expect(await waitUntil { reader.readCount == 1 })

        preferences.processes.topProcessCount = 3
        #expect(await waitUntil { reader.includeProcessesRequests == [false, true] })
        #expect(monitor.model.processLimit == 3)
        preferences.processes.topProcessCount = 10
        #expect(await waitUntil { reader.readCount == 3 })
        monitor.detailDidClose()
    }

    @Test func menuItemsOpenActivityMonitor() throws {
        let monitor = MemoryMonitor(reader: FakeMemoryReader([]), preferences: try preferences(topProcessCount: 5))
        #expect(monitor.menuItems.map(\.id) == ["activityMonitor"])
        #expect(monitor.menuItems.map { String(localized: $0.title) } == ["Open Activity Monitor"])
    }
}
