import AppKit
import Foundation
import GaugeCore
import GaugeTestSupport
import GaugeUI
import SwiftUI
import SystemKit
import Testing

@testable import BatteryFeature

/// A battery charging at 80%, full in 38 minutes, as the board draws it.
private func boardSnapshot(
    charge: Double = 0.8, state: ChargingState = .charging, minutes: Int? = 38, condition: BatteryCondition = .normal
) -> BatterySnapshot {
    let onAC = state != .discharging
    return BatterySnapshot(
        charge: charge, state: state, isOnACPower: onAC, minutesRemaining: minutes, condition: condition,
        maximumCapacity: 0.91, cycleCount: 183,
        adapter: onAC ? PowerAdapterDetails(watts: 96, name: "96W USB-C Power Adapter") : nil,
        batteryWatts: onAC ? 41.2 : -9.4, temperatureCelsius: 32, systemWatts: 18.4, currentCapacity: 7905,
        designCapacity: 8694)
}

/// Battery's dropdown, read as VoiceOver does.
@Suite(.serialized, .survivesRunLoopStops) @MainActor struct BatteryDropdownTests {
    private let store = TestDefaults()

    private func monitor(
        _ snapshot: BatterySnapshot = boardSnapshot(), saved: [String: Any] = [:]
    ) async -> BatteryMonitor {
        for (key, value) in saved { store.defaults.set(value, forKey: key) }
        let monitor = BatteryMonitor(
            reader: FakeBatteryReader([.success(snapshot)]), energyReader: FakeEnergyReader(),
            settings: SettingsStore(defaults: store.defaults),
            preferences: BatteryPreferences(defaults: store.defaults))
        await monitor.model.sample()
        return monitor
    }

    private func said(_ view: some View) async throws -> String {
        try await HostedView(view).elements().map(\.spoken).joined(separator: "|")
    }

