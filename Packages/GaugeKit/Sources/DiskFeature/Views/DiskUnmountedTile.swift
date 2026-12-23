import GaugeCore
import GaugeUI
import SwiftUI

/// Attached volumes that aren't mounted: name, size and a Mount button.
struct DiskUnmountedTile: View {
    let volumes: [UnmountedVolume]
    let actions: DiskActions

    var body: some View {
        Tile(title: LocalizedStringResource("Not Mounted", bundle: .diskFeature)) {
            ForEach(volumes) { volume in
                row(volume)
            }
        }
    }

    private func row(_ volume: UnmountedVolume) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(verbatim: volume.name).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 8)
                    Text(verbatim: Self.sizeText(volume)).monospacedDigit().foregroundStyle(.secondary).lineLimit(1)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: volume.name))
                .accessibilityValue(Text(verbatim: Self.sizeText(volume)))
                VolumeActionButton(isWorking: actions.states[volume.id] == .working) {
                    Button {
                        actions.mount(volume.id)
                    } label: {
                        Text("Mount", bundle: .module)
                    }
                    .controlSize(.small)
                    .accessibilityLabel(Text(verbatim: VolumeActionText.button(.mount, name: volume.name)))
                }
            }
            if case .failed(let reason) = actions.states[volume.id] {
                VolumeMessage(text: reason)
            }
        }
    }

    /// The volume's size, such as "128 GB"; "—" when unknown.
    static func sizeText(_ volume: UnmountedVolume) -> String {
        volume.sizeBytes.map { Formatters.bytes($0) } ?? "—"
    }
}
