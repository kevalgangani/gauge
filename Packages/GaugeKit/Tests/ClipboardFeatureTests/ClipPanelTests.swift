import AppKit
import Carbon.HIToolbox
import GaugeTestSupport
import Testing

@testable import ClipboardFeature

/// Pins the panel's window: how it opens, and which keys it takes. It never shows, and never has the keyboard.
@MainActor
@Suite(.showsNothing, .survivesRunLoopStops) struct ClipPanelTests {
    typealias Harness = WindowHarness

    // MARK: The window

    @Test func itTakesKeysWithoutActivatingGauge() {
        let panel = ClipPanel()
        #expect(panel.styleMask.contains(.nonactivatingPanel) && panel.canBecomeKey && !panel.canBecomeMain)
        #expect(panel.level == .popUpMenu && !panel.hidesOnDeactivate)
        #expect(panel.collectionBehavior.contains([.canJoinAllSpaces, .fullScreenAuxiliary]))
    }

    @Test func itHidesFromCaptureAsSet() async throws {
        try await Harness.run { harness async throws in
            try await harness.open()
            let panel = try harness.panel
            #expect(panel.sharingType == .none)
            harness.harness.settings.hidesFromCapture = false
            #expect(await waitUntil { panel.sharingType == .readOnly })
            harness.harness.settings.hidesFromCapture = true
            #expect(await waitUntil { panel.sharingType == .none })
        }
    }

    // MARK: Opening

    @Test func itOpensWithTheListOnTheScreenWithThePointer() async throws {
        try await Harness.run { harness async throws in
            harness.pointer = Harness.second
            try await harness.open(with: "a", "b")
            #expect(harness.controller.isOpen && harness.model.isOpen)
            #expect(harness.harness.texts == ["b", "a"])
            #expect(harness.model.app == PanelHarness.app)
            #expect(try harness.panel.frame == PanelPlacement.frame(in: Harness.second.visible))
            #expect(try harness.panel.alphaValue == 1)
            harness.controller.close()
            harness.pointer = Harness.first
            try await harness.open()
            #expect(try harness.panel.frame == PanelPlacement.frame(in: Harness.first.visible))
        }
    }

    /// As from its Settings window: nothing can be pasted there.
    @Test func openedFromGaugeThereIsNoAppToPasteInto() async throws {
        try await Harness.run { harness async throws in
            harness.harness.mac.front = getpid()
            try await harness.open()
            #expect(harness.model.app == nil)
        }
    }

    @Test func theSameKeysCloseIt() async throws {
        try await Harness.run { harness async throws in
            harness.controller.toggle()
            #expect(harness.controller.isOpen)
            harness.controller.toggle()
            #expect(!harness.controller.isOpen && !harness.model.isOpen)
        }
    }

    @Test func closedWhileItsListIsReadItStaysClosed() async throws {
        try await Harness.run { harness async throws in
            harness.controller.toggle()
            harness.controller.toggle()
            for _ in 0..<50 { await Task.yield() }
            #expect(!harness.model.isOpen)
            let busy = await harness.harness.keepStoreBusy()
            harness.controller.toggle()
            #expect(await waitUntil { harness.model.isOpen })
            harness.controller.toggle()
            harness.harness.store.letGo()
            try await busy.value
            #expect(try await harness.harness.store.list() == ["busy"])
            #expect(!harness.controller.isOpen && !harness.model.isOpen)
            try await harness.open()
            #expect(harness.harness.texts == ["busy"])
        }
    }

    @Test func aHistoryThatCannotBeReadOpensItToo() async throws {
        try await Harness.run { harness async throws in
            let file = harness.harness.store.parent.appending(path: "file")
            try Data().write(to: file)
            let (recorder, settings) = (harness.harness.recorder, harness.harness.settings)
            let model = PanelModel(
                store: ClipStore(directory: file.appending(path: "Clipboard")), recorder: recorder,
                paster: harness.model.paster, settings: settings, openURL: { _ in })
            let controller = ClipPanelController(model: model, desktop: harness.desktop)
            controller.open()
            #expect(await waitUntil { model.hasLoaded })
            #expect(model.problem == .loading)
            controller.close()
        }
    }

    // MARK: Keys

