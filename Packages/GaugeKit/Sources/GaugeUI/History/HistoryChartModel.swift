import GaugeCore
import SwiftUI

/// Everything one chart draws, worked out once per load so hovering never recomputes it.
struct HistoryChartModel {
    let spec: HistoryChartSpec
    let range: HistoryRange
    /// Each series' buckets with non-finite values dropped, oldest first.
    let buckets: [String: [HistoryPoint]]
    let domain: ClosedRange<Double>
    let marks: [HistoryMark]
    /// The marks grouped into continuous runs, each drawn as one band and one line.
    let runs: [HistoryRun]
    /// The VoiceOver summary, one sentence per series with data.
    let summary: [String]

    init(spec: HistoryChartSpec, range: HistoryRange, points: [String: [HistoryPoint]]) {
        let buckets = Dictionary(
            uniqueKeysWithValues: spec.seriesKeys.map { key in
                (key, (points[key] ?? []).filter { $0.min.isFinite && $0.average.isFinite && $0.max.isFinite })
            })
        let domain = HistoryChartMath.domain(spec.scale, layout: spec.layout, points: buckets)
        self.spec = spec
        self.range = range
        self.buckets = buckets
        self.domain = domain
        let marks = HistoryMark.marks(spec: spec, range: range, buckets: buckets, domain: domain)
        self.marks = marks
        self.runs = HistoryRun.runs(of: marks)
        self.summary = HistoryChartMath.summary(spec, points: buckets)
    }

    /// The figures of a chart with a single series; nil for more, where they would need a table.
    var figures: HistoryFigures? {
        guard spec.lines.count == 1, let line = spec.lines.first else { return nil }
        return HistoryChartMath.figures(buckets[line.seriesKey] ?? [])
    }

    var isMirrored: Bool {
        if case .mirrored = spec.layout { return true }
        return false
    }

    /// Mirrored charts and signed scales get a zero line.
    var showsZeroRule: Bool {
        if case .signedPeak = spec.scale { return true }
        return isMirrored
    }
}

/// One plotted bucket: a band from `low` to `high` and the `average` line, already negated
/// for the lower half of a mirrored chart and clamped to the value axis.
struct HistoryMark: Identifiable {
    /// The line's index in the spec and the bucket time: unique within one chart.
    struct Key: Hashable {
        let seriesIndex: Int
        let time: Int64
    }

    let id: Key
    /// The run the bucket belongs to, "<key>#<n>" for the n-th continuous run of its series.
    let series: String
    let color: Color
    let date: Date
    let low: Double
    let average: Double
    let high: Double
    /// The only bucket of its run, so it draws as a point (a line needs two).
    let isLone: Bool

    /// Every bucket of `spec`, one series name per continuous run.
    static func marks(
        spec: HistoryChartSpec, range: HistoryRange, buckets: [String: [HistoryPoint]],
        domain: ClosedRange<Double>
    ) -> [HistoryMark] {
        let downKey: String? = if case .mirrored(_, let down) = spec.layout { down.seriesKey } else { nil }
        let clamp = { (value: Double) in min(max(value, domain.lowerBound), domain.upperBound) }
        return spec.lines.enumerated().flatMap { seriesIndex, line in
            let isDown = line.seriesKey == downKey
            let runs = HistorySegments.split(buckets[line.seriesKey] ?? [], gapThreshold: range.gapThreshold)
            return runs.enumerated().flatMap { runIndex, run in
                run.map { point in
                    HistoryMark(
                        id: Key(seriesIndex: seriesIndex, time: point.time),
                        series: "\(line.seriesKey)#\(runIndex)", color: line.color, date: point.date,
                        low: clamp(isDown ? -point.max : point.min),
                        average: clamp(isDown ? -point.average : point.average),
                        high: clamp(isDown ? -point.min : point.max), isLone: run.count == 1)
                }
            }
        }
    }
}

/// One continuous run of a series: buckets with no gap between them, oldest first.
struct HistoryRun: Identifiable {
    /// The run's series name, "<key>#<n>".
    let id: String
    let color: Color
    let marks: [HistoryMark]

    /// `marks` split where the series name changes, in drawing order.
    static func runs(of marks: [HistoryMark]) -> [HistoryRun] {
        marks.chunked { $0.series == $1.series }.compactMap { chunk in
            chunk.first.map { HistoryRun(id: $0.series, color: $0.color, marks: Array(chunk)) }
        }
    }
}

extension Array {
    /// Splits the array wherever `belongsTogether` is false for two neighbours.
    fileprivate func chunked(by belongsTogether: (Element, Element) -> Bool) -> [ArraySlice<Element>] {
        guard !isEmpty else { return [] }
        let breaks = indices.dropFirst().filter { !belongsTogether(self[$0 - 1], self[$0]) }
        return zip([startIndex] + breaks, breaks + [endIndex]).map { self[$0..<$1] }
    }
}
