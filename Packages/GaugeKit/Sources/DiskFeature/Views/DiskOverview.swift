import GaugeCore
import GaugeUI
import SwiftUI

/// The ring of the startup disk, beside its free space and the read and write rates.
struct DiskOverview: View {
    let model: DiskModel
    @Environment(\.dropdownPalette) private var palette
    @Environment(\.isDropdownSummary) private var isSummary

    /// The arrows of the menu bar item: what is read comes down, what is written goes up.
    static let rateSymbols = (read: "arrow.down", write: "arrow.up")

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
        let read = rates.map { Formatters.bytesPerSecond($0.readBytesPerSecond) }
        let write = rates.map { Formatters.bytesPerSecond($0.writeBytesPerSecond) }
        let free =
            OverviewRow(
                id: "free", symbolName: DiskMonitor.symbolName,
                value: model.startupLoadState.text(startup.map { Formatters.bytes($0.availableBytes) }),
                label: total.map { LocalizedStringResource("Free of \($0)", bundle: .diskFeature) }
                    ?? LocalizedStringResource("Free", bundle: .diskFeature))
        // A Combined summary shows two readings, so both rates share a line there.
        if isSummary {
            return [
                OverviewRow(
                    id: "free", symbolName: free.symbolName, value: free.value,
                    label: LocalizedStringResource("Free", bundle: .diskFeature)),
                OverviewRow(
                    id: "activity", symbolName: "arrow.up.arrow.down",
                    value: activity.text(rates.map { _ in both(read, write) }),
                    label: LocalizedStringResource("Read / write", bundle: .diskFeature)),
            ]
        }
        return [
            free,
            OverviewRow(
                id: "read", symbolName: Self.rateSymbols.read,
                value: activity.text(read),
                label: LocalizedStringResource("Read", bundle: .diskFeature)),
            OverviewRow(
                id: "write", symbolName: Self.rateSymbols.write,
                value: activity.text(write),
                label: LocalizedStringResource("Write", bundle: .diskFeature)),
        ]
    }

    /// "1.8 MB/s / 344 kB/s", read then write.
    private func both(_ read: String?, _ write: String?) -> String {
        String(localized: "\(read ?? "—") / \(write ?? "—")", bundle: .module)
    }
}
