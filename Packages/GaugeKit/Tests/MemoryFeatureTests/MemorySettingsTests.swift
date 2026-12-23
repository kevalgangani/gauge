import AppKit
import GaugeTestSupport
import GaugeUI
import SwiftUI
import Testing

@testable import MemoryFeature

/// Pins what Memory adds to its Settings page, and where.
@Suite(.serialized, .survivesRunLoopStops) @MainActor struct MemorySettingsTests {
    private let store = TestDefaults()

    private func monitor() -> MemoryMonitor {
        MemoryMonitor(reader: FakeMemoryReader([]), preferences: MemoryPreferences(defaults: store.defaults))
    }

    private func form(_ rows: AnyView?) -> HostedView {
        HostedView(Form { rows }.formStyle(.grouped).frame(height: 300), width: 600)
    }

    private func texts(_ view: HostedView) async throws -> [String] {
        try await view.elements().flatMap { [$0.label, $0.text] }
    }

    private func toggles(_ view: HostedView) async throws -> [AccessibilityElement] {
        try await view.elements().filter { $0.role == NSAccessibility.Role.checkBox.rawValue }
    }

    /// Everything is sorted into the tabs, so nothing shows twice and there is no Options tab.
    @Test func nothingIsLeftInTheOldPlaces() {
        defer { store.cleanUp() }
        let monitor = monitor()
        #expect(monitor.settingsView == nil)
        for item in monitor.menuBarItems {
            #expect(monitor.settingsView(for: item.id) == nil)
            #expect(monitor.settingsSections(for: item.id) == nil)
        }
        for tab in SettingsTab.allCases {
            #expect(monitor.settingsSections(in: tab) == nil)
        }
    }

    @Test func inactiveMemoryIsAnOptionOfTheMemoryItemOnly() async throws {
        defer { store.cleanUp() }
        let monitor = monitor()
        for id in ["memory.pages", "memory.usedFree"] {
            #expect(monitor.settingsRows(in: .itemOptions(itemID: id)) == nil)
        }
        let rows = form(monitor.settingsRows(in: .itemOptions(itemID: "memory")))
        #expect(try await texts(rows).contains("Count inactive memory as free"))
        let toggle = try #require(try await toggles(rows).first)
        toggle.press()
        #expect(store.defaults.object(forKey: "memory.inactiveIsFree") as? Bool == true)
        #expect(monitor.model.countsInactiveAsFree)
    }

    @Test func theDropdownsContentsHoldTheProcessOptions() async throws {
        defer { store.cleanUp() }
        let monitor = monitor()
        let rows = form(monitor.settingsRows(in: .dropdownContents))
        let texts = try await texts(rows)
        #expect(texts.contains("Top processes"), "\(texts)")
        #expect(texts.contains("Group by app"), "\(texts)")
        // "App memory" is gone: processes always show their footprint.
        #expect(!texts.contains { $0.contains("footprint") || $0 == "App memory" }, "\(texts)")
        let toggle = try #require(try await toggles(rows).first)
        toggle.press()
        #expect(store.defaults.object(forKey: "memory.groupsProcesses") as? Bool == false)
        #expect(!monitor.model.groupsProcesses)
    }

    @Test func theAlertSwitchUsesTheBoardsWords() throws {
        defer { store.cleanUp() }
        let item = try #require(monitor().menuBarItems.first)
        #expect(item.warningSwitchTitle.map { String(localized: $0) } == "Turn red when pressure is high")
    }
}
