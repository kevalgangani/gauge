import GaugeCore
import GaugeUI
import SwiftUI
import SystemKit

/// The Processes tile: the five apps, or processes, moving the most data right now, each with
/// its download and upload rates. Sampled only while the dropdown is open.
struct NetworkProcessesTile: View {
    let processes: [ProcessListRow<TrafficRates>]?
    let status: SampleStatus
    var options: RateFormatOptions = .standard

    /// A row's value, for example "↓ 52 kB/s  ↑ 4.1 kB/s".
    static func value(_ rates: TrafficRates, options: RateFormatOptions = .standard) -> String {
        let download = RateFormat.rate(rates.download, options: options)
        let upload = RateFormat.rate(rates.upload, options: options)
        return "↓ \(download)  ↑ \(upload)"
    }

    var body: some View {
        Tile(title: LocalizedStringResource("Processes", bundle: .networkFeature)) {
            if let processes, status != .unavailable {
                if processes.isEmpty {
                    Text("No network activity", bundle: .module).foregroundStyle(.secondary)
                } else {
                    ProcessRows(processes) { Self.value($0, options: options) }
                }
            } else if status == .unavailable {
                Text(verbatim: "—")
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(Text("No data", bundle: .module))
            } else {
                LoadingIndicator().frame(maxWidth: .infinity)
            }
        }
    }
}
