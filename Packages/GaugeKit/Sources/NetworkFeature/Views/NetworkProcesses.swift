import GaugeCore
import GaugeUI
import SwiftUI
import SystemKit

/// The five apps, or processes, moving the most data right now, each with what it downloads
/// and uploads. Sampled only while the dropdown is open.
struct NetworkProcesses: View {
    let processes: [ProcessListRow<TrafficRates>]?
    let status: SampleStatus
    let options: RateFormatOptions

    var body: some View {
        let options = options
        let download = ProcessColumn<TrafficRates>(title: LocalizedStringResource("Down", bundle: .networkFeature)) {
            RateFormat.rate($0.download, options: options)
        }
        let upload = ProcessColumn<TrafficRates>(title: LocalizedStringResource("Up", bundle: .networkFeature)) {
            RateFormat.rate($0.upload, options: options)
        }
        ProcessSection(
            title: LocalizedStringResource("Top processes", bundle: .networkFeature), rows: processes ?? [],
            columns: [download, upload], loadState: LoadState(status: status, hasData: processes != nil),
            emptyText: LocalizedStringResource("No network activity", bundle: .networkFeature))
    }
}
