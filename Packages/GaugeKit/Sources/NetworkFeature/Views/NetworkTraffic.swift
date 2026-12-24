import GaugeCore
import GaugeUI
import SwiftUI

/// The traffic graph, with each direction's peak in the legend.
struct NetworkTraffic: View {
    let model: NetworkModel
    let preferences: NetworkPreferences
    /// Whether the legend also gives the current rates: the overview, which has them, is hidden.
    let showsRates: Bool
    @Environment(\.samplingInterval) private var samplingInterval
    /// Combined always shows the overview, whatever the dropdown hides.
    @Environment(\.isDropdownSummary) private var isInCombined

    private var loadState: LoadState { LoadState(status: model.status, hasData: model.displayedUsage != nil) }

    var body: some View {
        let options = preferences.rateFormat
        let usage = model.displayedUsage
        HistorySection(
            title: LocalizedStringResource("Usage history", bundle: .networkFeature),
            graph: .recorded(
                NetworkDropdown.chart(layout: preferences.graphLayout, options: options),
                [
                    line(NetworkMonitor.downloadSeriesKey, model.downloadHistory.elements, usage?.download),
                    line(NetworkMonitor.uploadSeriesKey, model.uploadHistory.elements, usage?.upload),
                ]),
            label: LocalizedStringResource("Network history", bundle: .networkFeature), loadState: loadState,
            // Nothing in the block above it says what the two colours are.
            keepsLegendInCombined: true)
    }

    private func line(_ key: String, _ samples: [Double], _ current: Double?) -> LiveLine {
        LiveLine(seriesKey: key, samples: samples, text: legend(samples, current: current))
    }

    /// "peak 24 MB/s" over the ten minutes drawn, after the current rate when it is wanted.
    private func legend(_ samples: [Double], current: Double?) -> String {
        let shown = samples.suffix(GraphRange.liveSampleCount(interval: samplingInterval))
        guard let current, let highest = shown.max() else {
            return loadState.text(nil)
        }
        let peak = RateFormat.rate(highest, options: preferences.rateFormat)
        guard showsRates, !isInCombined else { return String(localized: "peak \(peak)", bundle: .module) }
        let rate = RateFormat.rate(current, options: preferences.rateFormat)
        return String(localized: "\(rate), peak \(peak)", bundle: .module)
    }
}
