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

    /// With nothing picked yet, the last 24 hours.
    @Test func theGraphOpensAtTheLastDayOfRecordedHistory() async throws {
        defer { store.cleanUp() }
        let monitor = await monitor()
        let selection = HistoryRangeSelection()
        let now = Int64(Date.now.timeIntervalSince1970)
        let points = (0..<24).map { hour in
            HistoryPoint(time: now + Int64(hour - 24) * 3600, min: 0.4, average: 0.5, max: 0.6, count: 1)
        }
        let source = DropdownHistorySource(
            feature: "battery", charts: monitor.historyCharts, selection: selection,
            load: { _, _ in .points(["battery.charge": points]) }, openWindow: {},
            openSettings: {})
        let said = try await HostedView(monitor.detailView.environment(\.historySource, source))
            .elements { $0.contains { $0.spoken.contains("Charge: average") } }.map(\.spoken)
        #expect(said.contains { $0.hasPrefix("Charge history, last 24 hours, Charge: average") }, "\(said)")
        #expect(said.contains("Time range, Last 24 hours"), "\(said)")
    }

    /// Red exactly where the menu bar item is: at the limit too, on battery power, with the warning on.
    @Test func aLowChargeIsAWarningOnlyWhereTheMenuBarsIs() {
        func isLow(_ snapshot: BatterySnapshot?, _ limit: Double?, wasLow: Bool = false) -> Bool {
            BatteryOverview.isLow(snapshot, limit: limit, wasLow: wasLow)
        }
        func running(_ charge: Double) -> BatterySnapshot { boardSnapshot(charge: charge, state: .discharging) }
        #expect(isLow(running(0.14), 0.2))
        #expect(isLow(running(0.2), 0.2))
        #expect(!isLow(running(0.21), 0.2))
        #expect(isLow(running(0.21), 0.2, wasLow: true))
        #expect(!isLow(running(0.22), 0.2, wasLow: true))
        #expect(!isLow(running(0.14), 0.1))
        #expect(!isLow(running(0.14), nil))
        #expect(!isLow(boardSnapshot(charge: 0.14), 0.2))
        #expect(!isLow(nil, 0.2))
    }

    /// The word, not only the colour; the whole way from the item's limit to the dropdown.
    @Test func aLowBatteryIsSaidInWords() async throws {
        defer { store.cleanUp() }
        // The view asks its monitor for the limit, so the monitor has to outlive it.
        let atTheLimit = await monitor(boardSnapshot(charge: 0.2, state: .discharging))
        let low = try await said(atTheLimit.detailView)
        #expect(low.contains("20%") && low.contains("Low battery"), "\(low)")
        SettingsStore(defaults: store.defaults).setWarningEnabled(false, itemID: "battery")
        let off = try await said(atTheLimit.detailView)
        #expect(!off.contains("Low battery") && off.contains("On battery"), "\(off)")
    }

    /// The item stays red until the charge is 2 points clear; the dropdown reads the same memory.
    @Test func theDropdownStaysLowAsLongAsTheItemDoes() async throws {
        defer { store.cleanUp() }
        let monitor = await monitor(boardSnapshot(charge: 0.21, state: .discharging))
        let item = try #require(monitor.menuBarItems.first)
        let warnings = WarningStates()
        let view = monitor.detailView.environment(\.warningStates, warnings)
        #expect(try await !said(view).contains("Low battery"))
        var low = item.reading()
        low.warningValue = 0.2
        warnings.record(low, of: item, limit: 0.2)
        #expect(try await said(view).contains("Low battery"))
    }

    @Test(arguments: [
        (ChargingState.notCharging, "Not charging", "Plugged in"), (.charged, "Fully charged", "Plugged in"),
    ])
    func aPluggedInBatterySaysWhatItDoes(state: ChargingState, name: String, detail: String) async throws {
        defer { store.cleanUp() }
        let said = try await said(await monitor(boardSnapshot(state: state, minutes: nil)).detailView)
        #expect(said.contains(name) && said.contains(detail), "\(said)")
    }

    @Test func beforeTheFirstReadingItIsLoadingAndAfterAFailureThereIsNoData() async throws {
        defer { store.cleanUp() }
        let monitor = BatteryMonitor(
            reader: FakeBatteryReader([]), energyReader: FakeEnergyReader(),
            settings: SettingsStore(defaults: store.defaults),
            preferences: BatteryPreferences(defaults: store.defaults))
        let loading = try await said(monitor.detailView)
        // The legend has its dot and name; the value isn't missing yet.
        #expect(loading.components(separatedBy: "|").contains("Charge"), "\(loading)")
        #expect(loading.contains("Loading") && !loading.components(separatedBy: "|").contains("No data"), "\(loading)")
        await monitor.model.sample()
        let failed = try await HostedView(monitor.detailView).elements().map(\.spoken)
        #expect(failed.contains("No data"), "the overview says it alone, without a dash: \(failed)")
        #expect(!failed.contains { $0.contains("—, No data") || $0.contains("—\nNo data") }, "\(failed)")
        #expect(failed.contains { $0.hasPrefix("Battery charge history, No data") }, "\(failed)")
        #expect(failed.contains("Charge, No data"), "\(failed)")
    }

    /// The graph has samples by then: it must not read them as if they were current.
    @Test func afterGoodReadingsAFailureLeavesNoOldCharge() async throws {
        defer { store.cleanUp() }
        let monitor = await monitor()
        let good = try await HostedView(monitor.detailView).elements().map(\.spoken)
        #expect(!good.contains { $0.hasPrefix("Battery charge history, No data") }, "\(good)")
        for _ in 0..<BatteryModel.failuresUntilUnavailable { await monitor.model.sample() }
        let failed = try await HostedView(monitor.detailView).elements().map(\.spoken)
        #expect(failed.contains { $0.hasPrefix("Battery charge history, No data") }, "\(failed)")
        #expect(failed.contains("Charge, No data"), "\(failed)")
        #expect(!failed.contains { $0.contains("80%") }, "\(failed)")
    }

    @Test func theGraphsLegendReadsTheCharge() async throws {
        defer { store.cleanUp() }
        let said = try await HostedView(await monitor().detailView).elements().map(\.spoken)
        #expect(said.contains("Charge, 80%"), "\(said)")
    }

    @Test func theLineAboutBluetoothSaysWhatTheAppGivesIt() async throws {
        defer { store.cleanUp() }
        let modules = RelatedModulesAction(
            summary: { id in
                guard id == "bluetooth" else { return nil }
                return RelatedSummary(title: "Bluetooth", symbolName: "headphones", value: "2 devices")
            }, open: { _ in })
        let said = try await said(await monitor().detailView.environment(\.relatedModules, modules))
        #expect(said.contains("Bluetooth") && said.contains("2 devices"), "\(said)")
    }

    /// The part of the overview that holds the battery's picture, drawn for `state`.
    private func picture(_ state: ChargingState, charge: Double) async throws -> Data {
        let overview = BatteryOverview(
            snapshot: boardSnapshot(charge: charge, state: state), loadState: .ready, lowChargeLimit: nil)
        let image = try #require(try await HostedView(overview.frame(width: 320)).picture())
        let scale = CGFloat(image.pixelsWide) / 320
        let area = CGRect(x: 0, y: 0, width: 130 * scale, height: CGFloat(image.pixelsHigh))
        let cropped = try #require(image.cgImage?.cropping(to: area))
        return try #require(NSBitmapImageRep(cgImage: cropped).representation(using: .png, properties: [:]))
    }

    @Test func aBoltAndAPlugAreDrawnOnExternalPower() async throws {
        let charging = try await picture(.charging, charge: 0.5)
        let plugged = try await picture(.notCharging, charge: 0.5)
        let unplugged = try await picture(.discharging, charge: 0.5)
        #expect(charging != unplugged, "the bolt")
        #expect(plugged != unplugged, "the plug")
        #expect(charging != plugged)
        store.cleanUp()
    }

    /// Nearly empty, the bolt stands on the light background: it has to be dark there.
    @Test func theBoltIsReadableOverAnEmptyBattery() async throws {
        let data = try await picture(.charging, charge: 0.05)
        let image = try #require(NSBitmapImageRep(data: data))
        // The middle of the battery's body, where only the bolt is.
        let columns = (image.pixelsWide * 3 / 10)..<(image.pixelsWide * 5 / 10)
        let rows = (image.pixelsHigh * 3 / 10)..<(image.pixelsHigh * 7 / 10)
        let darkest = columns.flatMap { x in
            rows.compactMap { y -> CGFloat? in
                guard let color = image.colorAt(x: x, y: y)?.usingColorSpace(.sRGB), color.alphaComponent > 0.9
                else { return nil }
                return color.brightnessComponent
            }
        }.min()
        #expect((darkest ?? 1) < 0.3, "\(String(describing: darkest))")
        store.cleanUp()
    }

    @Test func theCapacityBarAgreesWithTheMaximumCapacityUnderIt() {
        #expect(BatteryHealth.fill(maximumCapacity: 0.91, current: 7_000, new: 8_694) == 0.91)
        #expect(BatteryHealth.fill(maximumCapacity: 1.02, current: 8_800, new: 8_694) == 1)
        #expect(BatteryHealth.fill(maximumCapacity: nil, current: 8_800, new: 8_694) == 1)
        #expect(BatteryHealth.fill(maximumCapacity: nil, current: 4_347, new: 8_694) == 0.5)
    }

    @Test func theSettingsCommandHasTheBolt() async {
        #expect(await monitor().menuItems.map(\.symbolName) == ["bolt"])
        store.cleanUp()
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
