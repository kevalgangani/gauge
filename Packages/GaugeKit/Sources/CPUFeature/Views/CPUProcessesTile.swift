import GaugeCore
import GaugeUI
import SwiftUI
import SystemKit

/// The Top Processes tile: the busiest apps, or processes, with their icons.
struct CPUProcessesTile: View {
    /// The rows to list, busiest first, as shares of one core.
    let processes: [ProcessListRow<Double>]
    /// `.loading` shows a spinner, `.unavailable` shows "—", and `.ready` with no rows says so.
    let loadState: LoadState

    /// How many rows the spinner's box reserves, so the popover doesn't jump much when rows arrive.
    static let loadingRowCount = 3
    /// The spinner box's height: `loadingRowCount` rows plus the tile's 8 pt gaps.
    static var loadingHeight: CGFloat {
        CGFloat(loadingRowCount) * ProcessRow.rowHeight + CGFloat(loadingRowCount - 1) * 8
    }

    /// The unit of the rows' values, shown beside the title.
    static var qualifier: String { String(localized: "% CPU", bundle: .module) }

    var body: some View {
        Tile(
            title: LocalizedStringResource("Top Processes", bundle: .cpuFeature),
            qualifier: Self.qualifier
        ) {
            switch loadState {
            case .loading:
                LoadingIndicator()
                    .frame(maxWidth: .infinity, minHeight: Self.loadingHeight)
            case .unavailable:
                Text(verbatim: "—")
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(Text("No data", bundle: .module))
            case .ready where processes.isEmpty:
                Text("No processes to show", bundle: .module)
                    .foregroundStyle(.secondary)
            case .ready:
                // Not `Formatters.percent`: a process can use more than one core,
                // so values above 100% are meaningful and must not be clamped.
                ProcessRows(processes) { $0.formatted(.percent.precision(.fractionLength(0))) }
            }
            // Without privileges, proc_pid_rusage fails for other users' and system processes.
            Text("Processes of other users and the system aren't shown.", bundle: .module)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
