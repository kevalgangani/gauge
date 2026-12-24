import GaugeCore
import SystemKit

/// Cumulative I/O counters of every drive, captured at one instant.
///
/// A snapshot on its own says nothing about rates; ``diskRates(from:to:)`` compares two.
public struct DiskActivitySnapshot: Sendable, Equatable {
    /// The counters of each block storage driver.
    public let drives: [BlockDriveCounters]
    /// When the snapshot was taken.
    public let timestamp: ContinuousClock.Instant

    /// Creates a snapshot.
    public init(drives: [BlockDriveCounters], timestamp: ContinuousClock.Instant) {
        self.drives = drives
        self.timestamp = timestamp
    }
}

/// A source of disk activity and volume snapshots.
///
/// The model talks to this protocol rather than to `SystemKit` directly, so tests can
/// substitute a scripted reader. Implementations may block; callers run them off the main actor.
public protocol DiskReading: Sendable {
    /// Captures the cumulative I/O counters of every drive.
    func readActivity() throws -> DiskActivitySnapshot
    /// Captures the listed volumes. Capacities are read for the startup volume and those in
    /// `uuids`, or for all with `nil`; the others are listed with a total of 0, from the mount
    /// table and Disk Arbitration alone, so a disk nobody looks at is never touched.
    func readVolumes(measuring uuids: Set<String>?) throws -> VolumesSnapshot
    /// Captures only the startup volume, for the menu bar while the dropdown is closed.
    func readStartupVolume() throws -> VolumesSnapshot
}

/// Reads live disk counters and volumes via `SystemKit`.
public struct SystemDiskReader: DiskReading {
    private static let logger = Log.logger(category: "disk")

    private let mounts: @Sendable () throws -> [MountedFileSystem]
    private let capacity: @Sendable (String) throws -> VolumeCapacity
    private let location: @Sendable (String) -> DiskLocation?
    private let drives: @Sendable () throws -> [BlockDriveCounters]
    private let inventory: @Sendable () -> [DiskDescription]
    private let driveID: @Sendable (String) -> UInt64?
    private let describe: @Sendable (String) -> DiskDescription?

    /// Creates a reader of the real system.
    public init() {
        self.init(
            mounts: MountedFileSystems.all, capacity: VolumeCapacityReader.read(mountPoint:),
            location: BlockStorage.location(forBSDName:), drives: BlockStorage.driveCounters,
            inventory: { DiskArbitrationInventory.shared.disks() }, driveID: BlockStorage.driverID(forBSDName:),
            describe: { DiskArbitrationInventory.shared.disk(bsdName: $0) })
    }

    /// Creates a reader from replaceable system calls, for tests.
    init(
        mounts: @escaping @Sendable () throws -> [MountedFileSystem],
        capacity: @escaping @Sendable (String) throws -> VolumeCapacity,
        location: @escaping @Sendable (String) -> DiskLocation?,
        drives: @escaping @Sendable () throws -> [BlockDriveCounters],
        inventory: @escaping @Sendable () -> [DiskDescription] = { [] },
        driveID: @escaping @Sendable (String) -> UInt64? = { _ in nil },
        describe: @escaping @Sendable (String) -> DiskDescription? = { _ in nil }
    ) {
        self.mounts = mounts
        self.capacity = capacity
        self.location = location
        self.drives = drives
        self.inventory = inventory
        self.driveID = driveID
        self.describe = describe
    }

    /// Captures the counters of every block storage driver.
    public func readActivity() throws -> DiskActivitySnapshot {
        DiskActivitySnapshot(drives: try drives(), timestamp: .now)
    }

    /// Captures the listed volumes, startup first, and the attached volumes that aren't mounted.
    ///
    /// A local volume whose capacity can't be read is left out, unless it is the startup
    /// volume, which fails the whole read. Network shares are never queried: their figures
    /// come from the mount table's cache, so a dead server can't block the read. Disk
    /// Arbitration adds each volume's UUID and whether its media is removable, matched by
    /// mount point; the capacity read's UUID stands in until Disk Arbitration knows it.
    public func readVolumes(measuring uuids: Set<String>?) throws -> VolumesSnapshot {
        let disks = inventory()
        let described = Self.byMountPoint(disks)
        let listed = try mounts().filter(VolumeList.isListed)
        let volumes = try listed.compactMap { fileSystem -> Volume? in
            let known = described[fileSystem.mountPoint]
            guard fileSystem.isLocal else { return Self.networkVolume(fileSystem, described: known) }
            // The inventory hears of disks a little after it starts; this asks at once.
            let description = known ?? VolumeList.bsdName(fromDevice: fileSystem.device).flatMap(describe)
            if Self.isMeasured(fileSystem, uuid: description?.volumeUUID, asked: uuids) {
                return try localVolume(fileSystem, described: description)
            }
            return unmeasuredVolume(fileSystem, described: description)
        }
        return VolumesSnapshot(
            volumes: VolumeList.sorted(volumes), unmounted: VolumeList.unmounted(disks), timestamp: .now)
    }

