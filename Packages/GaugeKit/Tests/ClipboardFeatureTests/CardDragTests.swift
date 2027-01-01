import AppKit
import GaugeTestSupport
import Testing

@testable import ClipboardFeature

/// Pins what a card gives to another app when it is dragged there, and that the panel waits for the drop.
@MainActor
@Suite(.serialized, .survivesRunLoopStops) struct CardDragTests {
    typealias Harness = WindowHarness

    private let settings = ClipboardSettings(defaults: TestDefaults().defaults)

    private func types(_ items: [NSPasteboardItem]) -> [Set<String>] { items.map { Set($0.types.map(\.rawValue)) } }

    // MARK: What is offered

    @Test func aDragOffersWhatPastingWould() async throws {
        let link = CardDrag.items(for: [Clips.text("https://a.com/?utm_source=x&b=1")], settings)
        #expect(types(link) == [["public.utf8-plain-text", "public.url"]])
        #expect(link.first?.string(forType: .string) == "https://a.com/?b=1")
        #expect(link.first?.string(forType: .URL) == "https://a.com/?b=1")
        let image = CardDrag.items(for: [StoreHarness.picture()], settings)
        #expect(types(image) == [["public.png"]])
        let styled = StoreHarness.copied("a", styles: #"{\rtf1 a}"#)
        #expect(types(CardDrag.items(for: [styled], settings)) == [["public.utf8-plain-text", "public.rtf"]])
        settings.plainText = true
        #expect(types(CardDrag.items(for: [styled], settings)) == [["public.utf8-plain-text"]])
    }

    /// Other apps that keep what they get are told that it is private.
    @Test func aSecretIsOnlyAText() throws {
        var secret = Clips.secret("sample-Token4f7A91c2")
        secret.forms.append(Clips.form(.html, "<b>sample-Token4f7A91c2</b>"))
        let items = CardDrag.items(for: [secret], settings)
        #expect(types(items) == [["public.utf8-plain-text", IgnoreRules.concealedType]])
    }

    @Test func filesThatAreGoneArentOffered() async throws {
        try await Clips.withFiles(["a.txt", "b.txt", "c.txt"]) { files in
            let clip = try Clips.files(files)
            try FileManager.default.removeItem(at: files[1])
            let items = CardDrag.items(for: [clip], settings)
            #expect(types(items) == [["public.file-url"], ["public.file-url"]])
            #expect(
                items.compactMap { $0.string(forType: .fileURL).flatMap(URL.init)?.lastPathComponent }
                    == ["a.txt", "c.txt"])
            for file in [files[0], files[2]] { try FileManager.default.removeItem(at: file) }
            #expect(CardDrag.items(for: [clip], settings).isEmpty)
        }
    }

    /// Texts become one, as when they are pasted, and all else is an item of its own.
    @Test func severalGoTogether() async throws {
        try await Clips.withFiles(["a.txt"]) { files in
            let clips = [Clips.text("a"), Clips.text("b"), StoreHarness.picture(), try Clips.files(files)]
            let items = CardDrag.items(for: clips, settings)
            #expect(types(items) == [["public.utf8-plain-text"], ["public.png"], ["public.file-url"]])
            #expect(items.first?.string(forType: .string) == "a\nb")
        }
    }

    // MARK: Dragging

    /// Presses on the card of `text` and moves the mouse, until something is dragged or nothing is for a while.
    private func drag(_ text: String, _ harness: Harness) async throws {
        let id = try #require(harness.model.clips.first { $0.excerpt == text }).id
        try await drag(id, harness)
    }

