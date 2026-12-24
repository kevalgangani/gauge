import GaugeCore
import GaugeTestSupport
import SwiftUI
import SystemKit
import Testing

@testable import GaugeUI

/// Pins what a module gives the Combined dropdown for a block that is open: the sections it marks, in
/// short, in the user's order.
@Suite @MainActor struct CombinedDetailTests {
    private let store = TestDefaults()

    private func feature(_ sections: [DropdownSection]) -> BlockFeature {
        BlockFeature(sections, settings: SettingsStore(defaults: store.defaults))
    }

    private static let sections = [
        DropdownSection.overview, DropdownSection(id: "graph", title: "Usage history", isInCombined: true),
        DropdownSection(id: "cores", title: "Cores"),
        DropdownSection(id: "processes", title: "Top processes", isInCombined: true),
    ]

    private func spoken(_ view: AnyView?) async throws -> [String] {
        try await HostedView(#require(view)).elements().map(\.spoken)
    }

    @Test func itIsTheMarkedSectionsWithoutTheirTitles() async throws {
        let feature = feature(Self.sections)
        #expect(
            try await spoken(feature.combinedDetail) == [
                "CPU history, User: 24%", "Xcode, 142%", "Safari, 39%", "Photos, 21%",
            ])
        #expect(try await spoken(feature.combinedSummary) == ["CPU load, 24%", "Load average, 2.07"])
    }

    /// What somebody hid in the module's own dropdown stays hidden, and their order counts.
    @Test func itFollowsTheUsersSections() async throws {
        let feature = feature(Self.sections)
        feature.customization.setOrder(["processes", "graph", "cores", "overview"])
        #expect(try await spoken(feature.combinedDetail).first == "Xcode, 142%")
        feature.customization.setShown(false, sectionID: "processes")
        #expect(try await spoken(feature.combinedDetail) == ["CPU history, User: 24%"])
        feature.customization.setShown(false, sectionID: "graph")
        #expect(feature.combinedDetail == nil)
    }

    /// For a graph whose colours mean something else in the ring above it.
    @Test func aGraphCanKeepItsLegend() async throws {
        let feature = feature(Self.sections)
        feature.keepsLegend = true
        #expect(try await spoken(feature.combinedDetail).prefix(2) == ["CPU history, User: 24%", "User, 24%"])
    }

    /// The processes set to None, or Clock without a city. The module says it once: the dropdown leaves the
    /// section out, and a block that would show only its button doesn't open.
    @Test func aSectionWithNothingInItIsNowhere() async throws {
        let feature = feature(Self.sections)
        feature.emptySections = ["processes"]
        #expect(try await spoken(feature.combinedDetail) == ["CPU history, User: 24%"])
        #expect(try await !spoken(feature.detailView).contains("Top processes"))
        feature.customization.setShown(false, sectionID: "graph")
        #expect(feature.combinedDetail == nil)
        feature.emptySections = []
        #expect(try await spoken(feature.detailView).contains("Top processes"))
        #expect(feature.combinedDetail != nil)
    }

    @Test func aModuleThatMarksNothingAddsNothing() {
        #expect(feature([.overview, DropdownSection(id: "graph", title: "Graph")]).combinedDetail == nil)
    }

    /// The name stands beside the ring of an ``OverviewSection``, else the Combined dropdown draws it.
    @Test func aModuleWithAnOverviewHasItsNameInIt() {
        #expect(feature(Self.sections).hasNameInSummary)
        #expect(!feature([DropdownSection(id: "graph", title: "Graph")]).hasNameInSummary)
    }

    /// Two columns need their headings to be told apart; one is the module's own value.
    @Test func severalColumnsKeepTheirHeadings() async throws {
        let feature = feature(Self.sections)
        feature.columns = 2
        #expect(
            try await spoken(feature.combinedDetail).dropFirst().prefix(2)
                == ["Process, Down, Up", "Xcode, Down 142%, Up 142%"])
    }

    @Test func whileTheProcessesAreReadThereIsRoomForThree() async throws {
        let feature = feature([.overview, DropdownSection(id: "processes", title: "Top processes", isInCombined: true)])
        let height = {
            try NSHostingView(rootView: #require(feature.combinedDetail).frame(width: 292)).fittingSize.height
        }
        let ready = try height()
        feature.loadState = .loading
        #expect(try abs(height() - ready) < 2)
    }
}

/// A module with a ring, a graph, cores and five processes.
@MainActor private final class BlockFeature: Feature {
    static let id: FeatureID = "cpu"
    static let displayName: LocalizedStringResource = "CPU"
    static let symbolName = "cpu"
    let customization: DropdownCustomization
    var columns = 1
    private let empty = EmptySections()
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
                DropdownHeader(title: "CPU", context: nil, value: "24", unit: "%")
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
