import AppKit
import Carbon.HIToolbox
import GaugeTestSupport
import Testing

@testable import ClipboardFeature

/// Pins that a name typed in a dialog is there again when something else than the user closed the panel, as a text is.
@MainActor
@Suite(.serialized, .survivesRunLoopStops) struct UnsavedNamesTests {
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
