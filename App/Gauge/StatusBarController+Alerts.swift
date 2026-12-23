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

    /// Opens what a clicked alert is about: the dropdown of its item, else of its module's first
    /// item, else the Combined dropdown if it includes the module. A dropdown that is already
    /// open stays open. Returns false, doing nothing, when the menu bar shows none of them.
    func openDropdown(for target: AlertTarget) -> Bool {
        let own = displayedItemIDs.filter { entries[$0]?.itemID == target.itemID }
        if let id = own.first ?? firstShownInstance(of: target.featureID) {
            let isOpen = shownDropdownIDs.contains { own.contains($0) || $0 == id }
            if !isOpen { toggleDropdown(itemID: id) }
            return true
        }
        guard combined != nil, combinedDropdownFeatures.contains(where: { $0.featureID == target.featureID })
        else { return false }
        if !isCombinedDropdownShown { toggleCombinedDropdown() }
        return true
    }
}
