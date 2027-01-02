import Foundation
import GaugeTestSupport
import Testing

@testable import ClipboardFeature

/// Files on disks that are slow or say nothing. None of these files exists.
extension PanelActionTests {
    /// 150 files at 20 ms each: 12 in each step.
    static let slowly = Array(repeating: 12, count: 12) + [6]

    /// Runs `body` with these disks, the files and texts that were saved, and the panel open.
    func withDisks(
        _ files: Copied, _ texts: String..., body: @MainActor (Harness, MadeUpDisks, Int64) async throws -> Void
    ) async throws {
        try await Harness.run { harness async throws in
            let disks = MadeUpDisks()
            defer { disks.letGo() }
            let id = try await harness.store.store.save(files).id
            for text in texts { try await harness.store.save(text) }
            // What the panel looks for by itself has no part in this.
            harness.model.files.find = { content, _ in Array(repeating: URL(filePath: "/"), count: content.forms.count)
            }
            await harness.open()
            #expect(await waitUntil { harness.model.beingLookedFor.isEmpty })
            harness.model.files.find = disks.find
            harness.mac.hasKeyWindow = false
            try await body(harness, disks, id)
        }
    }

    @Test(arguments: [PanelAction.paste, .copy]) func manyFilesOnASlowDiskAreNotGivenUp(
        action: PanelAction
    ) async throws {
        try await withDisks(MadeUpDisks.item(150)) { harness, disks, id in
            harness.mac.answer(Self.slowly, on: disks) { step in
                // With the last of them it is over.
                guard step < Self.slowly.count else { return }
                #expect(harness.requests.saysItLooks == (step > 2) && harness.model.isOpen)
            }
            await harness.model.perform(action, on: [id])
            #expect(harness.mac.written.map(\.urls.count) == [150])
            #expect(harness.requests.notices.isEmpty && !harness.requests.saysItLooks)
            #expect(disks.asked.count == 150 && !disks.wasOnMainThread)
        }
    }

    /// Nor does it begin anew.
    @Test(arguments: [PanelAction.paste, .copy]) func aSecondPressIsOneWithTheFirst(
        action: PanelAction
    ) async throws {
        try await withDisks(MadeUpDisks.item(150)) { harness, disks, id in
            var copied = 0
            harness.model.onCopy = { copied += $0.count }
            var others: [Task<Void, Never>] = []
            harness.mac.answer(Self.slowly, on: disks) { step in
                if [3, 6].contains(step) { others.append(Task { await harness.model.perform(action, on: [id]) }) }
            }
            await harness.model.perform(action, on: [id])
            for other in others { await other.value }
            #expect(others.count == 2 && harness.mac.written.count == 1 && disks.searches == 1)
            #expect(copied == (action == .copy ? 1 : 0) && harness.requests.searches == 1)
            // Once it is done, it can be done again.
            if action == .copy {
                harness.mac.passesDiskTime = false
                disks.letGo()
                await harness.model.perform(.copy, on: [id])
                #expect(copied == 2)
            }
        }
    }

    /// Escape closes the panel.
    @Test(arguments: [PanelAction.paste, .copy]) func closingThePanelEndsTheWait(action: PanelAction) async throws {
        try await withDisks(MadeUpDisks.item(150)) { harness, disks, id in
            var steps = 0
            harness.mac.answer(Self.slowly, on: disks) { step in
                steps = step
                if step == 5 { harness.model.didClose() }
            }
            await harness.model.perform(action, on: [id])
            #expect(steps <= 6 && harness.mac.log.isEmpty && !harness.requests.saysItLooks)
            #expect(harness.requests.notices == [action == .copy ? .failed : .notPasted])
        }
    }

    /// Not only with the next look at how far it is.
    @Test func closingThePanelEndsTheWaitAtOnce() async throws {
        try await withDisks(MadeUpDisks.item(2)) { harness, disks, id in
            var isOver = false
            let pasting = Task {
                await harness.model.perform(.paste, on: [id])
                isOver = true
            }
            #expect(await waitUntil { disks.asked.count == 1 })
            harness.model.didClose()
            #expect(await waitUntil { isOver })
            disks.letGo()
            await pasting.value
            #expect(harness.mac.log.isEmpty)
        }
    }

