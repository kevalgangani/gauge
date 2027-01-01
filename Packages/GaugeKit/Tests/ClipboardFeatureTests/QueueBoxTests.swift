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
            #expect(rows.first?.actionNames == ["Move Down", "Remove from queue"])
            #expect(rows.last?.actionNames == ["Move Up", "Remove from queue"])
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
            try #require(try await view.element("Remove from queue")).press { harness.texts == ["c", "d"] }
            try #require(try await view.element("Paste All")).press()
            #expect(await waitUntil { harness.queue.entries.isEmpty && harness.written.last == "c\nd" })
            await harness.copy("e")
            try #require(try await view.element("Clear")).press { harness.queue.entries.isEmpty }
            try #require(try await view.element("Close queue")).press { !harness.queue.isOpen }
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

    // MARK: Pictures

    @Test(.enabled(if: ViewRenderer.writes)) func pictures() async throws {
        let several: [Copied] = [
            Clips.text("Window seat, and the quiet car if there is one left"),
            Clips.text("https://example.com/destinations/spring"), Self.drawing(), Clips.text("#1F9D8A"),
            Clips.secret("made-up"),
        ]
        try await draw("empty", [])
        try await draw("several", several)
        try await draw("long", several + (1...9).map { Clips.text("Stop \($0) of the walk") })
        try await draw("no-accessibility", several, hasAccessibility: false)
        let gone = try await Clips.withFiles(["Packing list.pdf"]) { try Clips.files($0) }
        // Pasting the one below it finds that out.
        try await draw("missing", [gone, Clips.text("Ferry times")] + several, pasting: 1)
        let share = try await Clips.withFiles(["Tickets.pdf"]) { try Clips.files($0) }
        try await draw("silent-disk", [share] + several, pasting: 1, isSilent: true)
        try await draw("looking-for-files", [share] + several, isSearched: true)
    }

    private func draw(
        _ name: String, _ items: [Copied], hasAccessibility: Bool = true, pasting count: Int = 0,
        isSilent: Bool = false,
        isSearched: Bool = false
    ) async throws {
        try await Harness.run { harness async throws in
            harness.mac.hasAccessibility = hasAccessibility
            harness.queue.isOpen = true
            for item in items { try await harness.add(item) }
            let hang = Hang()
            if isSilent {
                harness.mac.passesDiskTime = true
                harness.queue.files.find = { content, _ in await hang.wait(for: content) }
            }
            defer { hang.letGo() }
            for _ in 0..<count { await harness.queue.pasteNext() }
            if isSearched { harness.queue.searched = [try harness.entry(0).id] }
            #expect(await waitUntil { harness.tool.queueBox?.panel?.contentView != nil })
            try await Task.sleep(for: .milliseconds(100))
            let panel = try #require(harness.tool.queueBox?.panel)
            // Its own setting would leave it out of the picture.
            harness.panel.settings.hidesFromCapture = false
            #expect(await waitUntil { panel.sharingType == .readOnly })
            for isDark in [false, true] {
                try await WindowRenderer.write(panel, named: "queue-\(name)", isDark: isDark)
            }
            panel.orderOut(nil)
        }
    }

    /// A made-up picture: hills before an evening sky.
    private static func drawing() -> Copied {
        let image = NSImage(size: NSSize(width: 300, height: 200), flipped: false) { rect in
            NSGradient(starting: .systemOrange, ending: .systemIndigo)?.draw(in: rect, angle: 90)
            NSColor.systemGreen.setFill()
            NSBezierPath(ovalIn: NSRect(x: -60, y: -110, width: 420, height: 200)).fill()
            return true
        }
        let data = image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:))?
            .representation(using: .png, properties: [:])
        let form = ClipForm(type: NSPasteboard.PasteboardType.png.rawValue, data: data ?? Data())
        return Copied(kind: .image, text: "", forms: [form], source: ClipSource())
    }
}
