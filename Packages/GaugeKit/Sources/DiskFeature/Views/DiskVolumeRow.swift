import GaugeCore
import GaugeUI
import SwiftUI

/// One mounted volume: name, kind, "used of total" and a capacity bar, with its Eject or
/// Disconnect button. Below them, the question before other volumes are ejected too, or why
/// the last attempt failed.
///
/// VoiceOver reads the volume as one element and reaches the buttons as elements of their own.
struct DiskVolumeRow: View {
    /// The Eject button's size, larger than its symbol so it is easy to hit.
    static let buttonSize = CGSize(width: 18, height: 16)

    let volume: Volume
    /// Whether a row without a button keeps its room, so the section's figures line up.
    let reservesButton: Bool
    let actions: DiskActions
    @Environment(\.dropdownPalette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                text
                if let action = actions.action(for: volume) {
                    VolumeActionButton(isWorking: actions.states[volume.id] == .working) {
                        ejectButton(action)
                    }
                } else if reservesButton {
                    Color.clear.frame(width: Self.buttonSize.width, height: 1)
                }
            }
            CapacityBar(fraction: volume.usedFraction, color: palette.color(DiskDropdown.used))
                .accessibilityHidden(true)
            message
        }
    }

    private var text: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(verbatim: volume.name).lineLimit(1).truncationMode(.middle)
            if let tag = DiskVolumesTile.tag(for: volume.kind) {
                Text(tag).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            Text(verbatim: DiskVolumesTile.usageText(volume))
                .monospacedDigit().foregroundStyle(.secondary).lineLimit(1)
                // A long name gives way, not the figures.
                .layoutPriority(1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: DiskVolumesTile.accessibilityLabel(volume)))
        .accessibilityValue(Text(verbatim: DiskVolumesTile.accessibilityValue(volume)))
    }

    private func ejectButton(_ action: VolumeAction) -> some View {
        let title = VolumeActionText.button(action, name: volume.name)
        return Button {
            actions.eject(volume.id)
        } label: {
            Image(systemName: "eject.fill")
                .imageScale(.small)
                .foregroundStyle(.secondary)
                .frame(width: Self.buttonSize.width, height: Self.buttonSize.height)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .disabled(actions.isBusy(volume))
        .help(Text(verbatim: title))
        .accessibilityLabel(Text(verbatim: title))
    }

    @ViewBuilder private var message: some View {
        switch actions.states[volume.id] {
        case .confirming(let others):
            VolumeMessage(text: VolumeActionText.question(others: others))
            HStack(spacing: 8) {
                Button {
                    actions.cancel(volume.id)
                } label: {
                    Text("Cancel", bundle: .module)
                }
                Button {
                    actions.confirm(volume.id)
                } label: {
                    Text("Eject All", bundle: .module)
                }
            }
            .controlSize(.small)
        case .failed(let reason): VolumeMessage(text: reason)
        case .working, nil: EmptyView()
        }
    }
}

/// A row's button, replaced by a spinner of the same size while it works.
struct VolumeActionButton<Label: View>: View {
    let isWorking: Bool
    @ViewBuilder let button: Label

    var body: some View {
        button
            .opacity(isWorking ? 0 : 1)
            .accessibilityHidden(isWorking)
            .disabled(isWorking)
            .overlay {
                if isWorking { LoadingIndicator().scaleEffect(0.8) }
            }
    }
}

/// A sentence below a volume's row, wrapped over as many lines as it needs.
struct VolumeMessage: View {
    let text: String

    var body: some View {
        Text(verbatim: text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}
