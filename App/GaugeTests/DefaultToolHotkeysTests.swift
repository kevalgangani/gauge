import Carbon.HIToolbox
import GaugeTestSupport
import GaugeUI
import HotkeyKit
import Testing

@testable import Gauge

/// Pins the keys Clipboard gets when it is turned on for the first time, and never again.
@MainActor
@Suite(.showsNothing) struct DefaultToolHotkeysTests {
    private let store = MemoryHotkeyStore()
    private let defaults = TestDefaults().defaults
    private let names = ["dropdown.cpu", "copyText.area", "clipboard.show", "clipboard.pasteNext"]
    private let showKeys = Hotkey(carbonKeyCode: 9, carbonModifiers: cmdKey | shiftKey)
    private let pasteNextKeys = Hotkey(carbonKeyCode: 9, carbonModifiers: cmdKey | optionKey | controlKey)

    private func set(inUse: [Hotkey] = []) {
        DefaultToolHotkeys.setOnce(store: store, defaults: defaults, names: names, inUse: inUse)
    }

    @Test func firstTurningOnSetsBothKeys() {
        set()
        #expect(store.hotkey(named: "clipboard.show") == showKeys)
        #expect(store.hotkey(named: "clipboard.pasteNext") == pasteNextKeys)
        #expect(defaults.bool(forKey: "clipboard.keysWereSet"))
    }

    @Test func aKeyAnotherShortcutHasIsLeftOut() {
        store.setHotkey(showKeys, named: "copyText.area")
        set()
        #expect(store.hotkey(named: "clipboard.show") == nil)
        #expect(store.hotkey(named: "clipboard.pasteNext") == pasteNextKeys)
        // Not later either, when the keys are free: by then they would come as a surprise.
        store.setHotkey(nil, named: "copyText.area")
        set()
        #expect(store.hotkey(named: "clipboard.show") == nil)
    }

    /// The App Switcher keeps its keys in its own settings, and sees them before any shortcut does.
    @Test func aKeyOfTheAppSwitcherIsLeftOut() {
        set(inUse: [showKeys])
        #expect(store.hotkey(named: "clipboard.show") == nil)
        #expect(store.hotkey(named: "clipboard.pasteNext") == pasteNextKeys)
    }

    @Test func removedKeysStayRemoved() {
        set()
        store.setHotkey(nil, named: "clipboard.show")
        store.setHotkey(nil, named: "clipboard.pasteNext")
        set()
        #expect(store.hotkey(named: "clipboard.show") == nil)
        #expect(store.hotkey(named: "clipboard.pasteNext") == nil)
    }

    /// Paste Next began as ⌃⌘V. Whoever got that keeps it.
    @Test func theFirstKeysOfEarlierStay() {
        let earlier = Hotkey(carbonKeyCode: 9, carbonModifiers: cmdKey | controlKey)
        store.setHotkey(earlier, named: "clipboard.pasteNext")
        defaults.set(true, forKey: "clipboard.keysWereSet")
        set()
        #expect(store.hotkey(named: "clipboard.pasteNext") == earlier)
        #expect(store.hotkey(named: "clipboard.show") == nil)
    }

    /// Edit Shortcuts in General records them while the tool is still off.
    @Test func keysRecordedBeforeAreKept() {
        let own = Hotkey(carbonKeyCode: 8, carbonModifiers: cmdKey | optionKey)
        store.setHotkey(own, named: "clipboard.show")
        set()
        #expect(store.hotkey(named: "clipboard.show") == own)
        #expect(store.hotkey(named: "clipboard.pasteNext") == pasteNextKeys)
    }

    /// As on Clipboard's page: neither of its shortcuts takes the keys of the other, or of another tool.
    @Test func keysThatAreTakenAreRefused() {
        set()
        let (model, area) = (AppDelegate().settingsModel, Hotkey(carbonKeyCode: 8, carbonModifiers: cmdKey | shiftKey))
        store.setHotkey(area, named: "copyText.area")
        let hotkeys = DropdownHotkeys(
            featureIDs: [], shortcuts: model.toolShortcuts.map { FeatureShortcut(id: $0.id, title: "") {} },
            store: store, setActions: { _ in })
        let taken = [
            ("clipboard.show", pasteNextKeys, "Clipboard: Paste Next from Queue"),
            ("clipboard.pasteNext", area, "Copy Text"),
            ("clipboard.pasteNext", showKeys, "Clipboard: Show History"),
        ]
        for (name, keys, owner) in taken {
            let edit = hotkeys.editModel(name: name, refusalText: model.shortcutIsTaken)
            edit.recordAndSave(keys)
            #expect(edit.refusal == "\(keys.displayText) is already the shortcut for \(owner).")
        }
        #expect(store.hotkey(named: "clipboard.show") == showKeys)
        #expect(store.hotkey(named: "clipboard.pasteNext") == pasteNextKeys)
    }

    @Test func theyAreSetAsSoonAsTheToolIsOn() async {
        let tool = PlainTool()
        tool.isEnabled = false
        var runs = 0
        DefaultToolHotkeys.whenOn({ tool.isEnabled }, run: { runs += 1 })
        #expect(runs == 0)
        tool.isEnabled = true
        #expect(await waitUntil { runs == 1 })
        // One that is on already, as at a later launch.
        DefaultToolHotkeys.whenOn({ tool.isEnabled }, run: { runs += 1 })
        #expect(runs == 2)
    }
}
