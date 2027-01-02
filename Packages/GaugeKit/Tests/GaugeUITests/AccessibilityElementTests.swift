import AppKit
import GaugeTestSupport
import SwiftUI
import Testing

/// Pins that the tests' own way to read and use what VoiceOver gets never sends an element something
/// it can't answer: the exception would crash the whole run, somewhere else.
@Suite(.showsNothing) @MainActor struct AccessibilityElementTests {
    @Test func aLinkInATextCannotBePressedThroughIt() throws {
        let (window, root) = AccessibilityElement.host(LinkHost())
        defer { window.close() }
        let link = try #require(root.first(.link, label: "Options"))
        #expect(!link.canBePressed)
        link.press()
        link.increment()
    }

    /// Its value is an object, the chosen segment, and a new one at each look.
    @Test func aSegmentedControlSaysItsChosenSegment() throws {
        let (window, root) = AccessibilityElement.host(SegmentsHost())
        defer { window.close() }
        for _ in 1...2 { #expect(try #require(root.first(.radioGroup)).text == "Slow") }
    }

    /// Reading a page is over once two looks find the same.
    @Test func aPageWithASegmentedControlSettles() async throws {
        let page = HostedView(form: SegmentsHost())
        var looks: [[String]] = []
        for _ in 1...2 { looks.append(try await page.elements { _ in true }.map(\.spoken)) }
        #expect(!looks[0].isEmpty)
        #expect(looks[0] == looks[1])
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

private struct SegmentsHost: View {
    var body: some View {
        Picker(selection: .constant(1)) {
            Text(verbatim: "Slow").tag(1)
            Text(verbatim: "Fast").tag(2)
        } label: {
            Text(verbatim: "Speed")
        }
        .pickerStyle(.segmented)
    }
}
