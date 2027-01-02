import AppKit
import Carbon.HIToolbox
import GaugeTestSupport
import Testing

@testable import ClipboardFeature

/// Pins that a name typed in a dialog is there again when something else than the user closed the panel, as a text is.
@MainActor
@Suite(.showsNothing, .serialized, .survivesRunLoopStops) struct UnsavedNamesTests {
    typealias Harness = WindowHarness

    private func open(_ action: PanelAction, _ harness: Harness) async throws -> DialogForm {
        await harness.model.perform(action)
        return try #require(harness.model.form)
    }

    private func settle() async { for _ in 0..<50 { await Task.yield() } }

    /// As a paste from the queue does.
    private func closeAndOpen(_ harness: Harness) async throws {
        harness.controller.close()
        #expect(!harness.controller.isOpen && harness.model.form == nil)
        try await harness.open()
    }

    @Test func theNameOfAnItemIsThereAgain() async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "a", "b")
            try await open(.rename, harness).name = "Mine"
            try await closeAndOpen(harness)
            // Only for that item, and only as its name.
            try harness.harness.select("a")
            let other = try await open(.rename, harness)
            #expect(other.name.isEmpty && !other.hasChanges)
            other.cancel()
            try harness.harness.select("b")
            let editor = try await open(.edit, harness)
            #expect(await waitUntil { editor.text == "b" })
            editor.cancel()
            let form = try await open(.rename, harness)
            #expect(form.name == "Mine" && form.hasChanges)
            // And again, until it is saved.
            try await closeAndOpen(harness)
            let again = try await open(.rename, harness)
            #expect(again.name == "Mine")
            await again.confirm()?.value
            #expect(harness.model.clips.first?.name == "Mine" && harness.model.drafts.isEmpty)
            #expect(try await !open(.rename, harness).hasChanges)
        }
    }

    @Test func theNameOfACollectionIsThereAgain() async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "a", "b")
            let first = try await open(.newCollection, harness)
            (first.name, first.color) = ("Trips", .purple)
            try await closeAndOpen(harness)
            // Whichever item it was for.
            try harness.harness.select("a")
            let form = try await open(.newCollection, harness)
            #expect(form.name == "Trips" && form.color == .purple)
            await form.confirm()?.value
            #expect(harness.model.collections.map(\.name) == ["Trips"] && harness.model.drafts.isEmpty)
            #expect(try await open(.newCollection, harness).name.isEmpty)
        }
    }

    /// By the button as by the key. Both do the same to what was there before, too.
    @Test(arguments: [PanelAction.rename, .newCollection], [true, false])
    func canceledItIsForgotten(_ action: PanelAction, byKey: Bool) async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "a")
            try await open(action, harness).name = "Mine"
            try await closeAndOpen(harness)
            let form = try await open(action, harness)
            #expect(form.name == "Mine")
            form.name = "Mine too"
            if byKey { try harness.press("\u{1B}", kVK_Escape) } else { form.cancel() }
            #expect(await waitUntil { harness.model.form == nil })
            #expect(try await open(action, harness).name.isEmpty && harness.model.drafts.isEmpty)
        }
    }

    /// Emptied, it is as it was at first.
    @Test(arguments: [PanelAction.rename, .newCollection])
    func takenBackItIsForgotten(_ action: PanelAction) async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "a")
            try await open(action, harness).name = "Mine"
            try await closeAndOpen(harness)
            try await open(action, harness).name = ""
            try await closeAndOpen(harness)
            #expect(harness.model.drafts.isEmpty)
        }
    }

    /// What is saved takes the draft with it that it was made of, whatever was made of that.
    @Test(arguments: [(PanelAction.newCollection, "Trips 2027"), (.rename, "Trips 2027"), (.rename, "")])
    func changedAndSavedItIsForgotten(_ action: PanelAction, _ name: String) async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "a")
            try await open(action, harness).name = "Trips"
            try await closeAndOpen(harness)
            let form = try await open(action, harness)
            #expect(form.name == "Trips")
            form.name = name
            await form.confirm()?.value
            #expect(harness.model.form == nil && harness.model.drafts.isEmpty)
            let saved = action == .rename ? harness.model.clips.first?.name : harness.model.collections.first?.name
            #expect(saved == (name.isEmpty ? nil : name))
            let next = try await open(action, harness)
            #expect(next.name == (action == .rename ? name : "") && !next.hasChanges)
        }
    }

    /// A dialog that was opened meanwhile has a draft of its own. That is none of what was saved.
    @Test(arguments: [PanelAction.rename, .newCollection])
    func aNewerDraftOutlivesWhatIsSaved(_ action: PanelAction) async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "a")
            try await open(action, harness).name = "Trips"
            try await closeAndOpen(harness)
            let form = try await open(action, harness)
            form.name = "Trips 2027"
            let busy = await harness.harness.keepStoreBusy()
            let saving = try #require(form.confirm())
            harness.controller.close()
            harness.controller.open()
            // The list can't be read yet, and what was there is still known.
            harness.model.dialog = form.dialog
            try #require(harness.model.form !== form)
            harness.model.form?.name = "Another"
            harness.controller.close()
            harness.harness.store.letGo()
            await saving.value
            _ = try? await busy.value
            // A name of the item is another one now, and what was typed for the old one is gone with it.
            if action == .newCollection { #expect(harness.model.drafts.collection?.name == "Another") }
            #expect(harness.model.drafts.count <= 1)
        }
    }

    /// In the field, which has the keyboard, with all of it there to be typed on.
    @Test(arguments: [PanelAction.rename, .newCollection])
    func itIsInTheFieldAndTypedOn(_ action: PanelAction) async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "a")
            try await open(action, harness).name = "Mine"
            try await closeAndOpen(harness)
            let form = try await open(action, harness)
            #expect(await waitUntil { editor(harness)?.string == "Mine" })
            editor(harness)?.insertText(" too", replacementRange: NSRange(location: 4, length: 0))
            #expect(form.name == "Mine too" && editor(harness)?.string == "Mine too")
            try harness.press("\r", kVK_Return)
            #expect(await waitUntil { harness.model.form == nil && harness.model.drafts.isEmpty })
        }
    }

    /// The view that is typed in, unless that is the search field.
    private func editor(_ harness: Harness) -> NSTextView? {
        let view = harness.controller.panel?.firstResponder as? NSTextView
        return view?.delegate is NSSearchField ? nil : view
    }

    /// Also while the panel is closed: nothing that is for an item outlives it.
    @Test func itGoesWithTheItemAndItsName() async throws {
        try await Harness.run { harness async throws in
            let store = harness.harness.store.store
            try await harness.open(with: "a", "b")
            let ids = [try harness.harness.id("a"), try harness.harness.id("b")]
            for id in ids {
                harness.model.select(id, extending: false, range: false)
                try await open(.rename, harness).name = "typed"
                try await closeAndOpen(harness)
            }
            harness.controller.close()
            try await store.setPinned(true, [ids[0]])
            _ = try await store.replaceText(ids[1], with: "c")
            await settle()
            #expect(harness.model.drafts.count == 2)
            try await store.delete([ids[0]])
            #expect(await waitUntil { harness.model.drafts.count == 1 })
            try await store.rename(ids[1], to: "other")
            #expect(await waitUntil { harness.model.drafts.isEmpty })
        }
    }

    /// Escape closes the panel while it is being saved.
    @Test(arguments: [PanelAction.rename, .newCollection], [true, false])
    func whatIsSavedAfterAllIsNoDraft(_ action: PanelAction, fails: Bool) async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "a")
            if fails {
                let table = action == .rename ? "UPDATE ON clips" : "INSERT ON collections"
                try harness.harness.store.database().execute(
                    "CREATE TRIGGER full BEFORE \(table) BEGIN SELECT RAISE(ABORT, 'full'); END")
            }
            let form = try await open(action, harness)
            form.name = "Mine"
            let busy = await harness.harness.keepStoreBusy()
            let saving = try #require(form.confirm())
            try harness.press("\u{1B}", kVK_Escape)
            #expect(!harness.controller.isOpen && harness.model.drafts.count == 1)
            harness.harness.store.letGo()
            await saving.value
            _ = try? await busy.value
            #expect(await waitUntil { harness.model.drafts.isEmpty == !fails })
            if fails {
                try await harness.open()
                #expect(try await open(action, harness).name == "Mine")
            }
        }
    }
}
