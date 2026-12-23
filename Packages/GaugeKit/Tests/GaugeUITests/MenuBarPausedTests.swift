import GaugeCore
import SwiftUI
import Testing

@testable import GaugeUI

/// What pausing does to a label, and what VoiceOver reads of a pair that only arranges text.
@Suite @MainActor struct MenuBarPausedTests {
    private func item(dimsWhenPaused: Bool) -> MenuBarItem {
        MenuBarItem(
            id: "x", title: "X", caption: "X", symbolName: "cpu", tint: .blue, defaultEnabled: true,
            dimsWhenPaused: dimsWhenPaused,
            reading: { MenuBarReading(valueText: "1", fraction: nil, warningValue: nil) })
    }

    @Test func onlyAMonitoringItemIsDimmedWhilePaused() {
        #expect(MenuBarLabel.opacity(of: item(dimsWhenPaused: true), isPaused: true) == MenuBarLabel.pausedOpacity)
        #expect(MenuBarLabel.opacity(of: item(dimsWhenPaused: true), isPaused: false) == 1)
        #expect(MenuBarLabel.opacity(of: item(dimsWhenPaused: false), isPaused: true) == 1)
    }

    @Test func aPairWithoutSymbolsIsSpokenAsItsSpokenValue() {
        let half = MenuBarPair.Half(symbol: "", label: "City", valueText: "Tokyo", fraction: nil)
        let reading = MenuBarReading(
            valueText: "Thu 2:41 AM", fraction: nil, warningValue: nil, pair: MenuBarPair(top: half, bottom: half),
            spokenValue: "Thu 2:41 AM")
        #expect(MenuBarLabel.accessibilityValueText(for: reading) == "Thu 2:41 AM")
    }
}
