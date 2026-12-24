import GaugeCore
import SwiftUI

/// One line in a dropdown graph: its identity, colour, VoiceOver name and samples, oldest first.
public struct ChartSeries: Identifiable, Sendable {
    /// Stable identifier, unique within one chart, for example "user".
    public let id: String
    /// The series colour; use a ``GaugeColor`` member.
    public let color: Color
    /// The name VoiceOver reads before the series' latest value, for example "User";
    /// `nil` reads the value alone.
    public let label: LocalizedStringResource?
    /// The samples, oldest first. Series of different lengths are aligned on the newest sample.
    public let values: [Double]

    /// Creates a series.
    public init(id: String, color: Color, label: LocalizedStringResource? = nil, values: [Double]) {
        self.id = id
        self.color = color
        self.label = label
        self.values = values
    }
}

/// A plotted sample: the band from `lower` to `upper` at `index` for one series.
public struct StackedPoint: Hashable, Sendable {
    /// The ``ChartSeries/id`` the point belongs to.
    public let series: String
    /// The sample's position on the shared time axis (0 is the oldest sample of the longest series).
    public let index: Int
    /// Bottom of the band: the total of the series drawn below it, or the baseline.
    public let lower: Double
    /// Top of the band.
    public let upper: Double

    /// Creates a point.
    public init(series: String, index: Int, lower: Double, upper: Double) {
        self.series = series
        self.index = index
        self.lower = lower
        self.upper = upper
    }
}

/// The graph tile's history: a line per series, with the area below it filled, about 60 pt tall, no
/// axes.
///
/// With `stacked`, each series sits on top of the ones before it (CPU system on user);
/// otherwise every series is drawn from the bottom of `range`, overlapping.
/// VoiceOver reads the chart as one element: `label`, then each series' latest raw value.
public struct HistoryChart: View {
    private let series: [ChartSeries]
    private let range: ClosedRange<Double>
    private let stacked: Bool
    private let isFilled: Bool
    private let label: LocalizedStringResource
    private let format: @Sendable (Double) -> String
    private let loadState: LoadState

    /// Creates a history chart.
    ///
    /// - Parameters:
    ///   - series: The series to draw, bottom to top.
    ///   - range: The y-axis domain; values outside it are clamped.
    ///   - stacked: Whether series accumulate on top of each other.
    ///   - isFilled: Whether the area below each line is filled. Those that are stacked always are: without
    ///     their areas nobody could tell that they add up.
    ///   - label: What VoiceOver calls the chart, for example "CPU history".
    ///   - format: Formats a raw sample for VoiceOver; defaults to a whole percentage of 1.
    ///   - loadState: Without samples VoiceOver reads "Loading", or "No data" once a read failed, which also
    ///     dims the chart.
    public init(
        series: [ChartSeries], range: ClosedRange<Double>, stacked: Bool, isFilled: Bool = true,
        label: LocalizedStringResource,
        format: @escaping @Sendable (Double) -> String = { Formatters.percent($0) }, loadState: LoadState = .ready
    ) {
        self.series = series
        self.range = range
        self.stacked = stacked
        self.isFilled = isFilled || stacked
        self.label = label
        self.format = format
        self.loadState = loadState
    }

    /// One VoiceOver phrase per series with a finite sample: its label and latest raw value.
    public nonisolated static func accessibilitySummary(
        _ series: [ChartSeries], format: (Double) -> String
    ) -> [String] {
        series.compactMap { line in
            guard let latest = line.values.last(where: \.isFinite) else { return nil }
            let value = format(latest)
            guard let label = line.label else { return value }
            return String(localized: "\(String(localized: label)): \(value)", bundle: .module)
        }
    }

    /// What VoiceOver reads as a chart's value: the phrases of its series, or why there are none. Samples
    /// from before a module was stopped are drawn while it loads, but aren't read out as if they were now's.
    static func spoken(_ summary: [String], _ loadState: LoadState = .ready) -> Text {
        let value =
            loadState == .ready && !summary.isEmpty ? summary.formatted(.list(type: .and, width: .narrow)) : nil
        return Text(verbatim: ValueRow.spokenText(loadState.text(value)))
    }

    /// Cumulative bands per sample index, series in order, aligned on the newest sample.
    ///
    /// Non-finite samples are skipped and add nothing to the series above them.
    public nonisolated static func stackedPoints(_ series: [ChartSeries]) -> [StackedPoint] {
        let length = series.map(\.values.count).max() ?? 0
        var totals = [Double](repeating: 0, count: length)
        var points: [StackedPoint] = []
        for line in series {
            for (index, value) in aligned(line.values, length: length) {
                let lower = totals[index]
                totals[index] = lower + value
                points.append(StackedPoint(series: line.id, index: index, lower: lower, upper: lower + value))
            }
        }
        return points
    }

    /// Bands from `baseline` to each finite sample, aligned on the newest sample.
    nonisolated static func overlaidPoints(_ series: [ChartSeries], baseline: Double) -> [StackedPoint] {
        let length = series.map(\.values.count).max() ?? 0
        return series.flatMap { line in
            aligned(line.values, length: length).map { index, value in
                StackedPoint(series: line.id, index: index, lower: baseline, upper: value)
            }
        }
    }

    /// The finite samples of `values` with their index on an axis of `length` samples.
    nonisolated static func aligned(_ values: [Double], length: Int) -> [(index: Int, value: Double)] {
        let offset = length - values.count
        return values.enumerated().compactMap { index, value in
            value.isFinite ? (offset + index, value) : nil
        }
    }

    /// The chart.
    public var body: some View {
        AreaLineChart(
            points: stacked
                ? Self.stackedPoints(series) : Self.overlaidPoints(series, baseline: range.lowerBound),
            colors: Dictionary(series.map { ($0.id, $0.color) }, uniquingKeysWith: { first, _ in first }),
            sampleCount: series.map(\.values.count).max() ?? 0,
            domain: range,
            showsCentreLine: false,
            isFilled: isFilled,
            label: label,
            summary: Self.accessibilitySummary(series, format: format),
            loadState: loadState)
    }
}
