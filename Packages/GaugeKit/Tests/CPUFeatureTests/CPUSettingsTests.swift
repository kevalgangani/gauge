import AppKit
import GaugeCore
import GaugeTestSupport
import GaugeUI
import SwiftUI
import Testing

@testable import CPUFeature

/// Pins what CPU adds to its Settings page, and where.
@Suite(.serialized, .survivesRunLoopStops) @MainActor struct CPUSettingsTests {
    private func page(_ cpu: SampleCPU) -> HostedView {
        HostedView(
            Form { Section { cpu.monitor.settingsRows(in: .dropdownContents) } }.formStyle(.grouped).frame(height: 300),
            width: 600)
    }

    private func switches(_ page: HostedView) async throws -> [AccessibilityElement] {
        try await page.elements().filter { $0.role == NSAccessibility.Role.checkBox.rawValue }
    }

    /// Everything is in the group "Contents" of the Dropdown tab, so there is no Options tab, and
    /// nothing is given a second time.
    @Test func allOptionsAreOnTheDropdownTab() {
        let monitor = SampleCPU().monitor
        #expect(monitor.settingsRows(in: .dropdownContents) != nil)
        #expect(monitor.settingsView == nil)
        #expect(SettingsTab.allCases.allSatisfy { monitor.settingsSections(in: $0) == nil })
        for item in monitor.menuBarItems {
            #expect(monitor.settingsRows(in: .itemOptions(itemID: item.id)) == nil)
            #expect(monitor.settingsView(for: item.id) == nil && monitor.settingsSections(for: item.id) == nil)
        }
    }

    @Test func theRowsAreInTheDesignsOrder() async throws {
        let cpu = SampleCPU()
        let texts = try await page(cpu).elements().flatMap { [$0.label, $0.text] }
        let places = ["Top processes", "Group by app", "Group cores by type"].map { texts.firstIndex(of: $0) }
        #expect(!places.contains(nil), "\(texts)")
        #expect(places.compactMap(\.self) == places.compactMap(\.self).sorted())
        // "Show cores" is the switch of the section now.
        #expect(try await switches(page(cpu)).count == 2)
    }

    @Test func theSwitchesChangeTheOptions() async throws {
        let cpu = SampleCPU()
        let page = page(cpu)
        let switches = try await switches(page)
        try #require(switches.count == 2)
        switches[0].press { !cpu.preferences.processes.groupsProcesses }
        #expect(cpu.defaults.object(forKey: "cpu.groupsProcesses") as? Bool == false)
        switches[1].press { cpu.preferences.groupsCoresByKind }
        #expect(cpu.defaults.object(forKey: "cpu.groupCores") as? Bool == true)
    }

    /// As in 1.7.0, an option that has nothing to act on can't be changed.
    @Test func anOptionWithoutItsSectionIsOff() async throws {
        let cpu = SampleCPU()
        #expect(try await switches(page(cpu)).map(\.isEnabled) == [true, true])
        cpu.customization?.setShown(false, sectionID: "cores")
        #expect(try await switches(page(cpu)).map(\.isEnabled) == [true, false])
        cpu.preferences.processes.topProcessCount = 0
        #expect(try await switches(page(cpu)).map(\.isEnabled) == [false, false])
    }
}
