import AppKit
import GaugeTestSupport
import GaugeUI
import SwiftUI
import Testing

@testable import ClipboardFeature

/// Pins what the box says and offers. Set GAUGE_RENDER_DIR to write its pictures there.
@MainActor
@Suite(.survivesRunLoopStops) struct QueueBoxTests {
    typealias Harness = QueueHarness

    private func hosted(_ harness: Harness) -> HostedView {
        HostedView(QueueBox(queue: harness.queue), width: QueuePanel.width)
    }

    @Test func emptyItSaysWhatItIsFor() async throws {
        try await Harness.run { harness async throws in
            let elements = try await hosted(harness).elements()
            #expect(elements.contains { $0.spoken.hasPrefix("Copy items in any app and they line up here.") })
            for name in ["Paste Next", "Paste All", "Clear"] {
                #expect(elements.first { $0.label == name }?.isEnabled == false)
            }
        }
    }

    @Test func itListsWhatIsInLine() async throws {
        try await Harness.run { harness async throws in
            harness.queue.isOpen = true
            try await harness.add(
                Clips.text("\n  Window seat\nsecond line"), Clips.secret("hunter2"), StoreHarness.picture(),
                Clips.text("https://example.com/trips"), Clips.text("#1F9D8A"))
            let elements = try await hosted(harness).elements()
            let rows = elements.filter { $0.actionNames.contains("Move Up") || $0.actionNames.contains("Move Down") }
            #expect(
                rows.map(\.label) == [
                    "1, Window seat", "2, Hidden item", "3, Image", "4, example.com/trips", "5, #1F9D8A",
                ])
            #expect(rows.first?.actionNames == ["Move Down", "Remove from Queue"])
            #expect(rows.last?.actionNames == ["Move Up", "Remove from Queue"])
            #expect(!elements.contains { $0.spoken.contains("hunter2") })
        }
    }

    @Test(arguments: [
        ("text", "  \n \tfirst\nsecond", "first"), ("link", "HTTPS://Example.com/a?b", "Example.com/a?b"),
        ("files", "a.txt\nb.txt", "a.txt, b.txt"), ("text", " \n ", "Text"), ("text", "https://x.y", "https://x.y"),
    ])
    func aRowHasOneLine(kind: String, text: String, title: String) throws {
        #expect(QueueRow.title(of: Self.clip(try #require(ClipKind(rawValue: kind)), text)) == title)
    }

    @Test func aNameIsShownAlsoOfAHiddenItem() {
        var clip = Self.clip(.text, "a")
        clip.name = "Seat"
        #expect(QueueRow.title(of: clip) == "Seat")
        clip.isSecret = true
        #expect(QueueRow.title(of: clip) == "Seat")
        clip.name = nil
        #expect(QueueRow.title(of: clip) == "Hidden item")
    }

    @Test func itsButtonsDoWhatTheySay() async throws {
        try await Harness.run { harness async throws in
            await harness.line(up: "a", "b", "c", "d")
            let view = hosted(harness)
            try #require(try await view.element("Paste Next")).press()
            #expect(await waitUntil { harness.texts == ["b", "c", "d"] && harness.written == ["a"] })
            try #require(try await view.element("Remove from Queue")).press { harness.texts == ["c", "d"] }
            try #require(try await view.element("Paste All")).press()
            #expect(await waitUntil { harness.queue.entries.isEmpty && harness.written.last == "c\nd" })
            await harness.copy("e")
            try #require(try await view.element("Clear")).press { harness.queue.entries.isEmpty }
        }
    }

    @Test func pasteAllIsOffWithTheReason() async throws {
        try await Harness.run { harness async throws in
            harness.queue.isOpen = true
            harness.mac.hasAccessibility = false
            try await harness.add(StoreHarness.picture(), Clips.text("a"))
            let view = hosted(harness)
            #expect(try await view.element("Paste All")?.isEnabled == false)
            #expect(try await view.element("Paste Next")?.isEnabled == true)
            let spoken = try await view.elements().map(\.spoken)
            let list = String(localized: AccessibilityList.name)
            #expect(
                spoken.contains(
                    "Gauge can't paste these together yet. Allow it in System Settings, under \(list)."))
            harness.mac.hasSecureInput = true
            harness.mac.hasAccessibility = true
            harness.mac.fire(2)
            let other = try await hosted(harness).elements().map(\.spoken)
            #expect(other.contains("These can't be pasted together right now. Paste them one at a time."))
        }
    }

    @Test func filesThatAreGoneAreMarked() async throws {
        try await Harness.run { harness async throws in
            harness.queue.isOpen = true
            try await harness.add(
                try await Clips.withFiles(["a.txt"]) { try Clips.files($0) }, Clips.text("b"), Clips.text("c"))
            await harness.queue.pasteNext()
            let elements = try await hosted(harness).elements()
            #expect(elements.contains { $0.label == "1, a.txt, can't be found" })
            #expect(elements.contains { $0.label == "2, c" })
        }
    }

    @Test func filesOnASilentDiskAreMarked() async throws {
        try await Harness.run { harness async throws in
            let hang = Hang()
            harness.queue.isOpen = true
            harness.queue.files.find = { content, _ in await hang.wait(for: content) }
            harness.mac.passesDiskTime = true
            try await harness.add(try await Clips.withFiles(["a.txt"]) { try Clips.files($0) })
            await harness.queue.pasteNext()
            let elements = try await hosted(harness).elements()
            #expect(elements.contains { $0.label == "1, a.txt, its disk doesn't respond" })
            hang.letGo()
        }
    }

    @Test func filesThatAreLookedForAreMarked() async throws {
        try await Harness.run { harness async throws in
            harness.queue.isOpen = true
            try await harness.add(MadeUpDisks.item(1), Clips.text("b"))
            harness.queue.searched = [try harness.entry(0).id]
            let elements = try await hosted(harness).elements()
            #expect(elements.contains { $0.label == "1, a 1.txt, looking for its files" })
            #expect(elements.contains { $0.label == "2, b" })
        }
    }

    static func clip(_ kind: ClipKind, _ text: String) -> Clip {
        Clip(
            id: 1, kind: kind, excerpt: text, source: ClipSource(), date: .now, isPinned: false, isSecret: false,
            hasStyles: false, byteCount: 1, characterCount: text.count)
    }
}
