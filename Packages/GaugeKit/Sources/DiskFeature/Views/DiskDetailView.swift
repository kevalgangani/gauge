import GaugeCore
import GaugeUI
import SwiftUI

/// The Disk dropdown (spec §5.2): how full the startup volume is, a mirrored read/write
/// graph and the volumes in sections: Disks, Network Disks, Removable and Not Mounted, whose
/// rows eject, disconnect and mount.
struct DiskDetailView: View {
    /// The tiles the dropdown can show, top to bottom by default.
    enum TileKind: String, Equatable {
        case activity, volumes, networkDisks, removable, notMounted, apps
    }

    let model: DiskModel
    let actions: DiskActions
    var activityMode: DiskActivityMode = .total
    var sectionOptions: DiskSections.Options = .standard
    /// The user's section order, colours and apps row; nil for the defaults and no apps.
    var customization: DropdownCustomization?

    @Environment(\.isDropdownSummary) private var isSummary

    var body: some View {
        let startup = model.displayedStartupVolume
        let sections = DiskSections(volumes: model.volumes, unmounted: model.unmountedVolumes, options: sectionOptions)
        let loadState = model.volumesLoadState
        DropdownContainer {
            DropdownHeader(
                title: DiskMonitor.displayName, context: Self.context(for: startup),
                value: startup?.usedFraction.map { Formatters.percent($0) }, unit: nil,
                isLoading: model.startupLoadState == .loading)
        } content: {
            ForEach(
                DropdownSummary.tiles(
                    Self.visibleTiles(
                        sections: sections, isLoading: loadState == .loading,
                        hasApps: !(customization?.apps.isEmpty ?? true),
                        order: customization?.visibleSectionIDs ?? Self.defaultOrder), isSummary: isSummary),
                id: \.self
            ) { tile in
                switch tile {
                case .activity:
                    DiskActivityTile(model: model, mode: activityMode)
                case .volumes:
                    volumesTile("Disks", sections.disks)
                case .networkDisks:
                    volumesTile("Network Disks", sections.network)
                case .removable:
                    volumesTile("Removable", sections.removable)
                case .notMounted:
                    DiskUnmountedTile(volumes: sections.notMounted, actions: actions)
                case .apps:
                    DropdownAppsTile(bundleIDs: customization?.apps ?? [])
                }
            }
        }
        .environment(\.dropdownPalette, customization?.palette ?? DropdownPalette())
    }

    private func volumesTile(_ title: String.LocalizationValue, _ volumes: [Volume]) -> some View {
        DiskVolumesTile(
            title: Self.resource(title), volumes: volumes, loadState: model.volumesLoadState, actions: actions)
    }

    /// Every section's id in the default order.
    static let defaultOrder = DiskDropdown.sections.map(\.id)

    /// The tiles to show, in the shown sections' `order`: activity and Disks always; Network
    /// Disks, Removable and Not Mounted once loaded and only when they list something; the
    /// apps row when `hasApps`.
    static func visibleTiles(
        sections: DiskSections, isLoading: Bool, hasApps: Bool, order: [String] = defaultOrder
    ) -> [TileKind] {
        order.compactMap(TileKind.init(rawValue:)).filter { kind in
            switch kind {
            case .activity, .volumes: true
            case .networkDisks: !isLoading && !sections.network.isEmpty
            case .removable: !isLoading && !sections.removable.isEmpty
            case .notMounted: !isLoading && !sections.notMounted.isEmpty
            case .apps: hasApps
            }
        }
    }

    private static func resource(_ key: String.LocalizationValue) -> LocalizedStringResource {
        LocalizedStringResource(key, bundle: .diskFeature)
    }

    /// The header's context line, for example "Macintosh HD · 124 GB free"; `nil` without a startup volume.
    static func context(for startup: Volume?) -> String? {
        guard let startup else { return nil }
        let free = Formatters.bytes(startup.availableBytes)
        return String(localized: "\(startup.name) · \(free) free", bundle: .module)
    }
}
