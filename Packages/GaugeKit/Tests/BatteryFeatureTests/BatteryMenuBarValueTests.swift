import Foundation
import GaugeCore
import GaugeUI
import SwiftUI
import Testing

@testable import BatteryFeature

/// Pins what the Battery item shows as "Menu bar shows" is Charge or Time Remaining.
@Suite @MainActor struct BatteryMenuBarValueTests {
    /// The reading for one sample of `snapshot`.
    private func reading(_ snapshot: BatterySnapshot, shows value: BatteryMenuBarValue) async -> MenuBarReading {
        let model = BatteryModel(reader: FakeBatteryReader([.success(snapshot)]))
        await model.sample()
        return BatteryMonitor.menuBarReading(model, shows: value)
    }

    @Test func onBatteryItShowsTheTimeToEmpty() async {
        let reading = await reading(batterySnapshot(charge: 0.15, minutes: 161), shows: .timeRemaining)
        #expect(reading.valueText == BatteryText.clock(minutes: 161))
        #expect(MenuBarLabel.accessibilityValueText(for: reading) == "2 hours, 41 minutes left")
    }

    @Test func whileChargingItShowsTheTimeToFull() async {
        let reading = await reading(batterySnapshot(state: .charging, minutes: 38), shows: .timeRemaining)
        #expect(reading.valueText == BatteryText.clock(minutes: 38))
        #expect(MenuBarLabel.accessibilityValueText(for: reading) == "Full in 38 minutes, charging")
    }

    @Test(arguments: [ChargingState.discharging, .charging, .notCharging, .charged])
    func withoutAnEstimateItShowsTheCharge(state: ChargingState) async {
        let snapshot = batterySnapshot(charge: 0.8, state: state)
        let time = await reading(snapshot, shows: .timeRemaining)
        #expect(time.valueText == Formatters.percent(0.8) && time.spokenValue == nil)
    }

    /// The meter, the graph and the warning follow the charge whatever the text shows.
    @Test func everythingButTheTextFollowsTheCharge() async {
        let snapshot = batterySnapshot(charge: 0.15, minutes: 161)
        let charge = await reading(snapshot, shows: .charge)
        var time = await reading(snapshot, shows: .timeRemaining)
        #expect(time.fraction == 0.15 && time.warningValue == 0.15 && time.history == [0.15])
        time.valueText = charge.valueText
        time.spokenValue = nil
        time.reservedValueTexts = charge.reservedValueTexts
        #expect(time == charge)
    }

    @Test func withoutDataItShowsNoValue() {
        let model = BatteryModel(reader: FakeBatteryReader([]))
        #expect(BatteryMonitor.menuBarReading(model, shows: .timeRemaining).valueText == nil)
    }

    @Test func theClockReadsHoursAndMinutes() {
        let en = Locale(identifier: "en_US")
        #expect(BatteryText.clock(minutes: 161, locale: en) == "2:41")
        #expect(BatteryText.clock(minutes: 5, locale: en) == "0:05")
        #expect(BatteryText.clock(minutes: 600, locale: en) == "10:00")
        #expect(BatteryText.clock(minutes: 1_439, locale: en) == "23:59")
    }

    /// The item is as wide with a short estimate, a long one or the charge.
    @Test(arguments: [MenuBarStyle.value, .labelValue])
    func theWidthStaysSteady(style: MenuBarStyle) async {
        let snapshots = [
            batterySnapshot(minutes: 5), batterySnapshot(minutes: 59), batterySnapshot(minutes: 161),
            batterySnapshot(minutes: 1_199), batterySnapshot(charge: 0.05), batterySnapshot(charge: 1),
        ]
        var widths: Set<CGFloat> = []
        for snapshot in snapshots {
            let reading = await reading(snapshot, shows: .timeRemaining)
            let item = MenuBarItem(
                id: "battery", title: "Battery", caption: "Battery", symbolName: BatteryMonitor.symbolName,
                tint: .green, defaultEnabled: true, reading: { reading })
            let options = MenuBarOptions(style: style, showValue: true, warningEnabled: false, warningThreshold: 0)
            let label = MenuBarLabel(item: item, reading: reading, options: options)
            widths.insert(NSHostingView(rootView: label).fittingSize.width)
        }
        #expect(widths.count == 1)
    }

    @Test func theItemFollowsTheOption() async throws {
        let (defaults, name) = try batteryTestDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let preferences = BatteryPreferences(defaults: defaults)
        let monitor = BatteryMonitor(
            reader: FakeBatteryReader([.success(batterySnapshot(charge: 0.8, minutes: 161))]),
            deviceReader: FakeDeviceBatteryReader(), settings: SettingsStore(defaults: defaults),
            preferences: preferences)
        await monitor.model.sample()
        let item = try #require(monitor.menuBarItems.first { $0.id == "battery" })
        #expect(item.reading().valueText == Formatters.percent(0.8))
        preferences.menuBarValue = .timeRemaining
        #expect(item.reading().valueText == BatteryText.clock(minutes: 161))
    }
}
