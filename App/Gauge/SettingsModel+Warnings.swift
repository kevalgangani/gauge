import GaugeUI

// MARK: - Warnings and alerts

extension SettingsModel {
    /// `item`'s own options, which hold the warning every instance of it shares.
    func options(_ item: MenuBarItem) -> MenuBarOptions {
        itemOptions[item.id] ?? item.options(in: settings)
    }

    /// Turns `item`'s red warning on or off, for all its instances.
    func setWarningEnabled(_ isOn: Bool, _ item: MenuBarItem) {
        settings.setWarningEnabled(isOn, itemID: item.warningSettingsID)
        apply()
    }

    /// Changes the value at which `item` turns red. The value is saved and the Settings
    /// previews update at once; pass `updatesMenuBar: false` while a slider is being
    /// dragged and call `updateMenuBar()` when the drag ends.
    func setWarningThreshold(_ threshold: Double, _ item: MenuBarItem, updatesMenuBar: Bool = true) {
        settings.setWarningThreshold(threshold, itemID: item.warningSettingsID)
        apply(updatesMenuBar: updatesMenuBar)
    }

    /// Whether the user is notified when `item` stays past its limit.
    func isAlertOn(_ item: MenuBarItem) -> Bool {
        alertItemIDs.contains(item.id)
    }

    /// Turns `item`'s alert on or off. On, its module keeps running with nothing in the menu bar.
    func setAlertEnabled(_ isOn: Bool, _ item: MenuBarItem) {
        settings.setAlertEnabled(isOn, itemID: item.warningSettingsID)
        apply()
    }

    /// Opens what a clicked alert is about: its dropdown, or its module's page in Settings when
    /// the menu bar doesn't show the module.
    func open(_ target: AlertTarget) {
        guard !controller.openDropdown(for: target) else { return }
        requestedModule = target.featureID
        controller.openSettings()
    }
}
