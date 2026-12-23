import SystemKit

/// What the button on a volume's row does.
enum VolumeAction: Equatable, Sendable {
    /// Unmounts every volume of the physical disk and ejects it.
    case eject
    /// Disconnects a network share.
    case disconnect
    /// Mounts a volume that is attached but not mounted.
    case mount

    /// What the row of the mounted `volume` offers, or nil for no button: never on the
    /// startup volume, an internal volume, or a disk that holds either.
    ///
    /// Decided by where the volume lives, not by whether macOS calls its media ejectable:
    /// many USB and Thunderbolt drives aren't, yet are ejected in Finder all the time.
    init?(for volume: Volume, among volumes: [Volume]) {
        guard !volume.isStartup else { return nil }
        switch volume.kind {
        case .internal: return nil
        case .network: self = .disconnect
        case .external, .diskImage:
            let others = Self.siblings(of: volume, in: volumes)
            guard !others.contains(where: { $0.isStartup || $0.kind == .internal }) else { return nil }
            self = .eject
        }
    }

    /// The other mounted volumes on `volume`'s physical disk, in their order: ejecting it
    /// ejects them too. None when the disk is unknown, as for a network share.
    static func siblings(of volume: Volume, in volumes: [Volume]) -> [Volume] {
        guard let driveID = volume.driveID else { return [] }
        return volumes.filter { $0.driveID == driveID && $0.id != volume.id }
    }
}
