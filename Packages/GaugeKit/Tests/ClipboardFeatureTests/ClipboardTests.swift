import AppKit
import GaugeTestSupport
import GaugeUI
import SwiftUI
import Testing

@testable import ClipboardFeature

/// Pins what Clipboard offers the app: its icon, its shortcuts and its Settings page.
@MainActor
@Suite(.survivesRunLoopStops) struct ClipboardTests {
    private let defaults = TestDefaults().defaults

    private func tool() -> Clipboard {
        Clipboard(settings: ClipboardSettings(defaults: defaults), readText: { _ in nil })
    }

    @Test func itsSwitchIsSaved() {
        let tool = tool()
        #expect(!tool.isEnabled)
        tool.isEnabled = true
        #expect(self.tool().isEnabled)
    }

    /// Settings records the keys of both. Neither takes them from other apps while it would do nothing: there is
    /// no history to show yet, and the queue is empty.
    @Test(arguments: [false, true])
    func itsShortcutsLeaveTheirKeysToOtherAppsUntilTheyDoSomething(isEnabled: Bool) {
        let tool = tool()
        tool.isEnabled = isEnabled
        #expect(tool.shortcuts.map(\.id) == ["clipboard.show", "clipboard.pasteNext"])
        #expect(tool.shortcuts.map { String(localized: $0.title) } == ["Show History", "Paste Next"])
        #expect(tool.shortcuts.allSatisfy { !$0.isActive() && $0.detail != nil })
    }

    @Test func itsIconIsThereAtFirstAndCanBeHidden() {
        let tool = tool()
        #expect(tool.menuBarID == "tool.clipboard")
        #expect(tool.menuBarSymbolName == "clipboard")
        #expect(String(localized: tool.menuBarTitle) == "Clipboard")
        #expect(tool.isInMenuBar)
        tool.isInMenuBar = false
        #expect(!self.tool().isInMenuBar)
    }

    /// Without a history to show, a click opens the menu, to which the app adds the line that opens Settings.
    @Test func itsIconOffersNothingOfItsOwnYet() {
        let tool = tool()
        tool.isEnabled = true
        #expect(tool.primaryAction == nil)
        #expect(tool.menu.isEmpty)
        #expect(!tool.isMenuBarDimmed)
    }

    @Test func thePageHasOnlyRowsThatDoSomething() async throws {
        let tool = tool()
        tool.isEnabled = true
        #expect(tool.tabs.map(\.id) == ["general"])
        #expect(tool.tabs.map { String(localized: $0.title) } == ["General"])
        let page = HostedView(form: try #require(tool.tabs.first).content)
        let elements = try await page.elements()
        #expect(elements.map(\.spoken).filter { !$0.isEmpty } == ["Show in menu bar", "1"])
        let box = try #require(elements.first { $0.role == NSAccessibility.Role.checkBox.rawValue })
        box.press { !tool.isInMenuBar }
        #expect(!tool.isInMenuBar)
    }
}
