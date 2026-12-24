import SwiftUI

/// Sample overviews for Xcode previews and the render tests.
@MainActor
enum OverviewPreviewData {
    private static let user = [0.12, 0.18, 0.15, 0.3, 0.26, 0.4, 0.33, 0.29, 0.36, 0.16]
    private static let system = [0.05, 0.06, 0.08, 0.1, 0.09, 0.14, 0.12, 0.1, 0.13, 0.08]

    private static let cpuRows = [
        OverviewRow(id: "load", symbolName: "waveform.path.ecg", value: "2.07", label: .verbatim("Load average")),
        OverviewRow(id: "uptime", symbolName: "clock", value: "4 days, 18 hr", label: .verbatim("Uptime")),
        OverviewRow(id: "chip", symbolName: "cpu", value: "Apple M4 Max", label: .verbatim("14 cores")),
    ]
    private static let memoryRows = [
        OverviewRow(id: "used", symbolName: "memorychip", value: "28.44 GB", label: .verbatim("Used")),
        OverviewRow(
            id: "pressure", symbolName: "gauge.with.dots.needle.33percent", value: nil, label: .verbatim("Pressure")),
    ]

    /// A CPU dropdown with an overview and two sections under it.
    static var dropdown: some View {
        DropdownContainer(maxHeight: 900) {
            header
        } content: {
            OverviewSection(rows: cpuRows) {
                RingView(parts: RingPreviewData.cores, valueText: "24%", label: .verbatim("CPU load"))
            }
            Tile(title: .verbatim("Usage history")) {
                Text(verbatim: "Last 10 min")
            } content: {
                HistoryChart(
                    series: [
                        ChartSeries(id: "user", color: GaugeColor.userLoad, label: .verbatim("User"), values: user),
                        ChartSeries(
                            id: "system", color: GaugeColor.systemLoad, label: .verbatim("System"), values: system),
                    ],
                    range: 0...1, stacked: true, label: .verbatim("CPU history"))
                LegendRow(items: [
                    LegendItem(color: GaugeColor.systemLoad, label: .verbatim("System"), value: "8%"),
                    LegendItem(color: GaugeColor.userLoad, label: .verbatim("User"), value: "16%"),
                    LegendItem(color: nil, label: .verbatim("Idle"), value: "76%"),
                ])
            }
            Tile(title: .verbatim("Cores"), qualifier: "4 + 10") {
                ValueRow(label: "Efficiency", value: "42%")
                ValueRow(label: "Performance", value: "17%")
            }
        }
        .environment(
            \.dropdownCommand,
            DropdownMenuItem(id: "monitor", title: .verbatim("Open Activity Monitor"), symbolName: "chart.bar.xaxis") {}
        )
        .environment(\.openModuleSettings) {}
    }

    /// Two overviews as summaries of the Combined dropdown, the second without a reading.
    static var summaries: some View {
        VStack(spacing: 20) {
            OverviewSection(rows: cpuRows) {
                RingView(parts: RingPreviewData.cores, valueText: "24%", label: .verbatim("CPU load"))
            }
            OverviewSection(rows: memoryRows) {
                RingView(parts: RingPreviewData.memory, valueText: "79%", label: .verbatim("Memory used"))
            }
            OverviewSection(rows: memoryRows) {
                RingView(parts: [], valueText: nil, label: .verbatim("Memory used"), isAvailable: false)
            }
        }
        .padding(DropdownContainer<EmptyView, EmptyView>.inset)
        .environment(\.isDropdownSummary, true)
    }

    private static var header: some View {
        DropdownHeader(title: .verbatim("CPU"))
    }
}

#Preview("Overview, light") { OverviewPreviewData.dropdown.preferredColorScheme(.light) }

#Preview("Overview, dark") { OverviewPreviewData.dropdown.preferredColorScheme(.dark) }

#Preview("Overview, paused") { OverviewPreviewData.dropdown.environment(\.isMonitoringPaused, true) }

#Preview("Overview summaries") { OverviewPreviewData.summaries.frame(width: 320) }
