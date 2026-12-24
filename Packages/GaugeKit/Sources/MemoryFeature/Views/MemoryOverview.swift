import GaugeCore
import GaugeUI
import SwiftUI

/// The ring of app, wired and compressed memory, beside memory used, pressure and swap.
struct MemoryOverview: View {
    let model: MemoryModel
    let loadState: LoadState
    @Environment(\.dropdownPalette) private var palette

    var body: some View {
        let usage = model.displayedUsage
        OverviewSection(rows: rows) {
            RingView(
                parts: usage.map { MemoryPart.shares(of: $0, palette: palette) } ?? [],
                valueText: loadState.text(usage.map { Formatters.percent($0.usedFraction) }),
                label: LocalizedStringResource("Memory used", bundle: .memoryFeature),
                isAvailable: loadState != .unavailable)
        }
    }

    private var rows: [OverviewRow] {
        let usage = model.displayedUsage
        let pressure = model.displayedPressure
        let total = usage.map { memoryText($0.physicalBytes) }
        return [
            OverviewRow(
                id: "used", symbolName: MemoryMonitor.symbolName,
                value: loadState.text(usage.map { memoryText($0.usedBytes) }),
                label: total.map { LocalizedStringResource("Used of \($0)", bundle: .memoryFeature) }
                    ?? LocalizedStringResource("Used", bundle: .memoryFeature)),
            OverviewRow(
                id: "pressure", symbolName: (pressure ?? .normal).symbolName,
                value: loadState.text(pressure.map { String(localized: $0.title) }),
                label: LocalizedStringResource("Pressure", bundle: .memoryFeature), warning: pressure?.alertColor),
            OverviewRow(
                id: "swap", symbolName: "arrow.left.arrow.right.circle",
                value: loadState.text(model.displayedSwap.map { memoryText($0.usedBytes) }),
                label: LocalizedStringResource("Swap used", bundle: .memoryFeature)),
        ]
    }
}