    /// A copy goes on when the panel is closed right after the key, but not for long.
    @Test(arguments: [true, false]) func aCopyIsDoneAfterTheEndOnlyIfItIsQuick(isQuick: Bool) async throws {
        try await withDisks(MadeUpDisks.item(20)) { harness, disks, id in
            harness.mac.answer(isQuick ? [20] : [1, 1, 1], on: disks) { if $0 == 1 { harness.model.didClose() } }
            await harness.model.perform(.copy, on: [id])
            #expect(harness.mac.written.count == (isQuick ? 1 : 0) && harness.requests.searches == 0)
            #expect(harness.requests.notices == (isQuick ? [] : [.failed]))
        }
    }

    /// The newer copy is what the user wants.
    @Test func aNewerCopyEndsTheWait() async throws {
        try await withDisks(MadeUpDisks.item(150), "b") { harness, disks, id in
            let text = try harness.id("b")
            var steps = 0
            harness.mac.answer(Self.slowly, on: disks) { step in
                steps = step
                if step == 5 { await harness.model.perform(.copy, on: [text]) }
            }
            await harness.model.perform(.paste, on: [id])
            #expect(steps <= 6 && harness.written == ["b"] && harness.requests.notices == [.notPasted])
            #expect(!harness.requests.saysItLooks && harness.model.isOpen)
        }
    }

    /// Without the permission the user has to paste, and learns of both.
    @Test func aPasteOfSomeThatIsOnlyCopiedSaysBoth() async throws {
        try await ofTwoDisksOneIsDead { harness, ids in
            harness.mac.hasAccessibility = false
            await harness.model.perform(.paste, on: ids)
            #expect(harness.mac.written.map(\.urls.count) == [1] && harness.requests.notices == [.copiedInPart])
        }
    }

    @Test(arguments: [PanelAction.paste, .copy]) func whatIsLeftOutIsSaidAfterwards(action: PanelAction) async throws {
        try await ofTwoDisksOneIsDead { harness, ids in
            harness.mac.onWrite = { #expect(harness.requests.notices.isEmpty) }
            await harness.model.perform(action, on: ids)
            #expect(harness.mac.written.map(\.urls.count) == [1] && harness.requests.notices == [.filesLeftOut])
        }
    }

    /// The notice says that some weren't pasted. Those are all of them, and can be pasted again.
    @Test func whatIsLeftOutIsSelectedWithTheRest() async throws {
        try await withDisks(MadeUpDisks.item(1), "b") { harness, disks, silent in
            let other = try await harness.store.store.save(MadeUpDisks.item(1, on: MadeUpDisks.other)).id
            let text = try harness.id("b")
            harness.mac.answer([], on: disks) { if $0 == 1 { await disks.answer(1, on: MadeUpDisks.other) } }
            harness.mac.onPress = { harness.mac.copy("new") }
            await harness.model.perform(.paste, on: [other, silent, text])
            #expect(harness.mac.written.map(\.urls.count) == [1] && harness.requests.notices == [.restNotPasted])
            #expect(Set(harness.model.selection) == [silent, text])
        }
    }

    private func ofTwoDisksOneIsDead(_ body: @MainActor (Harness, [Int64]) async throws -> Void) async throws {
        try await withDisks(MadeUpDisks.item(1)) { harness, disks, id in
            let other = try await harness.store.store.save(MadeUpDisks.item(1, on: MadeUpDisks.other)).id
            harness.mac.answer([], on: disks) { if $0 == 1 { await disks.answer(1, on: MadeUpDisks.other) } }
            try await body(harness, [id, other])
        }
    }

    /// One that vanishes after it was found is pasted as the path it had.
    @Test func whatWasFoundIsNotLookedForAgain() async throws {
        try await Harness.run { harness async throws in
            try await Clips.withFiles(["a.txt"]) { files in
                let id = try await harness.store.store.save(Clips.files(files)).id
                await harness.open()
                harness.mac.hasKeyWindow = false
                harness.model.files.find = { content, _ in
                    let found = await content.foundFiles()
                    try? FileManager.default.removeItem(at: files[0])
                    return found
                }
                await harness.model.perform(.paste, on: [id])
                #expect(harness.mac.written.first?.urls.map(\.lastPathComponent) == ["a.txt"])
            }
        }
    }
}
