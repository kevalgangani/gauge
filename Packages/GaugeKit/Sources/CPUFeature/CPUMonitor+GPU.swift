import GaugeCore
import GaugeUI
import SwiftUI
import SystemKit

/// The GPU item and its history chart, offered only when the GPU reports statistics.
extension CPUMonitor {
    /// The GPU item's id, also its history series key.
    static let gpuItemID = "cpu.gpu"

    /// Red above a utilisation the user picks between 50 and 100%, 90% by default; off
    /// until turned on. It wobbles like the CPU's load, so it has the same 5 point margin.
    nonisolated static let gpuWarningRule = WarningRule(
        comparison: .above, range: 0.5...1, step: 0.05, defaultThreshold: 0.9, defaultEnabled: false,
        margin: 0.05)

    /// GPU utilisation, off by default.
    var gpuItem: MenuBarItem {
        let title = LocalizedStringResource("GPU", bundle: .cpuFeature)
        return MenuBarItem(
            id: Self.gpuItemID, title: title, caption: title,
            summary: LocalizedStringResource("How busy the graphics processor is.", bundle: .cpuFeature),
            symbolName: "gauge.gpu", tint: .purple, defaultEnabled: false,
            supportedStyles: [.value, .labelValue, .graph, .histogram, .ring, .bar],
            warningRule: Self.gpuWarningRule, formatThreshold: { Formatters.percent($0) },
            reading: { [model] in Self.gpuReading(model) })
    }

    /// The GPU reading: utilisation as a percentage, its history on a 0 to 100% axis, and
    /// the utilisation as the warning value.
    static func gpuReading(_ model: CPUModel) -> MenuBarReading {
        let utilization = model.displayedGPU?.deviceUtilization
        return MenuBarReading(
            valueText: utilization.map { Formatters.percent($0) }, fraction: utilization,
            history: model.gpuHistory.elements, historyRange: 0...1, warningValue: utilization,
            reservedValueTexts: [Formatters.percent(1)])
    }

    /// The GPU history chart: utilisation on a fixed 0 to 100% axis.
    var gpuChart: HistoryChartSpec {
        let line = HistoryLine(
            seriesKey: Self.gpuItemID, label: LocalizedStringResource("Utilization", bundle: .cpuFeature),
            color: GaugeColor.gpu)
        return HistoryChartSpec(
            id: Self.gpuItemID, title: LocalizedStringResource("GPU", bundle: .cpuFeature), layout: .lines([line]),
            scale: .fixed(0...1), format: { Formatters.percent($0) })
    }
}
