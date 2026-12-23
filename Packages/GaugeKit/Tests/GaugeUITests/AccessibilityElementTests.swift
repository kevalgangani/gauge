import AppKit
import GaugeTestSupport
import SwiftUI
import Testing

/// Pins that the tests' own way to read and use what VoiceOver gets never sends an element something
/// it can't answer: the exception would crash the whole run, somewhere else.
@Suite @MainActor struct AccessibilityElementTests {
    @Test func aLinkInATextCannotBePressedThroughIt() throws {
        let (window, root) = AccessibilityElement.host(LinkHost())
        defer { window.close() }
        let link = try #require(root.first(.link, label: "Options"))
        #expect(!link.canBePressed)
        link.press()
        link.increment()
    }

    @Test func everyElementOfASidebarCanBeRead() {
        let (window, _) = AccessibilityElement.host(EmptyView())
        defer { window.close() }
        window.contentView = NSHostingView(rootView: List { ForEach(0..<3) { Text(verbatim: "Row \($0)") } })
        window.contentView?.layoutSubtreeIfNeeded()
        let all = AccessibilityElement(of: window).all
        #expect(
            all.contains {
                $0.role == NSAccessibility.Role.outline.rawValue || $0.role == NSAccessibility.Role.table.rawValue
            })
        for element in all {
            _ = (element.frame, element.isEnabled, element.isSelected, element.help, element.canBePressed)
        }
    }
}

private struct LinkHost: View {
    var body: some View {
        Text(AttributedString(localized: "Choose cities in [Options](tab:options)."))
    }
}
