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
        VStack(alignment: .leading, spacing: 4) {
            BarRow(
                name: volume.name, value: volume.sizeBytes.map { Formatters.bytes($0) } ?? "—",
                symbolName: DiskMonitor.symbolName
            ) {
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
                DropdownNote(Text(verbatim: reason)).font(.caption)
            }
        }
    }
}
