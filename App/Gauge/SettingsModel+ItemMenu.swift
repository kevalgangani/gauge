import GaugeCore
import GaugeUI

// MARK: - Changes made in the menu bar

extension SettingsModel {
    /// Lets the menus and dropdowns of the menu bar items change what the Settings window does.
    func serveMenuBar() {
        controller.itemActions = MenuBarItemActions(
            hide: { [weak self] in self?.hide($0) },
            choose: { [weak self] in self?.draw($1, as: $0) },
            selectSettingsPage: { [weak self] in self?.requestedModule = $0 })
    }

    /// Takes an instance, or the Combined item, out of the menu bar.
    private func hide(_ id: String) {
        if id == MenuBarInstanceID.combinedID {
            combined.setEnabled(false)
        } else {
            removeInstance(id)
        }
    }

    /// Draws the instance `id` as `choice`. One of another item, which Settings shows as a style of
    /// this one, takes this one's place.
    private func draw(_ id: String, as choice: StyleChoice) {
        guard let instance = instance(id: id), choice.itemID != instance.templateID else {
            return setStyle(choice.style, instanceID: id)
        }
        guard let item = entry(id: choice.itemID)?.item, let feature = instance.feature,
            let module = modules.first(where: { $0.id == feature.featureID })
        else { return }
        let index = strip(of: module).firstIndex { $0.id == id } ?? .max
        addInstance(of: item, style: choice.style, at: index, in: module)
        removeInstance(id)
    }
}
