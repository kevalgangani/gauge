import Foundation
import GaugeCore
import GaugeUI

/// What is recorded of the CPU, as the dropdown's graphs and the history window draw it.
@MainActor enum CPUHistoryCharts {
    private static let total = HistoryLine(
        seriesKey: "cpu.total", label: LocalizedStringResource("Total", bundle: .cpuFeature),
        color: CPUDropdown.user.defaultColor, wellID: CPUDropdown.user.id)

    private static let oneMinute = HistoryLine(
        seriesKey: "cpu.load1", label: CPUDropdown.loadAverages[0].title,
        color: CPUDropdown.loadAverages[0].defaultColor, wellID: CPUDropdown.loadAverages[0].id)

    /// The total load on a fixed 0 to 100% axis. Its two parts are only in the live graph.
    static let usage = HistoryChartSpec(
        id: "cpu", title: CPUMonitor.displayName, layout: .lines([total]), scale: .fixed(0...1),
        format: { Formatters.percent($0) })

    /// The 1 minute load average, on a scale that reaches at least `coreCount`. Lines only: live there
    /// are three, which cross, and none is a part of another.
    static func loadAverage(coreCount: Int) -> HistoryChartSpec {
        HistoryChartSpec(
            id: CPUMonitor.loadItemID, title: CPUDropdown.loadAverage.title, layout: .lines([oneMinute]),
            scale: .peak(floor: Double(max(coreCount, 1))), isFilled: false, format: { CPUMonitor.formatLoad($0) })
    }
}
