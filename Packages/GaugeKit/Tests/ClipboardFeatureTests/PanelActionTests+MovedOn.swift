import Foundation
import GaugeTestSupport
import Testing

@testable import ClipboardFeature

/// What a paste or copy does when the user goes on to something else while its files are looked for.
extension PanelActionTests {
    enum Move: CaseIterable {
        case dialog, quickLook, copy
    }

    private func move(_ harness: Harness, by move: Move, _ text: Int64) async {
        switch move {
        case .dialog: await harness.model.perform(.edit, on: [text])
        case .quickLook: await harness.model.perform(.quickLook, on: [text])
        case .copy: harness.mac.copy("new")
        }
    }

    /// The panel stays as it is, with what is typed there.
    @Test(arguments: Move.allCases, [PanelAction.paste, .copy])
    func whoeverMovedOnKeepsThePanel(by move: Move, action: PanelAction) async throws {
        for step in [1, 5] {
            // A copy is no reason before the user was told to wait, and ends it only then.
            if move == .copy, step == 1 { continue }
            try await withDisks(MadeUpDisks.item(150), "b") { harness, disks, id in
                let text = try harness.id("b")
                var steps = 0
                harness.mac.answer(Self.slowly, on: disks) {
                    steps = $0
                    if steps == step { await self.move(harness, by: move, text) }
                }
                await harness.model.perform(action, on: [id])
                #expect(steps <= step + 1 && harness.mac.log.isEmpty && harness.model.isOpen)
                #expect((harness.model.dialog != nil) == (move == .dialog))
                let notice: ClipboardNotice = action == .copy ? .failed : .notPasted
                #expect(harness.requests.notices == (step > 2 ? [notice] : []))
            }
        }
    }

