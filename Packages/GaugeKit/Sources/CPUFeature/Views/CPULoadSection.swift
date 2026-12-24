import GaugeCore
import GaugeUI
import SwiftUI
import SystemKit

/// The Load average section: the 1, 5 and 15 minute averages over time. Longer ranges have the
/// 1 minute one, which is what is recorded.
struct CPULoadSection: View {
    let model: CPUModel
    @Environment(\.dropdownPalette) private var palette
    @Environment(\.samplingInterval) private var samplingInterval

    /// One of the three lines.
    private struct Line {
        let well: DropdownColorWell
        let value: KeyPath<LoadAverage, Double>
    }

    private static let lines = zip(
        CPUDropdown.loadAverages, [\LoadAverage.oneMinute, \.fiveMinutes, \.fifteenMinutes]
    ).map(Line.init)

    /// The top of the graph's scale: the highest of the last `count` of `loads`, which are the ones
    /// it shows, but at least the core count.
    static func scaleTop(of loads: [LoadAverage], count: Int, coreCount: Int) -> Double {
        let shown = loads.suffix(count).flatMap { load in lines.map { load[keyPath: $0.value] } }
        return CPUMonitor.loadScaleTop(coreCount: coreCount, history: shown)
    }

    var body: some View {
        let loads = model.loadAverageHistory.elements
        let latest = model.displayedLoadAverage
        let top = Self.scaleTop(
            of: loads, count: GraphRange.liveSampleCount(interval: samplingInterval),
            coreCount: model.topology.coreCount)
        HistorySection(
            title: CPUDropdown.loadAverage.title,
            graph: .parts(
                Self.lines.map { line in
                    ChartSeries(
                        id: line.well.id, color: palette.color(line.well), label: line.well.title,
                        values: loads.map { $0[keyPath: line.value] })
                },
                legend: Self.lines.map { line in
                    LegendItem(
                        color: palette.color(line.well), label: line.well.title,
                        value: model.loadAverageState.text(
                            latest.map { CPUMonitor.formatLoad($0[keyPath: line.value]) }))
                },
                range: 0...top, stacked: false, format: { CPUMonitor.formatLoad($0) },
                recordedAs: CPUHistoryCharts.loadAverage(coreCount: model.topology.coreCount)),
            label: LocalizedStringResource("Load average history", bundle: .cpuFeature),
            // The first reading has a load, and the graph a line only from the second on.
            loadState: LoadState(status: model.status, hasData: !loads.isEmpty))
    }
}
