import Foundation
import GaugeTestSupport
import Testing

@testable import ClipboardFeature

/// Which actions there are, and those that change or show an item.
extension PanelActionTests {
    // MARK: Which actions

    @Test(arguments: ClipKind.allCases) func eachKindHasItsActions(_ kind: ClipKind) async throws {
        let table: [ClipKind: [PanelAction]] = [
            .text: [
                .paste, .pastePlain, .copy, .addToQueue, .edit, .rename, .quickLook, .pin, .newCollection, .delete,
            ],
            .link: [
                .paste, .pastePlain, .copy, .addToQueue, .edit, .rename, .openLink, .refreshPreview, .quickLook, .pin,
                .newCollection, .delete,
            ],
            .image: [
                .paste, .pastePlain, .copy, .addToQueue, .rename, .copyImageText, .quickLook, .pin, .newCollection,
                .delete,
            ],
            .files: [
                .paste, .pastePlain, .copy, .addToQueue, .rename, .showInFinder, .quickLook, .pin, .newCollection,
                .delete,
            ],
            .color: [
                .paste, .pastePlain, .copy, .addToQueue, .edit, .rename, .quickLook, .pin, .newCollection, .delete,
            ],
        ]
        try await Harness.run { harness async throws in
            try await Clips.withFiles(["a.txt"]) { files in
                let copied: Copied =
                    switch kind {
                    case .text: Clips.text("a")
                    case .link: Clips.text("https://a.com")
                    case .image: StoreHarness.picture()
                    case .files: try Clips.files(files)
                    case .color: Clips.text("#FF0000")
                    }
                harness.settings.linkPreviews = true
                let clip = try await harness.store.store.save(copied)
                #expect(clip.kind == kind)
                await harness.open()
                #expect(harness.model.actions(for: [clip.id]) == table[kind])
                harness.settings.linkPreviews = false
                #expect(!harness.model.actions(for: [clip.id]).contains(.refreshPreview))
            }
        }
    }

