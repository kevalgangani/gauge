import GaugeCore
import GaugeTestSupport
import GaugeUI
import SwiftUI
import SystemKit

/// A module with a ring, a graph, cores and five processes.
@MainActor final class BlockFeature: Feature {
    static let id: FeatureID = "cpu"
    static let displayName: LocalizedStringResource = "CPU"
    static let symbolName = "cpu"
    let customization: DropdownCustomization
    var columns = 1
    private let empty = EmptySections()
    /// What the header gives Combined to show beside the name.
    let headline = Headline()
    var loadState = LoadState.ready
    /// The sections that have nothing in them now.
    var emptySections: Set<String> {
        get { empty.ids }
        set { empty.ids = newValue }
    }
    var keepsLegend = false

    init(_ sections: [DropdownSection], settings: SettingsStore) {
        customization = DropdownCustomization(
            featureID: Self.id, sections: sections, colorWells: [], settings: settings,
            present: { [empty] in Set(sections.map(\.id)).subtracting(empty.ids) })
    }

    var dropdownCustomization: DropdownCustomization? { customization }
    let isAvailable = true
    var menuBarItems: [MenuBarItem] { [] }
    var settingsView: AnyView? { nil }
    func start(sampler: Sampler) {}
    func stop() {}
    func detailDidOpen() {}
    func detailDidClose() {}

    var detailView: AnyView {
        AnyView(
            SectionedDropdown(
                customization: customization, sections: customization.sections
            ) {
                DropdownHeader(title: "CPU", value: self.headline.value)
            } section: { id in
                self.section(id)
            })
    }

    @ViewBuilder private func section(_ id: String) -> some View {
        switch id {
        case "overview":
            OverviewSection(rows: [OverviewRow(id: "load", symbolName: "cpu", value: "2.07", label: "Load average")]) {
                RingView(parts: [], valueText: "24%", label: "CPU load")
            }
        case "graph":
            HistorySection(
                title: "Usage history",
                graph: .parts(
                    [ChartSeries(id: "user", color: .blue, label: "User", values: [0.1, 0.24])],
                    legend: [LegendItem(color: .blue, label: "User", value: "24%")], range: 0...1, stacked: true,
                    format: HistoryChart.percentText, recordedAs: nil),
                label: "CPU history", isAvailable: true, keepsLegendInCombined: keepsLegend)
        case "cores": Tile(title: "Cores") { Text(verbatim: "14") }
        default: processes
        }
    }

    private var processes: some View {
        let names = ["Xcode", "Safari", "Photos", "Mail", "Notes"]
        let rows = zip(names, [1.42, 0.39, 0.21, 0.1, 0.05]).map { name, value in
            ProcessListRow(
                subject: ProcessSubject(
                    id: .app(path: "/Applications/\(name).app"), name: name, appPath: nil, filePath: nil,
                    showTargets: [], quitTargets: []),
                value: value, breakdown: ProcessBreakdown(members: [], otherCount: 0, otherValue: nil))
        }
        let titles: [LocalizedStringResource] = ["Down", "Up"]
        return ProcessSection(
            title: "Top processes", rows: rows,
            columns: titles.prefix(columns).map { title in
                ProcessColumn(title: title) { $0.formatted(.percent.precision(.fractionLength(0))) }
            },
            loadState: loadState, emptyText: "No processes to show", note: "Your own only.")
    }
}

@MainActor @Observable private final class EmptySections {
    var ids: Set<String> = []
}

@MainActor @Observable final class Headline {
    var value: String? = "24%"
}
