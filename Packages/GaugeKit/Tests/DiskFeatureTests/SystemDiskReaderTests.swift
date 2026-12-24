import SystemKit
import Testing
import os

@testable import DiskFeature

private struct CapacityFailure: Error {}

/// Records every argument passed to the reader's closures.
private final class CallLog: Sendable {
    private let calls = OSAllocatedUnfairLock<[String]>(initialState: [])
    var all: [String] { calls.withLock { $0 } }
    func record(_ call: String) { calls.withLock { $0.append(call) } }
}

private let rootFS = MountedFileSystem(
    mountPoint: "/", device: "/dev/disk3s1s1", typeName: "apfs", flags: 0x1000 | 0x4000, blockSize: 4096,
    totalBlocks: 1000, availableBlocks: 250)
private let usbFS = MountedFileSystem(
    mountPoint: "/Volumes/USB", device: "/dev/disk5s1", typeName: "msdos", flags: 0x1000, blockSize: 4096,
    totalBlocks: 1000, availableBlocks: 250)
private let shareFS = MountedFileSystem(
    mountPoint: "/Volumes/Share", device: "//guest@nas/Share", typeName: "smbfs", flags: 0, blockSize: 4096,
    totalBlocks: 1000, availableBlocks: 400)

private func capacity(_ name: String, mountPoint: String) -> VolumeCapacity {
    VolumeCapacity(
        name: name, totalBytes: 1000, availableBytes: 250, isInternal: true, isRemovable: false,
        availableExcludingPurgeableBytes: 200, uuid: "uuid-\(mountPoint)")
}

/// A Disk Arbitration description of a mounted or unmounted volume.
private func described(
    _ bsd: String?, mountPoint: String?, uuid: String?, removable: Bool = false, name: String = "USB"
) -> DiskDescription {
    DiskDescription(
        bsdName: bsd, volumeName: name, mountPoint: mountPoint, volumeUUID: uuid, fileSystemKind: "msdos",
        isInternal: false, isRemovable: removable, isEjectable: true, isNetwork: bsd == nil, isWhole: false,
        isMountable: true, sizeBytes: 64_000)
}

/// A reader whose capacity closure fails for the mount points in `failing`.
private func reader(
    mounts: [MountedFileSystem], failing: Set<String> = [], log: CallLog = CallLog(),
    inventory: [DiskDescription] = []
) -> SystemDiskReader {
    SystemDiskReader(
        mounts: { mounts },
        capacity: { mountPoint in
            log.record("capacity \(mountPoint)")
            guard !failing.contains(mountPoint) else { throw CapacityFailure() }
            return capacity(mountPoint == "/" ? "Macintosh HD" : "USB", mountPoint: mountPoint)
        },
        location: { name in
            log.record("location \(name)")
            return .internal
        },
        drives: { [] }, inventory: { inventory }, driveID: { $0 == "disk3s1s1" ? 7 : nil })
}

@Suite struct SystemDiskReaderTests {
    @Test func readVolumesSkipsAVolumeThatFailsButKeepsTheRest() throws {
        let result = try reader(mounts: [rootFS, usbFS], failing: ["/Volumes/USB"]).readVolumes()
        #expect(result.volumes.map(\.id) == ["/"])
    }

    @Test func rootCapacityFailureFailsTheRead() {
        #expect(throws: CapacityFailure.self) {
            try reader(mounts: [rootFS, usbFS], failing: ["/"]).readVolumes()
        }
    }

    @Test func networkVolumeNeverQueriesCapacityOrIOKit() throws {
        let log = CallLog()
        let result = try reader(mounts: [rootFS, shareFS], log: log).readVolumes()
        #expect(log.all == ["capacity /", "location disk3s1s1"])
        let share = try #require(result.volumes.first { $0.id == "/Volumes/Share" })
        #expect(share.kind == .network && share.name == "Share" && !share.isStartup)
        #expect(share.totalBytes == 4_096_000 && share.availableBytes == 1_638_400)
        let root = try #require(result.volumes.first)
        #expect(root.isStartup && root.name == "Macintosh HD" && root.kind == .internal)
    }

    @Test func diskArbitrationAddsUUIDsRemovabilityAndUnmountedVolumes() throws {
        let inventory = [
            described("disk5s1", mountPoint: "/Volumes/USB", uuid: "U-1", removable: true),
            described(nil, mountPoint: "/Volumes/Share", uuid: "S-1"),
            described("disk6s1", mountPoint: nil, uuid: nil, name: "Spare"),
        ]
        let result = try reader(mounts: [rootFS, usbFS, shareFS], inventory: inventory).readVolumes()
        let usb = try #require(result.volumes.first { $0.id == "/Volumes/USB" })
        #expect(usb.uuid == "U-1" && usb.isRemovable)
        #expect(result.volumes.first { $0.id == "/Volumes/Share" }?.uuid == "S-1")
        #expect(result.unmounted.map(\.name) == ["Spare"])
        // Without a Disk Arbitration entry, the capacity read's UUID is used.
        let root = try #require(result.volumes.first)
        #expect(root.uuid == "uuid-/" && root.driveID == 7 && !root.isRemovable)
        #expect(root.purgeableBytes == 50)
    }

    /// A disk nobody looks at is never asked, so one that stopped answering can't hold anything up.
    @Test(arguments: [[String](), ["U-OTHER"]])
    func aVolumeNobodyAsksForIsListedWithoutTouchingIt(asked: [String]) throws {
        let log = CallLog()
        let inventory = [described("disk5s1", mountPoint: "/Volumes/USB", uuid: "U-1", name: "Stick")]
        let result = try reader(mounts: [rootFS, usbFS], log: log, inventory: inventory)
            .readVolumes(measuring: Set(asked))
        #expect(!log.all.contains("capacity /Volumes/USB"))
        let usb = try #require(result.volumes.first { $0.id == "/Volumes/USB" })
        #expect(usb.name == "Stick" && usb.uuid == "U-1" && usb.totalBytes == 0 && usb.usedFraction == nil)
    }

    /// Without a UUID to go by it may be one of those asked for; with nothing asked for, it isn't.
    @Test func aVolumeWithoutAKnownUUIDIsMeasuredOnlyWhenSomethingIsAskedFor() throws {
        let log = CallLog()
        _ = try reader(mounts: [rootFS, usbFS], log: log).readVolumes(measuring: [])
        #expect(!log.all.contains("capacity /Volumes/USB"))
        _ = try reader(mounts: [rootFS, usbFS], log: log).readVolumes(measuring: ["U-1"])
        #expect(log.all.contains("capacity /Volumes/USB"))
    }

    @Test func readStartupVolumeQueriesOnlyTheRoot() throws {
        let log = CallLog()
        let result = try reader(mounts: [usbFS, rootFS, shareFS], log: log).readStartupVolume()
        #expect(log.all == ["capacity /", "location disk3s1s1"])
        #expect(result.volumes.map(\.id) == ["/"] && result.volumes.first?.isStartup == true)
    }

    @Test func readStartupVolumeFailsWithoutARootMount() {
        #expect(throws: StorageError.self) { try reader(mounts: [usbFS]).readStartupVolume() }
    }

    @Test func realReaderFindsOneStartupVolume() throws {  // untagged: works on CI VMs
        let v = try SystemDiskReader().readVolumes().volumes
        #expect(v.filter(\.isStartup).count == 1 && v.first?.isStartup == true)
    }

    @Test(.tags(.hardware), .enabled(if: !skipHardware)) func realReaderReadsActivity() throws {
        #expect(try !SystemDiskReader().readActivity().drives.isEmpty)
    }
}
