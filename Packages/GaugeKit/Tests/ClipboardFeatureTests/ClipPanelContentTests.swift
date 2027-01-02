import AppKit
import Carbon.HIToolbox
import GaugeTestSupport
import SwiftUI
import Testing

@testable import ClipboardFeature

/// Pins what the window shows, and when. It never shows on the screen.
@MainActor
@Suite(.showsNothing, .serialized, .survivesRunLoopStops) struct ClipPanelContentTests {
    typealias Harness = WindowHarness

    /// What VoiceOver finds in the window once `condition` holds, or after ten seconds.
    private func elements(
        _ harness: Harness, until condition: ([AccessibilityElement]) -> Bool
    ) async throws -> [AccessibilityElement] {
        let content = try #require(harness.panel.contentView)
        return try await HostedView.elements(in: content, until: condition)
    }

    private func isField(_ element: AccessibilityElement) -> Bool { element.label == "Search copied items" }

    // MARK: The first moment

    /// Before the list is there, and in the same turn: what is typed then is for the search.
    @Test func whatIsTypedAtOnceIsSearchedFor() async throws {
        try await Harness.run { harness async throws in
            for text in ["hill", "sea"] { try await harness.harness.store.save(text) }
            for _ in 0..<2 {
                harness.controller.open()
                #expect(!harness.model.hasLoaded)
                #expect(try (harness.panel.firstResponder as? NSText)?.delegate is NSSearchField)
                try harness.press("h", kVK_ANSI_H, at: harness.uptime)
                try harness.press("i", kVK_ANSI_I, at: harness.uptime)
                #expect(await waitUntil { harness.model.search == "hi" && harness.harness.texts == ["hill"] })
                harness.controller.close()
            }
        }
    }

    @Test func itShowsTheCards() async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "hill")
            let found = try await elements(harness) { $0.contains { $0.label.hasPrefix("Text, hill") } }
            #expect(found.contains { $0.label.hasPrefix("Text, hill") && $0.isSelected })
        }
    }

    /// A panel whose list isn't there yet. `body` gets what it shows, and how often it began to show something.
    private func whileLoading(
        patience: Duration, _ body: @MainActor (PanelHarness, HostedView, () -> Int) async throws -> Void
    ) async throws {
        try await PanelHarness.run { harness async throws in
            let busy = await harness.keepStoreBusy()
            harness.model.begin(from: PanelHarness.app)
            var shows = 0
            let view = PanelView(model: harness.model, onShow: { shows += 1 }, patience: patience)
            let hosted = HostedView(view.frame(height: 338), width: 1_412)
            try await body(harness, hosted) { shows }
            harness.store.letGo()
            try await busy.value
            let found = try await hosted.elements { $0.contains { $0.label.hasPrefix("Text, busy") } }
            #expect(found.contains { $0.label.hasPrefix("Text, busy") } && found.contains(where: isField))
            // It is told a moment after.
            #expect(await waitUntil { shows > 0 } && shows == 1)
        }
    }

    @Test func nothingIsDrawnBeforeTheListIsThere() async throws {
        try await whileLoading(patience: .seconds(600)) { harness, hosted, shows in
            try await Task.sleep(for: .milliseconds(300))
            let found = try await hosted.elements { _ in true }
            #expect(!harness.model.hasLoaded && shows() == 0)
            #expect(!found.contains { $0.isButton } && !found.contains { $0.spoken.contains("0 items") })
        }
    }

    @Test func aSlowListShowsTheFrameWithoutCards() async throws {
        try await whileLoading(patience: .milliseconds(20)) { harness, hosted, shows in
            let found = try await hosted.elements { $0.contains(where: isField) && shows() > 0 }
            #expect(!harness.model.hasLoaded && shows() == 1)
            #expect(found.contains(where: isField) && found.contains { $0.label == "Pinned" })
            try await Task.sleep(for: .milliseconds(100))
            // Nobody knows yet whether there is nothing.
            for element in try await hosted.elements() {
                #expect(!element.spoken.contains("Nothing copied yet") && !element.spoken.contains("0 items"))
            }
        }
    }

    // MARK: The menu and Settings

    @Test func commandKOpensTheMenuAtTheFocusedCard() async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "a", "b", "c")
            harness.model.move(1)
            let found = try await elements(harness) { $0.contains { $0.label.hasPrefix("Text, b") && $0.isSelected } }
            let card = try #require(found.first { $0.label.hasPrefix("Text, b") })
            #expect(try harness.press("k", kVK_ANSI_K, .command))
            #expect(await waitUntil { harness.menus.count == 1 })
            let (menu, place) = try #require(harness.menus.first)
            #expect(menu.items.first?.title == "Paste" && menu.items.contains { $0.title == "Delete" })
            #expect(try card.frame.contains(harness.panel.convertPoint(toScreen: place)))
        }
    }

    @Test func settingsOpenOnceItIsClosed() async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "a")
            let found = try await elements(harness) { $0.contains { $0.label == "Clipboard Settings" } }
            try #require(found.first { $0.label == "Clipboard Settings" }).press()
            #expect(harness.settingsAsked == [false] && !harness.controller.isOpen)
        }
    }
}
