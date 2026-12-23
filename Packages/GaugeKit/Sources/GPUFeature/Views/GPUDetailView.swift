import GaugeCore
import GaugeUI
import SwiftUI
import SystemKit

/// The GPU dropdown: utilisation, its history and what else the GPU reports.
struct GPUDetailView: View {
    let model: GPUModel
    /// The user's section order, colours and apps row.
    let customization: DropdownCustomization

    var body: some View {
        SectionedDropdown(
            customization: customization, sections: GPUDropdown.sections,
            present: GPUDropdown.present(hasDetails: !model.reportedStages.isEmpty)
        ) {
            // The value isn't drawn here: Combined shows it beside the module's name.
            DropdownHeader(
                title: GPUMonitor.displayName, context: nil,
                value: model.statistics.map { Formatters.percent($0.deviceUtilization) }, unit: nil)
        } section: { id in
            switch id {
            case DropdownSection.overview.id: GPUOverview(model: model)
            case GPUDropdown.graph.id: graph
            case GPUDropdown.details.id: details
            default: EmptyView()
            }
        }
    }

    /// Without a legend: the ring has the value of its one line.
    private var graph: some View {
        let usage = ChartSeries(
            id: GPUDropdown.usage.id, color: customization.palette.color(GPUDropdown.usage),
            label: GPUDropdown.usage.title, values: model.history.elements)
        return HistorySection(
            title: GPUDropdown.graph.title,
            graph: .parts(
                [usage], legend: [], range: 0...1, stacked: false, format: { Formatters.percent($0) },
                recordedAs: GPUMonitor.usageChart),
            label: LocalizedStringResource("GPU history", bundle: .gpuFeature), isAvailable: model.statistics != nil)
    }

    private var details: some View {
        Tile(title: GPUDropdown.details.title) {
            ForEach(model.reportedStages) { ValueRow(label: $0.title, value: model.text($0)) }
        }
    }
}

/// The first section of the dropdown: the ring of the utilisation, beside the GPU's stages and the
/// chip.
struct GPUOverview: View {
    let model: GPUModel
    @Environment(\.dropdownPalette) private var palette

    var body: some View {
        OverviewSection(rows: rows) {
            let utilization = model.statistics?.deviceUtilization
            RingView(
                parts: [RingPart(fraction: utilization ?? 0, color: palette.color(GPUDropdown.usage))],
                valueText: model.text(utilization), label: LocalizedStringResource("GPU load", bundle: .gpuFeature),
                isAvailable: model.loadState != .unavailable)
        }
    }

    private var rows: [OverviewRow] {
        model.reportedStages.map {
            OverviewRow(id: $0.id, symbolName: $0.symbolName, value: model.text($0), label: $0.title)
        } + [chip].compactMap(\.self)
    }

    /// The number of cores over the chip's name; with one of them unknown, the other over "GPU".
    private var chip: OverviewRow? {
        let cores = model.known?.coreCount.map { String(localized: "\($0) cores", bundle: .module) }
        let name = model.known?.model
        guard let value = cores ?? name else { return nil }
        return OverviewRow(
            id: "chip", symbolName: GPUMonitor.symbolName, value: value,
            label: cores == nil ? GPUMonitor.displayName : name.map { .verbatim($0) } ?? GPUMonitor.displayName)
    }
}
