import Foundation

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
