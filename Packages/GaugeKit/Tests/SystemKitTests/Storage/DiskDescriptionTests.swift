import DiskArbitration
import Foundation
import Testing

@testable import SystemKit

/// A Disk Arbitration description dictionary with the given keys.
private func description(_ pairs: [(CFString, Any)]) -> [String: Any] {
    Dictionary(pairs.map { ($0.0 as String, $0.1) }, uniquingKeysWith: { _, last in last })
}

private func uuid(_ text: String) throws -> CFUUID {
    try #require(CFUUIDCreateFromString(kCFAllocatorDefault, text as CFString))
}

@Suite struct DiskDescriptionTests {
    @Test func mapsAMountedExternalVolume() throws {
        let raw = description([
            (kDADiskDescriptionMediaBSDNameKey, "disk4s1"),
            (kDADiskDescriptionVolumeNameKey, "Backup"),
            (kDADiskDescriptionVolumePathKey, URL(fileURLWithPath: "/Volumes/Backup/", isDirectory: true)),
            (kDADiskDescriptionVolumeKindKey, "apfs"),
            (kDADiskDescriptionVolumeUUIDKey, try uuid("A0DC11A6-E21A-3E20-8B49-6BDADE2FC25F")),
            (kDADiskDescriptionVolumeMountableKey, true),
            (kDADiskDescriptionVolumeNetworkKey, false),
            (kDADiskDescriptionMediaWholeKey, false),
            (kDADiskDescriptionMediaRemovableKey, true),
            (kDADiskDescriptionMediaEjectableKey, true),
            (kDADiskDescriptionDeviceInternalKey, false),
            (kDADiskDescriptionMediaSizeKey, NSNumber(value: 127_848_677_376)),
        ])
        let disk = try #require(DiskDescription(description: raw))
        #expect(disk.bsdName == "disk4s1" && disk.volumeName == "Backup" && disk.mountPoint == "/Volumes/Backup")
        #expect(disk.volumeUUID == "A0DC11A6-E21A-3E20-8B49-6BDADE2FC25F" && disk.fileSystemKind == "apfs")
        #expect(disk.isMounted && disk.isMountable && !disk.isNetwork && !disk.isWhole)
        #expect(disk.isRemovable && disk.isEjectable && disk.isInternal == false)
        #expect(disk.sizeBytes == 127_848_677_376 && disk.apfsRoles.isEmpty)
    }

    @Test func rootMountPointStaysASlash() throws {
        let raw = description([
            (kDADiskDescriptionMediaBSDNameKey, "disk3s1s1"),
            (kDADiskDescriptionVolumePathKey, URL(fileURLWithPath: "/", isDirectory: true)),
        ])
        #expect(try #require(DiskDescription(description: raw)).mountPoint == "/")
    }

    @Test func anUnmountedVolumeHasNoMountPoint() throws {
        let raw = description([
            (kDADiskDescriptionMediaBSDNameKey, "disk4s1"), (kDADiskDescriptionVolumeNameKey, "Untitled"),
            (kDADiskDescriptionVolumeKindKey, "exfat"), (kDADiskDescriptionVolumeMountableKey, true),
        ])
        let disk = try #require(DiskDescription(description: raw, apfsRoles: ["Recovery"]))
        #expect(!disk.isMounted && disk.mountPoint == nil && disk.apfsRoles == ["Recovery"])
        // Missing flags read as false, a missing internal flag as unknown.
        #expect(!disk.isRemovable && !disk.isEjectable && !disk.isNetwork && disk.isInternal == nil)
    }

    @Test func aNetworkVolumeHasNoBSDName() throws {
        let raw = description([
            (kDADiskDescriptionVolumeNameKey, "Share"),
            (kDADiskDescriptionVolumePathKey, URL(fileURLWithPath: "/Volumes/Share", isDirectory: true)),
            (kDADiskDescriptionVolumeNetworkKey, NSNumber(value: true)),
            (kDADiskDescriptionVolumeUUIDKey, "not a CFUUID"),
        ])
        let disk = try #require(DiskDescription(description: raw))
        #expect(disk.bsdName == nil && disk.isNetwork && disk.mountPoint == "/Volumes/Share")
        #expect(disk.volumeUUID == nil)
    }

    @Test func valuesOfTheWrongTypeAreIgnored() throws {
        let raw = description([
            (kDADiskDescriptionMediaBSDNameKey, "disk9"), (kDADiskDescriptionVolumeNameKey, 42),
            (kDADiskDescriptionMediaSizeKey, "big"), (kDADiskDescriptionMediaWholeKey, true),
        ])
        let disk = try #require(DiskDescription(description: raw))
        #expect(disk.volumeName == nil && disk.sizeBytes == nil && disk.isWhole)
    }

    @Test func nothingToIdentifyIsNil() {
        #expect(DiskDescription(description: [:]) == nil)
        #expect(DiskDescription(description: description([(kDADiskDescriptionVolumeNameKey, "X")])) == nil)
    }

    @Test(.tags(.hardware), .enabled(if: !skipHardware)) func liveInventoryFindsTheStartupVolume() async throws {
        let inventory = DiskArbitrationInventory.shared
        let deadline = ContinuousClock.now + .seconds(5)
        while !inventory.disks().contains(where: { $0.mountPoint == "/" }), ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(inventory.disks().contains { $0.mountPoint == "/" && $0.bsdName != nil })
    }
}
