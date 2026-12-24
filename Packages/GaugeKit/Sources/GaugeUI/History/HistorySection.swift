import GaugeCore
import SwiftUI

/// The live side of one line of a recorded chart: its samples, and its value for the legend.
public struct LiveLine: Sendable {
    /// The ``HistoryLine/seriesKey`` of the line.
    public let seriesKey: String
    /// The module's samples, oldest first; only the last ten minutes are drawn.
    public let samples: [Double]
    /// The latest value as the legend shows it, for example "2 MB/s"; empty while loading.
    public let text: String

    /// Creates the live side of the line with `seriesKey`.
    public init(seriesKey: String, samples: [Double], text: String) {
        self.seriesKey = seriesKey
        self.samples = samples
        self.text = text
    }
}

/// What a ``HistorySection`` draws.
public enum LiveGraph {
    /// A chart whose lines are recorded as they are drawn live, such as downloads and uploads.
    ///
    /// The chart is the one description of its lines for every range: their order, side, name and
    /// colour, and the scale. The live side adds only samples and texts, so the two can't differ.
    /// `showsLegend: false` leaves out the live legend, where its one value stands beside the graph.
    case recorded(HistoryChartSpec, [LiveLine], showsLegend: Bool = true)
    /// Lines that aren't recorded one by one, such as CPU's user and system load, with their legend.
    /// They lie on top of each other when `stacked`. `recordedAs` is the chart of what is recorded of
    /// them, such as the total, for the longer ranges; `nil` when nothing is. It also says whether the
    /// areas below the lines are filled (``HistoryChartSpec/isFilled``), so the graph looks the same in
    /// every range; those that are stacked always are.
    case parts(
        [ChartSeries], legend: [LegendItem], range: ClosedRange<Double>, stacked: Bool,
        format: @Sendable (Double) -> String, recordedAs: HistoryChartSpec?)

    /// The chart for the recorded ranges.
    var chart: HistoryChartSpec? {
        switch self {
        case .recorded(let chart, _, _): chart
        case .parts(_, _, _, _, _, let chart): chart
        }
    }
}

/// A dropdown's graph with a menu for the time it covers: the last ten minutes live, or up to 30
/// days from the recorded history, drawn in place. The menu also opens the history window.
///
/// Every module's main graph is one of these. Its lines have the user's colours in every range. When
/// the `\.historySource` doesn't have the graph's chart, or there is none because history is off, the
/// menu has only the last ten minutes.
///
/// A section can open at a longer range than the live one. It does while the user has picked none and
/// something of that range is recorded. Until the user picks, the live graph has the longer range's
/// height, so the dropdown doesn't move when one gives way to the other.
public struct HistorySection: View {
    private let title: LocalizedStringResource
    private let graph: LiveGraph
    private let label: LocalizedStringResource
    private let loadState: LoadState
    private let keepsLegendInCombined: Bool
    private let opensAt: GraphRange
    private var footer: AnyView?
    @Environment(\.historySource) private var source
    @Environment(\.samplingInterval) private var samplingInterval
    @Environment(\.dropdownPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isSummaryDetail) private var isDetail

    /// Creates a section.
    ///
    /// - Parameters:
    ///   - title: The section's title, for example "Usage history".
    ///   - graph: The lines, live and recorded.
    ///   - label: What VoiceOver calls the live graph, for example "CPU history".
    ///   - loadState: Whether the live graph has a reading, as the module's ring takes it: while one is on
    ///     its way VoiceOver reads "Loading", and a failed one dims the graph.
    ///   - keepsLegendInCombined: Whether the legend stays in an open block of the Combined dropdown. Only
    ///     for a graph whose colours mean something else in the ring above it.
    ///   - opensAt: The range drawn until the user picks one, if something of it is recorded.
    public init(
        title: LocalizedStringResource, graph: LiveGraph, label: LocalizedStringResource, loadState: LoadState,
        keepsLegendInCombined: Bool = false, opensAt: GraphRange = .live
    ) {
        self.title = title
        self.graph = graph
        self.label = label
        self.loadState = loadState
        self.keepsLegendInCombined = keepsLegendInCombined
        self.opensAt = opensAt
    }

    /// This section with `footer` under its graph and legend, inside it. An open block of the
    /// Combined dropdown leaves it out.
    public func footer(@ViewBuilder _ footer: () -> some View) -> Self {
        var section = self
        section.footer = AnyView(footer())
        return section
    }

