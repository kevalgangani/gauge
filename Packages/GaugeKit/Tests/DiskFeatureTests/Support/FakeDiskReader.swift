import DiskFeature
import SystemKit
import os

/// The error a `FakeDiskReader` throws for a scripted failure or once a script runs out.
struct ReadFailure: Error {}

/// A reader that returns scripted activity, volume-list and startup-volume results in
/// order, each script failing once exhausted, and counts the reads.
///
/// Thread-safe without `@unchecked Sendable`: all mutable state sits behind locks.
final class FakeDiskReader: DiskReading {
    private let activityScript: OSAllocatedUnfairLock<[Result<DiskActivitySnapshot, any Error>]>
    private let volumesScript: OSAllocatedUnfairLock<[Result<VolumesSnapshot, any Error>]>
    private let startupScript: OSAllocatedUnfairLock<[Result<VolumesSnapshot, any Error>]>
    private let counts = OSAllocatedUnfairLock(initialState: (activity: 0, volumes: 0, startup: 0))
    private let volumeGate: (@Sendable () -> Void)?
    private let listGate: (@Sendable () -> Void)?
    private let asked = OSAllocatedUnfairLock<[Set<String>?]>(initialState: [])

    /// - Parameter volumeGate: Called inside every volume and startup read before it
    ///   returns, so a test can hold a read in flight.
    init(
        activity: [Result<DiskActivitySnapshot, any Error>] = [],
        volumes: [Result<VolumesSnapshot, any Error>] = [],
        startup: [Result<VolumesSnapshot, any Error>] = [],
        volumeGate: (@Sendable () -> Void)? = nil, listGate: (@Sendable () -> Void)? = nil
    ) {
        activityScript = OSAllocatedUnfairLock(initialState: activity)
        volumesScript = OSAllocatedUnfairLock(initialState: volumes)
        startupScript = OSAllocatedUnfairLock(initialState: startup)
        self.volumeGate = volumeGate
        self.listGate = listGate
    }

    /// How many activity reads have been attempted.
    var activityReadCount: Int { counts.withLock { $0.activity } }
    /// How many full volume-list reads have been attempted.
    var volumesReadCount: Int { counts.withLock { $0.volumes } }
    /// How many startup-volume reads have been attempted.
    var startupReadCount: Int { counts.withLock { $0.startup } }

    func readActivity() throws -> DiskActivitySnapshot {
        counts.withLock { $0.activity += 1 }
        return try Self.next(from: activityScript)
    }

    /// The UUIDs each list was asked to measure.
    var measured: [Set<String>?] { asked.withLock { $0 } }

    func readVolumes(measuring uuids: Set<String>?) throws -> VolumesSnapshot {
        asked.withLock { $0.append(uuids) }
        counts.withLock { $0.volumes += 1 }
        volumeGate?()
        listGate?()
        return try Self.next(from: volumesScript)
    }

    func readStartupVolume() throws -> VolumesSnapshot {
        counts.withLock { $0.startup += 1 }
        volumeGate?()
        return try Self.next(from: startupScript)
    }

    private static func next<T: Sendable>(from script: OSAllocatedUnfairLock<[Result<T, any Error>]>) throws -> T {
        let next = script.withLock { $0.isEmpty ? nil : $0.removeFirst() }
        guard let next else { throw ReadFailure() }
        return try next.get()
    }
}

/// A fixed reference time, so timestamps differ by exactly the offsets given.
let origin = ContinuousClock.Instant.now

/// Counters for one drive.
func drive(
    _ id: UInt64, read: UInt64, written: UInt64, location: DiskLocation = .internal, bsdName: String? = nil
) -> BlockDriveCounters {
    BlockDriveCounters(id: id, bytesRead: read, bytesWritten: written, location: location, bsdName: bsdName)
}

/// An activity snapshot taken `seconds` after a fixed origin.
func activity(_ drives: [BlockDriveCounters], at seconds: Int) -> DiskActivitySnapshot {
    activity(drives, at: .seconds(seconds))
}

/// An activity snapshot taken `offset` after a fixed origin.
func activity(_ drives: [BlockDriveCounters], at offset: Duration) -> DiskActivitySnapshot {
    DiskActivitySnapshot(drives: drives, timestamp: origin + offset)
}

/// A volume; `total` and `free` in bytes.
func volume(
    _ name: String, id: String? = nil, kind: VolumeKind = .internal, startup: Bool = false, total: Int64 = 1000,
    free: Int64 = 250, uuid: String? = nil, removable: Bool = false, purgeable: Int64 = 0, driveID: UInt64? = nil,
    measured: Bool = true
) -> Volume {
    Volume(
        id: id ?? "/Volumes/\(name)", name: name, kind: kind, isStartup: startup, totalBytes: total,
        availableBytes: free, uuid: uuid, isRemovable: removable, purgeableBytes: purgeable, driveID: driveID,
        isMeasured: measured)
}

/// A volumes snapshot taken `seconds` after a fixed origin.
func volumes(_ list: [Volume], at seconds: Int) -> VolumesSnapshot {
    VolumesSnapshot(volumes: list, timestamp: origin + .seconds(seconds))
}

/// The startup volume, `usedFraction` full of 1000 bytes.
func startup(used usedFraction: Double = 0.75) -> Volume {
    volume("Macintosh HD", id: "/", startup: true, total: 1000, free: Int64(1000 * (1 - usedFraction)))
}

/// A settable clock for the model's `now`, starting at the fixed origin.
final class TestClock: Sendable {
    private let instant = OSAllocatedUnfairLock(initialState: origin)

    /// The current time.
    var now: ContinuousClock.Instant { instant.withLock { $0 } }

    /// Moves the clock forward by `duration`.
    func advance(by duration: Duration) {
        instant.withLock { $0 += duration }
    }
}

extension SystemDiskReader {
    /// Every volume, measured.
    func readVolumes() throws -> VolumesSnapshot { try readVolumes(measuring: nil) }
}
