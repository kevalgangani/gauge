import Accessibility
import GaugeCore
import SwiftUI

/// The VoiceOver Audio Graph of one history chart: time across, one series of averages per line.
struct HistoryAudioGraph: AXChartDescriptorRepresentable {
    let title: LocalizedStringResource
    let range: HistoryRange
    let spec: HistoryChartSpec
    let points: [String: [HistoryPoint]]

    /// "Network history, last 24 hours": the chart's VoiceOver label, one phrase per range.
    static func label(title: LocalizedStringResource, range: HistoryRange) -> String {
        let name = String(localized: title)
        return switch range {
        case .hour: String(localized: "\(name) history, last hour", bundle: .module)
        case .day: String(localized: "\(name) history, last 24 hours", bundle: .module)
        case .week: String(localized: "\(name) history, last 7 days", bundle: .module)
        case .month: String(localized: "\(name) history, last 30 days", bundle: .module)
        }
    }

    func makeChartDescriptor() -> AXChartDescriptor {
        let buckets = spec.lines.map { line in
            (points[line.seriesKey] ?? []).filter { $0.average.isFinite }
        }
        let times = buckets.flatMap { $0.map { Double($0.time) } }
        let first = times.min() ?? 0
        let averages = buckets.flatMap { $0.map(\.average) }
        let style = HistoryChartMath.timeStyle(for: range)
        let format = spec.format
        let xAxis = AXNumericDataAxisDescriptor(
            title: String(localized: "Time", bundle: .module), range: first...(times.max() ?? first),
            gridlinePositions: []
        ) { Date(timeIntervalSince1970: $0).formatted(style) }
        let low = min(averages.min() ?? 0, 0)
        let yAxis = AXNumericDataAxisDescriptor(
            title: String(localized: "Value", bundle: .module), range: low...max(averages.max() ?? 1, low),
            gridlinePositions: []
        ) { format($0) }
        let series = zip(spec.lines, buckets).map { line, points in
            AXDataSeriesDescriptor(
                name: String(localized: line.label), isContinuous: true,
                dataPoints: points.map { AXDataPoint(x: Double($0.time), y: $0.average) })
        }
        return AXChartDescriptor(
            title: Self.label(title: spec.subject, range: range),
            summary: HistoryChartMath.text(of: HistoryChartMath.summary(spec, points: points)),
            xAxis: xAxis, yAxis: yAxis, additionalAxes: [], series: series)
    }

    func updateChartDescriptor(_ descriptor: AXChartDescriptor) {}
}
