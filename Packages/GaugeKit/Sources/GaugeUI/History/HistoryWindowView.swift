import GaugeCore
import SwiftUI

/// The content of a module's history window: a range picker above one chart per spec.
public struct HistoryWindowView: View {
    private let title: String
    private let charts: [HistoryChartSpec]
    private let load: HistoryLoader
    private let openSettings: @MainActor () -> Void
    @Binding private var range: HistoryRange
    @State private var feed: HistoryFeed
    @Environment(\.dropdownPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Creates the window's content.
    ///
    /// When `charts` change identity (another module's history in the same window), the old
    /// data is dropped and loading starts again.
    ///
    /// - Parameters:
    ///   - name: The module's name, already localized.
    ///   - charts: The charts to draw, top to bottom, in the colours of the `\.dropdownPalette`.
    ///   - range: The selected range. The owner keeps it so it is remembered for the session.
    ///   - load: Fetches the buckets of the charts' series for a range.
    ///   - openSettings: Opens the settings page with the "Keep history" control.
    public init(
        name: String, charts: [HistoryChartSpec], range: Binding<HistoryRange>, load: @escaping HistoryLoader,
        openSettings: @escaping @MainActor () -> Void
    ) {
        self.init(name: name, charts: charts, range: range, load: load, openSettings: openSettings, feed: HistoryFeed())
    }

    /// Creates the content with its own `feed`, already loaded for previews and rendering tests.
    init(
        name: String, charts: [HistoryChartSpec], range: Binding<HistoryRange>, load: @escaping HistoryLoader,
        openSettings: @escaping @MainActor () -> Void, feed: HistoryFeed
    ) {
        self.title = Self.title(name: name)
        self.charts = charts
        self.load = load
        self.openSettings = openSettings
        _range = range
        _feed = State(initialValue: feed)
    }

    /// "CPU history", the title above the charts and of the window.
    public static func title(name: String) -> String {
        String(localized: "\(name) history", bundle: .module)
    }

    private var key: HistoryRefreshKey { HistoryRefreshKey(range: range, charts: charts) }

    /// The window's content.
    public var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 16) {
                Text(verbatim: title)
                    .font(.title3.weight(.semibold))
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                Picker(selection: $range) {
                    ForEach(HistoryRange.allCases) { range in
                        Text(range.title).tag(range)
                    }
                } label: {
                    Text("Time range", bundle: .module)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(20)
        .task(id: key) {
            feed.animatesRangeChanges = !reduceMotion
            await feed.run(key, load: load)
        }
    }

    @ViewBuilder private var content: some View {
        switch feed.current(for: key)?.result {
        case nil:
            LoadingIndicator()
        case .off:
            ContentUnavailableView {
                Label {
                    Text("History Is Off", bundle: .module)
                } icon: {
                    Image(systemName: "clock")
                }
            } actions: {
                Button {
                    openSettings()
                } label: {
                    Text("Open Settings", bundle: .module)
                }
            }
        case .unavailable:
            ContentUnavailableView {
                Label {
                    Text("History Isn't Available", bundle: .module)
                } icon: {
                    Image(systemName: "exclamationmark.triangle")
                }
            }
        case .points(let points):
            if let loaded = feed.current(for: key), hasPoints(points) {
                VStack(spacing: 20) {
                    ForEach(charts) { spec in
                        HistoryChartView(
                            model: HistoryChartModel(
                                spec: spec.colored(by: palette), range: loaded.range, points: points),
                            now: loaded.now, showsTitle: charts.count > 1)
                    }
                }
            } else {
                ContentUnavailableView {
                    Label {
                        Text("No History Yet", bundle: .module)
                    } icon: {
                        Image(systemName: "chart.xyaxis.line")
                    }
                }
            }
        }
    }

    private func hasPoints(_ points: [String: [HistoryPoint]]) -> Bool {
        charts.flatMap(\.seriesKeys).contains { !(points[$0] ?? []).isEmpty }
    }
}