    /// Without a notice it is as with a text. What was copied is never replaced by a copy that was asked for before it.
    @Test(arguments: [PanelAction.paste, .copy])
    func aCopyStopsNoQuickPaste(action: PanelAction) async throws {
        try await withDisks(MadeUpDisks.item(20)) { harness, disks, id in
            // The copy is there before any file is found.
            harness.mac.answer([], on: disks) { step in
                if step == 1 {
                    harness.mac.copy("new")
                    disks.letGo()
                }
                // No step is over before all is found. After a copy they are looked for once more.
                _ = await waitUntil { harness.model.files.isIdle }
            }
            await harness.model.perform(action, on: [id])
            #expect(harness.mac.written.count == (action == .paste ? 1 : 0))
            if action == .paste { #expect(harness.requests.notices.isEmpty && !harness.model.isOpen) }
        }
    }

    /// The clipboard is compared with what was there at the press, and not at the notice.
    @Test(arguments: [PanelAction.paste, .copy])
    func aCopyBeforeTheNoticeIsKept(action: PanelAction) async throws {
        try await withDisks(MadeUpDisks.item(150)) { harness, disks, id in
            harness.mac.answer(Self.slowly, on: disks) { if $0 == 1 { harness.mac.copy("new") } }
            await harness.model.perform(action, on: [id])
            #expect(harness.mac.log.isEmpty && harness.model.isOpen)
            #expect(harness.requests.notices == [action == .copy ? .failed : .notPasted])
        }
    }

    /// The files were waited for, and the text after them isn't pasted over something newer.
    @Test(arguments: [true, false]) func aCopyAfterTheFirstOfSeveralIsKept(isRewritten: Bool) async throws {
        try await withDisks(MadeUpDisks.item(150), "b") { harness, disks, id in
            let (mac, text) = (harness.mac, try harness.id("b"))
            mac.answer(Self.slowly, on: disks)
            mac.onPress = {
                // The first is an app that writes what is copied anew.
                if isRewritten { mac.rewrite() }
                mac.copy("new")
            }
            await harness.model.perform(.paste, on: [id, text])
            #expect(mac.written.count == 1 && harness.requests.notices == [.restNotPasted])
        }
    }

    /// An app that writes each copy anew, a moment after it.
    @Test func aPasteAfterARewriteIsDone() async throws {
        try await withDisks(MadeUpDisks.item(150), "b") { harness, disks, id in
            let (mac, model) = (harness.mac, harness.model)
            let text = try harness.id("b")
            // Without the recorder nothing tells it from a copy of the user.
            harness.settings.isEnabled = true
            harness.recorder.apply()
            mac.answer(Self.slowly, on: disks) { if $0 == 3 { mac.rewrite() } }
            mac.passesDiskTime = true
            await model.perform(.copy, on: [text])
            await model.perform(.paste, on: [id])
            #expect(mac.written.map(\.urls.count) == [0, 150] && harness.requests.notices.isEmpty)
        }
    }

    /// A dialog can open while a text is read, too.
    @Test func noDialogIsClosedByAPaste() async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "a", "b")
            let (a, b) = (try harness.id("a"), try harness.id("b"))
            let busy = await harness.keepStoreBusy()
            let pasting = Task { await harness.model.perform(.paste, on: [a]) }
            await Task.yield()
            await harness.model.perform(.edit, on: [b])
            harness.store.letGo()
            await pasting.value
            try await busy.value
            #expect(harness.model.isOpen && harness.model.dialog != nil && harness.mac.log.isEmpty)
        }
    }

    /// The panel is closed by then, and the keys are still held.
    @Test(arguments: [true, false]) func itIsLookedAtRightBeforeTheWriting(isCopy: Bool) async throws {
        try await withDisks(MadeUpDisks.item(30)) { harness, disks, id in
            let (mac, store) = (harness.mac, harness.store.store)
            mac.answer([10, 10, 9], on: disks) { step in
                guard step == 3 else { return }
                mac.keysAreDown = true
                await disks.answer(1)
                mac.whileWaiting = { _ in
                    guard mac.keysAreDown else { return }
                    if isCopy { mac.copy("new") } else { try? await store.delete([id]) }
                    mac.keysAreDown = false
                }
            }
            await harness.model.perform(.paste, on: [id])
            #expect(mac.written.isEmpty && harness.requests.notices == [.notPasted])
        }
    }

    /// The others are pasted. Once none is left, the wait is over.
    @Test(arguments: [PanelAction.paste, .copy], [true, false])
    func aDeletedItemIsNotPasted(action: PanelAction, isAll: Bool) async throws {
        try await withDisks(MadeUpDisks.item(150), "b") { harness, disks, id in
            let other = try await harness.store.store.save(MadeUpDisks.item(3, on: MadeUpDisks.other)).id
            var steps = 0
            harness.mac.answer(Self.slowly, on: disks) { step in
                steps = step
                if step == 1 { await disks.answer(3, on: MadeUpDisks.other) }
                if step == 5 { try? await harness.store.store.delete(isAll ? [id, other] : [id]) }
            }
            await harness.model.perform(action, on: [id, other])
            #expect(steps <= 7 && harness.mac.written.map(\.urls.count) == (isAll ? [] : [3]))
            let notice: ClipboardNotice = action == .copy ? .failed : .notPasted
            #expect(harness.requests.notices == (isAll ? [notice] : []))
        }
    }

    /// Showing them puts nothing on the clipboard, so a copy has no part in it.
    @Test(arguments: Move.allCases) func onlyTheCopyDoesNotEndALook(move: Move) async throws {
        try await withDisks(MadeUpDisks.item(150), "b") { harness, disks, id in
            let text = try harness.id("b")
            harness.mac.answer(Self.slowly, on: disks) { if $0 == 5 { await self.move(harness, by: move, text) } }
            await harness.model.perform(.showInFinder, on: [id])
            #expect(harness.requests.shownInFinder.count == (move == .copy ? 150 : 0))
            #expect(harness.requests.notices.isEmpty && !harness.requests.saysItLooks)
        }
    }

    /// It isn't one with the press from before the copy.
    @Test func aPressAfterTheCopyBeginsAnew() async throws {
        try await withDisks(MadeUpDisks.item(150)) { harness, disks, id in
            var second: Task<Void, Never>?
            harness.mac.answer(Self.slowly, on: disks) { step in
                guard step == 5 else { return }
                harness.mac.copy("new")
                second = harness.model.press(.paste)
                // It has begun before the first one learns that it is over.
                _ = await waitUntil { harness.model.searching?.otherCopies == harness.model.paster.otherCopies }
                disks.letGo()
            }
            harness.model.select(id, extending: false, range: false)
            await harness.model.perform(.paste, on: [id])
            await second?.value
            #expect(harness.mac.written.map(\.urls.count) == [150] && !harness.model.isOpen)
        }
    }
}
