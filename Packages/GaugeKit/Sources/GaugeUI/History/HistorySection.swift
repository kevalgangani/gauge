import GaugeCore
import SwiftUI

/// The samples a ``HistorySection`` draws for the last ten minutes, and how.
public enum LiveGraph {
    /// Lines on one axis, on top of each other when `stacked`; see ``HistoryChart``.
    case lines([ChartSeries], range: ClosedRange<Double>, stacked: Bool)
    /// Two directions on either side of a line, up to `peak`; see ``MirroredChart``.
    case mirrored(up: ChartSeries, down: ChartSeries, peak: Double)  // swiftlint:disable:this identifier_name
}

/// A dropdown's graph with a menu for the time it covers: the last ten minutes live, or up to 30
/// days from the recorded history, drawn in place. The menu also opens the history window.
///
/// Every module's main graph is one of these. A recorded range draws the chart with `chartID` from
/// the `\.historySource`, in the user's colours. Without that chart, or with history off, the menu
/// has only the last ten minutes.
public struct HistorySection: View {
    private let title: LocalizedStringResource
    private let chartID: String?
    private let live: LiveGraph
    private let legend: [LegendItem]
    private let label: LocalizedStringResource
    private let format: @Sendable (Double) -> String
    private let isAvailable: Bool
    @Environment(\.historySource) private var source
    @Environment(\.samplingInterval) private var samplingInterval
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Creates a section.
    ///
    /// - Parameters:
    ///   - title: The section's title, for example "Usage history".
    ///   - chartID: The ``HistoryChartSpec/id`` of this graph's recorded history; `nil` for a graph
    ///     nothing is recorded for.
    ///   - live: The module's samples, oldest first; only the last ten minutes are drawn.
    ///   - legend: The legend under the live graph. A recorded range has its own.
    ///   - label: What VoiceOver calls the live graph, for example "CPU history".
    ///   - format: Formats a sample for VoiceOver.
    ///   - isAvailable: `false` dims the live graph and reads "No data".
    public init(
        title: LocalizedStringResource, chartID: String?, live: LiveGraph, legend: [LegendItem],
        label: LocalizedStringResource, format: @escaping @Sendable (Double) -> String, isAvailable: Bool
    ) {
        self.title = title
        self.chartID = chartID
        self.live = live
        self.legend = legend
        self.label = label
        self.format = format
        self.isAvailable = isAvailable
    }

    private func chart(in source: DropdownHistorySource?) -> HistoryChartSpec? {
        source?.charts.first { $0.id == chartID }
    }

    /// The ranges the menu offers with `source`.
    func ranges(in source: DropdownHistorySource?) -> [GraphRange] {
        chart(in: source) == nil ? [.live] : GraphRange.allCases
    }

    /// The range drawn with `source`: the one the user picked, as long as it can be shown.
    func range(in source: DropdownHistorySource?) -> GraphRange {
        guard let source, let chart = chart(in: source) else { return .live }
        return source.selection.range(of: chart.id)
    }

    /// The last `count` of `samples`. When there are fewer, the time before the first one stays
    /// empty, so ten minutes always take the whole width.
    static func recent(_ samples: [Double], count: Int) -> [Double] {
        Array(repeating: .nan, count: max(count - samples.count, 0)) + samples.suffix(count)
    }

    /// The section.
    public var body: some View {
        Tile(title: title) {
            menu
        } content: {
            if let source, let chart = chart(in: source), let stored = range(in: source).stored {
                StoredGraph(chart: chart, range: stored, load: source.load)
            } else {
                liveGraph
                LegendRow(items: legend)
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
                    // Carry on in the window from the range on screen.
                    if let stored = shown.stored { source.selection.windowRange = stored }
                    source.openWindow()
                } label: {
                    Text("Open in Window", bundle: .module)
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(shown.title)
                RowChevron()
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
            guard let source, let chart = chart(in: source) else { return }
            withAnimation(DisclosureMotion.animation(reduceMotion: reduceMotion)) {
                source.selection.setRange(range, of: chart.id)
            }
        }
    }

    @ViewBuilder private var liveGraph: some View {
        switch live {
        case .lines(let series, let range, let stacked):
            HistoryChart(
                series: series.map(recent), range: range, stacked: stacked, label: label, format: format,
                isAvailable: isAvailable)
        case .mirrored(let upper, let lower, let peak):
            MirroredChart(
                up: recent(upper), down: recent(lower), peak: peak, label: label, format: format,
                isAvailable: isAvailable)
        }
    }

    private func recent(_ series: ChartSeries) -> ChartSeries {
        ChartSeries(
            id: series.id, color: series.color, label: series.label,
            values: Self.recent(series.values, count: GraphRange.liveSampleCount(interval: samplingInterval)))
    }
}

/// A recorded range of one chart, drawn in the live graph's place.
private struct StoredGraph: View {
    let chart: HistoryChartSpec
    let range: HistoryRange
    let load: HistoryLoader
    @State private var feed = HistoryFeed()
    @Environment(\.dropdownPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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
