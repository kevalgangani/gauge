import Foundation
import GaugeCore
import GaugeTestSupport
import GaugeUI
import SwiftUI
import SystemKit
import Testing

@testable import BatteryFeature

/// Battery's block of the Combined dropdown.
@Suite(.serialized, .survivesRunLoopStops) @MainActor struct BatteryCombinedTests {
    private let store = TestDefaults()
    private let reader = FakeBatteryReader(Array(repeating: .success(batterySnapshot()), count: 5))
    private let energy = FakeEnergyReader()

    private func monitor(saved: [String: Any] = [:], reader: FakeBatteryReader? = nil) -> BatteryMonitor {
        for (key, value) in saved { store.defaults.set(value, forKey: key) }
        return BatteryMonitor(
            reader: reader ?? self.reader, energyReader: energy, settings: SettingsStore(defaults: store.defaults),
            preferences: BatteryPreferences(defaults: store.defaults))
    }

    /// What Combined shows of a battery in this state, without the module's name.
    private func summary(_ snapshot: BatterySnapshot?) async throws -> [String] {
        let monitor = monitor(reader: FakeBatteryReader(snapshot.map { [.success($0)] } ?? []))
        await monitor.model.sample()
        return try await HostedView(monitor.combinedSummary).elements().map(\.spoken)
    }

    /// The board's ring with the charge, then what the battery is doing, in the words of the dropdown.
    @Test func aSummaryIsTheRingWithTheStateAndTheMaximumCapacity() async throws {
        defer { store.cleanUp() }
        let states: [(BatterySnapshot, String)] = [
            (batterySnapshot(state: .charging, minutes: 38), "Charging, Full in 38 min"),
            (batterySnapshot(state: .charging), "Charging, Calculating…"),
            (batterySnapshot(state: .discharging, minutes: 192), "On battery, 3 hr, 12 min left"),
            (batterySnapshot(state: .notCharging), "Not charging, Plugged in"),
            (batterySnapshot(state: .charged), "Fully charged, Plugged in"),
        ]
        for (snapshot, state) in states {
            #expect(try await summary(snapshot) == ["Battery, 80%", state, "Maximum capacity, 89%"])
        }
    }

    /// Red alone says nothing to someone who doesn't see it.
    @Test func aLowChargeIsSaidInWordsInASummaryToo() async throws {
        defer { store.cleanUp() }
        let low = batterySnapshot(charge: 0.12, state: .discharging, minutes: 21)
        #expect(try await summary(low) == ["Battery, 12%", "Low battery, 21 min left", "Maximum capacity, 89%"])
        SettingsStore(defaults: store.defaults).setWarningEnabled(false, itemID: "battery")
        #expect(try await summary(low).contains("On battery, 21 min left"))
    }

    @Test func aSummaryKeepsItsRowsWhileLoadingAndWithoutData() async throws {
        defer { store.cleanUp() }
        let loading = try await HostedView(monitor().combinedSummary).elements().map(\.spoken)
        #expect(loading == ["Battery, Loading", "Status, Loading", "Maximum capacity, Loading"])
        let failing = monitor(reader: FakeBatteryReader([]))
        for _ in 0..<5 { await failing.model.sample() }
        let none = try await HostedView(failing.combinedSummary).elements().map(\.spoken)
        #expect(none == ["Battery, No data", "Status, No data", "Maximum capacity, No data"])
    }

    /// The summary shows it, so it is macOS's own figure there too, asked for at most once an hour.
    @Test func openingCombinedAsksForTheMaximumCapacityOnce() async throws {
        defer { store.cleanUp() }
        let reader = FakeBatteryReader(
            Array(repeating: .success(batterySnapshot()), count: 5), maximumCapacities: [0.91, 0.5])
        let monitor = monitor(reader: reader)
        monitor.summaryDidOpen()
        #expect(await waitUntil(timeout: .seconds(60)) { monitor.model.displayedMaximumCapacity == 0.91 })
        monitor.summaryDidClose()
        monitor.summaryDidOpen()
        monitor.detailDidOpen()
        #expect(await waitUntil(timeout: .seconds(60)) { monitor.energy.isOpen })
        #expect(reader.maximumCapacityReadCount == 1)
        monitor.detailDidClose()
        monitor.summaryDidClose()
    }

    /// The Combined dropdown lists no processes until Battery's block is opened.
    @Test func aSummaryReadsNoProcesses() async throws {
        defer { store.cleanUp() }
        let monitor = monitor()
        monitor.summaryDidOpen()
        let deadline = ContinuousClock.now + .seconds(60)
        while monitor.model.snapshot == nil, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(monitor.model.snapshot != nil)
        #expect(!monitor.energy.isOpen && energy.readCount == 0)
        monitor.detailDidOpen()
        #expect(monitor.energy.isOpen)
        monitor.detailDidClose()
        #expect(!monitor.energy.isOpen)
        monitor.summaryDidClose()
    }

    @Test func anEnergyListSetToNoneIsNothingToOpen() {
        defer { store.cleanUp() }
        let sections = { (monitor: BatteryMonitor) in monitor.dropdownCustomization?.presentSections ?? [] }
        #expect(sections(monitor()).contains(BatteryDropdown.energyID))
        let none = monitor(saved: ["battery.topProcessCount": 0])
        #expect(!sections(none).contains(BatteryDropdown.energyID))
        #expect(sections(none).contains(BatteryDropdown.historyID))
        // With the graph hidden too there is nothing to open the block to.
        none.dropdownCustomization?.setShown(false, sectionID: BatteryDropdown.historyID)
        #expect(none.combinedDetail == nil)
    }

    /// The last ten minutes, as every module's open block: the range the dropdown opens at is never
    /// loaded here, so nothing changes under the pointer.
    @Test func theOpenBlockKeepsTheLiveGraphAndItsHeight() async throws {
        defer { store.cleanUp() }
        let monitor = monitor()
        await monitor.model.sample()
        let loads = LoadCount()
        let source = DropdownHistorySource(
            feature: "battery", charts: monitor.historyCharts, selection: HistoryRangeSelection(),
            load: { _, _ in
                await loads.add()
                return .points([
                    "battery.charge": [HistoryPoint(time: 0, min: 0.4, average: 0.5, max: 0.6, count: 1)]
                ])
            }, openWindow: {}, openSettings: {})
        let block = try #require(monitor.combinedDetail).environment(\.historySource, source)
        let tree = HostedView(block)
        let before = try #require(tree.window.contentView).fittingSize.height
        let said = try await tree.elements().map(\.spoken)
        #expect(said.contains { $0.hasPrefix("Battery charge history, Charge: 80%") }, "\(said)")
        // The energy list, which has no title here and no reading yet.
        #expect(said.contains { $0.hasPrefix("Loading") }, "\(said)")
        #expect(!said.contains { $0.hasPrefix("Time range") }, "\(said)")
        #expect(try #require(tree.window.contentView).fittingSize.height == before)
        #expect(loads.count == 0)
    }
}

@MainActor private final class LoadCount {
    private(set) var count = 0
    func add() { count += 1 }
}
