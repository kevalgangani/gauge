import AppKit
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
        return Field(model: model, draw: UUID())
    }

    /// The field's width: the package's own 130 points, or what `placeholder` needs in some languages.
    static func width(for placeholder: String, font: NSFont) -> CGFloat {
        let text = (placeholder as NSString).size(withAttributes: [.font: font]).width
        return max(130, text.rounded(.up) + 24)
    }

    /// The package's field, in a view of our own: its SwiftUI one can't be made wider.
    private struct Field: NSViewRepresentable {
        let model: HotkeyEditModel
        /// Not read: a new one with each drawing, so that each drawing updates the field.
        let draw: UUID

        func makeNSView(context: Context) -> KeyboardShortcuts.RecorderCocoa {
            KeyboardShortcuts.RecorderCocoa(shortcut: model.hotkey?.shortcut) { [model] in
                model.recordAndSave($0.map(Hotkey.init))
            }
        }

        func updateNSView(_ field: KeyboardShortcuts.RecorderCocoa, context: Context) {
            if field.shortcut != model.hotkey?.shortcut { field.shortcut = model.hotkey?.shortcut }
        }

        func sizeThatFits(
            _ proposal: ProposedViewSize, nsView field: KeyboardShortcuts.RecorderCocoa, context: Context
        ) -> CGSize? {
            let font = field.font ?? .systemFont(ofSize: NSFont.systemFontSize)
            return CGSize(
                width: HotkeyRecorder.width(for: field.placeholderString ?? "", font: font),
                height: field.intrinsicContentSize.height)
        }
    }
}