    @Test func severalHaveOnlySharedActions() async throws {
        try await Harness.run { harness async throws in
            let model = harness.model
            let collection = try await harness.store.store.addCollection("Work", .blue)
            _ = try await harness.store.store.save(StoreHarness.picture())
            try await harness.open(with: "a", "https://a.com")
            let texts = [try harness.id("a"), try harness.id("https://a.com")]
            #expect(
                model.actions(for: texts) == [
                    .paste, .pastePlain, .copy, .addToQueue, .pin, .move(collection.id), .newCollection, .delete,
                ])
            // A picture and a text don't go on the clipboard together: that is off, with a reason.
            let all = model.clips.map(\.id)
            #expect(model.actions(for: all).contains(.copy))
            #expect(
                model.refusal(of: .copy, for: all) == .notCopiedTogether && model.refusal(of: .copy, for: texts) == nil)
            model.selectAll()
            await model.perform(.copy)
            #expect(harness.requests.notices == [.notCopiedTogether])
            #expect(harness.mac.log.isEmpty)
            #expect(model.actions(for: []).isEmpty && model.actions(for: [99]).isEmpty)
        }
    }

    @Test func aHiddenItemOffersToShowIt() async throws {
        try await Harness.run { harness async throws in
            let model = harness.model
            let id = try await harness.store.save("https://a.com/x", isSecret: true).id
            await harness.open()
            #expect(
                model.actions(for: [id]) == [
                    .paste, .pastePlain, .copy, .addToQueue, .showHidden, .alwaysShow, .rename, .pin, .newCollection,
                    .delete,
                ])
            await model.perform(.showHidden)
            #expect(
                model.actions(for: [id]) == [
                    .paste, .pastePlain, .copy, .addToQueue, .alwaysShow, .edit, .rename, .openLink, .quickLook, .pin,
                    .newCollection, .delete,
                ])
            // The queue outlives the panel.
            await model.perform(.addToQueue)
            #expect(harness.requests.queued.map { $0.map(\.excerpt) } == [[""]])
            await model.perform(.alwaysShow)
            model.didClose()
            await harness.open()
            #expect(harness.texts == ["https://a.com/x"])
        }
    }

    // MARK: What they do

    @Test func onlyWebLinksAreOpened() async throws {
        try await Harness.run { harness async throws in
            let long = "https://a.com/?q=" + String(repeating: "x", count: 3_000)
            try await harness.open(with: long)
            await harness.model.perform(.openLink)
            #expect(harness.requests.opened.map(\.absoluteString) == [long])
            harness.model.didClose()
            // Never made by the reader, but the file is only a file.
            let text = "file:///etc/hosts"
            let source = ClipSource()
            _ = try await harness.store.store.save(
                Copied(kind: .link, text: text, forms: [ClipForm(plainText: text)], source: source))
            await harness.open()
            await harness.model.perform(.openLink)
            #expect(harness.requests.opened.count == 1 && harness.model.problem == .action)
        }
    }

    @Test func refreshSaysWhyNothingCame() async throws {
        try await Harness.run { harness async throws in
            harness.settings.linkPreviews = true
            try await harness.open(with: "https://a.com/x")
            let expected: [(PreviewLoader.Outcome?, PanelProblem?)] = [
                (.skipped, .skippedLink), (.loaded, nil), (.nothing, .noPreview), (nil, nil),
            ]
            for (outcome, problem) in expected {
                harness.requests.outcome = outcome
                await harness.model.perform(.refreshPreview)
                #expect(harness.model.problem == problem)
                #expect((problem?.previewText == nil) == (problem == nil))
            }
            // It can take seconds, and is for the panel it was asked in, with nothing on top.
            harness.requests.outcome = .nothing
            let id = try #require(harness.model.clips.first?.id)
            harness.model.refresh = { _ in
                harness.model.dialog = .delete([id])
                return .nothing
            }
            await harness.model.perform(.refreshPreview)
            #expect(harness.model.problem == nil)
            harness.model.dialog = nil
            harness.model.refresh = { _ in
                harness.model.didClose()
                return .nothing
            }
            await harness.model.perform(.refreshPreview)
            #expect(harness.model.problem == nil)
        }
    }

    /// By then the user may be doing something else.
    @Test func aLateRefreshSaysNothing() async throws {
        try await Harness.run { harness async throws in
            harness.settings.linkPreviews = true
            try await harness.open(with: "a", "https://a.com/x")
            let model = harness.model
            let id = try harness.id("https://a.com/x")
            @MainActor func refresh(_ meanwhile: @escaping @MainActor () async -> Void) async {
                model.refresh = { _ in
                    await meanwhile()
                    return .nothing
                }
                await model.perform(.refreshPreview, on: [id])
            }
            await refresh {}
            #expect(model.problem == .noPreview)
            await refresh { await model.perform(.pin, on: [id]) }
            #expect(model.problem == nil)
            await refresh { model.problem = .action }
            #expect(model.problem == .action)
            await refresh { model.remove([id]) }
            #expect(model.problem == nil)
        }
    }

    @Test func pinAndCollectionGoBothWays() async throws {
        try await Harness.run { harness async throws in
            let model = harness.model
            let collection = try await harness.store.store.addCollection("Work", .blue)
            try await harness.open(with: "a", "b")
            await model.perform(.pin)
            #expect(model.clips.first?.isPinned == true)
            model.selectAll()
            await model.perform(.pin)
            #expect(model.clips.allSatisfy { $0.isPinned })
            // A menu that was opened before says Pin, and means it.
            await model.perform(.pin, on: model.selection)
            #expect(model.clips.allSatisfy { $0.isPinned })
            // ⌘P on what is pinned.
            await model.perform(.pin)
            #expect(model.clips.allSatisfy { !$0.isPinned })
            await model.perform(.move(collection.id))
            #expect(model.clips.allSatisfy { $0.collectionID == collection.id })
            await model.perform(.move(nil))
            #expect(model.clips.allSatisfy { $0.collectionID == nil })
        }
    }

    @Test func whatLeavesTheListHandsTheSelectionOn() async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "a", "b", "c")
            harness.model.selectAll()
            await harness.model.perform(.pin)
            harness.model.filter = .pinned
            await harness.model.settle()
            try harness.select("b")
            await harness.model.perform(.unpin)
            #expect(harness.texts == ["c", "a"] && harness.selected == ["a"])
        }
    }

    @Test func severalAreDeletedOnlyOnceConfirmed() async throws {
        try await Harness.run { harness async throws in
            let model = harness.model
            try await harness.open(with: "a", "b", "c")
            try harness.select("c", "b")
            await model.perform(.delete)
            let ids = model.selection
            #expect(model.dialog == .delete(ids) && model.clips.count == 3)
            await model.delete(ids)
            #expect(model.dialog == nil && harness.texts == ["a"] && harness.selected == ["a"])
        }
    }

    @Test func dialogsOpenForTheSelection() async throws {
        try await Harness.run { harness async throws in
            let model = harness.model
            try await harness.open(with: "a")
            let clip = try #require(model.clips.first)
            await model.perform(.edit)
            #expect(model.dialog == .edit(clip))
            // Nothing is done behind a dialog.
            await model.perform(.rename)
            #expect(model.dialog == .edit(clip))
            model.dialog = nil
            await model.perform(.rename)
            #expect(model.dialog == .rename(clip))
            model.dialog = nil
            await model.perform(.newCollection)
            #expect(model.dialog == .newCollection(for: [clip.id]))
            model.dialog = nil
            await model.perform(.quickLook)
            #expect(harness.requests.quickLooks == [clip])
        }
    }

    @Test func dialogsSaveWhatWasTyped() async throws {
        try await Harness.run { harness async throws in
            let model = harness.model
            let long = String(repeating: "x", count: 3_000)
            try await harness.open(with: long)
            let id = try #require(model.clips.first).id
            #expect(await model.text(of: id) == long)
            await model.perform(.edit)
            await model.saveText(" \n", of: id)
            #expect(model.dialog != nil && model.clips.first?.characterCount == 3_000)
            await model.saveText("https://a.com", of: id)
            #expect(model.dialog == nil && model.clips.first?.kind == .link)
            await model.perform(.rename)
            await model.rename(id, to: "Mine")
            #expect(model.dialog == nil && model.clips.first?.name == "Mine")
            await model.perform(.newCollection)
            #expect(await model.addCollection("Work", .red, for: [id]) == nil)
            #expect(model.dialog == nil && model.collections.map(\.name) == ["Work"])
            #expect(model.clips.first?.collectionID == model.collections.first?.id)
        }
    }

    @Test(arguments: [
        ("", CollectionNameError.empty), (" \n", .empty), ("work", .taken), ("History", .taken), (" hISTORY ", .taken),
        ("PINNED", .taken),
    ])
    func aCollectionCannotHaveEveryName(_ name: String, _ error: CollectionNameError) async throws {
        try await Harness.run { harness async throws in
            _ = try await harness.store.store.addCollection("Work", .blue)
            await harness.open()
            harness.model.dialog = .newCollection(for: [])
            #expect(await harness.model.addCollection(name, .red, for: []) == error)
            #expect(harness.model.dialog != nil && harness.model.collections.count == 1)
            #expect(harness.model.problem == nil)
        }
    }

    // MARK: Errors

    /// As on a full disk: another connection keeps the store from writing.
    @Test func anActionThatFailsSaysSo() async throws {
        try await Harness.run { harness async throws in
            let model = harness.model
            try await harness.open(with: "a", "b")
            let other = try harness.store.database()
            try other.execute("CREATE TRIGGER full BEFORE DELETE ON clips BEGIN SELECT RAISE(ABORT, 'full'); END")
            await model.perform(.delete)
            #expect(model.problem == .action && harness.texts == ["b", "a"] && harness.selected == ["b"])
            try other.execute("DROP TRIGGER full")
            await model.perform(.delete)
            #expect(model.problem == nil && harness.texts == ["a"])
        }
    }
}
