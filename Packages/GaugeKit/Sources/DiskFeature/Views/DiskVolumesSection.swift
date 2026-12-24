import GaugeCore
import GaugeUI
import SwiftUI

/// A group of listed volumes, a ``DiskVolumeRow`` each.
struct DiskVolumesSection: View {
    let title: LocalizedStringResource
    let volumes: [Volume]
    let loadState: LoadState
    let actions: DiskActions

    var body: some View {
        Tile(title: title) {
            LoadStateView(state) {
                // Volumes from before repeated failures stay listed, dimmed like other stale data.
                VStack(spacing: 13) {
                    ForEach(volumes) { DiskVolumeRow(volume: $0, actions: actions) }
                }
                .padding(.top, 1)
                .dimmedWhenUnavailable(loadState == .unavailable)
            }
        }
    }

    private var state: LoadState {
        if loadState == .loading { return .loading }
        return volumes.isEmpty ? .unavailable : .ready
    }
}

/// One mounted volume: its name with an Eject button, the space free, a capacity bar and, below
/// it, what kind of disk it is and how much is used. Then the question before other volumes are
/// ejected too, or why the last attempt failed.
struct DiskVolumeRow: View {
    /// The bar turns red from this share of the disk, where the menu bar's warning starts by default.
    static let fullFraction = DiskMonitor.usedWarningRule.defaultThreshold

    let volume: Volume
    let actions: DiskActions
    @Environment(\.dropdownPalette) private var palette

    var body: some View {
        let used = volume.usedFraction
        VStack(alignment: .leading, spacing: 4) {
            BarRow(
                name: volume.name, value: freeText, fraction: used,
                color: Self.isFull(volume) ? .red : palette.color(DiskDropdown.used),
                leading: String(localized: Self.kindTitle(of: volume)), trailing: usedText,
                symbolName: Self.symbolName(of: volume)
            ) {
                if let action = actions.action(for: volume) { ejectButton(action) }
            }
            message
        }
        // Where the free space will stand.
        .overlay(alignment: .topTrailing) {
            if !volume.isMeasured { LoadingIndicator().scaleEffect(0.6) }
        }
    }

    /// "382 GB free"; "—" when the total, and so the free space, is unknown; empty until read.
    private var freeText: String {
        guard volume.isMeasured else { return "" }
        guard volume.usedFraction != nil else { return "—" }
        let free = Formatters.bytes(volume.availableBytes)
        return String(localized: "\(free) free", bundle: .module)
    }

    /// "612 GB of 995 GB used"; nil when the total is unknown.
    private var usedText: String? {
        guard volume.usedFraction != nil else { return nil }
        let used = Formatters.bytes(volume.usedBytes)
        let total = Formatters.bytes(volume.totalBytes)
        return String(localized: "\(used) of \(total) used", bundle: .module)
    }

    /// Whether the bar is red. Nobody can free space on a disk image, so it never is.
    static func isFull(_ volume: Volume) -> Bool {
        volume.kind != .diskImage && (volume.usedFraction ?? 0) >= fullFraction
    }

    /// The symbol before the volume's name.
    static func symbolName(of volume: Volume) -> String {
        volume.kind == .network ? "server.rack" : DiskMonitor.symbolName
    }

    /// What the caption under the bar calls the volume.
    static func kindTitle(of volume: Volume) -> LocalizedStringResource {
        if VolumeList.section(of: volume) == .removable {
            return LocalizedStringResource("Removable", bundle: .diskFeature)
        }
        return switch volume.kind {
        case .internal: LocalizedStringResource("Internal", bundle: .diskFeature)
        case .external: LocalizedStringResource("External", bundle: .diskFeature)
        case .diskImage: LocalizedStringResource("Disk Image", bundle: .diskFeature)
        case .network: LocalizedStringResource("Network", bundle: .diskFeature)
        }
    }

    private func ejectButton(_ action: VolumeAction) -> some View {
        let title = VolumeActionText.button(action, name: volume.name)
        return VolumeActionButton(isWorking: actions.states[volume.id] == .working) {
            Button {
                actions.eject(volume.id)
            } label: {
                Image(systemName: "eject")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .disabled(actions.isBusy(volume))
            .help(Text(verbatim: title))
            .accessibilityLabel(Text(verbatim: title))
        }
        // Larger than its symbol, so it is easy to hit, without making the row taller.
        .padding(.vertical, -2)
        .padding(.leading, 2)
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
