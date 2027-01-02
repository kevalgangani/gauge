import Foundation
import GaugeTestSupport
import Testing
import os

@testable import ClipboardFeature

/// What an action is for when things change meanwhile, and what becomes of one that is late.
extension PanelActionTests {
    /// Waits for `body`, which is asked for while the store is busy, and for `meanwhile`, which runs before it gets on.
    private func late(
        _ harness: Harness, _ body: @escaping @MainActor () async -> Void, meanwhile: () async -> Void
    ) async throws {
        let busy = await harness.keepStoreBusy()
        let asked = Task { await body() }
        try await Task.sleep(for: .milliseconds(30))
        await meanwhile()
        harness.store.letGo()
        try await busy.value
        await asked.value
    }

    // MARK: Deleting

    @Test func deleteWaitsForNoOtherList() async throws {
        try await Harness.run { harness async throws in
            let model = harness.model
            try await harness.open(with: "a", "b", "c")
            try await harness.store.store.setPinned(true, [harness.id("a")])
            await model.load()
            model.filter = .pinned
            await model.perform(.delete)
            model.filter = .all
            // The key is pressed before the list is there, and its action begins after.
            let pressed = model.press(.delete)
            await model.settle()
            await pressed.value
            #expect(harness.texts == ["c", "b", "a"] && model.dialog == nil)
            await model.press(.delete).value
            #expect(harness.texts == ["b", "a"])
        }
    }

    @Test func aMenuActsOnWhatItWasOpenedFor() async throws {
        try await Harness.run { harness async throws in
            let model = harness.model
            try await harness.open(with: "a", "b", "c", "d")
            try harness.select("b")
            let ids = await model.idsForMenu()
            #expect(ids == [try harness.id("b")])
            try harness.select("d")
            // It isn't even listed any more.
            model.search = "c"
            await model.settle()
            await model.perform(.delete, on: ids)
            #expect(try await harness.store.list() == ["d", "c", "a"])
            #expect(harness.selected == ["c"])
            await model.perform(.delete, on: ids)
            await model.perform(.delete, on: [])
            #expect(try await harness.store.list().count == 3 && model.dialog == nil)
        }
    }

    @Test func aMenusItemsArePastedAsTheyAreInTheHistory() async throws {
        try await Harness.run { harness async throws in
            let model = harness.model
            try await harness.open(with: "a", "b", "c")
            let ids = [try harness.id("a"), try harness.id("c"), 99]
            model.search = "b"
            await model.settle()
            await model.perform(.paste, on: ids)
            #expect(harness.written == ["c\na"])
        }
    }

    /// What is left of a stopped paste is selected late.
    @Test(arguments: [false, true]) func whatIsLeftDoesNotReplaceAChoice(opensMenu: Bool) async throws {
        try await Harness.run { harness async throws in
            let model = harness.model
            try await harness.open(with: "a", "b")
            if opensMenu { _ = await model.idsForMenu() } else { await model.perform(.pin) }
            await model.keepSelected([try harness.id("a")])
            #expect(harness.selected == ["b"])
        }
    }

    // MARK: Pasting and copying

    @Test func aMixThatCannotBePastedIsOff() async throws {
        try await Harness.run { harness async throws in
            let model = harness.model
            _ = try await harness.store.store.save(StoreHarness.picture())
            try await harness.open(with: "a")
            let ids = model.clips.map(\.id)
            #expect(model.refusal(of: .paste, for: ids) == nil)
            harness.mac.hasSecureInput = true
            #expect(model.refusal(of: .paste, for: ids) == .notTogether)
            harness.mac.hasAccessibility = false
            #expect(model.refusal(of: .pastePlain, for: ids) == .needsAccessibility)
            #expect(model.refusal(of: .copy, for: ids) == .notCopiedTogether)
            #expect(model.refusal(of: .addToQueue, for: ids) == nil && model.refusal(of: .delete, for: ids) == nil)
            #expect(model.refusal(of: .paste, for: [ids[0]]) == nil)
            #expect(model.actions(for: ids).starts(with: [.paste, .pastePlain, .copy]))
        }
    }

    /// A file on a disk that doesn't answer.
    @Test func aReadThatHangsBlocksNoLaterPaste() async throws {
        try await Harness.run { harness async throws in
            try await Clips.withFiles(["a.txt"]) { files in
                let model = harness.model
                let hang = Hang()
                model.files.find = { content, _ in await hang.wait(for: content) }
                _ = try await harness.store.store.save(Clips.files(files))
                await harness.open()
                let pasting = Task { await model.perform(.paste) }
                #expect(await waitUntil { hang.count == 2 })
                model.didClose()
                try await harness.open(with: "b")
                try harness.select("b")
                await model.perform(.paste)
                #expect(harness.written == ["b"])
                hang.letGo()
                await pasting.value
                #expect(harness.written == ["b"])
            }
        }
    }

