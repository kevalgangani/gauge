import AppKit
import GaugeTestSupport
import SwiftUI
import Testing

@testable import ClipboardFeature

/// Pins the Links page: that nothing is opened before the user agreed to it, and what they are told first.
@MainActor
@Suite(.showsNothing, .survivesRunLoopStops, .serialized, .timeLimit(.minutes(2))) struct LinksTabTests {
    private let settings = ClipboardSettings(defaults: TestDefaults().defaults)

    /// The page as Settings has it, in a window that nobody sees.
    private func page() throws -> HostedView {
        settings.isEnabled = true
        let tool = Clipboard(settings: settings, readText: { _ in nil })
        let page = HostedView(form: try #require(tool.tabs.first { $0.id == "links" }).content)
        page.window.setFrameOrigin(CGPoint(x: -6_000, y: 200))
        ActiveApp.show(page.window)
        return page
    }

    /// The switches from the top: previews, and removing what tracks.
    private func switches(_ page: HostedView) async throws -> [AccessibilityElement] {
        try await page.elements().filter { $0.role == NSAccessibility.Role.checkBox.rawValue }
    }

    private func previews(_ page: HostedView) async throws -> AccessibilityElement {
        try #require(try await switches(page).first)
    }

    /// Turns previews on, and gives what is asked then.
    private func ask(_ page: HostedView) async throws -> NSWindow {
        try page.window.hiddenSheet(openedBy: try await previews(page))
    }

    private func answer(_ question: NSWindow, _ button: String, on page: HostedView) throws {
        let button = try #require(AccessibilityElement(of: question).first(.button, label: button))
        button.press { page.window.attachedSheet == nil }
        #expect(page.window.attachedSheet == nil)
    }

    @Test func itAsksWithTheseWords() async throws {
        let page = try page()
        defer { page.window.close() }
        let question = try await ask(page)
        let texts = AccessibilityElement(of: question).all.map(\.text)
        #expect(texts.contains("Show previews of links?"))
        let detail = """
            Gauge will open each link you copy to get its title and image. Each site sees your IP address, as when \
            you visit it.

            Gauge skips links that look like sign-in, password reset or local network links.
            """
        #expect(texts.contains(detail), "\(texts)")
        let buttons = AccessibilityElement(of: question).all.filter(\.isButton).map(\.label)
        #expect(Set(buttons) == ["Show Previews", "Cancel"])
        try answer(question, "Cancel", on: page)
    }

    /// While it asks, the switch shows what is true.
    @Test func declinedItStaysOff() async throws {
        let page = try page()
        defer { page.window.close() }
        for _ in 0..<2 {
            let question = try await ask(page)
            #expect(!settings.linkPreviews)
            #expect(try await previews(page).text == "0")
            try answer(question, "Cancel", on: page)
            #expect(!settings.linkPreviews)
            #expect(try await previews(page).text == "0")
        }
    }

    @Test func agreedToItGoesOnAndOffWithoutAQuestion() async throws {
        let page = try page()
        defer { page.window.close() }
        let question = try await ask(page)
        try answer(question, "Show Previews", on: page)
        #expect(await waitUntil { settings.linkPreviews })
        #expect(try await previews(page).text == "1")
        try await previews(page).press { !settings.linkPreviews }
        #expect(!settings.linkPreviews && page.window.attachedSheet == nil)
        #expect(try await previews(page).text == "0")
        // Each time anew.
        try answer(try await ask(page), "Cancel", on: page)
        #expect(!settings.linkPreviews)
    }

    @Test func trackingIsRemovedWithoutAQuestion() async throws {
        let page = try page()
        defer { page.window.close() }
        let tracking = try #require(try await switches(page).last)
        #expect(tracking.text == "1")
        tracking.press { !settings.removesTracking }
        #expect(!settings.removesTracking && page.window.attachedSheet == nil)
    }

    @Test func offItCannotBeChanged() async throws {
        let page = try page()
        defer { page.window.close() }
        #expect(try await previews(page).isEnabled)
        settings.isEnabled = false
        let after = try await page.elements { found in
            found.filter { $0.role == NSAccessibility.Role.checkBox.rawValue }.allSatisfy { !$0.isEnabled }
        }
        let boxes = after.filter { $0.role == NSAccessibility.Role.checkBox.rawValue }
        #expect(boxes.count == 2 && boxes.allSatisfy { !$0.isEnabled })
    }

    /// The list can't catch every link that works only once.
    @Test func itPromisesNothing() async throws {
        let page = try page()
        defer { page.window.close() }
        let texts = try await page.elements().map(\.spoken).joined(separator: " ")
        #expect(texts.contains("Gauge skips links that look like"))
        #expect(!texts.localizedCaseInsensitiveContains("never"))
    }
}
