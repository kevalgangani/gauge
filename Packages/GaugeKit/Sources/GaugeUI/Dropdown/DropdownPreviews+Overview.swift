import SwiftUI

/// Sample overviews for Xcode previews and the render tests.
@MainActor
enum OverviewPreviewData {
    private static let user = [0.12, 0.18, 0.15, 0.3, 0.26, 0.4, 0.33, 0.29, 0.36, 0.16]
    private static let system = [0.05, 0.06, 0.08, 0.1, 0.09, 0.14, 0.12, 0.1, 0.13, 0.08]

    private static let cpuParts = [
        RingPart(fraction: 0.08, color: GaugeColor.systemLoad), RingPart(fraction: 0.16, color: GaugeColor.userLoad),
    ]
    private static let memoryParts = [
        RingPart(fraction: 0.43, color: GaugeColor.memoryApp), RingPart(fraction: 0.11, color: GaugeColor.memoryWired),
        RingPart(fraction: 0.25, color: GaugeColor.memoryCompressed),
    ]
    private static let cpuRows = [
        OverviewRow(id: "load", symbolName: "waveform.path.ecg", value: "2.07", label: "Load average"),
        OverviewRow(id: "uptime", symbolName: "clock", value: "4 days, 18 hr", label: "Uptime"),
        OverviewRow(id: "chip", symbolName: "cpu", value: "Apple M4 Max", label: "14 cores"),
    ]
    private static let memoryRows = [
        OverviewRow(id: "used", symbolName: "memorychip", value: "28.44 GB", label: "Used"),
        OverviewRow(id: "pressure", symbolName: "gauge.with.dots.needle.33percent", value: nil, label: "Pressure"),
    ]

    /// A CPU dropdown with an overview and two sections under it.
    static var dropdown: some View {
        DropdownContainer(maxHeight: 900) {
            header
        } content: {
            OverviewSection(rows: cpuRows) {
                RingView(parts: cpuParts, valueText: "24%", label: "CPU load")
            }
            Tile(title: "Usage history") {
                Text(verbatim: "Last 10 min")
            } content: {
                HistoryChart(
                    series: [
                        ChartSeries(id: "user", color: GaugeColor.userLoad, label: "User", values: user),
                        ChartSeries(id: "system", color: GaugeColor.systemLoad, label: "System", values: system),
                    ],
                    range: 0...1, stacked: true, label: "CPU history")
                LegendRow(items: [
                    LegendItem(color: GaugeColor.systemLoad, label: "System", value: "8%"),
                    LegendItem(color: GaugeColor.userLoad, label: "User", value: "16%"),
                    LegendItem(color: nil, label: "Idle", value: "76%"),
                ])
            }
            Tile(title: "Cores", qualifier: "4 + 10") {
                ValueRow(label: "Efficiency", value: "42%")
                ValueRow(label: "Performance", value: "17%")
            }
        }
        .environment(
            \.dropdownCommand,
            DropdownMenuItem(id: "monitor", title: "Open Activity Monitor", symbolName: "chart.bar.xaxis") {}
        )
        .environment(\.openModuleSettings) {}
    }

    /// Two overviews as summaries of the Combined dropdown, the second without a reading.
    static var summaries: some View {
        VStack(spacing: 20) {
            OverviewSection(rows: cpuRows) {
                RingView(parts: cpuParts, valueText: "24%", label: "CPU load")
            }
            OverviewSection(rows: memoryRows) {
                RingView(parts: memoryParts, valueText: "79%", label: "Memory used")
            }
            OverviewSection(rows: memoryRows) {
                RingView(parts: [], valueText: nil, label: "Memory used", isAvailable: false)
            }
        }
        .padding(DropdownContainer<EmptyView, EmptyView>.inset)
        .environment(\.isDropdownSummary, true)
    }

    private static var header: some View {
        DropdownHeader(title: "CPU", context: "Apple M4 Max · 14 cores", value: "24", unit: "%")
    }
}

#Preview("Overview, light") { OverviewPreviewData.dropdown.preferredColorScheme(.light) }

#Preview("Overview, dark") { OverviewPreviewData.dropdown.preferredColorScheme(.dark) }

#Preview("Overview, paused") { OverviewPreviewData.dropdown.environment(\.isMonitoringPaused, true) }

#Preview("Overview summaries") { OverviewPreviewData.summaries.frame(width: 320) }
