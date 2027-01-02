import AppKit
import Carbon.HIToolbox
import GaugeTestSupport
import Testing

@testable import ClipboardFeature

/// Pins that what is typed in a dialog of the panel isn't lost when the user looks something up in another app.
@MainActor
@Suite(.showsNothing, .serialized, .survivesRunLoopStops) struct UnsavedChangesTests {
    typealias Harness = WindowHarness

    private func settle() async { for _ in 0..<50 { await Task.yield() } }

    /// Opens the dialog of `action` and waits until what it is about is there.
    private func open(_ action: PanelAction, _ harness: Harness) async throws -> DialogForm {
        await harness.model.perform(action)
        let form = try #require(harness.model.form)
        if action == .edit { try #require(await waitUntil { form.text != nil }) }
        return form
    }

    /// The user clicks in the app `pid`, which comes to the front.
    private func goTo(_ pid: pid_t, _ harness: Harness) async {
        harness.hasKeys = false
        harness.harness.mac.front = pid
        harness.center.post(name: NSWindow.didResignKeyNotification, object: nil)
        harness.workspace.post(name: NSWorkspace.didActivateApplicationNotification, object: nil)
        await settle()
    }

    /// The user clicks in the panel.
    private func comeBack(_ harness: Harness) throws {
        harness.hasKeys = true
        harness.center.post(name: NSWindow.didBecomeKeyNotification, object: try harness.panel)
    }

    private func isInField(_ harness: Harness) -> Bool {
        let editor = harness.controller.panel?.firstResponder as? NSText
        return editor != nil && !(editor?.delegate is NSSearchField)
    }

    // MARK: Staying open

    @Test(arguments: [PanelAction.edit, .rename, .newCollection])
    func withChangesItStaysOpen(_ action: PanelAction) async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "a")
            let form = try await open(action, harness)
            if action == .edit { form.text = "a changed" } else { form.name = "Trips" }
            await goTo(777, harness)
            #expect(harness.controller.isOpen && harness.model.form === form)
            // Something is copied there.
            try await harness.harness.store.save("found")
            #expect(await waitUntil { harness.harness.texts == ["found", "a"] })
            #expect(harness.model.form === form && (form.text ?? form.name) != "")
            // And another app after that.
            await goTo(778, harness)
            #expect(harness.controller.isOpen)
        }
    }

    @Test(arguments: [PanelAction.edit, .rename, .newCollection])
    func withoutChangesItCloses(_ action: PanelAction) async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "a")
            let form = try await open(action, harness)
            // Taken back, it is no change.
            if action == .edit { (form.text, form.text) = ("b", "a") } else { (form.name, form.name) = ("b", "") }
            await goTo(777, harness)
            #expect(!harness.controller.isOpen)
        }
    }

    @Test func aQuestionDoesntKeepItOpen() async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "a", "b")
            harness.model.selectAll()
            _ = try await open(.delete, harness)
            await goTo(777, harness)
            #expect(!harness.controller.isOpen && harness.model.clips.count == 2)
        }
    }

    @Test(arguments: [PanelAction.edit, .rename])
    func backInThePanelTheFieldHasTheKeyboard(_ action: PanelAction) async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "a")
            let form = try await open(action, harness)
            #expect(await waitUntil { self.isInField(harness) })
            try harness.press("x", kVK_ANSI_X)
            #expect(await waitUntil { form.hasChanges })
            await goTo(777, harness)
            // The click was beside the field.
            _ = try harness.panel.makeFirstResponder(nil)
            try comeBack(harness)
            #expect(await waitUntil { self.isInField(harness) })
            // It goes on where it was, and replaces nothing.
            try harness.press("y", kVK_ANSI_Y)
            #expect(await waitUntil { (action == .edit ? form.text : form.name) == (action == .edit ? "xya" : "xy") })
        }
    }

    /// The app in front is another one now, and gets what is pasted.
    @Test func afterTheDialogItPastesIntoTheAppInFront() async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "a")
            let form = try await open(.rename, harness)
            form.name = "Mine"
            await goTo(777, harness)
            try comeBack(harness)
            try harness.press("\r", kVK_Return)
            #expect(await waitUntil { harness.model.dialog == nil })
            await settle()
            #expect(harness.controller.isOpen && harness.model.app == 777)
            await goTo(778, harness)
            #expect(!harness.controller.isOpen)
        }
    }

    /// It was saved while the user was on the way to another app.
    @Test func savedWithoutTheKeyboardItCloses() async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "a")
            let form = try await open(.rename, harness)
            form.name = "Mine"
            await goTo(777, harness)
            await form.confirm()?.value
            #expect(await waitUntil { !harness.controller.isOpen })
        }
    }

    /// A click on Gauge's icon takes the keyboard away first. It mustn't close what stayed open for the changes.
    @Test func itsShortcutAndIconGiveTheKeyboardBack() async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "a")
            let form = try await open(.rename, harness)
            form.name = "Mine"
            await goTo(777, harness)
            let takings = harness.keyTakings
            harness.controller.iconClicked()
            #expect(harness.controller.isOpen && harness.keyTakings == takings + 1)
            harness.hasKeys = true
            harness.controller.toggle()
            #expect(!harness.controller.isOpen)
        }
    }

    // MARK: Closing with changes

    private enum End: CaseIterable { case lock, sleep, space, off }

    private func end(_ end: End, _ harness: Harness) {
        switch end {
        case .lock: harness.locks.post(name: PanelDesktop.locked, object: nil)
        case .sleep: harness.workspace.post(name: NSWorkspace.willSleepNotification, object: nil)
        case .space: harness.workspace.post(name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        // As the tool does when it is turned off.
        case .off: harness.controller.close()
        }
    }

    @Test(arguments: [0, 1, 2, 3])
    func whatWasTypedIsThereAgain(_ number: Int) async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "a", "b")
            try await open(.edit, harness).text = "b changed"
            end(End.allCases[number], harness)
            #expect(!harness.controller.isOpen && harness.model.form == nil)
            try await harness.open()
            // Only for that item.
            try harness.harness.select("a")
            let other = try await open(.edit, harness)
            #expect(other.text == "a" && !other.hasChanges)
            other.cancel()
            try harness.harness.select("b")
            let form = try await open(.edit, harness)
            #expect(form.text == "b changed" && form.hasChanges)
            #expect(try await harness.harness.store.list() == ["b", "a"])
            // And again, until it is saved.
            harness.controller.close()
            try await harness.open()
            let again = try await open(.edit, harness)
            #expect(again.text == "b changed")
            await again.confirm()?.value
            #expect(harness.harness.texts == ["b changed", "a"])
            #expect(try await !open(.edit, harness).hasChanges)
        }
    }

    @Test func canceledItIsForgotten() async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "a")
            try await open(.edit, harness).text = "b"
            harness.controller.close()
            try await harness.open()
            try await open(.edit, harness).cancel()
            #expect(try await open(.edit, harness).text == "a" && harness.model.drafts.isEmpty)
        }
    }

    /// Also while the panel is closed: nothing of what was deleted stays in memory.
    @Test func itGoesWithTheItemAndItsText() async throws {
        try await Harness.run { harness async throws in
            let store = harness.harness.store.store
            try await harness.open(with: "a", "b")
            let (first, second) = (try harness.harness.id("a"), try harness.harness.id("b"))
            for id in [first, second] {
                harness.model.select(id, extending: false, range: false)
                try await open(.edit, harness).text = "typed"
                harness.controller.close()
                try await harness.open()
            }
            harness.controller.close()
            // Another change leaves them.
            try await store.setPinned(true, [first])
            await settle()
            #expect(harness.model.drafts.count == 2)
            try await store.delete([first])
            #expect(await waitUntil { harness.model.drafts.count == 1 })
            _ = try await store.replaceText(second, with: "other")
            #expect(await waitUntil { harness.model.drafts.isEmpty })
            try await harness.open()
            #expect(try await open(.edit, harness).text == "other")
        }
    }

    @Test func itGoesWithTheWholeHistory() async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "a")
            try await open(.edit, harness).text = "typed"
            harness.controller.close()
            await settle()
            #expect(harness.model.drafts.count == 1)
            try await harness.harness.recorder.clearHistory()
            #expect(await waitUntil { harness.model.drafts.isEmpty })
        }
    }

    @Test func aHiddenItemHasToBeShownFirst() async throws {
        try await Harness.run { harness async throws in
            let secret = "sample-Token4f7A91c2"
            try await harness.harness.store.save(secret, isSecret: true)
            try await harness.open()
            await harness.model.perform(.showHidden)
            try await open(.edit, harness).text = secret + "x"
            harness.controller.close()
            try await harness.open()
            await harness.model.perform(.edit)
            #expect(harness.model.form == nil && harness.harness.requests.notices == [.hidden])
            await harness.model.perform(.showHidden)
            #expect(try await open(.edit, harness).text == secret + "x")
        }
    }

    /// A word that only the dialog has is in no file of the store.
    @Test func itIsNotOnTheDisk() async throws {
        try await Harness.run { harness async throws in
            try await harness.open(with: "a")
            try await open(.edit, harness).text = "onlytypedneversaved"
            harness.controller.close()
            await settle()
            let folder = harness.harness.store.directory
            for path in try FileManager.default.subpathsOfDirectory(atPath: folder.path) {
                guard let data = try? Data(contentsOf: folder.appending(path: path)) else { continue }
                #expect(data.range(of: Data("onlytypedneversaved".utf8)) == nil, "\(path)")
            }
        }
    }
}
