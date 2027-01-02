import Carbon.HIToolbox
import Foundation
import HotkeyKit
import Observation

/// The keys that Clipboard's shortcuts have from the start. They are set when it is turned on for the first
/// time and not before, so that nobody who doesn't use it loses keys to it. From then on they are the user's,
/// to change or to remove.
@MainActor
enum DefaultToolHotkeys {
    /// Saved once the keys were set.
    private static let wereSetKey = "clipboard.keysWereSet"

    private static let hotkeys = [
        ("clipboard.show", Hotkey(carbonKeyCode: kVK_ANSI_V, carbonModifiers: cmdKey | shiftKey)),
        // Other apps have ⌃⌘V from the start too, and then both would paste.
        (
            "clipboard.pasteNext",
            Hotkey(carbonKeyCode: kVK_ANSI_V, carbonModifiers: cmdKey | optionKey | controlKey)
        ),
    ]

    /// Sets the keys in `store`, the first time only. A shortcut that has keys already keeps them, and one whose
    /// keys belong to another of `names` or are among `inUse`, those of the App Switcher, gets none.
    static func setOnce(store: any HotkeyStoring, defaults: UserDefaults, names: [String], inUse: [Hotkey]) {
        guard !defaults.bool(forKey: wereSetKey) else { return }
        defaults.set(true, forKey: wereSetKey)
        for (name, hotkey) in hotkeys where store.hotkey(named: name) == nil && !inUse.contains(hotkey) {
            let owner = Hotkey.owner(of: hotkey, among: names, except: name) { store.hotkey(named: $0) }
            if owner == nil { store.setHotkey(hotkey, named: name) }
        }
    }

    /// Runs `run` once: now if `isOn`, or as soon as it is. What `isOn` reads has to be observable.
    static func whenOn(_ isOn: @escaping @MainActor () -> Bool, run: @escaping @MainActor () -> Void) {
        guard !isOn() else { return run() }
        withObservationTracking {
            _ = isOn()
        } onChange: {
            // It has its new value only after this.
            Task { @MainActor in whenOn(isOn, run: run) }
        }
    }
}
