import HotkeyKit
import SwiftUI

/// A row that records the shortcut of a module's dropdown, or of something it does.
struct ModuleShortcutRow: View {
    let model: SettingsModel
    let title: LocalizedStringResource
    var detail: LocalizedStringResource?
    /// The shortcut's name; see ``DropdownHotkeys``.
    let name: String
    @Environment(DropdownHotkeys.self) private var hotkeys
    /// Made when the row appears and kept, so what it says about a refused shortcut stays.
    @State private var edit: HotkeyEditModel?

    var body: some View {
        // Until it is there, the row's title keeps its place.
        Group {
            if let edit {
                ShortcutRow(title: title, detail: detail, model: edit)
            } else {
                LabeledContent {
                } label: {
                    Text(title)
                }
            }
        }
        .onAppear { edit = hotkeys.editModel(name: name, refusalText: model.shortcutIsTaken) }
        // A tool's first keys are set when it is turned on, which the sidebar does beside its open page.
        .onChange(of: hotkeys.shortcutHotkeys[name]) { edit?.reload() }
    }
}

extension SettingsModel {
    /// Says that `hotkey` is what `owner`, another shortcut's name, uses.
    func shortcutIsTaken(_ hotkey: Hotkey, by owner: String) -> String {
        let keys = hotkey.displayText
        let title = moduleName(forHotkey: owner) ?? owner
        return owner.hasPrefix(DropdownHotkeys.dropdownPrefix)
            ? String(localized: "\(keys) already opens the \(title) dropdown.")
            : String(localized: "\(keys) is already the shortcut for \(title).")
    }
}
