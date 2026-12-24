import AppKit
import GaugeCore
import GaugeTestSupport
import GaugeUI
import SwiftUI
import Testing

@testable import BatteryFeature

/// Pins what Battery adds to its Settings page, and where.
@Suite(.serialized, .survivesRunLoopStops) @MainActor struct BatterySettingsTests {
    private let store = TestDefaults()
    private let preferences: BatteryPreferences
    private let monitor: BatteryMonitor

    init() {
        preferences = BatteryPreferences(defaults: store.defaults)
        monitor = BatteryMonitor(
            reader: FakeBatteryReader([]), settings: SettingsStore(defaults: store.defaults), preferences: preferences)
    }

    private func page(_ rows: AnyView?) throws -> HostedView {
        HostedView(form: try #require(rows))
    }

    private func texts(_ view: HostedView) async throws -> [String] {
        try await view.elements().flatMap { [$0.label, $0.text] }
    }

    private func count(_ role: NSAccessibility.Role, in view: HostedView) async throws -> Int {
        try await view.elements().filter { $0.role == role.rawValue }.count
    }

    /// Everything is sorted into the tabs, so nothing shows twice.
    @Test func nothingIsLeftInTheOldPlaces() {
        defer { store.cleanUp() }
        #expect(monitor.settingsView == nil)
        #expect(monitor.settingsView(for: "battery") == nil)
        #expect(monitor.settingsSections(for: "battery") == nil)
        for tab in SettingsTab.allCases where tab != .options {
            #expect(monitor.settingsSections(in: tab) == nil)
        }
        #expect(String(localized: BatteryMonitor.summary) == "Charge level, health and time remaining.")
    }

    @Test func whatTheMenuBarShowsIsAnOptionOfTheItem() async throws {
        defer { store.cleanUp() }
        let rows = try page(monitor.settingsRows(in: .itemOptions(itemID: "battery")))
        #expect(try await texts(rows).contains { $0.hasPrefix("Menu bar shows") })
        #expect(try await count(.popUpButton, in: rows) == 1)
        #expect(monitor.settingsRows(in: .itemOptions(itemID: "other")) == nil)
    }

    @Test func theStylesForEachPowerStateAreOnOptions() async throws {
        defer { store.cleanUp() }
        let rows = try page(monitor.settingsSections(in: .options))
        #expect(try await texts(rows).contains("Different style for each power state"))
        #expect(try await count(.popUpButton, in: rows) == 0)
        let toggle = try #require(
            try await rows.elements().first { $0.role == NSAccessibility.Role.checkBox.rawValue })
        toggle.press { preferences.looksPerPowerState }
        #expect(store.defaults.object(forKey: "battery.lookPerPowerState") as? Bool == true)
        let shown = try await rows.elements { $0.contains { $0.spoken.contains("On battery") } }
        #expect(shown.filter { $0.role == NSAccessibility.Role.popUpButton.rawValue }.count == 3)
        for state in ["Charging", "On battery", "Charged"] {
            #expect(shown.contains { $0.spoken.contains(state) }, "\(state)")
        }
        // Each picker writes its own state's key.
        let pickers = shown.filter { $0.role == NSAccessibility.Role.popUpButton.rawValue }
        for (picker, key) in zip(pickers, ["charging", "onBattery", "charged"]) {
            let observer = NotificationCenter.default.addObserver(
                forName: NSMenu.didBeginTrackingNotification, object: nil, queue: nil
            ) { note in
                nonisolated(unsafe) let note = note
                MainActor.assumeIsolated { Self.pick(MenuBarStyle.ring, in: note.object as? NSMenu) }
            }
            defer { NotificationCenter.default.removeObserver(observer) }
            picker.press { store.defaults.string(forKey: "battery.style.\(key)") != nil }
            #expect(store.defaults.string(forKey: "battery.style.\(key)") == MenuBarStyle.ring.rawValue, "\(key)")
        }
    }

    /// Chooses `style` in the open menu; its tracking has its own run loop, hence the timer.
    private static func pick(_ style: MenuBarStyle, in menu: NSMenu?) {
        guard let found = menu else { return }
        nonisolated(unsafe) let menu = found
        let timer = Timer(timeInterval: 0.1, repeats: false) { _ in
            MainActor.assumeIsolated {
                menu.cancelTrackingWithoutAnimation()
                let index = menu.indexOfItem(withTitle: String(localized: style.displayName))
                if index >= 0 { menu.performActionForItem(at: index) }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
    }

    @Test func theDropdownsContentsHoldTheEnergyOptions() async throws {
        defer { store.cleanUp() }
        let rows = try page(monitor.settingsRows(in: .dropdownContents))
        let shown = try await texts(rows)
        #expect(shown.contains("Energy use") && shown.contains("Group by app"), "\(shown)")
        let toggle = try #require(
            try await rows.elements().first { $0.role == NSAccessibility.Role.checkBox.rawValue })
        toggle.press { !preferences.processes.groupsProcesses }
        #expect(store.defaults.object(forKey: "battery.groupsProcesses") as? Bool == false)
        #expect(!monitor.energy.groupsProcesses)
    }
}
