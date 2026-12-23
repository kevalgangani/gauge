import GaugeCore
import GaugeUI
import SwiftUI
import SystemKit

/// The GPU dropdown: utilisation, its history and what else the GPU reports.
struct GPUDetailView: View {
    let model: GPUModel
    /// The user's section order, colours and apps row.
    let customization: DropdownCustomization

    @Environment(\.isDropdownSummary) private var isSummary

    var body: some View {
        DropdownContainer {
            DropdownHeader(
                title: GPUMonitor.displayName, context: Self.context(for: model.statistics),
                value: model.statistics.map { Formatters.percent($0.deviceUtilization) }, unit: nil,
                isLoading: model.loadState == .loading)
        } content: {
            ForEach(DropdownSummary.tiles(customization.visibleSectionIDs, isSummary: isSummary), id: \.self) {
                section($0)
            }
        }
        .environment(\.dropdownPalette, customization.palette)
    }

    /// The header's context line, for example "Apple M4 Max · 32 cores"; either part alone
    /// when only one is known, `nil` when neither is.
    static func context(for statistics: GPUStatistics?) -> String? {
        let model = statistics?.model
        let cores = statistics?.coreCount
        switch (model, cores) {
        case (let model?, let cores?): return String(localized: "\(model) · \(cores) cores", bundle: .module)
        case (let model?, nil): return model
        case (nil, let cores?): return String(localized: "\(cores) cores", bundle: .module)
        case (nil, nil): return nil
        }
    }

    @ViewBuilder
    private func section(_ id: String) -> some View {
        switch id {
        case "overview": overview
        case "graph": graph
        case "details": details
        case DropdownSection.appsID:
            if !customization.apps.isEmpty { DropdownAppsTile(bundleIDs: customization.apps) }
        default: EmptyView()
        }
    }

    private var color: Color { customization.palette.color(GPUDropdown.gpu) }

    private var overview: some View {
        Tile(title: nil) {
            row(Self.resource("Utilization"), model.statistics?.deviceUtilization)
            CapacityBar(fraction: model.statistics?.deviceUtilization, color: color)
                .accessibilityHidden(true)
        }
    }

    private var graph: some View {
        let utilization = ChartSeries(
            id: "gpu", color: color, label: Self.resource("Utilization"), values: model.history.elements)
        return Tile(title: nil) {
            HistoryChart(
                series: [utilization], range: 0...1, stacked: false, label: Self.resource("GPU history"),
                isAvailable: model.statistics != nil
            )
            .showsHistoryOnHover(of: GPUMonitor.id)
        }
    }

    /// The renderer's and tiler's own shares, on a GPU that reports them.
    @ViewBuilder private var details: some View {
        let renderer = model.statistics?.rendererUtilization
        let tiler = model.statistics?.tilerUtilization
        if renderer != nil || tiler != nil {
            Tile(title: nil) {
                if let renderer { row(Self.resource("Renderer"), renderer) }
                if let tiler { row(Self.resource("Tiler"), tiler) }
            }
        }
    }

    /// A name and its share: empty while loading, "—" when unavailable.
    private func row(_ title: LocalizedStringResource, _ fraction: Double?) -> some View {
        HStack(spacing: 8) {
            Text(title)
            Spacer(minLength: 8)
            Text(verbatim: fraction.map { Formatters.percent($0) } ?? (model.loadState == .loading ? "" : "—"))
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }

    private static func resource(_ key: String.LocalizationValue) -> LocalizedStringResource {
        LocalizedStringResource(key, bundle: .gpuFeature)
    }
}
