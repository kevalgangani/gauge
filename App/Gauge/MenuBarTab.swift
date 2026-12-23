import GaugeUI
import SwiftUI

/// The Menu Bar tab of a module's page: its items, and what else the module has to say about them,
/// such as which disks can be one.
struct MenuBarTab: View {
    let model: SettingsModel
    let module: SettingsModel.Module

    var body: some View {
        Form {
            if !module.templates.isEmpty {
                ItemEditor(model: model, module: module) { itemID in
                    module.feature.settingsRows(in: .itemOptions(itemID: itemID))
                }
            }
            module.feature.settingsSections(in: .menuBar)
            // From modules that don't sort their settings into tabs yet.
            ForEach(module.templates) { entry in
                module.feature.settingsSections(for: entry.id)
            }
            if module.templates.isEmpty {
                module.feature.settingsPage?.content
            }
        }
        .formStyle(.grouped)
    }
}
