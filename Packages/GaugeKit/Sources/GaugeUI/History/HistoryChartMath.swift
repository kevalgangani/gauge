import Foundation
import GaugeCore

/// The pure calculations behind the history charts, kept out of the views for testing.
enum HistoryChartMath {
    /// The value axis for `scale`, given the loaded points.
    static func domain(
        _ scale: HistoryScale, layout: HistoryChartSpec.Layout, points: [String: [HistoryPoint]]
    ) -> ClosedRange<Double> {
        let buckets = HistoryChartSpec.keys(of: layout).flatMap { points[$0] ?? [] }
        let isMirrored = if case .mirrored = layout { true } else { false }
        return domain(scale, isMirrored: isMirrored, values: buckets.flatMap { [$0.min, $0.max] })
    }

    /// The value axis for `scale` that has room for `values`, whether samples or the extremes of
    /// recorded buckets.
    static func domain(_ scale: HistoryScale, isMirrored: Bool, values: [Double]) -> ClosedRange<Double> {
        let values = values.filter(\.isFinite)
        switch scale {
        case .fixed(let range):
            return range
        case .peak(let floor):
            let peak = nonZero(Swift.max(floor, values.max() ?? 0))
            return isMirrored ? -peak...peak : 0...peak
        case .signedPeak(let floor):
            let peak = nonZero(Swift.max(floor, values.map(abs).max() ?? 0))
            return -peak...peak
        }
    }

    /// `peak`, or 1 when it would give the axis no height (a zero or bad floor and no data).
    private static func nonZero(_ peak: Double) -> Double {
        peak.isFinite && peak > 0 ? peak : 1
    }

    /// The point closest to `time` in time-sorted `points`, if it is at most `within` seconds away.
    static func nearest(_ points: [HistoryPoint], to time: Int64, within: Int64) -> HistoryPoint? {
        guard !points.isEmpty else { return nil }
        var low = 0
        var high = points.count - 1
        while low < high {
            let mid = (low + high) / 2
            if points[mid].time < time { low = mid + 1 } else { high = mid }
        }
        let candidates = [low - 1, low].filter { points.indices.contains($0) }.map { points[$0] }
        guard let best = candidates.min(by: { abs($0.time - time) < abs($1.time - time) }) else { return nil }
        return abs(best.time - time) <= within ? best : nil
    }

    /// One sentence per series with data: "CPU: average 25%, peak 90%".
    static func summary(_ spec: HistoryChartSpec, points: [String: [HistoryPoint]]) -> [String] {
        spec.lines.compactMap { line in
            let buckets = (points[line.seriesKey] ?? []).filter { $0.average.isFinite && $0.max.isFinite }
            guard let peak = buckets.map(\.max).max() else { return nil }
            let label = String(localized: line.label)
            let average = spec.format(mean(buckets))
            let peakText = spec.format(peak)
            return String(localized: "\(label): average \(average), peak \(peakText).", bundle: .module)
        }
    }

    /// `sentences` read as one text, joined as the language joins its sentences.
    static func text(of sentences: [String]) -> String {
        guard let first = sentences.first else { return "" }
        return sentences.dropFirst().reduce(first) { before, next in
            String(localized: "history.sentences", defaultValue: "\(before) \(next)", bundle: .module)
        }
    }

    /// The average, highest and lowest reading in `buckets`; nil without any.
    static func figures(_ buckets: [HistoryPoint]) -> HistoryFigures? {
        guard let highest = buckets.map(\.max).max(), let lowest = buckets.map(\.min).min() else { return nil }
        return HistoryFigures(average: mean(buckets), highest: highest, lowest: lowest)
    }

    /// Hour and minute, plus weekday and day for the ranges that span several days.
    static func timeStyle(for range: HistoryRange) -> Date.FormatStyle {
        switch range {
        case .hour, .day: .dateTime.hour().minute()
        case .week, .month: .dateTime.weekday(.abbreviated).day().hour().minute()
        }
    }

    /// The readings' mean, weighting each bucket by how many readings it holds.
    private static func mean(_ buckets: [HistoryPoint]) -> Double {
        let weights = buckets.map { Double(Swift.max($0.count, 1)) }
        let total = weights.reduce(0, +)
        guard total > 0 else { return 0 }
        return zip(buckets, weights).map { $0.average * $1 }.reduce(0, +) / total
    }
}

/// What a series comes to over a range.
struct HistoryFigures: Equatable {
    let average: Double
    let highest: Double
    let lowest: Double
}

extension HistoryChartSpec {
    /// The stored keys a layout draws, without needing a whole spec.
    static func keys(of layout: Layout) -> [String] {
        switch layout {
        case .lines(let lines): lines.map(\.seriesKey)
        case .mirrored(let upper, let lower): [upper.seriesKey, lower.seriesKey]
        }
    }
}
