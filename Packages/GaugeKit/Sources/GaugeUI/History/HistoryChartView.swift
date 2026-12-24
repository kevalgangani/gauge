import GaugeCore
import SwiftUI

/// A recorded chart: its title, the chart, and its legend with the figures of a single series.
///
/// The plot depends only on the model, so hovering redraws just the hover layer and legend.
struct HistoryChartView: View {
    let model: HistoryChartModel
    /// The right edge of the time axis: when the points were loaded.
    let now: Date
    /// Whether the chart has its title above it; one alone in the window doesn't need it.
    let showsTitle: Bool
    /// Whether it is drawn in a dropdown: as tall as the live graph, without title, values at the
    /// side and figures.
    let isCompact: Bool
    @State private var hover: HistoryHoverTracker

    /// The height of the plot in a dropdown, without the row of times under it.
    private static let compactPlotHeight: CGFloat = 60

    /// Creates a chart; `hoverTime` pins the hover, for previews and rendering tests.
    init(
        model: HistoryChartModel, now: Date, showsTitle: Bool = true, isCompact: Bool = false, hoverTime: Int64? = nil
    ) {
        self.model = model
        self.now = now
        self.showsTitle = showsTitle && !isCompact
        self.isCompact = isCompact
        let tracker = HistoryHoverTracker()
        tracker.time = hoverTime
        _hover = State(initialValue: tracker)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if showsTitle {
                Text(model.spec.title)
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
            }
            if isCompact {
                chart.frame(height: Self.compactPlotHeight + HistoryPlot.timeAxisHeight)
                HistoryLegend(model: model, hover: hover)
            } else {
                chart.frame(minHeight: 100, maxHeight: .infinity)
                HStack(spacing: 16) {
                    HistoryLegend(model: model, hover: hover)
                    if let figures = model.figures { HistoryFiguresRow(figures: figures, format: model.spec.format) }
                }
            }
        }
    }

    private var chart: some View {
        HistoryPlot(model: model, now: now, showsValues: !isCompact, hover: hover)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: HistoryAudioGraph.label(title: model.spec.subject, range: model.range)))
            .accessibilityValue(accessibilityValue)
            .accessibilityChartDescriptor(
                HistoryAudioGraph(
                    title: model.spec.title, range: model.range, spec: model.spec, points: model.buckets))
    }

    private var accessibilityValue: Text {
        model.summary.isEmpty
            ? Text("No data", bundle: .module)
            : Text(verbatim: model.summary.formatted(.list(type: .and, width: .narrow)))
    }
}

/// "Average 36%  Highest 100%  Lowest 15%", for a chart with one series.
private struct HistoryFiguresRow: View {
    let figures: HistoryFigures
    let format: @Sendable (Double) -> String

    var body: some View {
        HStack(spacing: 16) {
            figure(Text("Average", bundle: .module), figures.average)
            figure(Text("Highest", bundle: .module), figures.highest)
            figure(Text("Lowest", bundle: .module), figures.lowest)
        }
        .font(.caption)
        .fixedSize()
    }

    private func figure(_ name: Text, _ value: Double) -> some View {
        HStack(spacing: 4) {
            name.foregroundStyle(.secondary)
            Text(verbatim: format(value)).fontWeight(.semibold).monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }
}
