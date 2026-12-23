import Foundation
import Testing

@testable import DiskFeature

@Suite @MainActor struct DiskPreferencesTests {
    @Test func defaultsKeepTodaysBehaviour() throws {
        let (defaults, _) = try testDefaults()
        let p = DiskPreferences(defaults: defaults)
        #expect(p.countsPurgeableAsFree)
        #expect(p.activityMode == .total && p.knownVolumes.isEmpty)
    }

    @Test func changesAreStoredAndReported() throws {
        let (defaults, _) = try testDefaults()
        let p = DiskPreferences(defaults: defaults)
        var changes = 0
        p.onChange = { changes += 1 }
        p.countsPurgeableAsFree = false
        p.activityMode = .perDisk
        p.knownVolumes = ["U-1": "Backup"]
        #expect(changes == 3)
        let reloaded = DiskPreferences(defaults: defaults)
        #expect(!reloaded.countsPurgeableAsFree && reloaded.activityMode == .perDisk)
        #expect(reloaded.knownVolumes == ["U-1": "Backup"])
        #expect(defaults.string(forKey: "disk.activityMode") == "perDisk")
    }

    @Test func unreadableValuesFallBack() throws {
        let (defaults, _) = try testDefaults()
        defaults.set("sideways", forKey: "disk.activityMode")
        defaults.set(Data("nope".utf8), forKey: "disk.knownVolumes")
        let p = DiskPreferences(defaults: defaults)
        #expect(p.activityMode == .total && p.knownVolumes.isEmpty)
    }
}
