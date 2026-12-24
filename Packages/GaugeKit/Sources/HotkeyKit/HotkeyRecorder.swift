import KeyboardShortcuts
import SwiftUI

/// The field of a ``ShortcutRow``: click it, then press a shortcut.
///
/// It is the `KeyboardShortcuts` recorder bound to `model`, which saves what is recorded. The package beeps
/// at a shortcut without ⌘, ⌃ or ⌥ (Shift alone doesn't count; a function key such as F5 needs none), refuses
/// one Gauge's menus use, and warns, with an alert, about one macOS already uses (offering to use it anyway).
struct HotkeyRecorder: View {
    let model: HotkeyEditModel

    var body: some View {
        // The field keeps a refused shortcut in itself, so it must be updated after a refusal
        // although the hotkey didn't change.
        _ = model.refusal
        return KeyboardShortcuts.Recorder(
            shortcut: Binding(
                get: { model.hotkey?.shortcut }, set: { model.recordAndSave($0.map(Hotkey.init)) }))
    }
}
