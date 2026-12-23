import GaugeCore
import SwiftUI
import Testing

@testable import GaugeUI

/// Pins how an item's live style override replaces the instance's own style.
@Suite @MainActor struct MenuBarStyleOverrideTests {
    private let options = MenuBarOptions(style: .graph, showValue: true, warningEnabled: false, warningThreshold: 0)

    private func item(supportedStyles: [MenuBarStyle] = MenuBarStyle.standard, override: MenuBarStyle?)
        -> MenuBarItem
    {
        MenuBarItem(
            id: "x", title: "X", caption: "X", symbolName: "cpu", tint: .blue, defaultEnabled: true,
            supportedStyles: supportedStyles, styleOverride: { override },
            reading: { MenuBarReading(valueText: "5%", fraction: 0.05, warningValue: nil) })
    }

    @Test func overrideReplacesOnlyTheStyle() {
        let live = item(override: .ring).liveOptions(options)
        #expect(live.style == .ring)
        #expect(live.showValue)
    }

    @Test func noOverrideKeepsTheInstanceStyle() {
        #expect(item(override: nil).liveOptions(options) == options)
        #expect(MenuBarItem.fixture().liveOptions(options) == options)
    }

    @Test func unsupportedOverrideIsIgnored() {
        #expect(item(supportedStyles: [.graph, .value], override: .ring).liveOptions(options) == options)
    }
}
