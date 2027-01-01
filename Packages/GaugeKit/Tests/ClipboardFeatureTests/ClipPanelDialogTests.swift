import AppKit
import Carbon.HIToolbox
import GaugeTestSupport
import Testing

@testable import ClipboardFeature

/// Pins the keys and the focus while a dialog is open in the panel. Its window never shows.
@MainActor
@Suite(.serialized, .survivesRunLoopStops) struct ClipPanelDialogTests {
    typealias Harness = WindowHarness

    /// Opens the dialog of `action` and waits until its field has the focus.
    private func open(_ action: PanelAction, _ harness: Harness) async throws -> DialogForm {
        await harness.model.perform(action)
        let form = try #require(harness.model.form)
        #expect(await waitUntil { self.isInField(harness) })
        return form
    }

    private func isInField(_ harness: Harness) -> Bool {
        let editor = harness.controller.panel?.firstResponder as? NSText
        return editor != nil && !(editor?.delegate is NSSearchField)
    }

    private func isInSearch(_ harness: Harness) -> Bool {
        (harness.controller.panel?.firstResponder as? NSText)?.delegate is NSSearchField
    }

    @Test func returnConfirmsANameAndTheSearchHasTheFocusAgain() async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "a", "b")
            harness.model.search = "b"
            await harness.model.settle()
            let form = try await open(.rename, harness)
            try harness.press("M", kVK_ANSI_M)
            #expect(await waitUntil { form.name == "M" } && harness.model.search == "b")
            try harness.press("\r", kVK_Return)
            #expect(await waitUntil { harness.model.dialog == nil && self.isInSearch(harness) })
            #expect(harness.model.clips.first?.name == "M" && harness.harness.mac.log.isEmpty)
            // Not selected, or the next letter would replace it and ⌘C copy it.
            #expect(try !harness.panel.hasSelectedText)
            try harness.press("x", kVK_ANSI_X)
            #expect(await waitUntil { harness.model.search == "bx" })
        }
    }

    /// Right after the key, before the dialog can be drawn.
    @Test func whatIsTypedAtOnceIsForTheDialog() async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "a")
            await harness.model.perform(.rename)
            try harness.press("h", kVK_ANSI_H, at: harness.uptime)
            try harness.press("i", kVK_ANSI_I, at: harness.uptime)
            let form = try #require(harness.model.form)
            #expect(await waitUntil { form.name == "hi" } && harness.model.search.isEmpty)
        }
    }

    @Test func escapeClosesOnlyTheDialog() async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "a", "b")
            for action in [PanelAction.edit, .rename, .newCollection] {
                _ = try await open(action, harness)
                try harness.press("\u{1B}", kVK_Escape)
                #expect(harness.model.dialog == nil && harness.controller.isOpen)
                #expect(await waitUntil { self.isInSearch(harness) })
            }
            harness.model.selectAll()
            await harness.model.perform(.delete)
            try harness.press("\u{1B}", kVK_Escape)
            #expect(harness.model.dialog == nil && harness.controller.isOpen && harness.model.clips.count == 2)
            // Still held, it closes nothing more.
            try harness.press("\u{1B}", kVK_Escape, isARepeat: true)
            #expect(harness.controller.isOpen)
            try harness.press("\u{1B}", kVK_Escape)
            #expect(!harness.controller.isOpen)
        }
    }

    @Test func inATextReturnIsANewLine() async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "a")
            let form = try await open(.edit, harness)
            // ⌘E or Return in a menu may still be down.
            try harness.press("\r", kVK_Return, isARepeat: true)
            #expect(form.text == "a")
            // It begins at the start of the text, as a long one is seen from there.
            try harness.press("b", kVK_ANSI_B)
            try harness.press("\r", kVK_Return)
            #expect(await waitUntil { form.text == "b\na" })
            #expect(try harness.press("\r", kVK_Return, .command))
            #expect(await waitUntil { harness.harness.texts == ["b\na"] && harness.model.dialog == nil })
        }
    }

    /// Keys that were down before the question came answer nothing.
    @Test func heldKeysDeleteNothing() async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "a", "b", "c")
            harness.model.selectAll()
            #expect(try harness.press("\u{7F}", kVK_Delete, .command))
            #expect(await waitUntil { harness.model.dialog != nil })
            for _ in 0..<3 {
                #expect(try harness.press("\u{7F}", kVK_Delete, .command, isARepeat: true))
                try harness.press("\r", kVK_Return, isARepeat: true)
            }
            try await Task.sleep(for: .milliseconds(50))
            #expect(harness.model.dialog != nil && harness.model.clips.count == 3)
            try harness.press("\r", kVK_Return)
            #expect(await waitUntil { harness.model.clips.isEmpty && harness.model.dialog == nil })
        }
    }

    @Test func thePanelsKeysDoNothingBehindIt() async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "a", "b")
            harness.model.selectAll()
            await harness.model.perform(.delete)
            let selected = harness.model.selection
            for (key, code) in [
                ("p", kVK_ANSI_P), ("1", kVK_ANSI_1), ("k", kVK_ANSI_K), ("w", kVK_ANSI_W), ("e", kVK_ANSI_E),
            ] {
                #expect(try harness.press(key, code, .command))
            }
            try harness.press("\u{F701}", kVK_DownArrow, [.function, .numericPad])
            try harness.press(" ", kVK_Space)
            try await Task.sleep(for: .milliseconds(50))
            #expect(harness.controller.isOpen && harness.model.selection == selected && harness.menus.isEmpty)
            #expect(harness.harness.mac.log.isEmpty && harness.model.clips.allSatisfy { !$0.isPinned })
            #expect(harness.model.dialog == .delete(selected) && !harness.controller.quickLook.isOpen)
        }
    }

    /// Two keys right after each other, while the list is still read: nothing is deleted behind the dialog.
    @Test func aKeyBeforeTheDialogDoesNothingBehindIt() async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "a", "b")
            harness.model.search = "b"
            #expect(try harness.press("e", kVK_ANSI_E, .command))
            #expect(try harness.press("\u{7F}", kVK_Delete, .command))
            #expect(await waitUntil { harness.model.form?.text != nil })
            try await Task.sleep(for: .milliseconds(50))
            #expect(try await harness.harness.store.list() == ["b", "a"])
        }
    }

    @Test func menusHideFromCaptureAsThePanelDoes() async throws {
        try await Harness.run { harness async throws in
            let menu = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: true)
            menu.isReleasedWhenClosed = false
            harness.menuWindows = [menu]
            try await harness.open(with: "a")
            harness.center.post(name: NSMenu.didBeginTrackingNotification, object: NSMenu())
            #expect(menu.sharingType == .none)
            // macOS uses the window again for other menus.
            harness.center.post(name: NSMenu.didEndTrackingNotification, object: nil)
            #expect(await waitUntil { menu.sharingType == .readOnly })
            harness.harness.settings.hidesFromCapture = false
            harness.center.post(name: NSMenu.didBeginTrackingNotification, object: NSMenu())
            #expect(menu.sharingType == .readOnly)
        }
    }
}
