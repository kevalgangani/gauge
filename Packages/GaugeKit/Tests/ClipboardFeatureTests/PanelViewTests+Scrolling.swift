import AppKit
import GaugeTestSupport
import SwiftUI
import Testing

@testable import ClipboardFeature

/// Which cards are in sight.
extension PanelViewTests {
    /// A panel with the texts "Number 1" to "Number 50", scrolled to `start`.
    private func scrolled(
        _ harness: PanelHarness, to start: CGFloat = 3_000, _ body: (HostedView, NSScrollView) async throws -> Void
    ) async throws {
        for number in 1...50 { try await harness.store.save("Number \(number)", from: "Notes") }
        await harness.open()
        let hosted = host(harness.model)
        _ = try await hosted.elements()
        try await scroll(to: start, in: hosted)
        try await body(hosted, try #require(hosted.scrollView))
    }

    private func scroll(to start: CGFloat, in hosted: HostedView) async throws {
        // Another opening can have another one.
        let strip = try #require(hosted.scrollView)
        strip.contentView.scroll(to: CGPoint(x: start, y: 0))
        strip.reflectScrolledClipView(strip.contentView)
        _ = try await hosted.elements()
        #expect(strip.contentView.bounds.minX == start)
    }

    /// Where the card of "Number `number`" is, once nothing moves.
    private func place(of number: Int, in hosted: HostedView) async throws -> CGFloat? {
        try await Task.sleep(for: .milliseconds(300))
        return cards(in: try await hosted.elements()).first { $0.label.hasPrefix("Text, Number \(number), ") }?.frame
            .minX
    }

    /// Whether the card of "Number `number`" comes to be the first in sight. The list may still be read.
    private func comesFirst(_ number: Int, in hosted: HostedView) async throws -> Bool {
        let deadline = ContinuousClock.now + .seconds(60)
        while try await place(of: number, in: hosted) != 16 {
            guard ContinuousClock.now < deadline else { return false }
        }
        return true
    }

    private func reopen(_ harness: PanelHarness, _ hosted: HostedView) async throws {
        harness.model.didClose()
        _ = try await hosted.elements()
        await harness.open()
    }

    @Test(arguments: [false, true]) func eachOpeningBeginsAtTheSelectedCard(_ isAtOnce: Bool) async throws {
        try await PanelHarness.run { harness async throws in
            try await scrolled(harness) { hosted, _ in
                // The model closes it itself when it opens again at once.
                if isAtOnce { await harness.open() } else { try await reopen(harness, hosted) }
                #expect(harness.selected == ["Number 50"])
                #expect(try await comesFirst(50, in: hosted))
            }
        }
    }

    @Test func aNewCopyAfterAnotherOpeningDoesntMoveTheCards() async throws {
        try await PanelHarness.run { harness async throws in
            try await scrolled(harness) { hosted, _ in
                try await reopen(harness, hosted)
                #expect(try await comesFirst(50, in: hosted))
                try await scroll(to: 3_000, in: hosted)
                let before = try await place(of: 35, in: hosted)
                try await harness.store.save("New", from: "Notes")
                #expect(await waitUntil { harness.model.clips.count == 51 })
                #expect(try await place(of: 35, in: hosted) == before && before != nil)
            }
        }
    }

    @Test func anotherTypeWithTheSameItemsBeginsAtTheSelectedCard() async throws {
        try await PanelHarness.run { harness async throws in
            try await scrolled(harness) { hosted, _ in
                harness.model.kind = .text
                #expect(try await comesFirst(50, in: hosted))
                // That is over then, and a new copy moves nothing.
                try await scroll(to: 3_000, in: hosted)
                let before = try await place(of: 35, in: hosted)
                try await harness.store.save("New", from: "Notes")
                #expect(await waitUntil { harness.model.clips.count == 51 })
                #expect(try await place(of: 35, in: hosted) == before && before != nil)
            }
        }
    }

    /// Its item goes to the front, and the strip doesn't follow.
    @Test func copyingTheFirstCardInSightAgainMovesNoOther() async throws {
        try await PanelHarness.run { harness async throws in
            try await scrolled(harness) { hosted, strip in
                // Of 238 points each, with 10 before the first: the thirteenth.
                let first = harness.model.clips[Int((3_000 - 10) / 238)].excerpt
                #expect(first == "Number 38")
                let before = try await place(of: 36, in: hosted)
                try await harness.store.save(first, from: "Notes")
                #expect(await waitUntil { harness.texts.first == first })
                #expect(try await place(of: 36, in: hosted) == before && before != nil)
                #expect(harness.selected == ["Number 50"])
                #expect(strip.contentView.bounds.minX == 3_000)
            }
        }
    }
}
