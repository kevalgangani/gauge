import AppKit
import Carbon.HIToolbox
import GaugeTestSupport
import Testing

@testable import ClipboardFeature

/// Pins that whatever opens in the panel, and a card that is dragged out, ends a wait for files: the paste would close
/// the panel under it. And what becomes of files on a slow disk that are dragged or looked at.
@MainActor
@Suite(.showsNothing, .serialized, .survivesRunLoopStops) struct PanelInterruptionTests {
    typealias Harness = WindowHarness

    enum Way: CaseIterable {
        case editKey, deleteKey, menu, actionsList, voiceOver, plusButton, lookKey, lookInMenu, look, drag

        var opensDialog: Bool { ![.lookKey, .lookInMenu, .look, .drag].contains(self) }
    }

    /// With the panel open, and the files of the first item on a made-up disk.
    private func withDisks(
        _ item: Copied, _ body: @MainActor (Harness, MadeUpDisks, _ id: Int64) async throws -> Void
    ) async throws {
        try await Harness.run { harness async throws in
            let disks = MadeUpDisks()
            defer { disks.letGo() }
            try await harness.harness.store.save("a")
            harness.harness.store.wait(1)
            try await harness.harness.store.save("b")
            harness.harness.store.wait(1)
            let id = try await harness.harness.store.store.save(item).id
            // The list looks for them too, and isn't to ask the disk here.
            harness.model.files.find = { content, _ in content.forms.map { _ in URL(filePath: "/made-up") } }
            try await harness.open()
            #expect(await waitUntil { harness.model.beingLookedFor.isEmpty && !harness.model.lookedFor.isEmpty })
            harness.model.files.find = disks.find
            try await body(harness, disks, id)
        }
    }

    private func go(_ way: Way, _ harness: Harness) async throws {
        let (model, text) = (harness.model, try harness.harness.id("b"))
        switch way {
        case .editKey, .deleteKey, .lookKey: try pressKeys(of: way, harness)
        case .menu, .lookInMenu:
            let title = way == .menu ? "Rename…" : "Quick Look"
            ClipMenu(model: model, ids: [text]).menu().items.first { $0.title == title }.map(choose)
        case .actionsList:
            try harness.harness.select("b")
            try harness.press("k", kVK_ANSI_K, .command)
            #expect(await waitUntil { !harness.menus.isEmpty })
            harness.menus.last?.menu.items.first { $0.title == "New Collection…" }.map(choose)
        case .voiceOver: ClipMenu(model: model, ids: [text]).run(.edit)
        case .plusButton:
            let content = try #require(harness.panel.contentView)
            let found = try await HostedView.elements(in: content) { $0.contains { $0.label == "New Collection" } }
            try #require(found.first { $0.label == "New Collection" }).press { model.dialog != nil }
        case .look: harness.controller.quickLook.show(try #require(model.clips.first { $0.id == text }))
        case .drag: try await drag(text, harness)
        }
        #expect(await waitUntil { self.isDone(way, harness) })
    }

    private func isDone(_ way: Way, _ harness: Harness) -> Bool {
        if way.opensDialog { return harness.model.dialog != nil }
        return way == .drag ? harness.drags.count == 1 : harness.controller.quickLook.isOpen
    }

    private func pressKeys(of way: Way, _ harness: Harness) throws {
        try harness.harness.select("b")
        switch way {
        case .editKey: try harness.press("e", kVK_ANSI_E, .command)
        case .deleteKey:
            // Several are deleted after a question only.
            harness.model.select(try harness.harness.id("a"), extending: true, range: false)
            try harness.press("\u{8}", kVK_Delete, .command)
        default: try harness.press(" ", kVK_Space)
        }
    }

    private func choose(_ item: NSMenuItem) { _ = item.target?.perform(item.action) }

    private func drag(_ id: Int64, _ harness: Harness) async throws {
        let place = try await press(id, harness)
        _ = await waitUntil {
            try? harness.mouse(.leftMouseDragged, CGPoint(x: place.x + 30, y: place.y))
            return !harness.drags.isEmpty
        }
    }

    /// Presses the mouse button on the card of `id`.
    private func press(_ id: Int64, _ harness: Harness) async throws -> CGPoint {
        let content = try #require(harness.panel.contentView)
        #expect(await waitUntil(each: content.layoutSubtreeIfNeeded) { CardMenuView.find(id, in: content) != nil })
        let card = try #require(CardMenuView.find(id, in: content))
        let place = card.convert(CGPoint(x: 40, y: 40), to: nil)
        try harness.mouse(.leftMouseDown, place)
        return place
    }

    @Test(arguments: Way.allCases) func whateverOpensEndsTheWait(by way: Way) async throws {
        try await withDisks(MadeUpDisks.item(150)) { harness, disks, id in
            let mac = harness.harness.mac
            var (steps, isOver) = (0, false)
            var failure: (any Error)?
            mac.answer(Array(repeating: 12, count: 12) + [6], on: disks) { step in
                steps = step
                guard step == 5 else { return }
                do { try await self.go(way, harness) } catch { failure = error }
                isOver = true
            }
            await harness.model.perform(.paste, on: [id])
            // The paste ends with the first move of a drag, before that has begun.
            #expect(await waitUntil(timeout: .seconds(20)) { isOver })
            if let failure { throw failure }
            #expect(steps <= 6 && mac.log.isEmpty && harness.controller.isOpen)
            #expect(harness.harness.requests.notices == [.notPasted])
            #expect((harness.model.dialog != nil) == way.opensDialog)
            harness.controller.cardDrag.ended([])
        }
    }

    // MARK: Files that are dragged

    /// How many files `disks` were asked for by the searches that are over. Its disk does one thing after the other, so
    /// a search that went on would come first.
    private func filesAsked(after disks: MadeUpDisks) async -> Int {
        disks.letGo()
        _ = await disks.find(MadeUpDisks.item(1, "last"), FileWatch())
        return disks.asked.firstIndex { $0.hasSuffix("last 1.txt") } ?? .max
    }

    /// Nobody waits for them then, so the disk isn't asked any more.
    @Test func lettingGoEndsTheSearch() async throws {
        try await withDisks(MadeUpDisks.item(150)) { harness, disks, id in
            let place = try await press(id, harness)
            try harness.mouse(.leftMouseDragged, CGPoint(x: place.x + 30, y: place.y))
            #expect(await waitUntil { disks.asked.count == 1 })
            try harness.mouse(.leftMouseUp, place)
            #expect(await waitUntil { harness.model.files.isIdle })
            #expect(
                await filesAsked(after: disks) == 1 && harness.drags.isEmpty && harness.harness.requests.notices.isEmpty
            )
        }
    }

