import GaugeCore
import GaugeUI
import SwiftUI
import SystemKit

/// The Top Processes tile: the apps, or processes, using the most memory (footprint or real
/// memory), with their icons.
struct MemoryProcessesTile: View {
    /// The rows to list, largest first.
    let processes: [ProcessListRow<ProcessMemoryAmount>]
    /// Which memory the rows show.
    let processMemory: ProcessMemory
    /// `.loading` shows a spinner, `.unavailable` shows "—", and `.ready` with no rows says so.
    let loadState: LoadState

    /// How many rows the spinner's box reserves, so the popover doesn't jump much when rows arrive.
    static let loadingRowCount = 3
    /// The spinner box's height: `loadingRowCount` rows plus the tile's 8 pt gaps.
    static var loadingHeight: CGFloat {
        CGFloat(loadingRowCount) * ProcessRow.rowHeight + CGFloat(loadingRowCount - 1) * 8
    }

    /// The measure of the rows' values, shown beside the title, as Activity Monitor names it.
    static func qualifier(for processMemory: ProcessMemory) -> String {
        switch processMemory {
        case .footprint: String(localized: "Memory", bundle: .module)
        case .resident: String(localized: "Real Memory", bundle: .module)
        }
    }

    var body: some View {
        Tile(
            title: LocalizedStringResource("Top Processes", bundle: .memoryFeature),
            qualifier: Self.qualifier(for: processMemory)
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
                ProcessRows(processes) { amount in
                    Formatters.bytes(Int64(clamping: processMemory.bytes(of: amount)), style: .memory)
                }
            }
            // Without privileges, proc_pid_rusage fails for other users' and system processes.
            Text("Processes of other users and the system aren't shown.", bundle: .module)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