    /// The graph's chart if `source` has its history.
    private func chart(in source: DropdownHistorySource?) -> HistoryChartSpec? {
        graph.chart.flatMap { chart in source?.charts.contains { $0.id == chart.id } == true ? chart : nil }
    }

    /// The ranges the menu offers with `source`.
    func ranges(in source: DropdownHistorySource?) -> [GraphRange] {
        chart(in: source) == nil ? [.live] : GraphRange.allCases
    }

    /// The range drawn with `source`: the one the user picked, as long as it can be shown. Without a
    /// pick, ``opensAt`` once the section has found something of it, and live until then.
    func range(in source: DropdownHistorySource?) -> GraphRange {
        guard let source, let chart = chart(in: source) else { return .live }
        let isRecorded = source.selection.recordedCharts.contains(chart.id)
        return source.selection.pickedRange(of: chart.id) ?? (isRecorded ? opensAt : .live)
    }

    /// Looks whether something of ``opensAt`` is recorded, while the user has picked no range.
    private func lookForRecorded() async {
        guard let stored = opensAt.stored, let source, let chart = chart(in: source),
            source.selection.pickedRange(of: chart.id) == nil
        else { return }
        let result = await source.load(chart.seriesKeys, stored)
        guard !Task.isCancelled else { return }
        if case .points(let points) = result, points.values.contains(where: { !$0.isEmpty }) {
            source.selection.recordedCharts.insert(chart.id)
        } else {
            source.selection.recordedCharts.remove(chart.id)
            source.selection.lastLoads[chart.id] = nil
        }
    }

    /// The lines of `chart` with the last `count` samples of `live`, in the order and the colours the
    /// recorded ranges have.
    static func series(
        of chart: HistoryChartSpec, with live: [LiveLine], palette: DropdownPalette, count: Int
    ) -> [ChartSeries] {
        chart.colored(by: palette).lines.map { line in
            let samples = live.first { $0.seriesKey == line.seriesKey }?.samples ?? []
            return ChartSeries(
                id: line.seriesKey, color: line.color, label: line.label, values: recent(samples, count: count))
        }
    }

    /// The last `count` of `samples`. When there are fewer, the time before the first one stays
    /// empty, so ten minutes always take the whole width.
    static func recent(_ samples: [Double], count: Int) -> [Double] {
        Array(repeating: .nan, count: max(count - samples.count, 0)) + samples.suffix(count)
    }

    /// The section; in an open block of the Combined dropdown only the live graph.
    public var body: some View {
        if isDetail {
            liveGraph
        } else {
            Tile(title: title) {
                menu
            } content: {
                if let source, let chart = chart(in: source), let stored = range(in: source).stored {
                    StoredGraph(chart: chart, range: stored, load: source.load, selection: source.selection)
                        .id(source.selection.deletions)
                } else if let source, let chart = chart(in: source), let stored = opensAt.stored,
                    source.selection.pickedRange(of: chart.id) == nil
                {
                    liveGraph(inRoomOf: chart, stored)
                } else {
                    liveGraph
                }
                footer
            }
            // Looks again after a deletion.
            .task(id: chart(in: source).map { "\($0.id) \(source?.selection.deletions ?? 0)" }) {
                await lookForRecorded()
            }
        }
    }

