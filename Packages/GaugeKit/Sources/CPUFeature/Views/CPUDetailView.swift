import GaugeCore
import GaugeUI
import SwiftUI
import SystemKit

/// The CPU dropdown: total load, a user/system history graph, the load averages and
/// uptime, per-core load and the busiest processes, built from the shared GaugeUI parts (spec §5.1, §5.2).
///
/// This is the reference dropdown: other features copy its structure.
struct CPUDetailView: View {
    /// The tiles the dropdown can show, top to bottom.
    enum TileKind: String, Equatable {
        case history = "graph"
        case loadAverage, cores, processes, apps
    }

    let model: CPUModel
    let preferences: CPUPreferences
    /// The user's section order, colours and apps row; nil for the defaults and no apps.
    var customization: DropdownCustomization?

    private var palette: DropdownPalette { customization?.palette ?? DropdownPalette() }

    private var load: CPULoad? { model.displayedLoad }
    /// Loading until the first load arrives (the first sample is only a baseline); unavailable only on a failed read.
    private var loadState: LoadState { LoadState(status: model.status, hasData: load != nil) }

    @Environment(\.isDropdownSummary) private var isSummary

    var body: some View {
        DropdownContainer {
            DropdownHeader(
                title: CPUMonitor.displayName, context: Self.context(for: model.topology),
                value: load.map { Formatters.percent($0.total) }, unit: nil,
                isLoading: loadState == .loading)
        } content: {
            ForEach(
                DropdownSummary.tiles(
                    Self.visibleTiles(
                        showCores: preferences.showCores, topProcessCount: preferences.topProcessCount,
                        hasApps: !(customization?.apps.isEmpty ?? true),
                        order: customization?.visibleSectionIDs ?? Self.defaultOrder), isSummary: isSummary),
                id: \.self
            ) { tile in
                switch tile {
                case .history:
                    historyTile
                case .loadAverage:
                    CPULoadTile(
                        loadAverage: model.displayedLoadAverage, history: model.loadAverageHistory.elements,
                        coreCount: model.topology.coreCount, bootTime: model.bootTime,
                        loadState: LoadState(status: model.status, hasData: model.loadAverage != nil))
                case .cores:
                    CPUCoresTile(
                        perCore: load?.perCore, topology: model.topology, loadState: loadState,
                        groupsByKind: preferences.groupsCoresByKind)
                case .processes:
                    CPUProcessesTile(
                        processes: Array(model.topProcesses.prefix(preferences.topProcessCount)),
                        loadState: model.processesLoadState)
                case .apps:
                    DropdownAppsTile(bundleIDs: customization?.apps ?? [])
                }
            }
        }
        .environment(\.dropdownPalette, palette)
    }

    /// Every section's id in the default order.
    static let defaultOrder = CPUDropdown.sections.map(\.id)

    /// The tiles to show, in the shown sections' `order`: the graph and Load Average
    /// always, Cores when `showCores`, Top Processes when
    /// `topProcessCount` is above 0 and the apps row when `hasApps`.
    static func visibleTiles(
        showCores: Bool, topProcessCount: Int, hasApps: Bool = false,
        order: [String] = defaultOrder
    ) -> [TileKind] {
        let present: Set<TileKind> = Set(
            [.history, .loadAverage] + (showCores ? [.cores] : [])
                + (topProcessCount > 0 ? [.processes] : []) + (hasApps ? [.apps] : []))
        return order.compactMap(TileKind.init(rawValue:)).filter(present.contains)
    }

    /// The header's context line, for example "Apple M4 Max · 14 cores".
    static func context(for topology: CPUTopology) -> String {
        String(localized: "\(topology.chipName) · \(topology.coreCount) cores", bundle: .module)
    }

    private var historyTile: some View {
        let history = model.loadHistory.elements
        return Tile(title: nil) {
            HistoryChart(
                series: [
                    ChartSeries(
                        id: "user", color: palette.color(CPUDropdown.user), label: Self.resource("User"),
                        values: history.map(\.user)),
                    ChartSeries(
                        id: "system", color: palette.color(CPUDropdown.system), label: Self.resource("System"),
                        values: history.map(\.system)),
                ],
                range: 0...1, stacked: true, label: Self.resource("CPU history"), isAvailable: load != nil
            )
            .showsHistoryOnHover(of: CPUMonitor.id)
            LegendRow(items: [
                LegendItem(
                    color: palette.color(CPUDropdown.system), label: Self.resource("System"),
                    value: percent(load?.system)),
                LegendItem(
                    color: palette.color(CPUDropdown.user), label: Self.resource("User"), value: percent(load?.user)),
                LegendItem(color: nil, label: Self.resource("Idle"), value: percent(load.map { 1 - $0.total })),
            ])
        }
    }

    private static func resource(_ key: String.LocalizationValue) -> LocalizedStringResource {
        LocalizedStringResource(key, bundle: .cpuFeature)
    }

    /// A legend value: empty while loading (the dot and label stay), "—" when unavailable.
    private func percent(_ fraction: Double?) -> String {
        if let fraction { return Formatters.percent(fraction) }
        return loadState == .loading ? "" : "—"
    }
}
