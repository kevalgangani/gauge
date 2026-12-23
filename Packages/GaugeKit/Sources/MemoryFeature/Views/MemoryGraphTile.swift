import GaugeCore
import GaugeUI
import SwiftUI

/// The graph tile, stacked like CPU's: App, Wired and Compressed memory over time. The top of
/// the stack is memory used, the number the header and the menu bar show.
///
/// macOS's memory pressure is a level, not a share of memory, so it is a word under the graph.
/// A pressure percentage beside the used one reads as one thing measured twice.
struct MemoryGraphTile: View {
    /// The latest usage; `nil` while loading or when unavailable.
    let usage: MemoryUsage?
    /// The kernel's pressure level; `nil` when unknown.
    let pressure: MemoryPressure?
    /// Recent usage, oldest first.
    let history: [MemoryUsage]
    let loadState: LoadState
    @Environment(\.dropdownPalette) private var palette

    var body: some View {
        Tile(title: nil) {
            HistoryChart(
                series: Self.series(for: history, palette: palette), range: 0...1, stacked: true,
                label: Self.resource("Memory history"), isAvailable: usage != nil
            )
            .showsHistoryOnHover(of: MemoryMonitor.id)
            VStack(spacing: 4) {
                LegendRow(items: Self.partItems(for: shares, loadState: loadState, palette: palette))
                HStack(spacing: 12) {
                    LegendRow(items: [freeItem])
                    pressureLevel
                }
            }
        }
    }

    private var shares: MemoryShares? { usage.flatMap(MemoryShares.init) }

    private var freeItem: LegendItem {
        LegendItem(color: nil, label: Self.resource("Free"), value: Self.value(shares?.free, loadState))
    }

    /// The pressure level in words, quiet while normal; a dot in yellow or red draws the eye to
    /// a warning or critical level.
    private var pressureLevel: some View {
        let alert = pressure?.alertColor
        return HStack(spacing: 4) {
            if let alert {
                Circle().fill(alert).frame(width: 7, height: 7).accessibilityHidden(true)
            }
            Text(verbatim: Self.pressureText(pressure))
                .foregroundStyle(alert == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
        }
        .font(.caption)
        .lineLimit(1)
        .fixedSize()
    }

    /// macOS's pressure level in words, for example "Pressure: Normal"; "—" when unknown.
    static func pressureText(_ pressure: MemoryPressure?) -> String {
        let level = pressure.map { String(localized: $0.title) } ?? "—"
        return String(localized: "Pressure: \(level)", bundle: .module)
    }

    /// The graph's bands, bottom to top, in the breakdown's order and colours.
    static func series(for history: [MemoryUsage], palette: DropdownPalette = DropdownPalette()) -> [ChartSeries] {
        func band(_ id: String, _ well: DropdownColorWell, _ bytes: KeyPath<MemoryUsage, UInt64>) -> ChartSeries {
            ChartSeries(
                id: id, color: palette.color(well), label: well.title,
                values: history.map { $0.fraction(of: $0[keyPath: bytes]) })
        }
        return [
            band("app", MemoryDropdown.app, \.usedAppBytes),
            band("wired", MemoryDropdown.wired, \.wiredBytes),
            band("compressed", MemoryDropdown.compressed, \.compressedBytes),
        ]
    }

    /// The legend's first row: a dot, name and percentage for each band.
    static func partItems(
        for shares: MemoryShares?, loadState: LoadState, palette: DropdownPalette = DropdownPalette()
    ) -> [LegendItem] {
        let parts = [
            (MemoryDropdown.app, shares?.app), (MemoryDropdown.wired, shares?.wired),
            (MemoryDropdown.compressed, shares?.compressed),
        ]
        return parts.map { well, percent in
            LegendItem(color: palette.color(well), label: well.title, value: value(percent, loadState))
        }
    }

    /// A legend value: empty while loading (the dot and label stay), "—" when unavailable.
    private static func value(_ percent: Int?, _ loadState: LoadState) -> String {
        if let percent { return Formatters.percent(Double(percent) / 100) }
        return loadState == .loading ? "" : "—"
    }

    private static func resource(_ key: String.LocalizationValue) -> LocalizedStringResource {
        LocalizedStringResource(key, bundle: .memoryFeature)
    }
}
