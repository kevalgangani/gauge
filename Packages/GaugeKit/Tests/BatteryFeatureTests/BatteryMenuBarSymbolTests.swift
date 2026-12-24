import AppKit
import GaugeCore
import GaugeUI
import Testing

@testable import BatteryFeature

/// Pins the menu bar battery glyph: how full it looks, with a bolt while charging and a plug while
/// plugged in but not charging.
@Suite @MainActor struct BatteryMenuBarSymbolTests {
    nonisolated private static let levelCases: [(Double, BatteryGlyph.Level)] = [
        (0, .low), (0.374, .low), (0.375, .half), (0.5, .half), (0.624, .half), (0.625, .full), (1, .full),
        (-0.5, .low), (1.7, .full), (.nan, .low), (.infinity, .full),
    ]

    @Test(arguments: levelCases)
    func theLevelIsOneOfThree(charge: Double, level: BatteryGlyph.Level) {
        for (onAC, charging) in [(false, false), (true, true), (true, false)] {
            #expect(BatteryGlyph.for(level: charge, isOnACPower: onAC, isCharging: charging).level == level)
        }
    }

    nonisolated private static let overlayCases: [(BatteryGlyph.Overlay, String?)] = [
        (.none, nil), (.bolt, "bolt.fill"), (.plug, "powerplug.fill"),
    ]

    @Test(arguments: overlayCases)
    func overlaySymbols(overlay: BatteryGlyph.Overlay, symbol: String?) {
        #expect(overlay.symbolName == symbol)
        if let symbol { #expect(NSImage(systemSymbolName: symbol, accessibilityDescription: nil) != nil) }
    }

    @Test(arguments: [
        (1.0, "gauge.battery.full"), (0.8, "gauge.battery.full"), (0.5, "gauge.battery.half"),
        (0.3, "gauge.battery.low"), (0.0, "gauge.battery.low"),
    ])
    func onBatteryTheGaugeIconFollowsTheLevel(charge: Double, symbol: String) {
        let glyph = BatteryGlyph.for(level: charge, isOnACPower: false, isCharging: false)
        #expect(glyph.overlay == .none && glyph.symbolName == symbol)
        #expect(GaugeIcon.isGaugeIcon(symbol))
    }

    @Test func onPowerTheGaugeIconShowsTheState() {
        let charging = BatteryGlyph.for(level: 0.3, isOnACPower: true, isCharging: true)
        #expect(charging.overlay == .bolt && charging.symbolName == "gauge.battery.charging")
        let plugged = BatteryGlyph.for(level: 1.0, isOnACPower: true, isCharging: false)
        #expect(plugged.overlay == .plug && plugged.symbolName == "gauge.battery.plugged")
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
