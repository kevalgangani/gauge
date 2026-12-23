import GaugeCore
import GaugeUI
import SwiftUI

/// The ring of the startup disk, beside its free space and the read and write rates.
struct DiskOverview: View {
    let model: DiskModel
    @Environment(\.dropdownPalette) private var palette

    var body: some View {
        let used = model.displayedStartupVolume?.usedFraction
        let state = model.startupLoadState
        OverviewSection(rows: rows) {
            RingView(
                parts: used.map { [RingPart(fraction: $0, color: palette.color(DiskDropdown.used))] } ?? [],
                valueText: state.text(used.map { Formatters.percent($0) }),
                label: LocalizedStringResource("Disk used", bundle: .diskFeature),
                isAvailable: state != .unavailable)
        }
    }

    private var rows: [OverviewRow] {
        let startup = model.displayedStartupVolume
        let total = startup.map { Formatters.bytes($0.totalBytes) }
        let rates = model.displayedRates
        let activity = model.activityLoadState
        return [
            OverviewRow(
                id: "free", symbolName: DiskMonitor.symbolName,
                value: model.startupLoadState.text(startup.map { Formatters.bytes($0.availableBytes) }),
                label: total.map { LocalizedStringResource("Free of \($0)", bundle: .diskFeature) }
                    ?? LocalizedStringResource("Free", bundle: .diskFeature)),
            OverviewRow(
                id: "read", symbolName: "arrow.up",
                value: activity.text(rates.map { Formatters.bytesPerSecond($0.readBytesPerSecond) }),
                label: LocalizedStringResource("Read", bundle: .diskFeature)),
            OverviewRow(
                id: "write", symbolName: "arrow.down",
                value: activity.text(rates.map { Formatters.bytesPerSecond($0.writeBytesPerSecond) }),
                label: LocalizedStringResource("Write", bundle: .diskFeature)),
        ]
    }
}
