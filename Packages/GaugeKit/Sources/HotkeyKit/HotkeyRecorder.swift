import KeyboardShortcuts
import SwiftUI

/// The shortcut recorder of an Edit Hotkey sheet: click it, then press a shortcut.
///
/// It is the `KeyboardShortcuts` recorder bound to `model`'s draft, so recording saves and
/// registers nothing. The package beeps at a shortcut without ⌘, ⌃ or ⌥ (Shift alone
/// doesn't count; a function key such as F5 needs none), refuses one Gauge's menus use, and
/// warns, with an alert, about one macOS already uses (offering to use it anyway).
public struct HotkeyRecorder: View {
    private let model: HotkeyEditModel
    private let onRecord: @MainActor (Hotkey?) -> Void

    /// A recorder feeding `model`'s draft.
    public init(model: HotkeyEditModel) {
        self.init(model: model, onRecord: model.record)
    }

    /// A recorder showing `model`'s draft and handing what is recorded to `onRecord`.
    init(model: HotkeyEditModel, onRecord: @escaping @MainActor (Hotkey?) -> Void) {
        self.model = model
        self.onRecord = onRecord
    }

    /// The recorder field.
    public var body: some View {
        // The field keeps a refused shortcut in itself, so it must be updated after a refusal
        // although the draft didn't change.
        _ = model.refusal
        return KeyboardShortcuts.Recorder(
            shortcut: Binding(
                get: { model.draft?.shortcut },
                set: { onRecord($0.map(Hotkey.init)) }))
    }
}
