import AppKit
import Carbon.HIToolbox
import GaugeTestSupport
import GaugeUI
import HotkeyKit
import SwiftUI
import Testing

@testable import Gauge

/// Pins the Settings page of a tool: its tabs in the toolbar, and its shortcuts above the first one's rows.
@MainActor
@Suite(.serialized)
final class ToolSettingsPaneTests {
    private let bench = AppPageBench([])
    private let tool = TabbedTool()
    private var openID: String?

    private var open: Binding<String?> { Binding(get: { self.openID }, set: { self.openID = $0 }) }

    private func texts(tabID: String?) async throws -> [String] {
        try await bench.host(ToolSettingsPane(model: bench.model, tool: tool, tabID: tabID)).elements().map(\.spoken)
    }

    @Test func oneTabNeedsNoBar() {
        tool.names = ["one"]
        #expect(tool.settingsTabs(open: open) == nil)
    }

    @Test func severalTabsAreInTheBarAndOpenTheFirst() throws {
        let tabs = try #require(tool.settingsTabs(open: open))
        #expect(tabs.titles.map { String(localized: $0) } == ["one", "two"])
        #expect(tabs.selection.wrappedValue == 0)
        tabs.selection.wrappedValue = 1
        #expect(openID == "two")
        #expect(tabs.selection.wrappedValue == 1)
        // One that the tool no longer has.
        openID = "three"
        #expect(tabs.selection.wrappedValue == 0)
    }

    @Test func theShortcutsAreOnTheFirstTabOnly() async throws {
        let first = try await texts(tabID: nil)
        #expect(first.contains("Row of one") && !first.contains("Row of two"))
        #expect(first.contains("Show it") && first.contains("Shows it in any app."))
        let second = try await texts(tabID: "two")
        #expect(second.contains("Row of two") && !second.contains("Row of one"))
        #expect(!second.contains("Show it"))
    }

    /// The page may be open while the tool is turned on in the sidebar, which sets its first keys.
    @Test func keysSetElsewhereShowUpInAnOpenRow() async throws {
        let store = MemoryHotkeyStore()
        let hotkeys = DropdownHotkeys(
            featureIDs: [], shortcuts: tool.shortcuts, store: store, setActions: { _ in })
        let page = HostedView(
            ToolSettingsPane(model: bench.model, tool: tool, tabID: nil).environment(hotkeys), width: 686)
        func recorder(in elements: [AccessibilityElement]) -> AccessibilityElement? {
            elements.first { $0.role == NSAccessibility.Role.textField.rawValue && $0.label == "Show it" }
        }
        #expect(recorder(in: try await page.elements())?.text == "")
        let keys = Hotkey(carbonKeyCode: kVK_ANSI_V, carbonModifiers: cmdKey | shiftKey)
        store.setHotkey(keys, named: "tabbed.show")
        hotkeys.refresh()
        let after = try await page.elements { recorder(in: $0)?.text == keys.displayText }
        #expect(recorder(in: after)?.text == keys.displayText)
    }
}

/// A tool with a page of several tabs and two shortcuts.
@MainActor
private final class TabbedTool: SettingsTool {
    var isEnabled = true
    var names = ["one", "two"]
    var tabs: [SettingsToolTab] {
        names.map { name in
            SettingsToolTab(
                id: name, title: LocalizedStringResource(String.LocalizationValue(name)),
                content: AnyView(Section { Text(verbatim: "Row of \(name)") }))
        }
    }
    var shortcuts: [FeatureShortcut] {
        [
            FeatureShortcut(id: "tabbed.show", title: "Show it", detail: "Shows it in any app.") {},
            FeatureShortcut(id: "tabbed.next", title: "Next one") {},
        ]
    }
    func apply() {}
}
