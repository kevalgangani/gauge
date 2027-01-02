import AppKit
import Carbon.HIToolbox
import GaugeTestSupport
import Testing

@testable import ClipboardFeature

/// Keys that come before the list or the search field is there, and those with Command.
extension ClipPanelTests {
    /// Nothing typed right after the shortcut may land in the app in front.
    @Test func itTakesTheKeyboardAtOnce() async throws {
        try await Harness.run { harness async throws in
            try await harness.harness.store.save("a")
            harness.controller.open()
            // In the same turn, and the list isn't there yet.
            #expect(harness.keyTakings == 1 && harness.model.isOpen && !harness.model.hasLoaded)
            #expect(try harness.panel.frame == PanelPlacement.frame(in: Harness.first.visible))
            harness.model.search = "a"
            #expect(await waitUntil { harness.model.hasLoaded })
            #expect(harness.model.search == "a" && harness.harness.texts == ["a"])
            harness.controller.close()
            harness.controller.open()
            #expect(harness.model.search.isEmpty && harness.model.clips.isEmpty && !harness.model.hasLoaded)
        }
    }

    @Test func keysPressedBeforeTheListActOnIt() async throws {
        try await Harness.run { harness async throws in
            for text in ["a", "b", "c"] { try await harness.harness.store.save(text) }
            harness.controller.open()
            try harness.press("\u{F701}", kVK_DownArrow, [.function, .numericPad])
            try harness.press("\r", kVK_Return)
            #expect(harness.harness.mac.log.isEmpty)
            #expect(await waitUntil { harness.harness.mac.log.contains("write") })
            #expect(harness.harness.written == ["b"] && harness.model.app == PanelHarness.app)
            harness.controller.open()
            #expect(try harness.press("a", kVK_ANSI_A, .command))
            #expect(try harness.press("c", kVK_ANSI_C, .command))
            #expect(await waitUntil { harness.harness.written.count == 2 })
            // "b" may not have been moved to the front yet.
            #expect(["b\nc\na", "c\nb\na"].contains(harness.harness.written.last))
        }
    }

    /// The search field gets the focus a moment after the window is there.
    @Test func whatIsTypedBeforeTheSearchFieldIsReadyIsntLost() async throws {
        try await Harness.run { harness async throws in
            harness.controller.open()
            #expect(try harness.panel.makeFirstResponder(nil))
            let now = harness.uptime
            try harness.press("h", kVK_ANSI_H, at: now)
            try harness.press("i", kVK_ANSI_I, at: now)
            let field = NSTextField(frame: CGRect(x: 0, y: 0, width: 100, height: 20))
            try #require(harness.panel.contentView).addSubview(field)
            #expect(try harness.panel.makeFirstResponder(field))
            #expect(await waitUntil { field.currentEditor()?.string == "hi" })
        }
    }

