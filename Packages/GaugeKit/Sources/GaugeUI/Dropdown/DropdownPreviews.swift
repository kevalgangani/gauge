import SwiftUI
import SystemKit

private struct SampleProcess {
    let pid: Int32
    let name: String
    let value: String
}

/// A complete sample dropdown built only from the shared parts, for Xcode previews.
private struct SampleDropdown: View {
    var maxHeight: CGFloat?

    private let user = [0.12, 0.18, 0.15, 0.3, 0.26, 0.4, 0.33, 0.29, 0.36, 0.27]
    private let system = [0.05, 0.06, 0.08, 0.1, 0.09, 0.14, 0.12, 0.1, 0.13, 0.11]
    private let processes = [
        SampleProcess(pid: 1, name: "launchd", value: "142%"),
        SampleProcess(pid: 2, name: "WindowServer", value: "38%"),
        SampleProcess(pid: 3, name: "kernel_task", value: "12%"),
    ]
    private let menuItems = [
        DropdownMenuItem(id: "monitor", title: "Open Activity Monitor") {},
        DropdownMenuItem(id: "app.settings", title: "Gauge Settings", shortcut: KeyboardShortcut(",")) {},
    ]

    var body: some View {
        VStack(spacing: 0) {
            DropdownContainer(maxHeight: maxHeight, menuItemCount: menuItems.count) {
                DropdownHeader(title: "CPU", context: "Apple M4 Max · 14 cores", value: "38", unit: "%")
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
                Tile(title: "Top Processes") {
                    ForEach(processes, id: \.pid) { process in
                        ProcessRow(
                            subject: ProcessSubject(pid: process.pid, name: process.name), value: process.value)
                    }
                }
            }
            Divider().padding(.horizontal, 14).padding(.bottom, 5)
            ForEach(menuItems) { item in
                MenuItemRow(item: item) {}
            }
        }
        .padding(.bottom, 5)
        .frame(width: DropdownContainer<EmptyView, EmptyView>.width)
    }
}

#Preview("Dropdown, light") { SampleDropdown().preferredColorScheme(.light) }

#Preview("Dropdown, dark") { SampleDropdown().preferredColorScheme(.dark) }

#Preview("Dropdown, scrolling") { SampleDropdown(maxHeight: 260) }

#Preview("Network header") {
    DropdownHeader(
        title: "Network", context: "Wi-Fi · Home",
        values: [
            DropdownHeader.StackedValue(symbol: "arrow.down", label: "Download", value: "4.2 MB/s"),
            DropdownHeader.StackedValue(symbol: "arrow.up", label: "Upload", value: "310 KB/s"),
        ]
    )
    .padding()
    .frame(width: 320)
}

#Preview("Header loading") {
    DropdownHeader(title: "CPU", context: "Apple M4 Max · 14 cores", value: nil, unit: "%", isLoading: true)
        .padding()
        .frame(width: 320)
}
