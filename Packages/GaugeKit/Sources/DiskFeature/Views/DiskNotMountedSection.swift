import GaugeCore
import GaugeUI
import SwiftUI

/// Attached volumes that aren't mounted: name, size and a Mount button, lined up with the rows
/// of the disks above.
struct DiskNotMountedSection: View {
    let volumes: [UnmountedVolume]
    let actions: DiskActions

    var body: some View {
        Tile(title: LocalizedStringResource("Not mounted", bundle: .diskFeature)) {
            ForEach(volumes) { volume in
                row(volume)
            }
        }
    }

    private func row(_ volume: UnmountedVolume) -> some View {
        let size = volume.sizeBytes.map { Formatters.bytes($0) }
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 7) {
                HStack(spacing: 7) {
                    GaugeSymbol(DiskMonitor.symbolName)
                        .frame(width: 16, height: 16)
                        .frame(width: 18)
                        .foregroundStyle(.secondary)
                    Text(verbatim: volume.name).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 1)
                    Text(verbatim: size ?? "—")
                        .monospacedDigit().foregroundStyle(.secondary).lineLimit(1).layoutPriority(1)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: volume.name))
                .accessibilityValue(Text(verbatim: size ?? String(localized: "Size unknown", bundle: .module)))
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
            .frame(minHeight: 22)
            if case .failed(let reason) = actions.states[volume.id] {
                VolumeMessage(text: reason)
            }
        }
    }
}
