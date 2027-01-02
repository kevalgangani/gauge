import Foundation
import GaugeTestSupport
import Testing

@testable import ClipboardFeature

/// Pins what can be done with which items, and what it does.
@MainActor
@Suite(.showsNothing) struct PanelActionTests {
    typealias Harness = PanelHarness

    // MARK: Pasting

    @Test func pastingMovesItToTheFront() async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "a", "b", "c")
            try harness.select("a")
            await harness.model.perform(.paste)
            // The panel is closed before the key is pressed, which would go there otherwise.
            #expect(harness.mac.log == ["close", "released", "write", "press"])
            #expect(harness.written == ["a"])
            #expect(try await harness.store.list() == ["a", "c", "b"])
            await harness.open()
            #expect(harness.selected == ["a"])
        }
    }

    @Test func severalArePastedAsTheyAreShown() async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "a", "b", "c", "d")
            try harness.select("a", "c", "b")
            await harness.model.perform(.paste)
            #expect(harness.written == ["c\nb\na"])
            #expect(try await harness.store.list() == ["c", "b", "a", "d"])
        }
    }

    @Test func itPastesPlainText() async throws {
        try await Harness.run { harness async throws in
            _ = try await harness.store.store.save(StoreHarness.copied("a", styles: "{\\rtf1 a}"))
            await harness.open()
            await harness.model.perform(.pastePlain)
            #expect(harness.mac.written.first?.forms.contains { $0.type == "public.rtf" } == false)
            await harness.open()
            await harness.model.perform(.paste)
            #expect(harness.mac.written.last?.forms.contains { $0.type == "public.rtf" } == true)
        }
    }

    @Test func aNumberPastesThatCard() async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "a", "b", "c")
            await harness.model.quickPaste(4)
            #expect(harness.mac.log.isEmpty && harness.model.isOpen)
            await harness.model.quickPaste(2)
            #expect(harness.written == ["b"])
        }
    }

    @Test func aStoppedPasteKeepsTheRestSelected() async throws {
        try await Harness.run { harness async throws in
            let model = harness.model
            try await harness.store.save("a")
            _ = try await harness.store.store.save(StoreHarness.picture())
            for number in 1...120 { try await harness.store.save("n\(number)") }
            await harness.open()
            await model.loadMore()
            try harness.select("a", "n1", "n120")
            let picture = try #require(model.clips.first { $0.kind == .image })
            model.select(picture.id, extending: true, range: false)
            // It stops before the picture, as another app is in front.
            harness.mac.whileWaiting = { if $0 == .milliseconds(300) { harness.mac.front = 7 } }
            await model.perform(.paste)
            #expect(harness.written == ["n120\nn1"])
            let rest = [picture.id, try harness.id("a")]
            #expect(model.selection == rest)
            await harness.open()
            // Although they are far down.
            #expect(model.selection == rest && model.clips.count == 122)
            #expect(Array(harness.texts.prefix(3)) == ["n120", "n1", "n119"])
            model.didClose()
            await harness.open()
            #expect(harness.selected == ["n120"])
        }
    }

    /// Opening the panel while a mix is pasted is what stops it.
    @Test func openingItWhilePastingSelectsTheRest() async throws {
        try await Harness.run { harness async throws in
            _ = try await harness.store.store.save(StoreHarness.picture())
            try await harness.open(with: "a", "b")
            harness.model.selectAll()
            harness.mac.whileWaiting = { if $0 == .milliseconds(300) { await harness.open() } }
            await harness.model.perform(.paste)
            #expect(harness.written == ["b\na"] && harness.model.isOpen)
            #expect(harness.model.selection == harness.model.clips.filter { $0.kind == .image }.map(\.id))
        }
    }

    @Test func aMixThatCannotBePastedStaysSelectedInTheOpenPanel() async throws {
        try await Harness.run { harness async throws in
            _ = try await harness.store.store.save(StoreHarness.picture())
            try await harness.open(with: "a")
            harness.mac.hasAccessibility = false
            harness.model.selectAll()
            await harness.model.perform(.paste)
            #expect(harness.requests.notices == [.needsAccessibility])
            #expect(harness.mac.log.isEmpty && harness.model.isOpen && harness.model.selection.count == 2)
        }
    }

    @Test func closingItBeforeTheContentIsReadPastesNothing() async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "a")
            let busy = await harness.keepStoreBusy()
            let pasting = Task { await harness.model.perform(.paste) }
            try await Task.sleep(for: .milliseconds(30))
            harness.model.didClose()
            harness.store.letGo()
            try await busy.value
            await pasting.value
            #expect(harness.mac.log.isEmpty)
        }
    }

    @Test func pressingReturnTwicePastesOnce() async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "a")
            async let first: Void = harness.model.perform(.paste)
            async let second: Void = harness.model.perform(.paste)
            _ = await (first, second)
            #expect(harness.written == ["a"])
        }
    }

    @Test func aHiddenItemIsPastedAndCopiedWithoutShowingIt() async throws {
        try await Harness.run { harness async throws in
            try await harness.store.save("hunter2", isSecret: true)
            await harness.open()
            await harness.model.perform(.copy)
            await harness.model.perform(.paste)
            #expect(harness.written == ["hunter2", "hunter2"])
            #expect(harness.texts == [""] && harness.model.revealed.isEmpty)
        }
    }

    // MARK: Copying

    @Test func copyingLeavesThePanelOpen() async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "a", "b")
            try harness.select("a")
            await harness.model.perform(.copy)
            #expect(harness.mac.log == ["write"] && harness.model.isOpen)
            #expect(harness.texts == ["a", "b"] && harness.selected == ["a"])
        }
    }

    @Test func theTextInAPictureIsCopied() async throws {
        try await Harness.run { harness async throws in
            let model = harness.model
            let id = try await harness.store.store.save(StoreHarness.picture()).id
            await harness.open()
            await model.perform(.copyImageText)
            #expect(harness.written.isEmpty && model.problem == .action)
            model.readImage = { $0 == id ? "read now" : nil }
            await model.perform(.copyImageText)
            try await harness.store.store.setImageText("read before", id)
            await model.load()
            await model.perform(.copyImageText)
            #expect(harness.written == ["read now", "read before"] && model.problem == nil)
            try await harness.store.store.setImageText("", id)
            await model.load()
            #expect(!model.actions(for: [id]).contains(.copyImageText))
        }
    }

    // MARK: Files

    @Test func missingFilesCannotBePasted() async throws {
        try await Harness.run { harness async throws in
            try await Clips.withFiles(["a.txt", "b.txt"]) { files in
                let model = harness.model
                let gone = try await harness.store.store.save(Clips.files([files[0]])).id
                let there = try await harness.store.store.save(Clips.files([files[1]])).id
                try FileManager.default.removeItem(at: files[0])
                await harness.open()
                #expect(await waitUntil { model.missing == [gone] })
                #expect(model.actions(for: [gone]) == model.actions(for: [there]))
                for action in model.actions(for: [gone]) {
                    let isOff = ![.rename, .pin, .newCollection, .delete].contains(action)
                    #expect(model.refusal(of: action, for: [gone]) == (isOff ? .filesGone : nil), "\(action)")
                    #expect(model.refusal(of: action, for: [there]) == nil)
                }
                #expect(model.refusal(of: .paste, for: [gone, there]) == nil)
                model.select(gone, extending: false, range: false)
                for action in [PanelAction.paste, .pastePlain, .copy, .addToQueue] { await model.perform(action) }
                #expect(harness.mac.log.isEmpty && harness.requests.queued.isEmpty && model.isOpen)
                // The one that is there is pasted alone.
                model.selectAll()
                await model.perform(.paste)
                #expect(harness.mac.written.map(\.urls.count) == [1])
                try Data().write(to: files[0])
                try FileManager.default.removeItem(at: files[1])
                await harness.open()
                #expect(await waitUntil { model.missing.contains(there) })
            }
        }
    }

    /// It went while the panel was open.
    @Test func aFileThatJustWentIsNoticedWhenPasting() async throws {
        try await Harness.run { harness async throws in
            try await Clips.withFiles(["a.txt"]) { files in
                let id = try await harness.store.store.save(Clips.files(files)).id
                await harness.open()
                try FileManager.default.removeItem(at: files[0])
                await harness.model.perform(.paste)
                #expect(harness.model.missing == [id] && harness.model.isOpen && harness.mac.log.isEmpty)
            }
        }
    }

    @Test func filesAreShownInFinder() async throws {
        try await Harness.run { harness async throws in
            try await Clips.withFiles(["a.txt", "b.txt"]) { files in
                _ = try await harness.store.store.save(Clips.files(files))
                await harness.open()
                await harness.model.perform(.showInFinder)
                #expect(harness.requests.shownInFinder.map(\.lastPathComponent) == ["a.txt", "b.txt"])
            }
        }
    }
}
