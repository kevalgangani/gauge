import GaugeCore
import GaugeUI
import HotkeyKit
import SwiftUI

/// General → Hotkeys: every module on this Mac, then Combined, with the shortcut that opens
/// its dropdown, or None, and Edit… for the same sheet as on its page.
struct HotkeysSettingsSection: View {
    let model: SettingsModel
    @Environment(DropdownHotkeys.self) private var hotkeys
    /// The open Edit Hotkey sheet: the dropdown it edits and its draft.
    @State private var edit: Edit?

    /// What the Edit Hotkey sheet needs, in one item. The name must travel with the draft:
    /// a separate `@State` read only inside the sheet's content isn't tracked by the body,
    /// so the content saw it as nil and drew an empty sheet with no way to close it.
    struct Edit: Identifiable {
        let name: LocalizedStringResource
        let model: HotkeyEditModel
        var id: HotkeyEditModel.ID { model.id }
    }

    var body: some View {
        Section {
            ForEach(model.modulesWithHotkeyRow(hotkeys)) { module in
                row(name: module.name, shortcut: hotkeys.hotkeys[module.id]) {
                    edit = Edit(name: module.name, model: hotkeys.editModel(for: module.id))
                }
            }
            row(name: Self.combinedName, shortcut: hotkeys.combinedHotkey) {
                edit = Edit(name: Self.combinedName, model: hotkeys.combinedEditModel())
            }
            ForEach(hotkeys.shortcuts) { shortcut in
                row(name: shortcut.title, shortcut: hotkeys.shortcutHotkeys[shortcut.id]) {
                    edit = Edit(name: shortcut.title, model: hotkeys.editModel(forShortcut: shortcut))
                }
            }
        } header: {
            Text("Hotkeys")
        } footer: {
            Text("Press a module's shortcut anywhere to open or close its dropdown. The others work anywhere too.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .sheet(item: $edit) { edit in
            EditHotkeySheet(
                moduleName: edit.name, model: edit.model, moduleNameForHotkey: model.moduleName(forHotkey:))
        }
    }

    static let combinedName: LocalizedStringResource = "Combined"

    private func row(name: LocalizedStringResource, shortcut: Hotkey?, edit: @escaping () -> Void) -> some View {
        LabeledContent {
            HStack {
                Group {
                    if let shortcut {
                        Text(verbatim: shortcut.displayText)
                    } else {
                        Text("None")
                    }
                }
                .foregroundStyle(.secondary)
                Button("Edit", action: edit)
                    .accessibilityLabel(Text("Edit \(String(localized: name)) Hotkey"))
                    .centeredInFormRow()
            }
        } label: {
            Text(name)
        }
        .accessibilityElement(children: .contain)
    }
}
