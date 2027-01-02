import GaugeCore
import GaugeUI

// MARK: - Changes made in the menu bar

extension SettingsModel {
    /// Lets the menus and dropdowns of the menu bar items change what the Settings window does.
    func serveMenuBar() {
        controller.itemActions = MenuBarItemActions(
            hide: { [weak self] in self?.hide($0) },
            choose: { [weak self] in self?.setChoice($0, instanceID: $1) },
            editDropdown: { [weak self] in self?.open(.module($0, .dropdown)) },
            openSettingsPage: { [weak self] in self?.openPage($0) })
        controller.openTool = { [weak self] in self?.openPage(.tool($0)) }
    }

    /// Takes an instance, or the Combined item, out of the menu bar.
    private func hide(_ id: String) {
        if id == MenuBarInstanceID.combinedID {
            combined.setEnabled(false)
        } else {
            removeInstance(id)
        }
    }
}
