import GaugeCore
import SwiftUI

/// A two-way history graph: `up` above a centre line and `down` mirrored below it.
///
/// Used for paired rates such as network download/upload and disk read/write, so both
/// directions share one time axis and one scale. VoiceOver reads it as one element:
/// `label`, then each direction's latest raw value.
public struct MirroredChart: View {
    private let upSeries: ChartSeries
    private let downSeries: ChartSeries
    private let peak: Double
    private let isFilled: Bool
    private let label: LocalizedStringResource
    private let format: @Sendable (Double) -> String
    private let loadState: LoadState

    /// Creates a mirrored chart.
    ///
    /// - Parameters:
    ///   - up: The series drawn above the centre line.
    ///   - down: The series drawn below it.
    ///   - peak: The scale for both halves: the chart spans `-peak...peak`, and samples are
    ///     clamped to `0...peak` before plotting. A non-positive peak is treated as 1.
    ///   - isFilled: Whether the areas between the lines and the centre are filled.
    ///   - label: What VoiceOver calls the chart, for example "Network history".
    ///   - format: Formats a raw sample for VoiceOver, for example as a byte rate.
    ///   - loadState: What the chart says without samples, as in ``HistoryChart``.
    public init(
        up upSeries: ChartSeries, down downSeries: ChartSeries, peak: Double, isFilled: Bool = true,
        label: LocalizedStringResource, format: @escaping @Sendable (Double) -> String, loadState: LoadState = .ready
    ) {
        self.upSeries = upSeries
        self.downSeries = downSeries
        self.peak = peak
        self.isFilled = isFilled
        self.label = label
        self.format = format
        self.loadState = loadState
    }

    /// `values` negated, so they plot below the centre line.
    public nonisolated static func mirroredValues(_ values: [Double]) -> [Double] {
        values.map { -$0 }
    }

    /// `values` clamped to `0...peak` (non-finite samples pass through and are skipped when plotted).
    nonisolated static func plottedValues(_ values: [Double], peak: Double) -> [Double] {
        values.map { $0.isFinite ? min(max($0, 0), peak) : $0 }
    }

    /// The scale actually used: `peak`, or 1 when it isn't positive and finite.
    nonisolated static func scale(peak: Double) -> Double {
        peak.isFinite && peak > 0 ? peak : 1
    }

    /// The chart.
    public var body: some View {
        let scale = Self.scale(peak: peak)
        let above = ChartSeries(
            id: upSeries.id, color: upSeries.color, values: Self.plottedValues(upSeries.values, peak: scale))
        let below = ChartSeries(
            id: downSeries.id, color: downSeries.color,
            values: Self.mirroredValues(Self.plottedValues(downSeries.values, peak: scale)))
        AreaLineChart(
            points: HistoryChart.overlaidPoints([above, below], baseline: 0),
            colors: [upSeries.id: upSeries.color, downSeries.id: downSeries.color],
            sampleCount: max(upSeries.values.count, downSeries.values.count),
            domain: -scale...scale,
            showsCentreLine: true,
            isFilled: isFilled,
            label: label,
            summary: HistoryChart.accessibilitySummary([upSeries, downSeries], format: format),
            loadState: loadState)
    }
}
