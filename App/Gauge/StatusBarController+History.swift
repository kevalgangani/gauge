import GaugeCore
import GaugeUI

// MARK: - History

extension StatusBarController {
    /// Where `feature`'s dropdown finds its recorded history, or nil (its graphs show only the last
    /// ten minutes) while history is off, the store isn't open, or the feature has no charts.
    ///
    /// It has all of the feature's charts: a graph picks its own by id, and the window shows them all.
    func historySource(for feature: any Feature) -> DropdownHistorySource? {
        let charts = feature.historyCharts
        guard let historyRecorder, historyRecorder.isEnabled, historyRecorder.isAvailable, !charts.isEmpty else {
            return nil
        }
        return DropdownHistorySource(
            feature: feature.featureID, charts: charts, selection: historySelection,
            load: HistoryLoading.loader(recorder: historyRecorder)
        ) { [weak self] in
            self?.showHistoryWindow(for: feature)
        } openSettings: { [weak self] in
            // Where history is turned on.
            self?.openSettings(at: .general)
        }
    }

    /// Opens the history window on `feature`'s charts. The dropdown closes by itself, as with any
    /// click outside it.
    func showHistoryWindow(for feature: any Feature) {
        guard let source = historySource(for: feature) else { return }
        historyWindow.show(feature, source: source)
    }

    /// Re-reads what history the graphs in the open dropdown of the item `instanceID` offer, after it
    /// was turned on or off. A closed one gets it when it opens.
    func refreshHistory(inDropdownOf instanceID: String) {
        guard let entry = entries[instanceID], entry.popover.isShown,
            let feature = moduleShown(inDropdownOf: instanceID)
        else { return }
        entry.popoverContent.setRootView(
            entry.popoverContent.content.rootView.with { $0.history = historySource(for: feature) })
    }

    /// Takes the history out of a dropdown that closed. A popover keeps its views, so a graph left on
    /// a recorded range would go on reading the store. Opening the dropdown puts it back.
    func stopReadingHistory(in dropdown: DropdownPopoverController) {
        dropdown.setRootView(dropdown.content.rootView.with { $0.history = nil })
    }

    /// Seconds between two samples now.
    var samplingInterval: Double { sampler.interval / .seconds(1) }
}
