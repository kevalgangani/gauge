import GaugeCore
import Observation
import SwiftUI

/// The hovered time of one chart. Only the views that read it (overlay and legend) redraw
/// when it changes, so the chart's marks stay put while the pointer moves.
@Observable @MainActor final class HistoryHoverTracker {
    /// Unix seconds under the pointer, or `nil` when it is outside the plot.
    var time: Int64?
}

/// The buckets under the pointer: each series' nearest bucket within the gap threshold.
struct HistoryHover {
    struct Entry {
        let line: HistoryLine
        let point: HistoryPoint
        let text: String
    }

    /// Where the rule is drawn: the hovered bucket closest to the pointer.
    let date: Date
    let entries: [Entry]

    /// `nil` when no series has a bucket close enough to `time`.
    init?(model: HistoryChartModel, time: Int64) {
        let entries = model.spec.lines.compactMap { line -> Entry? in
            let buckets = model.buckets[line.seriesKey] ?? []
            guard let point = HistoryChartMath.nearest(buckets, to: time, within: model.range.gapThreshold) else {
                return nil
            }
            return Entry(
                line: line, point: point, text: Self.text(point, format: model.spec.format, range: model.range))
        }
        guard let closest = entries.min(by: { abs($0.point.time - time) < abs($1.point.time - time) }) else {
            return nil
        }
        self.date = closest.point.date
        self.entries = entries
    }

    /// The average, plus "min–max" for buckets coarser than 2 s.
    private static func text(_ point: HistoryPoint, format: (Double) -> String, range: HistoryRange) -> String {
        let average = format(point.average)
        guard range.resolution > 2 else { return average }
        let low = format(point.min)
        let high = format(point.max)
        return String(localized: "\(average) (\(low)–\(high))", bundle: .module)
    }
}

/// Tracks the pointer over the plot and draws the hover rule and annotation.
///
/// The annotation sits in the plot area beside the rule (right of it in the left half, left of it in
/// the right half), so it never covers the axis labels. One with more lines than the plot has room
/// for reaches over its top, onto the title.
struct HistoryHoverLayer: View {
    let model: HistoryChartModel
    /// Where times lie in the plot, which this layer covers exactly.
    let geometry: HistoryPlotGeometry
    let hover: HistoryHoverTracker

    var body: some View {
        let plot = geometry.rect
        ZStack(alignment: .topLeading) {
            Rectangle().fill(.clear).contentShape(Rectangle())
                .onContinuousHover { phase in
                    let time = time(at: phase)
                    if hover.time != time { hover.time = time }
                }
            if let time = hover.time, let current = HistoryHover(model: model, time: time) {
                marker(current, ruleX: geometry.xPosition(of: current.date) - plot.minX, plot: plot)
            }
        }
    }

    private func marker(_ current: HistoryHover, ruleX: CGFloat, plot: CGRect) -> some View {
        let onRight = ruleX > plot.width / 2
        // Overlays, which a tall annotation can reach out of without moving the rule or itself.
        return Color.clear
            .frame(width: plot.width, height: plot.height)
            .overlay(alignment: .topLeading) {
                Rectangle().fill(Color.secondary)
                    .frame(width: 1, height: plot.height)
                    .offset(x: ruleX)
            }
            .overlay(alignment: .topLeading) {
                HistoryHoverAnnotation(hover: current, style: HistoryChartMath.timeStyle(for: model.range))
                    .fixedSize()
                    .alignmentGuide(.leading) { size in onRight ? size.width - (ruleX - 6) : -(ruleX + 6) }
                    .alignmentGuide(.top) { size in
                        -Self.annotationTop(height: size.height, plotHeight: plot.height)
                    }
            }
            .foregroundStyle(.primary)
            .allowsHitTesting(false)
    }

    /// Space between the annotation and the top and bottom of the plot.
    nonisolated static let annotationInset: CGFloat = 4

    /// Where the top of an annotation of `height` lies below that of the plot: just inside it, or above
    /// it when the annotation would otherwise reach the times under the plot.
    nonisolated static func annotationTop(height: CGFloat, plotHeight: CGFloat) -> CGFloat {
        min(annotationInset, plotHeight - annotationInset - height)
    }

    /// The hovered time in Unix seconds, or `nil` when the pointer left the plot.
    private func time(at phase: HoverPhase) -> Int64? {
        guard case .active(let location) = phase else { return nil }
        return geometry.time(atX: location.x + geometry.rect.minX)
    }
}

/// The legend under a chart: each series' value at the hovered bucket, or its latest value.
struct HistoryLegend: View {
    let model: HistoryChartModel
    let hover: HistoryHoverTracker

    var body: some View {
        let current = hover.time.flatMap { HistoryHover(model: model, time: $0) }
        LegendRow(
            items: model.spec.lines.map { line in
                let point =
                    current == nil
                    ? model.buckets[line.seriesKey]?.last
                    : current?.entries.first { $0.line.seriesKey == line.seriesKey }?.point
                return LegendItem(
                    color: line.color, label: line.label, value: point.map { model.spec.format($0.average) } ?? "")
            })
    }
}

/// The small label beside the hover rule: the time, then each series' value.
struct HistoryHoverAnnotation: View {
    let hover: HistoryHover
    let style: Date.FormatStyle

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(hover.date, format: style)
                .foregroundStyle(.secondary)
            ForEach(hover.entries.indices, id: \.self) { index in
                let entry = hover.entries[index]
                HStack(spacing: 4) {
                    // Smaller than a SeriesDot, beside smaller text.
                    Circle().fill(entry.line.color).frame(width: 6, height: 6)
                    Text(entry.line.label)
                    Text(verbatim: entry.text).monospacedDigit()
                }
            }
        }
        .font(.caption)
        .padding(6)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
    }
}