    @Test func cleaningIsNotHeldByAReadThatIsOver() async throws {
        try await Harness.run { harness async throws in
            try await Clips.withFiles(["a.txt"]) { files in
                harness.settings.isEnabled = true
                harness.settings.keepsFor = .day
                harness.recorder.apply()
                await harness.recorder.cleaning?.value
                let hang = Hang()
                harness.model.files.find = { content, _ in await hang.wait(for: content) }
                harness.store.wait(1)
                _ = try await harness.store.store.save(Clips.files(files))
                await harness.open()
                let pasting = Task { await harness.model.perform(.paste) }
                #expect(await waitUntil { hang.count == 2 })
                harness.store.wait(90_000)
                harness.mac.fire(3_600)
                harness.model.didClose()
                await harness.recorder.cleaning?.value
                #expect(try await harness.store.list().isEmpty)
                hang.letGo()
                await pasting.value
            }
        }
    }

    @Test func textReadFromAPictureReplacesNoNewerCopy() async throws {
        try await Harness.run { harness async throws in
            _ = try await harness.store.store.save(StoreHarness.picture())
            await harness.open()
            harness.model.readImage = { _ in
                harness.mac.copy("newer")
                return "old"
            }
            await harness.model.perform(.copyImageText)
            #expect(harness.written.isEmpty && harness.model.problem == nil)
        }
    }

    @Test func aSlowCopyReplacesNoNewerOne() async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "a")
            try await late(harness, { await harness.model.perform(.copy) }, meanwhile: { harness.mac.copy("newer") })
            #expect(harness.written.isEmpty)
        }
    }

    // MARK: Another opening

    @Test func aLateFailureIsNotSaidInTheNextOpening() async throws {
        try await Harness.run { harness async throws in
            let model = harness.model
            _ = try await harness.store.store.save(StoreHarness.picture())
            await harness.open()
            model.readImage = { _ in
                await harness.open()
                return nil
            }
            await model.perform(.copyImageText)
            #expect(model.isOpen && model.problem == nil)
        }
    }

    @Test func aLateChangeThatFailsIsNotSaidEither() async throws {
        try await Harness.run { harness async throws in
            let model = harness.model
            try await harness.open(with: "a")
            let asked = PanelDialog.newCollection(for: [])
            model.dialog = asked
            let isDone = await model.change { _ in
                await harness.open()
                model.dialog = asked
                throw ClipStoreError.notFound
            }
            #expect(!isDone && model.problem == nil && model.dialog == asked)
        }
    }

    @Test func aLateTextIsForNobody() async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "a")
            let id = try harness.id("a")
            var text: String? = "none yet"
            try await late(
                harness, { text = await harness.model.text(of: id) },
                meanwhile: {
                    harness.model.didClose()
                })
            #expect(text == nil)
        }
    }

    /// The same dialog, opened again.
    @Test func aLateSuccessClosesNoNewDialog() async throws {
        try await Harness.run { harness async throws in
            let model = harness.model
            try await harness.open(with: "a", "b")
            let (id, asked) = (try harness.id("a"), PanelDialog.newCollection(for: []))
            model.dialog = asked
            let busy = await harness.keepStoreBusy()
            let naming = Task { _ = await model.rename(id, to: "Mine") }
            try await Task.sleep(for: .milliseconds(30))
            model.didClose()
            let opening = Task { await harness.open() }
            await Task.yield()
            model.dialog = asked
            harness.store.letGo()
            try await busy.value
            await naming.value
            await opening.value
            #expect(model.dialog == asked)
        }
    }
}

/// Files that are looked for and not found until ``letGo()``.
final class Hang: Sendable {
    private let state = OSAllocatedUnfairLock(initialState: (count: 0, isOver: false))

    /// How often somebody began to wait.
    var count: Int { state.withLock { $0.count } }

    func wait(for content: Copied) async -> [URL?] {
        state.withLock { $0.count += 1 }
        while !state.withLock({ $0.isOver }) { try? await Task.sleep(for: .milliseconds(2)) }
        return await content.foundFiles()
    }

    func letGo() { state.withLock { $0.isOver = true } }
}

/// Files on a disk that doesn't answer.
extension PanelActionTests {
    @Test(arguments: [PanelAction.paste, .copy]) func aDiskThatDoesNotAnswerHoldsNothingUp(
        action: PanelAction
    ) async throws {
        try await PanelHarness.run { harness async throws in
            try await Clips.withFiles(["a.txt", "b.txt"]) { files in
                let (model, hang) = (harness.model, Hang())
                let clips = [
                    try await harness.store.store.save(Clips.files([files[0]])),
                    try await harness.store.store.save(Clips.files([files[1]])),
                    try await harness.store.save("c"),
                ]
                model.files.find = { content, _ in await hang.wait(for: content) }
                await harness.open()
                harness.mac.passesDiskTime = true
                await model.perform(action, on: [clips[0].id])
                #expect(harness.requests.notices == [.diskIsSilent] && model.isOpen && harness.mac.written.isEmpty)
                // Nobody knows whether they are gone.
                #expect(model.missing.isEmpty && model.problem == nil)
                harness.mac.hasKeyWindow = false
                // The disk is waited for once, and not once for each.
                let waits = harness.mac.waits.filter { $0 == FileLookup.step }.count
                await model.perform(action == .copy ? .paste : action, on: clips.map(\.id))
                #expect(harness.written == ["c"] && harness.requests.notices == [.diskIsSilent, .filesLeftOut])
                #expect(harness.mac.waits.filter { $0 == FileLookup.step }.count == waits + 8)
                hang.letGo()
            }
        }
    }
}
