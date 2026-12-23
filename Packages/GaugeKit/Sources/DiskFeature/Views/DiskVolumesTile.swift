import GaugeCore
import GaugeUI
import SwiftUI

/// One section of listed volumes, a ``DiskVolumeRow`` each.
struct DiskVolumesTile: View {
    let title: LocalizedStringResource
    let volumes: [Volume]
    let loadState: LoadState
    let actions: DiskActions

    var body: some View {
        Tile(title: title) {
            if loadState == .loading {
                LoadingIndicator().frame(maxWidth: .infinity)
            } else if volumes.isEmpty {
                Text(verbatim: "—").foregroundStyle(.secondary)
            } else {
                // Volumes from before repeated failures stay listed, dimmed like other stale data.
                let reservesButton = volumes.contains { actions.action(for: $0) != nil }
                ForEach(volumes) { volume in
                    DiskVolumeRow(volume: volume, reservesButton: reservesButton, actions: actions)
                }
                .dimmedWhenUnavailable(loadState == .unavailable)
            }
        }
    }

    /// "<used> of <total>", for example "370 GB of 494 GB"; "—" when the total is unknown.
    static func usageText(_ volume: Volume) -> String {
        guard volume.totalBytes > 0 else { return "—" }
        let used = Formatters.bytes(volume.usedBytes)
        let total = Formatters.bytes(volume.totalBytes)
        return String(localized: "\(used) of \(total)", bundle: .module)
    }

    /// The small tag after a volume's name; internal volumes have none.
    static func tag(for kind: VolumeKind) -> LocalizedStringResource? {
        switch kind {
        case .internal: nil
        case .external: LocalizedStringResource("External", bundle: .diskFeature)
        case .diskImage: LocalizedStringResource("Disk Image", bundle: .diskFeature)
        case .network: LocalizedStringResource("Network", bundle: .diskFeature)
        }
    }

    /// What VoiceOver calls a row: the name, then its tag if any.
    static func accessibilityLabel(_ volume: Volume) -> String {
        guard let tag = tag(for: volume.kind) else { return volume.name }
        let tagText = String(localized: tag)
        return String(localized: "\(volume.name), \(tagText)", bundle: .module)
    }

    /// What VoiceOver reads as a row's value, for example "370 GB of 494 GB used".
    static func accessibilityValue(_ volume: Volume) -> String {
        let usage = usageText(volume)
        guard volume.usedFraction != nil else { return usage }
        return String(localized: "\(usage) used", bundle: .module)
    }
}
