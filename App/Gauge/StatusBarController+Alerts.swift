import GaugeCore
import GaugeUI

// MARK: - Alerts

extension StatusBarController {
    /// The running modules with an alert on, as of the last reload.
    var runningFeaturesWithAlerts: [any Feature] {
        features.filter { featuresWithAlerts.contains($0.featureID) && startedFeatures.contains($0.featureID) }
    }

    /// Whether `source`'s readings are kept in history: only those of modules shown in the menu
    /// bar, not of one that runs just for an alert or while something holds it running.
    func keepsHistory(of source: any HistorySource) -> Bool {
        !featuresRunningUnseen.contains(source.historySourceID)
    }

    /// Opens what a clicked alert is about, the first of these that there is:
    /// 1. the dropdown of its item, else of another item of its module;
    /// 2. the Combined dropdown, if it shows the module;
    /// 3. the module, in place of one that has a line of it, such as the GPU at CPU's item.
    ///
    /// Never another module's dropdown, which a shortcut may open (``hotkeyTarget(for:)``): that says
    /// nothing of the alert. A dropdown that already shows the module stays open. Returns false, doing
    /// nothing, when the menu bar has no place for it.
    func openDropdown(for target: AlertTarget) -> Bool {
        let featureID = target.featureID
        let open = displayedItemIDs.filter { entries[$0]?.popover.isOpen == true }
        let own = displayedItemIDs.filter { entries[$0]?.itemID == target.itemID }
        if let id = own.first(where: open.contains) ?? own.first {
            showModule(featureID, atItem: id)
            return true
        }
        if open.contains(where: { moduleShown(inDropdownOf: $0)?.featureID == featureID }) { return true }
        if let id = firstShownInstance(of: featureID) {
            showModule(featureID, atItem: id)
            return true
        }
        if openCombinedDropdown(showing: featureID) { return true }
        guard moduleOn(featureID) != nil, let id = firstShownInstance(withLineOf: featureID) else { return false }
        showModule(featureID, atItem: id)
        return true
    }
}
