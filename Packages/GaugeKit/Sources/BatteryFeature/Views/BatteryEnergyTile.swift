import GaugeCore
import GaugeUI
import SwiftUI
import SystemKit

/// The Energy Use tile: the apps, or processes, using the most processor energy now, in watts,
/// and what that leaves out. The same rows as CPU's Top Processes, with the same actions.
struct BatteryEnergyTile: View {
    /// The rows to list, highest first, in watts.
    let rows: [ProcessListRow<Double>]
    /// `.loading` shows a spinner, `.unavailable` shows "—", and `.ready` with no rows says so.
    let loadState: LoadState

    /// How many rows the spinner's box reserves, so the dropdown doesn't jump much when rows arrive.
    static let loadingRowCount = 3
    /// The spinner box's height: `loadingRowCount` rows plus the tile's 8 pt gaps.
    static var loadingHeight: CGFloat {
        CGFloat(loadingRowCount) * ProcessRow.rowHeight + CGFloat(loadingRowCount - 1) * 8
    }

    /// What the values cover, shown beside the title.
    static var qualifier: String { String(localized: "Processor only", bundle: .module) }

    var body: some View {
        Tile(title: LocalizedStringResource("Energy Use", bundle: .batteryFeature), qualifier: Self.qualifier) {
            switch loadState {
            case .loading:
                LoadingIndicator()
                    .frame(maxWidth: .infinity, minHeight: Self.loadingHeight)
            case .unavailable:
                Text(verbatim: "—")
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(Text("No data", bundle: .module))
            case .ready where rows.isEmpty:
                Text("No processes to show", bundle: .module)
                    .foregroundStyle(.secondary)
            case .ready:
                ProcessRows(rows) { BatteryText.energyUse(watts: $0) }
            }
            // The rows must not look like a breakdown of the Power tile's This Mac.
            Text(
                """
                Processor energy of your own processes. The display, graphics and system processes aren't \
                counted, so this doesn't add up to what the whole Mac uses.
                """, bundle: .module
            )
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}