    private var menu: some View {
        let ranges = ranges(in: source)
        let shown = range(in: source)
        return Menu {
            Picker(selection: selection) {
                ForEach(ranges, id: \.self) { range in Text(range.title) }
            } label: {
                Text("Time range", bundle: .module)
            }
            .pickerStyle(.inline)
            .labelsHidden()
            if let source, ranges.count > 1 {
                Divider()
                Button {
                    openWindow(from: source)
                } label: {
                    Text("Open in Window", bundle: .module)
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(shown.title)
                // Ends where the values of the other sections do.
                RowChevron().padding(.trailing, -RowChevron.margin)
            }
            .contentShape(.rect)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel(Text("Time range", bundle: .module))
        .accessibilityValue(Text(shown.title))
    }

    private var selection: Binding<GraphRange> {
        Binding {
            range(in: source)
        } set: { range in
            withAnimation(DisclosureMotion.animation(reduceMotion: reduceMotion)) { pick(range, in: source) }
        }
    }

    /// Draws `range` of what `source` has from now on.
    func pick(_ range: GraphRange, in source: DropdownHistorySource?) {
        guard let source, let chart = chart(in: source) else { return }
        source.selection.setRange(range, of: chart.id)
    }

    /// Opens the history window, which carries on from the range on screen.
    func openWindow(from source: DropdownHistorySource) {
        if let stored = range(in: source).stored { source.selection.windowRange = stored }
        source.openWindow()
    }

    /// The live graph at the height `range` of `chart` takes.
    private func liveGraph(inRoomOf chart: HistoryChartSpec, _ range: HistoryRange) -> some View {
        ZStack(alignment: .top) {
            HistoryChartView(
                model: HistoryChartModel(spec: chart.colored(by: palette), range: range, points: [:]), now: .now,
                isCompact: true
            )
            .hidden()
            VStack(alignment: .leading, spacing: Tile<EmptyView, EmptyView>.spacing) { liveGraph }
        }
    }

    @ViewBuilder private var liveGraph: some View {
        let count = GraphRange.liveSampleCount(interval: samplingInterval)
        switch graph {
        case .recorded(let chart, let live, let showsLegend):
            let series = Self.series(of: chart, with: live, palette: palette, count: count)
            let domain = HistoryChartMath.domain(
                chart.scale, isMirrored: chart.isMirrored, values: series.flatMap(\.values))
            if chart.isMirrored, series.count == 2 {
                MirroredChart(
                    up: series[0], down: series[1], peak: domain.upperBound, isFilled: chart.isFilled, label: label,
                    format: chart.format,
                    loadState: loadState)
            } else {
                HistoryChart(
                    series: series, range: domain, stacked: false, isFilled: chart.isFilled, label: label,
                    format: chart.format,
                    loadState: loadState)
            }
            if showsLegend {
                legend(
                    zip(chart.lines, series).map { line, series in
                        LegendItem(
                            color: series.color, label: line.label,
                            value: live.first { $0.seriesKey == line.seriesKey }?.text ?? "")
                    })
            }
        case .parts(let series, let legend, let range, let stacked, let format, let chart):
            HistoryChart(
                series: series.map {
                    ChartSeries(
                        id: $0.id, color: $0.color, label: $0.label, values: Self.recent($0.values, count: count))
                }, range: range, stacked: stacked, isFilled: chart?.isFilled ?? true, label: label, format: format,
                loadState: loadState)
            self.legend(legend)
        }
    }

    /// What the colours are. The ring above an open block's graph mostly has the same ones.
    @ViewBuilder private func legend(_ items: [LegendItem]) -> some View {
        if !isDetail || keepsLegendInCombined { LegendRow(items: items) }
    }
}

/// A recorded range of one chart, drawn in the live graph's place.
private struct StoredGraph: View {
    let chart: HistoryChartSpec
    let range: HistoryRange
    let load: HistoryLoader
    let selection: HistoryRangeSelection
    @State private var feed: HistoryFeed
    @Environment(\.dropdownPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(
        chart: HistoryChartSpec, range: HistoryRange, load: @escaping HistoryLoader, selection: HistoryRangeSelection
    ) {
        self.chart = chart
        self.range = range
        self.load = load
        self.selection = selection
        _feed = State(wrappedValue: HistoryFeed(loaded: selection.lastLoads[chart.id]))
    }

    var body: some View {
        let key = HistoryRefreshKey(range: range, charts: [chart])
        let loaded = feed.current(for: key)
        let points: [String: [HistoryPoint]] = if case .points(let points) = loaded?.result { points } else { [:] }
        let model = HistoryChartModel(
            spec: chart.colored(by: palette), range: loaded?.range ?? range, points: points)
        // Drawn without points too, so the dropdown keeps its height while they load.
        HistoryChartView(model: model, now: loaded?.now ?? .now, isCompact: true)
            .overlay { status(loaded?.result, isEmpty: model.marks.isEmpty) }
            .task(id: key) {
                feed.animatesRangeChanges = !reduceMotion
                await feed.run(key, load: load)
            }
            .onChange(of: feed.loaded?.now) { selection.remember(feed.loaded, of: chart.id) }
    }

    @ViewBuilder private func status(_ result: HistoryLoadResult?, isEmpty: Bool) -> some View {
        switch result {
        case nil: LoadingIndicator()
        case .off: message(Text("History Is Off", bundle: .module))
        case .unavailable: message(Text("History Isn't Available", bundle: .module))
        case .points: if isEmpty { message(Text("No History Yet", bundle: .module)) }
        }
    }

    private func message(_ text: Text) -> some View {
        text.font(.subheadline).foregroundStyle(.secondary)
    }
}
