import Foundation
import GaugeUI

/// The mounted volumes of each volume section: Disks, Removable disks and Network disks.
struct DiskSections: Equatable {
    /// Internal and external local volumes, and disk images, startup first.
    let disks: [Volume]
    /// Network shares.
    let network: [Volume]
    /// Removable media.
    let removable: [Volume]

    /// Splits `volumes`, in their order.
    init(volumes: [Volume]) {
        disks = volumes.filter { VolumeList.section(of: $0) == .disks }
        network = volumes.filter { VolumeList.section(of: $0) == .network }
        removable = volumes.filter { VolumeList.section(of: $0) == .removable }
    }

    /// The volumes of the section `id`; none for any other section.
    func volumes(in id: String) -> [Volume] {
        switch id {
        case DiskDropdown.volumesID: disks
        case DiskDropdown.removableID: removable
        case DiskDropdown.networkID: network
        default: []
        }
    }

    /// The sections with something in them: the overview, activity and Disks always, the others
    /// once loaded and only when they list something.
    @MainActor static func content(of model: DiskModel) -> Set<String> {
        var content: Set = [DropdownSection.overview.id, DiskDropdown.activityID, DiskDropdown.volumesID]
        guard model.volumesLoadState != .loading else { return content }
        let sections = DiskSections(volumes: model.volumes)
        if !sections.removable.isEmpty { content.insert(DiskDropdown.removableID) }
        if !sections.network.isEmpty { content.insert(DiskDropdown.networkID) }
        if !model.unmountedVolumes.isEmpty { content.insert(DiskDropdown.notMountedID) }
        return content
    }

    /// The runs of volume sections among those `customization` shows that have something in them.
    @MainActor static func groups(model: DiskModel, customization: DropdownCustomization) -> [String: [String]] {
        let content = content(of: model)
        return groups(
            customization.visibleSectionIDs.filter {
                $0 == DropdownSection.appsID ? !customization.apps.isEmpty : content.contains($0)
            })
    }

    /// The sections that draw something of their own: those of a run after its first are drawn
    /// inside that one.
    @MainActor static func present(model: DiskModel, customization: DropdownCustomization) -> Set<String> {
        let followers = groups(model: model, customization: customization).values.flatMap { $0.dropFirst() }
        return content(of: model).subtracting(followers)
    }

    /// The volume sections of `visible` that follow each other, keyed by the first of each run.
    /// Each run is drawn as one group, as the disks of the board are.
    static func groups(_ visible: [String]) -> [String: [String]] {
        let volumeSections = [DiskDropdown.volumesID, DiskDropdown.removableID, DiskDropdown.networkID]
        var groups: [String: [String]] = [:]
        var first: String?
        for id in visible {
            guard volumeSections.contains(id) else {
                first = nil
                continue
            }
            let key = first ?? id
            first = key
            groups[key, default: []].append(id)
        }
        return groups
    }

    /// What the per-disk activity row calls `drive`: the names of the listed volumes on it,
    /// else its BSD name, else "Disk".
    static func label(for drive: DriveRates, volumes: [Volume]) -> String {
        let names = volumes.filter { $0.driveID == drive.id }.map(\.name)
        if !names.isEmpty { return names.formatted(.list(type: .and, width: .narrow)) }
        return drive.bsdName ?? String(localized: "Disk", bundle: .module)
    }
}
