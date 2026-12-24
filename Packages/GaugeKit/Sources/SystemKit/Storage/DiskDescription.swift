import DiskArbitration
import Foundation

/// One disk, partition or volume as Disk Arbitration describes it.
public struct DiskDescription: Sendable, Equatable {
    /// The BSD name, such as `"disk4s1"`; `nil` for a network volume.
    public let bsdName: String?
    /// The volume's name, if the media holds a recognised file system.
    public let volumeName: String?
    /// Where the volume is mounted, such as `"/Volumes/Backup"`; `nil` while not mounted.
    public let mountPoint: String?
    /// The volume's UUID, such as `"A0DC11A6-E21A-3E20-8B49-6BDADE2FC25F"`, if it has one.
    public let volumeUUID: String?
    /// The file system kind, such as `"apfs"`, `"hfs"` or `"exfat"`; `nil` for none recognised.
    public let fileSystemKind: String?
    /// Whether the device is built in, if known.
    public let isInternal: Bool?
    /// Whether the media is removable, such as a USB stick or SD card.
    public let isRemovable: Bool
    /// Whether the media can be ejected.
    public let isEjectable: Bool
    /// Whether the volume is a network share.
    public let isNetwork: Bool
    /// Whether this is a whole disk rather than a partition or volume.
    public let isWhole: Bool
    /// Whether the volume can be mounted.
    public let isMountable: Bool
    /// The media's size in bytes, if known.
    public let sizeBytes: Int64?
    /// The APFS roles of the volume, such as `["Recovery"]` or `["System"]`; empty for a
    /// volume the user made, and for anything that isn't APFS.
    public let apfsRoles: [String]

    /// Creates a description.
    public init(
        bsdName: String?, volumeName: String?, mountPoint: String?, volumeUUID: String?, fileSystemKind: String?,
        isInternal: Bool?, isRemovable: Bool, isEjectable: Bool, isNetwork: Bool, isWhole: Bool,
        isMountable: Bool, sizeBytes: Int64?, apfsRoles: [String] = []
    ) {
        self.bsdName = bsdName
        self.volumeName = volumeName
        self.mountPoint = mountPoint
        self.volumeUUID = volumeUUID
        self.fileSystemKind = fileSystemKind
        self.isInternal = isInternal
        self.isRemovable = isRemovable
        self.isEjectable = isEjectable
        self.isNetwork = isNetwork
        self.isWhole = isWhole
        self.isMountable = isMountable
        self.sizeBytes = sizeBytes
        self.apfsRoles = apfsRoles
    }

    /// Reads a `DADiskCopyDescription` dictionary. Values of the wrong type are ignored;
    /// a missing flag reads as false. `nil` when there is neither a BSD name nor a mount
    /// point to identify the disk by.
    public init?(description: [String: Any], apfsRoles: [String] = []) {
        func value<T>(_ key: CFString, as type: T.Type = T.self) -> T? { description[key as String] as? T }
        func flag(_ key: CFString) -> Bool { value(key, as: Bool.self) ?? false }
        let bsdName: String? = value(kDADiskDescriptionMediaBSDNameKey)
        let mountPoint = value(kDADiskDescriptionVolumePathKey, as: URL.self).map { $0.standardizedFileURL.path }
        guard bsdName != nil || mountPoint != nil else { return nil }
        self.init(
            bsdName: bsdName, volumeName: value(kDADiskDescriptionVolumeNameKey), mountPoint: mountPoint,
            volumeUUID: Self.uuidString(description[kDADiskDescriptionVolumeUUIDKey as String]),
            fileSystemKind: value(kDADiskDescriptionVolumeKindKey),
            isInternal: value(kDADiskDescriptionDeviceInternalKey),
            isRemovable: flag(kDADiskDescriptionMediaRemovableKey),
            isEjectable: flag(kDADiskDescriptionMediaEjectableKey),
            isNetwork: flag(kDADiskDescriptionVolumeNetworkKey), isWhole: flag(kDADiskDescriptionMediaWholeKey),
            isMountable: flag(kDADiskDescriptionVolumeMountableKey),
            sizeBytes: value(kDADiskDescriptionMediaSizeKey, as: NSNumber.self)?.int64Value, apfsRoles: apfsRoles)
    }

    /// Whether the volume is mounted.
    public var isMounted: Bool { mountPoint != nil }

    /// The text of a `CFUUID`; `nil` for anything else.
    private static func uuidString(_ value: Any?) -> String? {
        guard let value else { return nil }
        let object = value as CFTypeRef
        guard CFGetTypeID(object) == CFUUIDGetTypeID() else { return nil }
        let uuid = unsafeDowncast(object, to: CFUUID.self)
        return CFUUIDCreateString(kCFAllocatorDefault, uuid) as String?
    }
}
