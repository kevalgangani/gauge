import GaugeCore
import GaugeUI
import SwiftUI

/// One module's page, at the tab that is open. The tabs themselves are in the window's toolbar.
struct ModuleSettingsPane: View {
    let model: SettingsModel
    let module: SettingsModel.Module

    var body: some View {
        switch model.openTab(of: module) {
        case .menuBar:
            MenuBarTab(model: model, module: module)
        case .dropdown:
            if let customization = module.feature.dropdownCustomization {
                DropdownTab(model: model, module: module, customization: customization)
            }
        case .alerts:
            AlertsTab(model: model, module: module)
        case .options:
            OptionsTab(model: model, module: module)
        }
    }
}

/// The Options tab of a module's page: what doesn't belong in the other tabs, and the shortcuts of
/// what the module can do.
struct OptionsTab: View {
    let model: SettingsModel
    let module: SettingsModel.Module

    var body: some View {
        Form {
            module.feature.settingsSections(in: .options)
            if let rows = model.optionRows(of: module) {
                Section { rows }
            }
            shortcuts
        }
        .formStyle(.grouped)
    }

    /// Whether `feature` has rows only for shortcuts it really has. One that answers for any id shows
    /// the same rows below each of them.
    static func answersOnlyForItsShortcuts(_ feature: any Feature) -> Bool {
        let taken = feature.shortcuts.map(\.id).joined(separator: " ")
        return feature.settingsRows(in: .shortcut(id: taken + " none")) == nil
    }

    private var featureShortcuts: [FeatureShortcut] {
        // not a text: for who builds the app.
        assert(Self.answersOnlyForItsShortcuts(module.feature), "\(module.id) has rows for a shortcut there isn't")
        return module.feature.shortcuts
    }

    @ViewBuilder private var shortcuts: some View {
        let opensDropdown = !model.hasDropdownTab(module)
        if opensDropdown || !module.feature.shortcuts.isEmpty {
            Section("Shortcuts") {
                ForEach(featureShortcuts) { shortcut in
                    ModuleShortcutRow(model: model, title: shortcut.title, name: shortcut.id)
                    module.feature.settingsRows(in: .shortcut(id: shortcut.id))
                }
                if opensDropdown {
                    ModuleShortcutRow(
                        model: model, title: "Open its dropdown", name: DropdownHotkeys.name(for: module.id))
                }
            }
        }
    }
}
