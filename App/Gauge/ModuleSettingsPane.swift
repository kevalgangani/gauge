import GaugeCore
import GaugeUI
import HotkeyKit
import SwiftUI

/// One module's page: its header, the Menu Bar Items it shows and can show, then the
/// options of each of its items and of the feature itself.
struct ModuleSettingsPane: View {
    let model: SettingsModel
    let module: SettingsModel.Module

    /// The Edit Dropdown sheet's draft while the sheet is open.
    @State private var dropdownEdit: EditDropdownModel?
    /// The Edit Hotkey sheet's draft while the sheet is open.
    @State private var hotkeyEdit: HotkeyEditModel?
    @Environment(DropdownHotkeys.self) private var hotkeys

    private var templates: [SettingsModel.Entry] { module.templates }

    var body: some View {
        Form {
            Section {
                SettingsPageHeader(appearance: .module(module.feature))
            }
            if !templates.isEmpty {
                ItemEditor(model: model, module: module)
                Section {
                    moduleActions
                }
            }
            options
        }
        .formStyle(.grouped)
    }

    /// Buttons acting on the whole module, below its items: Edit Dropdown, when the
    /// module's dropdown has sections, and Edit Hotkey.
    private var moduleActions: some View {
        HStack {
            Spacer()
            if let customization = module.feature.dropdownCustomization, !customization.sections.isEmpty {
                Button("Edit Dropdown") {
                    dropdownEdit = EditDropdownModel(customization: customization)
                }
                .help(Text("Choose the dropdown's sections, colours and apps."))
            }
            Button("Edit Hotkey") {
                hotkeyEdit = hotkeys.editModel(for: module.id)
            }
            .help(Text("Choose a shortcut that opens this module's dropdown from any app."))
        }
        .sheet(item: $dropdownEdit) { edit in
            EditDropdownSheet(moduleName: type(of: module.feature).displayName, model: edit)
        }
        .sheet(item: $hotkeyEdit) { edit in
            EditHotkeySheet(
                moduleName: type(of: module.feature).displayName, model: edit,
                moduleNameForHotkey: model.moduleName(forHotkey:))
        }
    }

    /// Each item's options (under its name when the module has several), the feature's
    /// own sections, and the feature's own page when none of its items has one.
    @ViewBuilder private var options: some View {
        ForEach(Array(templates.enumerated()), id: \.element.id) { index, entry in
            ItemOptionsSection(
                model: model, entry: entry, isFirst: index == 0, showsItemTitle: templates.count > 1)
            if let sections = module.feature.settingsSections(for: entry.id) {
                sections
            }
        }
        if templates.isEmpty, let page = module.feature.settingsPage {
            page.content
        }
    }
}

/// An item's part of its module's Options: its red warning, then its feature's dropdown rows.
private struct ItemOptionsSection: View {
    let model: SettingsModel
    let entry: SettingsModel.Entry
    /// Whether this is the module's first Options section, which carries the group's title.
    let isFirst: Bool
    /// Whether the section names its item, in a module with several.
    let showsItemTitle: Bool

    var body: some View {
        let settingsView = entry.feature.settingsView(for: entry.id)
        if entry.item.warningRule != nil || settingsView != nil {
            Section {
                if let rule = entry.item.warningRule {
                    ItemWarningRow(model: model, item: entry.item, rule: rule)
                }
                if let settingsView {
                    settingsView
                }
            } header: {
                VStack(alignment: .leading, spacing: 2) {
                    if isFirst || !showsItemTitle {
                        Text("Options")
                    }
                    if showsItemTitle {
                        Text(entry.item.title)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
}