    /// Return is for what was typed before it, so it waits with that. Escape doesn't.
    @Test func keysKeepTheirOrder() async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "a", "b")
            #expect(try harness.panel.makeFirstResponder(nil))
            let now = harness.uptime
            try harness.press("h", kVK_ANSI_H, at: now)
            try harness.press("\u{F701}", kVK_DownArrow, [.function, .numericPad], at: now)
            #expect(harness.harness.selected == ["b"])
            // Nothing took them for too long: this one is acted on.
            try harness.press("\u{F701}", kVK_DownArrow, [.function, .numericPad], at: now + 5)
            #expect(harness.harness.selected == ["a"])
            try harness.press("h", kVK_ANSI_H, at: now)
            try harness.press("\u{1B}", kVK_Escape, at: now)
            #expect(!harness.controller.isOpen)
        }
    }

    // MARK: Keys with Command

    /// What has the focus in the panel.
    enum Focus: CaseIterable { case nothing, button, buttonInDialog }

    /// A key that nobody handles comes back to the window, which mustn't hand it out again and again.
    @Test(arguments: Focus.allCases)
    func aKeyNobodyHandlesEndsThere(_ focus: Focus) async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "a")
            harness.model.search = "word"
            if focus != .nothing {
                let button = NSButton(title: "Button", target: nil, action: nil)
                try #require(harness.panel.contentView).addSubview(button)
                // A button takes the focus only with Keyboard Navigation on.
                #expect(try harness.panel.makeFirstResponder(FocusedView.added(to: button)))
            }
            if focus == .buttonInDialog { harness.model.dialog = .delete(harness.model.selection) }
            let keys = [
                kVK_LeftArrow, kVK_RightArrow, kVK_UpArrow, kVK_DownArrow, kVK_Home, kVK_End, kVK_Delete,
                kVK_ForwardDelete,
            ]
            for key in keys {
                for modifiers: NSEvent.ModifierFlags in [.command, [.command, .shift]] {
                    #expect(try harness.press("\u{F70F}", key, modifiers))
                }
                // Also when it comes by the other way.
                try harness.send("\u{F70F}", key, .command)
            }
            try harness.send("\u{F70F}", kVK_F13, [])
            try harness.send("\u{F70F}", kVK_F13, .command)
            try harness.send("c", kVK_ANSI_C, .control)
            #expect(harness.controller.isOpen && harness.model.search == "word")
        }
    }

    /// An editor leaves some keys to the window too.
    @Test func aKeyTheSearchDoesntHandleEndsThere() async throws {
        try await Harness.run { harness async throws in
            try await harness.open()
            harness.model.search = "word"
            let editor = Deaf(frame: CGRect(x: 0, y: 0, width: 100, height: 20))
            try #require(harness.panel.contentView).addSubview(editor)
            #expect(try harness.panel.makeFirstResponder(editor))
            #expect(try harness.press("\u{F702}", kVK_LeftArrow, .command))
            try harness.send("\u{F702}", kVK_LeftArrow, .command)
            try harness.send("\u{F702}", kVK_LeftArrow, .option)
            #expect(editor.keys == 3)
        }
    }

    /// Hands each key on, as a view does that has no use for it.
    private final class Deaf: NSTextView {
        private(set) var keys = 0
        override func keyDown(with event: NSEvent) {
            keys += 1
            nextResponder?.keyDown(with: event)
        }
    }

    private final class FocusedView: NSView {
        override var acceptsFirstResponder: Bool { true }

        static func added(to view: NSView) -> FocusedView {
            let focused = FocusedView(frame: view.bounds)
            view.addSubview(focused)
            return focused
        }
    }

    /// The menu bar shows another app's menus, so Gauge mustn't quit or hide.
    @Test(arguments: [("q", kVK_ANSI_Q), ("h", kVK_ANSI_H), ("m", kVK_ANSI_M), ("n", kVK_ANSI_N), ("s", kVK_ANSI_S)])
    func otherKeysWithCommandDoNothing(_ key: String, _ code: Int) async throws {
        try await Harness.run { harness async throws in
            try await harness.open()
            #expect(try harness.press(key, code, .command))
            #expect(try harness.press(key, code, [.command, .option]))
            #expect(harness.controller.isOpen)
        }
    }

    /// By the letter, which is elsewhere on other layouts.
    @Test func editingKeysReachTheMenu() async throws {
        try await Harness.run { harness async throws in
            try await harness.open()
            harness.model.search = "word"
            let editor = try edit("word", in: harness.panel)
            editor.setSelectedRange(NSRange(location: 0, length: 4))
            for key in ["x", "c", "v", "a", "z", ","] {
                #expect(try !harness.press(key, kVK_ANSI_Q, .command), "\(key)")
            }
            #expect(try !harness.press("z", kVK_ANSI_Z, [.command, .shift]))
            #expect(try harness.press("x", kVK_ANSI_X, [.command, .shift]))
        }
    }

    @Test func keysThatMoveOrDeleteInTheSearchReachIt() async throws {
        try await Harness.run { harness async throws in
            try await harness.open()
            harness.model.search = "word"
            let editor = try edit("word", in: harness.panel)
            editor.setSelectedRange(NSRange(location: 4, length: 0))
            #expect(try harness.press("\u{F702}", kVK_LeftArrow, [.command, .function, .numericPad]))
            #expect(editor.selectedRange().location == 0)
            editor.setSelectedRange(NSRange(location: 4, length: 0))
            #expect(try harness.press("\u{7F}", kVK_Delete, .command))
            #expect(editor.string.isEmpty)
        }
    }

    @Test func commandWClosesIt() async throws {
        try await Harness.run { harness async throws in
            try await harness.open()
            #expect(try harness.press("w", kVK_ANSI_Z, .command))
            #expect(!harness.controller.isOpen)
        }
    }
}