    @Test func aSlowDiskIsWaitedForWhileTheButtonIsDown() async throws {
        try await withDisks(MadeUpDisks.item(150)) { harness, disks, id in
            let requests = harness.harness.requests
            harness.harness.mac.answer(Array(repeating: 12, count: 12) + [6], on: disks) { step in
                if step < 13 { #expect(harness.drags.isEmpty && requests.saysItLooks == (step > 2)) }
            }
            try await drag(id, harness)
            #expect(harness.drags.map(\.count) == [150] && requests.notices.isEmpty && !requests.saysItLooks)
            harness.controller.cardDrag.ended([])
        }
    }

    @Test func aSilentDiskIsSaid() async throws {
        try await withDisks(MadeUpDisks.item(1)) { harness, disks, id in
            harness.harness.mac.answer([], on: disks)
            let place = try await press(id, harness)
            try harness.mouse(.leftMouseDragged, CGPoint(x: place.x + 30, y: place.y))
            #expect(await waitUntil { harness.harness.requests.notices == [.diskIsSilent] })
            #expect(harness.drags.isEmpty)
        }
    }

    // MARK: Files in Quick Look

    /// It doesn't jump to another size and back when the queue opens while files are looked for.
    @Test func quickLookKeepsItsSizeWhileFilesAreLookedFor() async throws {
        try await withDisks(MadeUpDisks.item(1)) { harness, disks, id in
            let (look, window) = (harness.controller.quickLook, harness.controller.quickLookWindow)
            look.show(try #require(harness.model.clips.first { $0.excerpt == "b" }))
            #expect(await waitUntil { window.panel.frame.height == 240 })
            let size = window.panel.frame.size
            var sizes: [CGSize] = []
            harness.harness.mac.answer([], on: disks) { _ in
                guard look.content == .searching else { return }
                window.placeAnew()
                sizes.append(window.panel.frame.size)
            }
            harness.model.select(id, extending: false, range: false)
            #expect(await waitUntil { look.content == .silent })
            #expect(!sizes.isEmpty && sizes.allSatisfy { $0 == size })
        }
    }

    @Test func quickLookSaysThatItLooksAndThatTheDiskIsSilent() async throws {
        try await withDisks(MadeUpDisks.item(1)) { harness, disks, _ in
            let look = harness.controller.quickLook
            var seen: [QuickLook.Content] = []
            harness.harness.mac.answer([], on: disks) { _ in if seen.last != look.content { seen.append(look.content) }
            }
            try harness.press(" ", kVK_Space)
            #expect(await waitUntil { look.content == .silent })
            #expect(seen == [.loading, .searching] && harness.harness.requests.notices.isEmpty)
            look.close()
            // It is looked for anew the next time.
            disks.letGo()
            try harness.press(" ", kVK_Space)
            #expect(await waitUntil { if case .files(let files) = look.content { files.count == 1 } else { false } })
        }
    }

    @Test func movingOnInQuickLookEndsTheSearch() async throws {
        try await withDisks(MadeUpDisks.item(150)) { harness, disks, _ in
            try harness.press(" ", kVK_Space)
            #expect(await waitUntil { disks.asked.count == 1 })
            harness.model.move(1)
            #expect(await waitUntil { harness.controller.quickLook.content == .text("b", isWhole: true) })
            #expect(await waitUntil { harness.model.files.isIdle })
            #expect(await filesAsked(after: disks) == 1)
        }
    }
}
