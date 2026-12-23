import GaugeCore
import Testing

@testable import DiskFeature

@Suite @MainActor struct DiskDetailViewTests {
    @Test func contextNamesTheStartupVolumeAndFreeSpace() {
        let disk = volume("Macintosh HD", id: "/", startup: true, total: 494_000_000_000, free: 124_000_000_000)
        #expect(DiskDetailView.context(for: disk) == "Macintosh HD · \(Formatters.bytes(124_000_000_000)) free")
        #expect(DiskDetailView.context(for: nil) == nil)
    }

    @Test func usageTextIsUsedOfTotal() {
        let disk = volume("Macintosh HD", total: 494_000_000_000, free: 124_000_000_000)
        #expect(
            DiskVolumesTile.usageText(disk)
                == "\(Formatters.bytes(370_000_000_000)) of \(Formatters.bytes(494_000_000_000))")
        #expect(DiskVolumesTile.usageText(volume("Empty", total: 0, free: 0)) == "—")
    }

    @Test func tagNamesEveryNonInternalKind() {
        #expect(DiskVolumesTile.tag(for: .internal) == nil)
        #expect(DiskVolumesTile.tag(for: .external).map { String(localized: $0) } == "External")
        #expect(DiskVolumesTile.tag(for: .diskImage).map { String(localized: $0) } == "Disk Image")
        #expect(DiskVolumesTile.tag(for: .network).map { String(localized: $0) } == "Network")
    }

    @Test func accessibilityLabelAddsTheTag() {
        #expect(DiskVolumesTile.accessibilityLabel(volume("Macintosh HD")) == "Macintosh HD")
        #expect(DiskVolumesTile.accessibilityLabel(volume("USB", kind: .external)) == "USB, External")
    }

    @Test func defaultSectionsAreTodaysTilesInTodaysOrder() throws {
        #expect(
            DiskDropdown.sections.map(\.id) == [
                "activity", "volumes", "networkDisks", "removable", "notMounted", "apps",
            ])
        let (defaults, _) = try testDefaults()
        let customization = DiskDropdown.customization(settings: SettingsStore(defaults: defaults))
        #expect(DiskDropdown.sectionOptions(customization) == .standard)
        #expect(
            DiskDetailView.visibleTiles(
                sections: allSections, isLoading: false, hasApps: true, order: DiskDropdown.sections.map(\.id))
                == [.activity, .volumes, .networkDisks, .removable, .notMounted, .apps])
    }

    @Test func hiddenAndEmptySectionsAreLeftOutAndOrderIsKept() {
        #expect(
            DiskDetailView.visibleTiles(
                sections: allSections, isLoading: false, hasApps: false,
                order: ["notMounted", "volumes", "apps", "activity"]) == [.notMounted, .volumes, .activity])
        let empty = DiskSections(volumes: [volume("Macintosh HD")], unmounted: [], options: .standard)
        #expect(
            DiskDetailView.visibleTiles(sections: empty, isLoading: false, hasApps: false)
                == [.activity, .volumes])
        #expect(
            DiskDetailView.visibleTiles(sections: allSections, isLoading: true, hasApps: true)
                == [.activity, .volumes, .apps])
    }

    @Test func removableAndNotMountedShareTheOptionsKeys() throws {
        let (defaults, _) = try testDefaults()
        let customization = DiskDropdown.customization(settings: SettingsStore(defaults: defaults))
        customization.setShown(false, sectionID: "removable")
        customization.setShown(true, sectionID: "notMounted")
        #expect(defaults.object(forKey: "disk.showRemovable") as? Bool == false)
        #expect(defaults.object(forKey: "disk.showNotMounted") as? Bool == true)
        defaults.set(false, forKey: "disk.showNetwork")
        customization.reload()
        #expect(
            DiskDropdown.sectionOptions(customization)
                == DiskSections.Options(showsRemovable: false, showsNetwork: false, showsNotMounted: true))
    }

    private var allSections: DiskSections {
        DiskSections(
            volumes: [
                volume("Macintosh HD"), volume("Share", kind: .network),
                volume("USB", kind: .external, removable: true),
            ],
            unmounted: [UnmountedVolume(id: "disk9s1", name: "Spare", sizeBytes: nil, fileSystemKind: "exfat")],
            options: DiskSections.Options(showsRemovable: true, showsNetwork: true, showsNotMounted: true))
    }

    @Test func peakHasAOneMegabytePerSecondFloor() {
        #expect(DiskActivityTile.peak([]) == 1_000_000)
        #expect(DiskActivityTile.peak([DiskRates(readBytesPerSecond: 5e6, writeBytesPerSecond: 8e6)]) == 8e6)
    }
}
