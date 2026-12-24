import GaugeCore
import SwiftUI

/// Fake history for previews and rendering tests: CPU and a mirrored network chart, with a
/// gap in the middle of the range.
enum HistoryPreviewData {
    static let charts: [HistoryChartSpec] = [
        HistoryChartSpec(
            id: "cpu", title: .verbatim("CPU"),
            layout: .lines([HistoryLine(seriesKey: "cpu.total", label: .verbatim("Total"), color: GaugeColor.userLoad)]
            ),
            scale: .fixed(0...1), format: { $0.formatted(.percent.precision(.fractionLength(0))) }),
        HistoryChartSpec(
            id: "network", title: .verbatim("Network"),
            layout: .mirrored(
                up: HistoryLine(
                    seriesKey: "network.download", label: .verbatim("Download"), color: GaugeColor.download,
                    wellID: "download"),
                down: HistoryLine(
                    seriesKey: "network.upload", label: .verbatim("Upload"), color: GaugeColor.upload, wellID: "upload")
            ),
            scale: .peak(floor: 1e6),
            format: { "\(($0 / 1e6).formatted(.number.precision(.fractionLength(1)))) MB/s" }),
    ]

    /// Buckets for every preview series over `range` ending at `now`, missing 55–65 % of the way through.
    static func points(_ range: HistoryRange, now: Date) -> [String: [HistoryPoint]] {
        let end = range.bucketStart(Int64(now.timeIntervalSince1970))
        let count = Int(range.retention / range.resolution)
        let indices = (0..<count).filter { !(count * 55 / 100..<count * 65 / 100).contains($0) }
        func series(_ shape: @escaping (Double) -> Double, spread: Double) -> [HistoryPoint] {
            indices.map { index in
                let phase = Double(index) / Double(count)
                let average = shape(phase)
                return HistoryPoint(
                    time: end - Int64(count - 1 - index) * range.resolution, min: average * (1 - spread),
                    average: average, max: average * (1 + spread), count: 1)
            }
        }
        return [
            "cpu.total": series({ 0.25 + 0.15 * sin($0 * 40) + 0.1 * sin($0 * 7) }, spread: 0.4),
            "network.upload": series({ 4e5 + 3e5 * max(0, sin($0 * 25)) }, spread: 0.6),
            "network.download": series({ 1.6e6 + 1.2e6 * sin($0 * 11) }, spread: 0.5),
        ]
    }

    /// A window already showing `range`.
    @MainActor static func window(
        _ range: HistoryRange, charts: [HistoryChartSpec] = charts, now: Date = .now
    ) -> HistoryWindowView {
        let points = points(range, now: now)
        return HistoryWindowView(
            name: "CPU", charts: charts, range: .constant(range), load: { _, _ in .points(points) }, openSettings: {},
            feed: HistoryFeed(
                loaded: .init(result: .points(points), key: HistoryRefreshKey(range: range, charts: charts), now: now)))
    }
}

#Preview("1 Hour, light") {
    HistoryPreviewData.window(.hour).frame(width: 600, height: 520).preferredColorScheme(.light)
}

#Preview("1 Hour, dark") {
    HistoryPreviewData.window(.hour).frame(width: 600, height: 520).preferredColorScheme(.dark)
}

#Preview("30 Days, light") {
    HistoryPreviewData.window(.month).frame(width: 600, height: 520).preferredColorScheme(.light)
}

#Preview("30 Days, dark") {
    HistoryPreviewData.window(.month).frame(width: 600, height: 520).preferredColorScheme(.dark)
}
