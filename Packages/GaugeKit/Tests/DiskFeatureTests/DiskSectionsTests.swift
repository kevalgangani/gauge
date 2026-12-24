import GaugeCore
import Testing

@testable import DiskFeature

@Suite @MainActor struct DiskSectionsTests {
    private let list = [
        startup(), volume("Backup", kind: .external), volume("Stick", kind: .external, removable: true),
        volume("Share", kind: .network),
    ]

    @Test func splitsVolumesIntoSections() {
        let s = DiskSections(volumes: list)
        #expect(s.disks.map(\.name) == ["Macintosh HD", "Backup"])
        #expect(s.network.map(\.name) == ["Share"] && s.removable.map(\.name) == ["Stick"])
    }

    /// Volume sections that follow each other make one group; anything between them splits it.
    @Test func neighbouringVolumeSectionsMakeOneGroup() {
        #expect(
            DiskSections.groups(["overview", "volumes", "removable", "networkDisks", "notMounted"])
                == ["volumes": ["volumes", "removable", "networkDisks"]])
        #expect(
            DiskSections.groups(["networkDisks", "activity", "volumes", "removable"])
                == ["networkDisks": ["networkDisks"], "volumes": ["volumes", "removable"]])
    }

    @Test func driveLabelNamesItsVolumesOrFallsBackToTheBSDName() {
        let volumes = [
            volume("Macintosh HD", startup: true, driveID: 1), volume("Data", driveID: 1),
            volume("Backup", kind: .external, driveID: 2),
        ]
        let rates = DiskRates(readBytesPerSecond: 0, writeBytesPerSecond: 0)
        #expect(
            DiskSections.label(for: DriveRates(id: 1, bsdName: "disk0", rates: rates), volumes: volumes)
                == "Macintosh HD, Data")
        #expect(DiskSections.label(for: DriveRates(id: 9, bsdName: "disk4", rates: rates), volumes: volumes) == "disk4")
        #expect(DiskSections.label(for: DriveRates(id: 9, bsdName: nil, rates: rates), volumes: []) == "Disk")
    }
}
