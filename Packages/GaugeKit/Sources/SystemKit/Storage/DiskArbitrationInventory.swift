import DiskArbitration
import Foundation
import IOKit
import os

/// A source of the disks and volumes the system knows about, mounted or not.
public protocol DiskInventory: Sendable {
    /// Every disk, partition and volume known right now, in no particular order.
    func disks() -> [DiskDescription]
}

/// Keeps a live list of disks and volumes from Disk Arbitration.
///
/// A session on its own serial queue is told when a disk appears, disappears or its
/// description changes (a volume mounts, unmounts or is renamed), and keeps the latest
/// ``DiskDescription`` of each. The list fills shortly after creation, as Disk Arbitration
/// reports the disks already attached; until then ``disks()`` may be empty. Reading it
/// never blocks on Disk Arbitration.
public final class DiskArbitrationInventory: DiskInventory {
    /// The inventory shared by every reader, started on first use.
    public static let shared = DiskArbitrationInventory()

    /// The `"Role"` property of an APFS volume's IOMedia, such as `["Recovery"]`.
    static let apfsRoleKey = "Role"

    private let state = OSAllocatedUnfairLock<[String: DiskDescription]>(initialState: [:])
    /// The session, kept alive while the inventory exists; only touched in `init`, `deinit` and
    /// on ``queue``.
    private nonisolated(unsafe) let session: DASession?
    private let queue = DispatchQueue(label: "Gauge.DiskArbitrationInventory")

    /// Creates an inventory and starts listening. Prefer ``shared``.
    public init() {
        session = DASessionCreate(kCFAllocatorDefault)
        guard let session else { return }
        let context = Unmanaged.passUnretained(self).toOpaque()
        DARegisterDiskAppearedCallback(
            session, nil, { disk, context in DiskArbitrationInventory.inventory(context)?.update(disk) }, context)
        DARegisterDiskDescriptionChangedCallback(
            session, nil, nil, { disk, _, context in DiskArbitrationInventory.inventory(context)?.update(disk) },
            context)
        DARegisterDiskDisappearedCallback(
            session, nil, { disk, context in DiskArbitrationInventory.inventory(context)?.remove(disk) }, context)
        DASessionSetDispatchQueue(session, queue)
    }

    deinit {
        if let session { DASessionSetDispatchQueue(session, nil) }
    }

    /// Every disk known right now.
    public func disks() -> [DiskDescription] {
        state.withLock { Array($0.values) }
    }

    /// The disk with `bsdName` as Disk Arbitration describes it now, without waiting to be told
    /// of it. It asks Disk Arbitration's daemon, not the disk. Without APFS roles.
    public func disk(bsdName: String) -> DiskDescription? {
        queue.sync {
            guard let session, let disk = DADiskCreateFromBSDName(kCFAllocatorDefault, session, bsdName),
                let raw = DADiskCopyDescription(disk) as? [String: Any]
            else { return nil }
            return DiskDescription(description: raw)
        }
    }

    private static func inventory(_ context: UnsafeMutableRawPointer?) -> DiskArbitrationInventory? {
        context.map { Unmanaged<DiskArbitrationInventory>.fromOpaque($0).takeUnretainedValue() }
    }

    private func update(_ disk: DADisk) {
        guard let raw = DADiskCopyDescription(disk) as? [String: Any],
            let description = DiskDescription(description: raw, apfsRoles: Self.apfsRoles(of: disk)),
            let key = Self.key(disk) ?? description.mountPoint
        else { return }
        state.withLock { $0[key] = description }
    }

    private func remove(_ disk: DADisk) {
        let raw = DADiskCopyDescription(disk) as? [String: Any]
        guard let key = Self.key(disk) ?? raw.flatMap({ DiskDescription(description: $0)?.mountPoint }) else { return }
        state.withLock { $0[key] = nil }
    }

    /// The disk's BSD name, which keys it; `nil` for a network volume.
    private static func key(_ disk: DADisk) -> String? {
        DADiskGetBSDName(disk).map { String(cString: $0) }
    }

    /// The APFS roles on the disk's IOMedia; empty when it has none.
    private static func apfsRoles(of disk: DADisk) -> [String] {
        let media = DADiskCopyIOMedia(disk)
        guard media != IO_OBJECT_NULL else { return [] }
        defer { IOObjectRelease(media) }
        let property = IORegistryEntryCreateCFProperty(media, apfsRoleKey as CFString, kCFAllocatorDefault, 0)
        return property?.takeRetainedValue() as? [String] ?? []
    }
}