    @Test func itsKeysActOnTheList() async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "a", "b", "c")
            try harness.press("\u{F701}", kVK_DownArrow, [.function, .numericPad])
            #expect(harness.harness.selected == ["b"])
            #expect(try harness.press("a", kVK_ANSI_A, .command))
            #expect(harness.harness.selected == ["c", "b", "a"])
            var menus = 0
            harness.controller.showMenu = { menus += 1 }
            #expect(try harness.press("k", kVK_ANSI_K, .command) && menus == 1)
            #expect(try harness.press("c", kVK_ANSI_C, .command))
            #expect(await waitUntil { harness.harness.written == ["c\nb\na"] })
            try harness.press("\u{1B}", kVK_Escape)
            #expect(!harness.controller.isOpen && !harness.model.isOpen)
        }
    }

    /// ⌘V goes where the keyboard is, so it has to be gone from here by then.
    @Test func itIsClosedBeforeItPastes() async throws {
        try await Harness.run { harness async throws in
            let mac = harness.harness.mac
            mac.hasKeyWindow = true
            let close = harness.model.closePanel
            harness.model.closePanel = {
                close()
                mac.hasKeyWindow = harness.controller.isOpen
            }
            try await harness.open(with: "a", "b")
            #expect(try harness.press("2", kVK_ANSI_2, .command))
            #expect(await waitUntil { mac.log.contains("press") })
            #expect(harness.harness.written == ["a"] && !harness.controller.isOpen)
        }
    }

    /// Held for too long, a key mustn't delete one after the other.
    @Test func aKeyThatIsHeldOnlyMoves() async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "a", "b", "c")
            try harness.press("\u{F701}", kVK_DownArrow, [.function, .numericPad], isARepeat: true)
            #expect(harness.harness.selected == ["b"])
            #expect(try harness.press("p", kVK_ANSI_P, .command, isARepeat: true))
            for _ in 0..<50 { await Task.yield() }
            #expect(harness.model.clips.allSatisfy { !$0.isPinned })
        }
    }

    /// The editor of a search field, in which an input method can write.
    func edit(_ text: String, in panel: ClipPanel) throws -> NSTextView {
        let editor = NSTextView(frame: CGRect(x: 0, y: 0, width: 100, height: 20))
        try #require(panel.contentView).addSubview(editor)
        editor.string = text
        #expect(panel.makeFirstResponder(editor))
        return editor
    }

    @Test func whileAnInputMethodWritesItGetsTheKeys() async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "a", "b")
            let editor = try edit("", in: harness.panel)
            let all = NSRange(location: NSNotFound, length: 0)
            editor.setMarkedText("か", selectedRange: NSRange(location: 1, length: 0), replacementRange: all)
            #expect(editor.hasMarkedText())
            try harness.press("\u{F701}", kVK_DownArrow, [.function, .numericPad])
            #expect(try !harness.press("a", kVK_ANSI_A, .command))
            #expect(harness.harness.selected == ["b"])
            editor.unmarkText()
            try harness.press("\u{F701}", kVK_DownArrow, [.function, .numericPad])
            #expect(harness.harness.selected == ["a"])
        }
    }

    @Test func textSelectedInTheSearchIsWhatIsCopied() async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "a")
            let editor = try edit("word", in: harness.panel)
            editor.setSelectedRange(NSRange(location: 0, length: 4))
            #expect(try !harness.press("c", kVK_ANSI_C, .command))
            editor.setSelectedRange(NSRange(location: 4, length: 0))
            #expect(try harness.press("c", kVK_ANSI_C, .command))
            #expect(await waitUntil { harness.harness.written == ["a"] })
        }
    }

    /// Its fields and buttons need them.
    @Test func aDialogGetsTheKeys() async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "a", "b")
            harness.model.dialog = .delete(harness.model.selection)
            try harness.press("\u{F701}", kVK_DownArrow, [.function, .numericPad])
            try harness.press("\u{1B}", kVK_Escape)
            #expect(harness.harness.selected == ["b"] && harness.controller.isOpen)
        }
    }

    /// What was selected when the key was pressed, and not what is by the time it is deleted.
    @Test func deleteIsForWhatIsSelectedThen() async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "a", "b", "c")
            #expect(try harness.press("\u{7F}", kVK_Delete, .command))
            try harness.press("\u{F701}", kVK_DownArrow, [.function, .numericPad])
            #expect(await waitUntil { harness.harness.texts == ["b", "a"] })
            #expect(try await harness.harness.store.list() == ["b", "a"])
        }
    }

    // MARK: Finder

    @Test func itMakesRoomForFinder() async throws {
        try await Harness.run { harness async throws in
            try await harness.open()
            let file = URL(filePath: "/tmp/a.txt")
            harness.model.showInFinder([file])
            #expect(harness.shownInFinder == [file] && !harness.controller.isOpen)
        }
    }

    @Test func itMakesRoomForTheBrowser() async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "https://example.com/a")
            await harness.model.perform(.openLink)
            #expect(harness.opened == [URL(string: "https://example.com/a")])
            #expect(!harness.controller.isOpen)
        }
    }
}
