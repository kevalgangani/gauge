import AppKit
import Foundation
import GaugeCore
import GaugeTestSupport
import GaugeUI
import SwiftUI
import Testing

@testable import SensorsFeature

@Suite(.serialized, .survivesRunLoopStops) @MainActor struct SensorsSettingsTests {
    private let store = TestDefaults()

    private var monitor: SensorsMonitor {
        SensorsMonitor(
            reader: FakeSensorReader(), preferences: SensorsPreferences(defaults: store.defaults),
            temperatureUnit: { .celsius }, settings: SettingsStore(defaults: store.defaults))
    }

    @Test func theOnlyRowsAreTheGroupsToShow() {
        #expect(monitor.settingsView == nil)
        #expect(monitor.settingsRows(in: .dropdownContents) != nil)
        #expect(monitor.settingsRows(in: .itemOptions(itemID: "temperature")) == nil)
        #expect(monitor.settingsRows(in: .itemOptions(itemID: "fans")) == nil)
        for tab in SettingsTab.allCases {
            #expect(monitor.settingsSections(in: tab) == nil)
        }
        store.cleanUp()
    }

    /// A checkbox for every group, and the one of a group writes the key 1.7.0 wrote.
    @Test func aCheckboxHidesItsGroup() async throws {
        defer { store.cleanUp() }
        let monitor = monitor
        let rows = try #require(monitor.settingsRows(in: .dropdownContents))
        let view = HostedView(rows.frame(width: 420))
        let elements = try await view.elements { $0.contains { $0.spoken.hasPrefix("Battery") } }
        for name in ["Temperatures to show", "CPU", "GPU", "SoC", "Memory", "Storage", "Battery"] {
            #expect(elements.contains { $0.spoken.hasPrefix(name) }, "\(name): \(elements.map(\.spoken))")
        }
        let gpu = try #require(
            elements.first { $0.spoken.hasPrefix("GPU") && $0.role == NSAccessibility.Role.checkBox.rawValue })
        try await gpu.press { store.defaults.stringArray(forKey: "sensors.hiddenGroups") != nil }
        #expect(store.defaults.stringArray(forKey: "sensors.hiddenGroups") == ["gpu"])
        // And shows it again.
        let again = try #require(try await view.elements().first { $0.spoken.hasPrefix("GPU") })
        try await again.press { store.defaults.stringArray(forKey: "sensors.hiddenGroups") == [] }
        #expect(store.defaults.stringArray(forKey: "sensors.hiddenGroups") == [])
    }
}
