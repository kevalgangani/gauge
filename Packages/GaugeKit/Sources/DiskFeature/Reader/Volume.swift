/// What kind of storage a volume lives on, in the order the Volumes tile lists them.
public enum VolumeKind: Sendable, Equatable, CaseIterable {
    /// A built-in, non-removable drive.
    case `internal`
    /// A USB or Thunderbolt drive, or removable media such as an SD card.
    case external
    /// A mounted disk image.
    case diskImage
    /// A network share.
    case network
}

/// The dropdown section a mounted volume is listed in.
public enum VolumeSection: Sendable, Equatable {
    /// Internal and external local drives, and disk images.
    case disks
    /// Network shares.
    case network
    /// Removable media, such as a USB stick or SD card.
    case removable
}

/// One mounted volume shown in the dropdown.
public struct Volume: Sendable, Equatable, Identifiable {
    /// The mount point, unique among mounted volumes.
    public let id: String
    /// The display name, such as "Macintosh HD".
    public let name: String
    /// What the volume lives on.
    public let kind: VolumeKind
    /// Whether this is the startup (root) volume.
    public let isStartup: Bool
    /// Total capacity in bytes.
    public let totalBytes: Int64
    /// Free bytes, counting purgeable space as Finder does.
    public let availableBytes: Int64
    /// The volume's UUID, which names its own menu bar item; `nil` when it has none.
    public let uuid: String?
    /// Whether the media is removable, such as a USB stick or SD card.
    public let isRemovable: Bool
    /// How much of ``availableBytes`` is purgeable space.
    public let purgeableBytes: Int64
    /// The registry entry ID of the drive the volume lives on, matching
    /// `BlockDriveCounters.id`; `nil` when unknown.
    public let driveID: UInt64?
    /// Whether the capacities were read: false for a volume listed by name alone, whose total
    /// is 0 until it has been read.
    public let isMeasured: Bool

    /// Creates a volume.
    public init(
        id: String, name: String, kind: VolumeKind, isStartup: Bool, totalBytes: Int64, availableBytes: Int64,
        uuid: String? = nil, isRemovable: Bool = false, purgeableBytes: Int64 = 0, driveID: UInt64? = nil,
        isMeasured: Bool = true
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.isStartup = isStartup
        self.totalBytes = totalBytes
        self.availableBytes = availableBytes
        self.uuid = uuid
        self.isRemovable = isRemovable
        self.purgeableBytes = purgeableBytes
        self.driveID = driveID
        self.isMeasured = isMeasured
    }

    /// Bytes in use, never negative.
    public var usedBytes: Int64 { max(totalBytes - availableBytes, 0) }

    /// How full the volume is, in 0...1; `nil` when its total is unknown (zero or less).
    public var usedFraction: Double? {
        guard totalBytes > 0 else { return nil }
        return min(Double(usedBytes) / Double(totalBytes), 1)
    }

    /// This volume with purgeable space counted as free (itself) or as used.
    public func countingPurgeable(_ countsAsFree: Bool) -> Volume {
        guard !countsAsFree, purgeableBytes > 0 else { return self }
        return Volume(
            id: id, name: name, kind: kind, isStartup: isStartup, totalBytes: totalBytes,
            availableBytes: max(availableBytes - purgeableBytes, 0), uuid: uuid, isRemovable: isRemovable,
            purgeableBytes: 0, driveID: driveID)
    }
}

/// A volume that is attached but not mounted, listed by name and size only.
public struct UnmountedVolume: Sendable, Equatable, Identifiable {
    /// The BSD name, such as `"disk4s1"`.
    public let id: String
    /// The volume's name, or its BSD name when it has none.
    public let name: String
    /// The partition's size in bytes, if known.
    public let sizeBytes: Int64?
    /// The file system kind, such as `"exfat"`.
    public let fileSystemKind: String

    /// Creates an unmounted volume.
    public init(id: String, name: String, sizeBytes: Int64?, fileSystemKind: String) {
        self.id = id
        self.name = name
        self.sizeBytes = sizeBytes
        self.fileSystemKind = fileSystemKind
    }
}

/// Every listed volume, captured at one instant.
public struct VolumesSnapshot: Sendable, Equatable {
    /// The volumes, startup first (see ``VolumeList/sorted(_:)``).
    public let volumes: [Volume]
    /// Attached volumes that aren't mounted, by name; empty for a startup-only read.
    public let unmounted: [UnmountedVolume]
    /// When the snapshot was taken.
    public let timestamp: ContinuousClock.Instant

    /// Creates a snapshot.
    public init(volumes: [Volume], unmounted: [UnmountedVolume] = [], timestamp: ContinuousClock.Instant) {
        self.volumes = volumes
        self.unmounted = unmounted
        self.timestamp = timestamp
    }
}