    @Test func theSectionsAreTheBoardsWithTheOverviewFirst() {
        #expect(
            BatteryDropdown.sections.map(\.id)
                == ["overview", "graph", "health", "power", "energy", "devices", "apps"])
        #expect(
            BatteryDropdown.sections.dropLast().dropFirst().map { String(localized: $0.title) }
                == ["Charge history", "Health", "Power", "Energy use", "Devices"])
    }

    @Test func itShowsWhatTheBoardShows() async throws {
        defer { store.cleanUp() }
        let said = try await said(await monitor().detailView)
        for part in [
            "80%", "Charging", "Full in 38 min", "Charge history", "7,905 mAh", "8,694 mAh", "Condition, Normal",
            "Maximum capacity, 91%", "Cycle count, 183", "Temperature, 32", "Source, 96 W adapter",
            "Charging at, 41.2 W", "Whole Mac, 18.4 W", "Energy use",
        ] {
            #expect(said.contains(part), "\(part): \(said)")
        }
    }

    @Test func aWornBatteryAndOneRunningDownSaySo() async throws {
        defer { store.cleanUp() }
        let worn = boardSnapshot(state: .discharging, minutes: nil, condition: .serviceRecommended)
        let said = try await said(await monitor(worn).detailView)
        for part in [
            "On battery", "Calculating…", "Condition, Service recommended", "Source, Battery",
            "Discharging at, 9.4 W",
        ] {
            #expect(said.contains(part), "\(part): \(said)")
        }
    }

    @Test func theEnergySectionGoesWithItsRowCount() async throws {
        defer { store.cleanUp() }
        let said = try await said(await monitor(saved: ["battery.topProcessCount": 0]).detailView)
        #expect(!said.contains("Energy use"), "\(said)")
    }

    /// The temperature was in Power: who hid Health and kept Power still sees it.
    @Test func theTemperatureMovesToPowerWhileHealthIsHidden() async throws {
        defer { store.cleanUp() }
        let both = try await said(await monitor().detailView)
        #expect(both.components(separatedBy: "Temperature").count == 2, "\(both)")
        // As 1.7.0 wrote it: the order and the hidden ones.
        let saved = [
            "dropdown.battery.sections": ["graph", "health", "power", "energy", "devices", "apps"],
            "dropdown.battery.hidden": ["health"],
        ]
        let hidden = try await said(await monitor(saved: saved).detailView)
        #expect(!hidden.contains("Cycle count"), "the key hides Health: \(hidden)")
        #expect(hidden.components(separatedBy: "Temperature").count == 2, "\(hidden)")
    }

    /// macOS's name for an adapter can be long: it takes a second line and "Source" stays whole.
    @Test func aLongAdapterNameWraps() throws {
        func height(_ name: String) -> CGFloat {
            let snapshot = BatterySnapshot(
                charge: 0.8, state: .charging, isOnACPower: true, minutesRemaining: 38, condition: .normal,
                maximumCapacity: 0.91, cycleCount: 183, adapter: PowerAdapterDetails(watts: nil, name: name),
                batteryWatts: 41.2, temperatureCelsius: 32, systemWatts: 18.4)
            let section = BatteryPower(
                snapshot: snapshot, systemWatts: 18.4, loadState: .ready, temperatureUnit: nil)
            return NSHostingView(rootView: section.frame(width: 320)).fittingSize.height
        }
        #expect(height("Studio Display with a very long adapter name indeed") > height("Adapter"))
        store.cleanUp()
    }

    @Test func aLayoutSavedByTheOldDropdownKeepsItsOrderAndColour() async throws {
        defer { store.cleanUp() }
        let colour = RGBAColor(red: 1, green: 0, blue: 0)
        SettingsStore(defaults: store.defaults).setDropdownColor(colour, featureID: "battery", wellID: "charge")
        #expect(store.defaults.object(forKey: "dropdown.battery.color.charge") != nil)
        let saved = ["dropdown.battery.sections": ["power", "graph", "health", "energy", "devices", "apps"]]
        let monitor = await monitor(saved: saved)
        let said = try await said(monitor.detailView)
        let power = try #require(said.range(of: "Whole Mac"))
        let history = try #require(said.range(of: "Charge history"))
        #expect(power.lowerBound < history.lowerBound, "\(said)")
        let palette = try #require(monitor.dropdownCustomization?.palette)
        #expect(palette.override("charge") != nil)
        #expect(BatteryDropdown.chargeChart.lines.map(\.wellID) == ["charge"])
    }

    @Test func theGraphShowsTheRecordedHistory() async throws {
        defer { store.cleanUp() }
        let monitor = await monitor()
        let selection = HistoryRangeSelection()
        selection.setRange(.day, of: "battery.charge")
        let now = Int64(Date.now.timeIntervalSince1970)
        let points = (0..<24).map { hour in
            HistoryPoint(time: now + Int64(hour - 24) * 3600, min: 0.4, average: 0.5, max: 0.6, count: 1)
        }
        let source = DropdownHistorySource(
            feature: "battery", charts: monitor.historyCharts, selection: selection,
            load: { _, _ in .points(["battery.charge": points]) }, openWindow: {},
            openSettings: {})
        let said = try await HostedView(monitor.detailView.environment(\.historySource, source))
            .elements { $0.contains { $0.spoken.contains("average") } }.map(\.spoken)
        #expect(said.contains { $0.hasPrefix("Charge history, last 24 hours, Charge: average") }, "\(said)")
        #expect(said.contains("Time range, Last 24 hours"), "\(said)")
    }

    /// Red as in the menu bar: below the limit, on battery power, with the warning on.
    @Test func aLowChargeIsAWarningOnlyWhereTheMenuBarsIs() {
        let low = boardSnapshot(charge: 0.14, state: .discharging)
        #expect(BatteryOverview.isLow(low, limit: 0.2))
        #expect(!BatteryOverview.isLow(low, limit: 0.1))
        #expect(!BatteryOverview.isLow(low, limit: nil))
        #expect(!BatteryOverview.isLow(boardSnapshot(charge: 0.14), limit: 0.2))
        #expect(!BatteryOverview.isLow(nil, limit: 0.2))
    }

    @Test func theWarningsLimitIsTheItemsAndGoesWithItsSwitch() async {
        defer { store.cleanUp() }
        let monitor = await monitor()
        #expect(monitor.lowChargeLimit == 0.2)
        SettingsStore(defaults: store.defaults).setWarningEnabled(false, itemID: "battery")
        #expect(monitor.lowChargeLimit == nil)
    }

    @Test func combinedShowsTheChargeAndItsState() async throws {
        defer { store.cleanUp() }
        let view = await monitor().detailView.environment(\.isDropdownSummary, true)
        let said = try await said(view)
        #expect(said.contains("80%") && said.contains("Charging"), "\(said)")
        #expect(!said.contains("Charge history"), "\(said)")
    }
}
