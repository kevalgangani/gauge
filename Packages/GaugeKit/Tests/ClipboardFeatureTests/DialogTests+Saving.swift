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

    /// SwiftUI moves the field into another view when the dialog has faded in, and may do that at any time.
    @Test(arguments: [0, 1, 2], [false, true]) func theFieldKeepsTheKeyboardWhenItIsMoved(
        _ index: Int, _ isSaving: Bool
    ) async throws {
        try await WindowHarness.run { harness async throws in
            try await harness.open(with: "a")
            let form = try await type("b", in: Self.actions[index], harness)
            var (saving, busy): (Task<Void, Never>?, Task<Void, any Error>?)
            if isSaving {
                busy = await harness.harness.keepStoreBusy()
                saving = form.confirm()
                try #require(await waitUntil { Self.editor(harness)?.isEditable == false })
            }
            let place = Self.editor(harness)?.selectedRange()
            let content = try #require(harness.panel.contentView)
            try move(from: index, in: content)
            // What is typed next goes on there, and replaces nothing.
            #expect(Self.editor(harness) != nil && Self.editor(harness)?.selectedRange() == place)
            if isSaving { harness.harness.store.letGo() }
            await saving?.value
            try await busy?.value
        }
    }

    /// Something else has the keyboard, as a button reached with Tab.
    @Test(arguments: [0, 1, 2]) func aFieldThatIsMovedTakesTheKeyboardFromNobody(_ index: Int) async throws {
        try await WindowHarness.run { harness async throws in
            try await harness.open(with: "a")
            _ = try await type("b", in: Self.actions[index], harness)
            let content = try #require(harness.panel.contentView)
            let other = Focusable(frame: CGRect(x: 0, y: 0, width: 10, height: 10))
            content.addSubview(other)
            try #require(harness.panel.makeFirstResponder(other))
            try move(from: index, in: content)
            #expect(try harness.panel.firstResponder === other)
        }
    }

    /// AppKit gives it to the window when the field is taken out for a moment.
    @Test(arguments: [0, 1, 2]) func aFieldThatComesBackHasTheKeyboardAndWhatWasTyped(_ index: Int) async throws {
        try await WindowHarness.run { harness async throws in
            try await harness.open(with: "a")
            let form = try await type("bcd", in: Self.actions[index], harness)
            let content = try #require(harness.panel.contentView)
            try move(from: index, in: content) {
                $0.removeFromSuperview()
                #expect(Self.editor(harness) == nil)
            }
            Self.editor(harness)?.insertText("e", replacementRange: NSRange(location: NSNotFound, length: 0))
            #expect((index == 0 ? form.text : form.name)?.hasPrefix("bcde") == true)
        }
    }

    private final class Focusable: NSView { override var acceptsFirstResponder: Bool { true } }

    /// Moves the field of the dialog at `index` into another view, after `before`.
    private func move(from index: Int, in content: NSView, after before: (NSView) -> Void = { _ in }) throws {
        let field = try #require(content.first(NSView.self) { $0 is any DialogField })
        let moved = try #require(index == 0 ? field.enclosingScrollView : field)
        let old = try #require(moved.superview)
        let new = NSView(frame: old.bounds)
        old.addSubview(new)
        before(moved)
        new.addSubview(moved)
    }

    /// Nobody has to wait for a disk that is slow. What was typed is there again if it isn't saved after all.
    @Test(arguments: [false, true]) func escapeWhileItSavesClosesThePanel(_ fails: Bool) async throws {
        try await WindowHarness.run { harness async throws in
            try await harness.open(with: "a")
            let other = try harness.harness.store.database()
            if fails {
                try other.execute(
                    "CREATE TRIGGER full BEFORE UPDATE ON clips BEGIN SELECT RAISE(ABORT, 'full'); END")
            }
            let form = try await type("b", in: .edit, harness)
            let busy = await harness.harness.keepStoreBusy()
            let saving = try #require(form.confirm())
            try harness.press("\u{1B}", kVK_Escape)
            #expect(!harness.controller.isOpen && harness.model.dialog == nil)
            #expect(harness.model.drafts.count == 1)
            harness.harness.store.letGo()
            await saving.value
            // It changes the store too, which fails then.
            _ = try? await busy.value
            #expect(await waitUntil { harness.model.drafts.isEmpty == !fails })
            try await harness.open()
            try harness.harness.select(fails ? "a" : "ba")
            await harness.model.perform(.edit)
            let again = try #require(harness.model.form)
            #expect(await waitUntil { again.text == "ba" })
            #expect(again.hasChanges == fails)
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

    /// Also when it went with all others.
    @Test(arguments: [0, 1], [false, true])
    func aDeletedItemIsSaidAndTheTextCanBeCopied(_ index: Int, _ isCleared: Bool) async throws {
        try await WindowHarness.run { harness async throws in
            try await harness.open(with: "a", "b")
            let form = try await type("mine", in: Self.actions[index], harness)
            if isCleared {
                try await harness.harness.recorder.clearHistory()
                #expect(await waitUntil { harness.model.clips.isEmpty })
                // What was typed is still there.
                #expect(harness.model.form === form && Self.editor(harness)?.string.hasPrefix("mine") == true)
            } else {
                try await harness.harness.store.store.delete(harness.model.selection)
            }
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
