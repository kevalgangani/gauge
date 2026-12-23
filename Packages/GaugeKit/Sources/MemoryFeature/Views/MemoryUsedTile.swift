import GaugeCore
import GaugeUI
import SwiftUI

/// The graph tile: memory used over time, the same number the header and the menu bar show.
///
/// macOS's memory pressure is a level, not a share of memory, so it appears only as a word
/// beside the graph and in the graph's colour. A pressure percentage next to the used one
/// reads as the same thing measured twice with two answers.
struct MemoryUsedTile: View {
    /// The latest usage; `nil` while loading or when unavailable.
    let usage: MemoryUsage?
    /// The kernel's pressure level; `nil` when unknown.
    let pressure: MemoryPressure?
    /// Recent used fractions, oldest first.
    let history: [Double]
    let loadState: LoadState
    @Environment(\.dropdownPalette) private var palette

    /// The whole graph turns yellow or red at a warning or critical level; the user's Used
    /// colour (green by default) while normal or unknown.
    private var color: Color {
        guard let pressure, pressure != .normal else { return palette.color(MemoryDropdown.used) }
        return pressure.color
    }

    /// macOS's pressure level in words, for example "Pressure: Normal"; "—" when unknown.
    static func qualifier(for pressure: MemoryPressure?) -> String {
        let level = pressure.map { String(localized: $0.title) } ?? "—"
        return String(localized: "Pressure: \(level)", bundle: .module)
    }

    var body: some View {
        Tile(title: nil, qualifier: Self.qualifier(for: pressure)) {
            HistoryChart(
                series: [ChartSeries(id: "used", color: color, label: resource("Used"), values: history)],
                range: 0...1, stacked: false, label: resource("Memory used history"),
                isAvailable: usage != nil
            )
            .showsHistoryOnHover(of: MemoryMonitor.id)
            LegendRow(items: [
                LegendItem(color: color, label: resource("Used"), value: percent(usage?.usedFraction))
            ])
        }
    }

    private func resource(_ key: String.LocalizationValue) -> LocalizedStringResource {
        LocalizedStringResource(key, bundle: .memoryFeature)
    }

    /// A legend value: empty while loading (the dot and label stay), "—" when unavailable.
    private func percent(_ fraction: Double?) -> String {
        if let fraction { return Formatters.percent(fraction) }
        return loadState == .loading ? "" : "—"
    }
}
