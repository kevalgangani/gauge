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

    /// Nothing opens the picture for that: under the pointer is the tile that every picture has.
    @Test func aPictureGoesAsItWasCopied() async throws {
        try await PictureHelperTests.inFolder("cat > /dev/null; cat answer") { folder in
            try folder.save(PictureHelperTests.picture(40, 40), "answer")
            let (webP, png) = (PictureHelperTests.webP, try PictureHelperTests.picture(50, 50))
            try await Harness.run(helper: PictureHelper(program: folder.program)) { harness async throws in
                for (type, data) in [("org.webmproject.webp", webP), ("public.png", png)] {
                    harness.harness.store.wait(1)
                    let form = ClipForm(type: type, data: data)
                    _ = try await harness.harness.store.store.save(
                        Copied(kind: .image, text: "", forms: [form], source: ClipSource()))
                }
                try await harness.open()
                // The card's own.
                #expect(await waitUntil { folder.starts == 1 })
                try await drag(try #require(harness.model.clips.last).id, harness)
                let dragged = try #require(harness.drags.first?.first)
                let item = try #require(dragged.item as? NSPasteboardItem)
                #expect(item.types.map(\.rawValue) == ["org.webmproject.webp"])
                #expect(item.data(forType: .init("org.webmproject.webp")) == webP)
                let tile = try #require(dragged.imageComponents?.first?.contents as? NSImage)
                harness.controller.cardDrag.ended([])
                harness.forgetDrags()
                try await drag(try #require(harness.model.clips.first).id, harness)
                let other = try #require(harness.drags.first?.first?.imageComponents?.first?.contents as? NSImage)
                #expect(tile.tiffRepresentation != nil && tile.tiffRepresentation == other.tiffRepresentation)
                #expect(folder.starts == 1)
                harness.controller.cardDrag.ended([])
            }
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

    /// The drop can come to nothing after the user went away. Nobody is at the panel then.
    @Test(arguments: [false, true]) func droppedNowhereElsewhereItCloses(_ isApp: Bool) async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "a", "b")
            try await drag("a", harness)
            if isApp {
                harness.harness.mac.front = 777
                harness.workspace.post(name: NSWorkspace.didActivateApplicationNotification, object: nil)
            } else {
                harness.workspace.post(name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
            }
            #expect(harness.controller.isOpen)
            // It still has the keyboard, so only where the user went closes it.
            harness.controller.cardDrag.ended([])
            for _ in 0..<50 { await Task.yield() }
            #expect(!harness.controller.isOpen)
        }
    }

    /// Nobody can drop it then. macOS may never say that the drag ended, as its view is gone with the panel.
    @Test(arguments: [
        NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification,
        NSWorkspace.sessionDidResignActiveNotification, nil,
    ]) func itClosesWhenNobodyIsThere(_ name: Notification.Name?) async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "a", "b")
            try await drag("a", harness)
            // Otherwise the Mac is locked.
            if let name {
                harness.workspace.post(name: name, object: nil)
            } else {
                harness.locks.post(name: PanelDesktop.locked, object: nil)
            }
            #expect(!harness.controller.isOpen)
            try await harness.open()
            #expect(!harness.controller.cardDrag.isDragging)
            harness.workspace.post(name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
            #expect(!harness.controller.isOpen)
        }
    }

    /// The button can't go down while something is dragged with it.
    @Test func aPressEndsADragThatNobodyEnded() async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "a", "b")
            try await drag("a", harness)
            harness.workspace.post(name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
            #expect(harness.controller.isOpen)
            try harness.mouse(.leftMouseDown, .zero)
            try harness.mouse(.leftMouseUp, .zero)
            #expect(!harness.controller.cardDrag.isDragging && !harness.controller.wentElsewhere)
            harness.workspace.post(name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
            #expect(!harness.controller.isOpen)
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
