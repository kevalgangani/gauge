import GaugeCore
import GaugeUI
import SwiftUI
import SystemKit

/// The Memory dropdown: used memory in the header and as a stacked graph, then the breakdown
/// with swap, paging rates and the largest processes (spec §5.1, §5.2). Copies `CPUDetailView`'s structure.
struct MemoryDetailView: View {
    /// The tiles the dropdown can show, top to bottom.
    enum TileKind: String, Equatable {
        /// Saved layouts know the graph as "pressure", which it showed at first.
        case graph = "pressure"
        case breakdown, pages, processes, apps
    }

    let model: MemoryModel
    /// How many processes the Top Processes tile lists; 0 hides it.
    let topProcessCount: Int
    /// Which memory the Top Processes tile shows.
    let processMemory: ProcessMemory
    /// The user's section order, colours and apps row; nil for the defaults and no apps.
    let customization: DropdownCustomization?

    init(
        model: MemoryModel, topProcessCount: Int, processMemory: ProcessMemory = .footprint,
        customization: DropdownCustomization? = nil
    ) {
        self.model = model
        self.topProcessCount = topProcessCount
        self.processMemory = processMemory
        self.customization = customization
    }

    private var usage: MemoryUsage? { model.displayedUsage }
    /// Loading until the first sample arrives; unavailable only on a failed read.
    private var loadState: LoadState { LoadState(status: model.status, hasData: usage != nil) }

    @Environment(\.isDropdownSummary) private var isSummary

    var body: some View {
        DropdownContainer {
            DropdownHeader(
                title: LocalizedStringResource("Memory", bundle: .memoryFeature),
                context: usage.map(Self.context(for:)),
                value: usage.map { Formatters.percent($0.usedFraction) }, unit: nil,
                isLoading: loadState == .loading)
        } content: {
            ForEach(
                DropdownSummary.tiles(
                    Self.visibleTiles(
                        topProcessCount: topProcessCount, hasApps: !(customization?.apps.isEmpty ?? true),
                        order: customization?.visibleSectionIDs ?? Self.defaultOrder), isSummary: isSummary),
                id: \.self
            ) { tile in
                switch tile {
                case .graph:
                    MemoryGraphTile(
                        usage: usage, pressure: model.displayedPressure, history: model.usageHistory.elements,
                        loadState: loadState)
                case .breakdown:
                    MemoryBreakdownTile(usage: usage, swap: model.displayedSwap, loadState: loadState)
                case .pages:
                    MemoryPagesTile(
                        rates: model.displayedPageRates,
                        loadState: LoadState(status: model.status, hasData: model.pageRates != nil))
                case .processes:
                    MemoryProcessesTile(
                        processes: Array(model.topProcesses.prefix(topProcessCount)), processMemory: processMemory,
                        loadState: model.processesLoadState)
                case .apps:
                    DropdownAppsTile(bundleIDs: customization?.apps ?? [])
                }
            }
        }
        .environment(\.dropdownPalette, customization?.palette ?? DropdownPalette())
    }

    /// Every section's id in the default order.
    static let defaultOrder = MemoryDropdown.sections.map(\.id)

    /// The tiles to show, in the shown sections' `order`: the graph, breakdown and pages
    /// always, Top Processes when `topProcessCount` is above 0, the apps row when `hasApps`.
    static func visibleTiles(
        topProcessCount: Int, hasApps: Bool = false, order: [String] = defaultOrder
    ) -> [TileKind] {
        let present: Set<TileKind> = Set(
            [.graph, .breakdown, .pages] + (topProcessCount > 0 ? [.processes] : []) + (hasApps ? [.apps] : []))
        return order.compactMap(TileKind.init(rawValue:)).filter(present.contains)
    }

    /// The header's context line, for example "7 GB of 16 GB used".
    static func context(for usage: MemoryUsage) -> String {
        let used = Formatters.bytes(Int64(clamping: usage.usedBytes), style: .memory)
        let total = Formatters.bytes(Int64(clamping: usage.physicalBytes), style: .memory)
        return String(localized: "\(used) of \(total) used", bundle: .module)
    }
}
