import Foundation
import GaugeCore
import Testing

@testable import GaugeUI

/// Pins which items have an alert: those with a warning rule whose "Notify Me" is on, saved
/// under the same id as the warning.
@Suite @MainActor struct AlertItemsTests {
    private let rule = WarningRule.onOff(defaultEnabled: true)

    @Test func alertsAreOffUntilTurnedOn() throws {
        let (defaults, name) = try testDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let settings = SettingsStore(defaults: defaults)
        let item = MenuBarItem.fixture(id: "cpu", warningRule: rule)
        #expect(!item.isAlertOn(in: settings))
        settings.setAlertEnabled(true, itemID: item.warningSettingsID)
        #expect(item.isAlertOn(in: settings))
        // The key is permanent.
        #expect(defaults.object(forKey: "item.cpu.alert.enabled") as? Bool == true)
        settings.setAlertEnabled(false, itemID: "cpu")
        #expect(!item.isAlertOn(in: settings))
    }

    /// It has its own switch: the red warning says nothing about it.
    @Test func theRedWarningAndTheAlertAreIndependent() throws {
        let (defaults, name) = try testDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let settings = SettingsStore(defaults: defaults)
        let item = MenuBarItem.fixture(id: "cpu", warningRule: rule)
        settings.setWarningEnabled(false, itemID: "cpu")
        settings.setAlertEnabled(true, itemID: "cpu")
        #expect(item.isAlertOn(in: settings))
        #expect(!item.options(in: settings).warningEnabled)
    }

    @Test func anItemWithoutARuleHasNoAlert() throws {
        let (defaults, name) = try testDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let settings = SettingsStore(defaults: defaults)
        settings.setAlertEnabled(true, itemID: "network")
        #expect(!MenuBarItem.fixture(id: "network").isAlertOn(in: settings))
    }
}
