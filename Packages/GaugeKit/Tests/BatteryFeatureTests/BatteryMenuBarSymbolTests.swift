import AppKit
import GaugeCore
import Testing

@testable import BatteryFeature
@testable import GaugeUI

/// Pins the menu bar battery glyph: plain on battery power, with a bolt while charging and a plug
/// while plugged in but not charging.
@Suite @MainActor struct BatteryMenuBarSymbolTests {
    nonisolated private static let overlayCases: [(BatteryGlyph.Overlay, String?)] = [
        (.none, nil), (.bolt, "bolt.fill"), (.plug, "powerplug.fill"),
    ]

    @Test(arguments: overlayCases)
    func overlaySymbols(overlay: BatteryGlyph.Overlay, symbol: String?) {
        #expect(overlay.symbolName == symbol)
        if let symbol { #expect(NSImage(systemSymbolName: symbol, accessibilityDescription: nil) != nil) }
    }

    @Test(arguments: [
        (false, false, BatteryGlyph.Overlay.none, "gauge.battery.full"),
        (true, true, .bolt, "gauge.battery.charging"), (true, false, .plug, "gauge.battery.plugged"),
    ])
    func theIconShowsThePowerState(
        isOnACPower: Bool, isCharging: Bool, overlay: BatteryGlyph.Overlay, symbol: String
    ) {
        let glyph = BatteryGlyph.for(isOnACPower: isOnACPower, isCharging: isCharging)
        #expect(glyph.overlay == overlay && glyph.symbolName == symbol)
        #expect(MenuBarIcon.named(symbol, level: 0.5) != nil)
    }

    /// The menu bar draws the battery as full as it is: the reading's level is the charge.
    @Test func theReadingsLevelIsTheCharge() async {
        for power in Self.powerCases {
            #expect(await reading(for: power).fraction == 0.8)
        }
    }

    /// A power state, the overlay it draws and what VoiceOver reads at 80%.
    struct PowerCase: Sendable, CustomTestStringConvertible {
        let state: ChargingState
        let isOnACPower: Bool
        let symbol: String
        let spoken: String
        var testDescription: String { spoken }
    }

    nonisolated private static let powerCases = [
        PowerCase(state: .discharging, isOnACPower: false, symbol: "gauge.battery.full", spoken: "80%"),
        PowerCase(state: .charging, isOnACPower: true, symbol: "gauge.battery.charging", spoken: "80%, charging"),
        PowerCase(state: .notCharging, isOnACPower: true, symbol: "gauge.battery.plugged", spoken: "80%, plugged in"),
        PowerCase(state: .charged, isOnACPower: true, symbol: "gauge.battery.plugged", spoken: "80%, plugged in"),
    ]

    private func reading(for power: PowerCase) async -> MenuBarReading {
        let snapshot = batterySnapshot(charge: 0.8, state: power.state, isOnACPower: power.isOnACPower)
        let monitor = BatteryMonitor(reader: FakeBatteryReader(Array(repeating: .success(snapshot), count: 10)))
        await monitor.model.sample()
        return BatteryMonitor.menuBarReading(monitor.model)
    }

    @Test(arguments: powerCases)
    func readingCarriesTheGlyph(power: PowerCase) async {
        let reading = await reading(for: power)
        #expect(reading.symbolName == power.symbol)
        #expect(reading.symbolOverlay == nil)
    }

    @Test(arguments: powerCases)
    func voiceOverReadsTheState(power: PowerCase) async {
        let reading = await reading(for: power)
        #expect(MenuBarLabel.accessibilityValueText(for: reading) == power.spoken)
    }

    @Test func readingWithoutDataKeepsTheItemSymbol() {
        let monitor = BatteryMonitor(reader: FakeBatteryReader([]))
        let reading = BatteryMonitor.menuBarReading(monitor.model)
        #expect(reading.symbolName == nil)
        #expect(reading.symbolOverlay == nil)
        #expect(MenuBarLabel.accessibilityValueText(for: reading) == "No data")
        #expect(BatteryMonitor.symbolName == "gauge.battery.full")
    }
}
