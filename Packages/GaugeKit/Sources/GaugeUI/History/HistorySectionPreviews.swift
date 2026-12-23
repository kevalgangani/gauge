import GaugeCore
import SwiftUI

/// Sample history sections, live and recorded, for Xcode previews and the render tests.
@MainActor
enum HistorySectionPreviewData {
    private static func samples(_ shape: (Double) -> Double) -> [Double] {
        (0..<300).map { max(shape(Double($0) / 300), 0) }
    }

    private static let user = samples { phase in
        0.08 + 0.55 * exp(-pow((phase - 0.32) / 0.07, 2)) + 0.65 * exp(-pow((phase - 0.62) / 0.05, 2))
            + 0.02 * sin(phase * 90)
    }
    private static let system = samples { 0.06 + 0.03 * sin($0 * 40) }
    private static let down = samples { 1.5e6 + 1.2e6 * sin($0 * 14) }
    private static let up = samples { 0.8e6 + 0.7e6 * sin($0 * 21) }  // swiftlint:disable:this identifier_name

    private static func source(_ range: GraphRange) -> DropdownHistorySource {
        let selection = HistoryRangeSelection()
        selection.setRange(range, of: "cpu")
        selection.setRange(range, of: "network")
        return DropdownHistorySource(
            feature: "cpu", charts: HistoryPreviewData.charts, selection: selection,
            load: { _, range in .points(HistoryPreviewData.points(range, now: .now)) }, openWindow: {},
            openSettings: {})
    }

    private static func dropdown(range: GraphRange?) -> some View {
        DropdownContainer(maxHeight: 900) {
            DropdownHeader(title: "CPU", context: nil, value: nil, unit: nil)
        } content: {
            HistorySection(
                title: "Usage history", chartID: "cpu",
                live: .lines(
                    [
                        ChartSeries(id: "user", color: GaugeColor.userLoad, label: "User", values: user),
                        ChartSeries(id: "system", color: GaugeColor.systemLoad, label: "System", values: system),
                    ], range: 0...1, stacked: true),
                legend: [
                    LegendItem(color: GaugeColor.systemLoad, label: "System", value: "8%"),
                    LegendItem(color: GaugeColor.userLoad, label: "User", value: "16%"),
                    LegendItem(color: nil, label: "Idle", value: "76%"),
                ], label: "CPU history", format: HistoryChart.percentText, isAvailable: true)
            HistorySection(
                title: "Traffic", chartID: "network",
                live: .mirrored(
                    up: ChartSeries(id: "down", color: GaugeColor.download, label: "Down", values: down),
                    down: ChartSeries(id: "up", color: GaugeColor.upload, label: "Up", values: up), peak: 3e6),
                legend: [
                    LegendItem(color: GaugeColor.download, label: "Down", value: "8.4 MB/s"),
                    LegendItem(color: GaugeColor.upload, label: "Up", value: "1.2 MB/s"),
                ], label: "Network history", format: { "\(Int($0))" }, isAvailable: true)
        }
        .environment(\.historySource, range.map(source))
        .background(Color(nsColor: .windowBackgroundColor))
    }

    /// The last ten minutes, a recorded day, and what is left with history off.
    static var pictures: [(name: String, view: AnyView)] {
        [
            ("history-live", AnyView(dropdown(range: .live))), ("history-day", AnyView(dropdown(range: .day))),
            ("history-menu-off", AnyView(dropdown(range: nil))),
        ]
    }
}

#Preview("History section, live") { HistorySectionPreviewData.pictures[0].view }

#Preview("History section, a day") { HistorySectionPreviewData.pictures[1].view }
