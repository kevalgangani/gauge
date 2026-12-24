import GaugeCore
import GaugeUI
import SwiftUI

/// The Usage history section: the system's share of the load on top of the user's, live; longer
/// ranges have the total, which is what is recorded.
struct CPUUsageSection: View {
    let model: CPUModel
    @Environment(\.dropdownPalette) private var palette

    var body: some View {
        let loads = model.loadHistory.elements
        HistorySection(
            title: CPUDropdown.graph.title,
            graph: .parts(
                [series(CPUDropdown.user, loads.map(\.user)), series(CPUDropdown.system, loads.map(\.system))],
                legend: Self.legend(of: model, palette: palette), range: 0...1, stacked: true,
                format: { Formatters.percent($0) }, recordedAs: CPUHistoryCharts.usage),
            label: LocalizedStringResource("CPU history", bundle: .cpuFeature),
            isAvailable: model.displayedLoad != nil,
            // Its blue is the user's share, the ring's the performance cores.
            keepsLegendInCombined: true)
    }

    private func series(_ well: DropdownColorWell, _ values: [Double]) -> ChartSeries {
        ChartSeries(id: well.id, color: palette.color(well), label: well.title, values: values)
    }

    /// The parts of the load with their latest shares.
    static func legend(of model: CPUModel, palette: DropdownPalette) -> [LegendItem] {
        let load = model.displayedLoad
        func text(_ share: Double?) -> String { model.loadState.text(share.map { Formatters.percent($0) }) }
        return [
            LegendItem(
                color: palette.color(CPUDropdown.system), label: CPUDropdown.system.title, value: text(load?.system)),
            LegendItem(color: palette.color(CPUDropdown.user), label: CPUDropdown.user.title, value: text(load?.user)),
            LegendItem(
                color: nil, label: LocalizedStringResource("Idle", bundle: .cpuFeature),
                value: text(load.map { 1 - $0.total })),
        ]
    }
}
