import SwiftUI

/// A complete sample dropdown built only from the shared parts, for Xcode previews.
private struct SampleDropdown: View {
    var maxHeight: CGFloat?

    private let user = [0.12, 0.18, 0.15, 0.3, 0.26, 0.4, 0.33, 0.29, 0.36, 0.27]
    private let system = [0.05, 0.06, 0.08, 0.1, 0.09, 0.14, 0.12, 0.1, 0.13, 0.11]

    var body: some View {
        DropdownContainer(maxHeight: maxHeight) {
            DropdownHeader(title: "CPU")
        } content: {
            Tile(title: nil) {
                HistoryChart(
                    series: [
                        ChartSeries(id: "user", color: GaugeColor.userLoad, label: "User", values: user),
                        ChartSeries(id: "system", color: GaugeColor.systemLoad, label: "System", values: system),
                    ],
                    range: 0...1, stacked: true, label: "CPU history")
                LegendRow(items: [
                    LegendItem(color: GaugeColor.systemLoad, label: "System", value: "11%"),
                    LegendItem(color: GaugeColor.userLoad, label: "User", value: "27%"),
                ])
            }
            Tile(title: "Network", qualifier: "Peak 4.2 MB/s") {
                MirroredChart(
                    up: ChartSeries(id: "down", color: GaugeColor.download, label: "Download", values: user),
                    down: ChartSeries(id: "up", color: GaugeColor.upload, label: "Upload", values: system),
                    peak: 1, label: "Network history", format: HistoryChart.percentText)
            }
        }
    }
}

#Preview("Dropdown, light") { SampleDropdown().preferredColorScheme(.light) }

#Preview("Dropdown, dark") { SampleDropdown().preferredColorScheme(.dark) }

#Preview("Dropdown, scrolling") { SampleDropdown(maxHeight: 260) }