    private func drag(_ id: Int64, _ harness: Harness) async throws {
        let content = try #require(harness.panel.contentView)
        #expect(await waitUntil(each: content.layoutSubtreeIfNeeded) { CardMenuView.find(id, in: content) != nil })
        let card = try #require(CardMenuView.find(id, in: content))
        let start = card.convert(CGPoint(x: 40, y: 40), to: nil)
        try harness.mouse(.leftMouseDown, start)
        try harness.mouse(.leftMouseDragged, CGPoint(x: start.x + 1, y: start.y))
        try await Task.sleep(for: .milliseconds(30))
        // A hand that shakes drags nothing.
        try harness.mouse(.leftMouseDragged, CGPoint(x: start.x + 2, y: start.y))
        #expect(harness.drags.isEmpty)
        for step in 1...40 where harness.drags.isEmpty {
            try harness.mouse(.leftMouseDragged, CGPoint(x: start.x + 5 + CGFloat(step), y: start.y + 9))
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    private func texts(_ items: [NSDraggingItem]?) -> [String] {
        (items ?? []).compactMap { ($0.item as? NSPasteboardItem)?.string(forType: .string) }
    }

    @Test func thePanelStaysOpenUntilTheDrop() async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "a", "b")
            try await drag("a", harness)
            #expect(harness.drags.map { texts($0) } == [["a"]])
            // The user is over another app, and on another Space.
            harness.hasKeys = false
            harness.harness.mac.front = 777
            harness.center.post(name: NSWindow.didResignKeyNotification, object: nil)
            harness.workspace.post(name: NSWorkspace.didActivateApplicationNotification, object: nil)
            harness.workspace.post(name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
            for _ in 0..<50 { await Task.yield() }
            #expect(harness.controller.isOpen)
            harness.controller.cardDrag.ended(.copy)
            #expect(!harness.controller.isOpen)
            // As pasted.
            #expect(await waitUntil { (try? harness.harness.store.database()) != nil })
            try await harness.open()
            #expect(await waitUntil { harness.harness.texts == ["a", "b"] })
        }
    }

    @Test func droppedNowhereItStaysOpen() async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "a", "b")
            try await drag("a", harness)
            harness.controller.cardDrag.ended([])
            for _ in 0..<50 { await Task.yield() }
            #expect(harness.controller.isOpen)
            // And it closes as always again.
            harness.hasKeys = false
            harness.center.post(name: NSWindow.didResignKeyNotification, object: nil)
            #expect(await waitUntil { !harness.controller.isOpen })
        }
    }

    @Test func allThatAreSelectedGoAlong() async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "a", "b", "c")
            try harness.harness.select("c", "a")
            try await drag("a", harness)
            #expect(harness.drags.map { texts($0) } == [["c\na"]])
            harness.controller.cardDrag.ended([])
            try await harness.open()
        }
    }

    @Test func aCardThatIsntSelectedGoesAlone() async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "a", "b", "c")
            try harness.harness.select("c", "a")
            try await drag("b", harness)
            #expect(harness.drags.map { texts($0) } == [["b"]])
        }
    }

    @Test func nothingHiddenIsDraggedOut() async throws {
        try await Harness.run { harness async throws in
            let secret = "sample-Token4f7A91c2"
            try await harness.harness.store.save(secret, isSecret: true)
            try await harness.open(with: "a")
            let id = try #require(harness.model.clips.last).id
            try await drag(id, harness)
            #expect(harness.drags.isEmpty && harness.harness.requests.notices == [.hidden])
            try harness.mouse(.leftMouseUp, .zero)
            // Nor along with others.
            harness.model.selectAll()
            try await drag("a", harness)
            #expect(harness.drags.map { texts($0) } == [["a"]])
            harness.controller.cardDrag.ended([])
            try await harness.model.reveal(id)
            harness.model.selectAll()
            #expect(await harness.model.draggedItems([id]).compactMap { $0.string(forType: .string) } == [secret])
        }
    }

    /// A file that was moved instead would be gone from where it was.
    @Test func itOnlyCopies() {
        #expect(CardDrag.operations(for: .outsideApplication) == .copy)
        #expect(CardDrag.operations(for: .withinApplication) == [])
    }
}