    /// A volume whose UUID isn't known may be one of those asked for.
    private static func isMeasured(_ fileSystem: MountedFileSystem, uuid: String?, asked: Set<String>?) -> Bool {
        guard let asked, !fileSystem.isRoot else { return true }
        guard let uuid else { return !asked.isEmpty }
        return asked.contains(uuid)
    }

    private func unmeasuredVolume(_ fileSystem: MountedFileSystem, described: DiskDescription?) -> Volume {
        let bsdName = VolumeList.bsdName(fromDevice: fileSystem.device)
        let isRemovable = described?.isRemovable ?? false
        let kind = VolumeList.kind(
            isLocal: true, location: bsdName.flatMap(location), isInternal: nil, isRemovable: isRemovable)
        return Volume(
            id: fileSystem.mountPoint, name: described?.volumeName ?? Self.name(of: fileSystem), kind: kind,
            isStartup: false, totalBytes: 0, availableBytes: 0, uuid: described?.volumeUUID,
            isRemovable: isRemovable, driveID: bsdName.flatMap(driveID), isMeasured: false)
    }

    private static func name(of fileSystem: MountedFileSystem) -> String {
        fileSystem.mountPoint.split(separator: "/").last.map(String.init) ?? fileSystem.mountPoint
    }

    private static func byMountPoint(_ disks: [DiskDescription]) -> [String: DiskDescription] {
        Dictionary(
            disks.compactMap { disk in disk.mountPoint.map { ($0, disk) } }, uniquingKeysWith: { first, _ in first })
    }

    /// Captures the startup volume alone: one capacity read and one IOKit lookup.
    /// - Throws: `StorageError.capacityUnavailable` when there is no root mount, or the
    ///   capacity read's error.
    public func readStartupVolume() throws -> VolumesSnapshot {
        guard let root = try mounts().first(where: \.isRoot) else {
            throw StorageError.capacityUnavailable(mountPoint: "/", reason: "no root file system mounted")
        }
        let described = Self.byMountPoint(inventory())[root.mountPoint]
        let volumes = try localVolume(root, described: described).map { [$0] } ?? []
        return VolumesSnapshot(volumes: volumes, timestamp: .now)
    }

    private func localVolume(_ fileSystem: MountedFileSystem, described: DiskDescription?) throws -> Volume? {
        let values: VolumeCapacity
        do {
            values = try capacity(fileSystem.mountPoint)
        } catch {
            if fileSystem.isRoot { throw error }
            // The mount point is a path the system created; the error stays private.
            Self.logger.info(
                """
                Skipped volume at \(fileSystem.mountPoint, privacy: .public): \
                \(String(describing: error), privacy: .private)
                """
            )
            return nil
        }
        let bsdName = VolumeList.bsdName(fromDevice: fileSystem.device)
        let diskLocation = bsdName.flatMap(location)
        let isRemovable = described?.isRemovable ?? values.isRemovable ?? false
        let kind = VolumeList.kind(
            isLocal: true, location: diskLocation, isInternal: values.isInternal, isRemovable: isRemovable)
        return Volume(
            id: fileSystem.mountPoint, name: values.name, kind: kind, isStartup: fileSystem.isRoot,
            totalBytes: values.totalBytes, availableBytes: values.availableBytes,
            uuid: described?.volumeUUID ?? values.uuid, isRemovable: isRemovable,
            purgeableBytes: values.availableBytes - values.availableExcludingPurgeableBytes,
            driveID: bsdName.flatMap(driveID))
    }

    private static func networkVolume(_ fileSystem: MountedFileSystem, described: DiskDescription?) -> Volume {
        Volume(
            id: fileSystem.mountPoint, name: described?.volumeName ?? name(of: fileSystem), kind: .network,
            isStartup: fileSystem.isRoot, totalBytes: Int64(clamping: fileSystem.totalBytes),
            availableBytes: Int64(clamping: fileSystem.availableBytes), uuid: described?.volumeUUID)
    }
}
