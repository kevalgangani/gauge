import AppKit
import GaugeTestSupport
import GaugeUI
import HotkeyKit
import Testing

@testable import Gauge

/// Pins the menu bar icon of a tool: when it is there, and what its menu has.
@MainActor
@Suite(.showsNothing, .serialized)
struct ToolStatusItemTests {
    private let tool = PlainTool()

    @Test func theMenuIsMadeAnewEachTimeItOpens() throws {
        var log: [String] = []
        let hotkey = Hotkey(carbonKeyCode: 8, carbonModifiers: 4096 + 512)
        let item = ToolStatusItem(
            tool: tool, hotkey: { $0 == "copy" ? hotkey : nil }, openSettings: { log.append("settings") })
        defer { item.remove() }
        let menu = NSMenu()
        item.menuNeedsUpdate(menu)
        #expect(menu.items.map(\.title) == ["Gauge Settings"])

        tool.menu = [
            .action(title: "Copy", shortcutID: "copy") { log.append("copy") }, .separator, .header("Recent"),
            .action(title: "Other") {},
        ]
        item.menuNeedsUpdate(menu)
        #expect(menu.items.map(\.title) == ["Copy", "", "Recent", "Other", "", "Gauge Settings"])
        #expect(menu.items[0].keyEquivalent == "c")
        #expect(menu.items[0].keyEquivalentModifierMask == [.control, .shift])
        #expect(menu.items[2].isSectionHeader)
        #expect(menu.items[3].keyEquivalent.isEmpty)
        for title in ["Copy", "Gauge Settings"] {
            try #require(menu.items.first { $0.title == title } as? ActionMenuItem).run()
        }
        #expect(log == ["copy", "settings"])
    }

    @Test func theIconHasItsNameForVoiceOver() {
        let item = ToolStatusItem(tool: tool, hotkey: { _ in nil }, openSettings: {})
        defer { item.remove() }
        #expect(item.statusItem.button?.accessibilityLabel() == "Copy Text")
        #expect(item.statusItem.button?.image != nil)
    }
}
