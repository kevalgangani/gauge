import AppKit
import Carbon.HIToolbox
import GaugeTestSupport
import Testing

@testable import ClipboardFeature

/// What a dialog does while it saves, and when its item is gone.
extension DialogTests {
    private static let actions: [PanelAction] = [.edit, .rename, .newCollection]

    /// Opens the dialog of `action` in a window and types `text` into it.
    private func type(_ text: String, in action: PanelAction, _ harness: WindowHarness) async throws -> DialogForm {
        await harness.model.perform(action)
        let form = try #require(harness.model.form)
        try #require(await waitUntil { Self.editor(harness) != nil })
        Self.editor(harness)?.insertText(text, replacementRange: NSRange(location: 0, length: 0))
        try #require((action == .edit ? form.text : form.name)?.hasPrefix(text) == true)
        return form
    }

    /// The view that is typed in, unless that is the search field.
    private static func editor(_ harness: WindowHarness) -> NSTextView? {
        let view = harness.controller.panel?.firstResponder as? NSTextView
        return view?.delegate is NSSearchField ? nil : view
    }

    @Test(arguments: [0, 1, 2]) func nothingChangesWhileItSaves(_ index: Int) async throws {
        try await WindowHarness.run { harness async throws in
            try await harness.open(with: "a")
            let action = Self.actions[index]
            let form = try await type("b", in: action, harness)
            let busy = await harness.harness.keepStoreBusy()
            let saving = try #require(form.confirm())
            #expect(form.isSaving)
            #expect(await waitUntil { Self.editor(harness)?.isEditable == false })
            // Neither typed, nor canceled.
            try harness.press("x", kVK_ANSI_X)
            try harness.press("\u{1B}", kVK_Escape)
            form.cancel()
            #expect(harness.model.form === form && (action == .edit ? form.text : form.name)?.contains("x") == false)
            let content = try #require(harness.panel.contentView)
            let found = try await HostedView.elements(in: content) { all in
                all.contains { $0.label == "Cancel" && !$0.isEnabled }
            }
            #expect(found.first { $0.label == "Cancel" }?.isEnabled == false)
            harness.harness.store.letGo()
            await saving.value
            try await busy.value
            #expect(harness.model.dialog == nil && harness.model.problem == nil)
        }
    }

    /// What wasn't saved can be changed again at once.
    @Test func afterAFailureItIsTypedInAgain() async throws {
        try await WindowHarness.run { harness async throws in
            try await harness.open(with: "a")
            let other = try harness.harness.store.database()
            try other.execute("CREATE TRIGGER full BEFORE UPDATE ON clips BEGIN SELECT RAISE(ABORT, 'full'); END")
            for action in [PanelAction.edit, .rename] {
                let form = try await type("b", in: action, harness)
                await form.confirm()?.value
                #expect(form.hint == .failed && !form.isSaving)
                #expect(await waitUntil { Self.editor(harness)?.isEditable == true })
                try harness.press("c", kVK_ANSI_C)
                #expect((action == .edit ? form.text : form.name)?.contains("c") == true)
                form.cancel()
            }
        }
    }

    /// The panel was closed while the first one saved, and the same item is named again.
    @Test func savingClosesOnlyItsOwnDialog() async throws {
        try await PanelHarness.run { harness async throws in
            try await harness.open(with: "a")
            let clip = try #require(harness.model.clips.first)
            await harness.model.perform(.rename)
            let first = try #require(harness.model.form)
            first.name = "Mine"
            let busy = await harness.keepStoreBusy()
            let saving = first.confirm()
            harness.model.dialog = nil
            harness.model.dialog = .rename(clip)
            let second = try #require(harness.model.form)
            second.name = "Yours"
            harness.store.letGo()
            await saving?.value
            try await busy.value
            #expect(harness.model.form === second && second.name == "Yours")
        }
    }

    @Test(arguments: [0, 1]) func aDeletedItemIsSaidAndTheTextCanBeCopied(_ index: Int) async throws {
        try await WindowHarness.run { harness async throws in
            try await harness.open(with: "a", "b")
            let form = try await type("mine", in: Self.actions[index], harness)
            try await harness.harness.store.store.delete(harness.model.selection)
            await form.confirm()?.value
            #expect(harness.model.form === form && form.hint == .deleted && !form.canConfirm && !form.isSaving)
            #expect(String(localized: try #require(form.hint).text) == "This item was deleted.")
            // The line of the panel doesn't say to try it again.
            #expect(harness.model.problem == nil)
            let editor = try #require(Self.editor(harness))
            #expect(await waitUntil { !editor.isEditable })
            #expect(editor.isSelectable && editor.string.hasPrefix("mine"))
            try harness.press("\u{1B}", kVK_Escape)
            #expect(harness.model.dialog == nil && harness.controller.isOpen)
        }
    }
}
