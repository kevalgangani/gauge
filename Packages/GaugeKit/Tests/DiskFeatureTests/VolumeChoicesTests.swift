import Foundation
import GaugeCore
import GaugeUI
import Testing

@testable import DiskFeature

@Suite @MainActor struct VolumeChoicesTests {
    private struct Fixture {
        let choices: VolumeChoices
        let settings: SettingsStore
        let preferences: DiskPreferences
    }

    private func choices(_ test: String = #function) throws -> Fixture {
        let (defaults, _) = try testDefaults(test)
        let settings = SettingsStore(defaults: defaults)
        let preferences = DiskPreferences(defaults: defaults)
        return Fixture(
            choices: VolumeChoices(settings: settings, preferences: preferences), settings: settings,
            preferences: preferences)
    }

    @Test func itemIDsComeFromTheVolumeUUID() {
        #expect(VolumeChoices.itemID("U-1") == "disk.volume.U-1")
        #expect(VolumeChoices.uuid(fromItemID: "disk.volume.U-1") == "U-1")
        #expect(VolumeChoices.uuid(fromItemID: "disk") == nil)
    }

    @Test func knownVolumesAreListedByNameAndTheShownOnesWatched() throws {
        let f = try choices()
        f.choices.remember([volume("Backup", uuid: "U-1"), volume("Archive", uuid: "U-2")])
        #expect(f.choices.knownIDs == ["U-2", "U-1"] && f.choices.watchedIDs.isEmpty)
        f.settings.setEnabled(true, itemID: "disk.volume.U-1")
        #expect(f.choices.watchedIDs == ["U-1"] && f.choices.isWatched("U-1") && !f.choices.isWatched("U-2"))
    }

    @Test func rememberKeepsNamesAndReportsRenames() throws {
        let f = try choices()
        let (c, preferences) = (f.choices, f.preferences)
        #expect(c.remember([volume("Backup", uuid: "U-1"), volume("No UUID"), startup()]))
        #expect(preferences.knownVolumes == ["U-1": "Backup"])
        #expect(!c.remember([volume("Backup", uuid: "U-1")]))
        #expect(c.remember([volume("Backup 2", uuid: "U-1")]))
        #expect(c.name("U-1") == "Backup 2")
    }

    @Test func rememberForgetsUnshownAbsentVolumesPastTheCap() throws {
        let f = try choices()
        let (c, preferences) = (f.choices, f.preferences)
        let many = (0..<VolumeChoices.maxRemembered).map { volume("V\($0)", uuid: String(format: "U-%03d", $0)) }
        c.remember(many)
        f.settings.setEnabled(true, itemID: "disk.volume.U-000")
        c.remember([volume("New", uuid: "U-new")])
        #expect(preferences.knownVolumes.count == VolumeChoices.maxRemembered)
        #expect(preferences.knownVolumes["U-000"] != nil && preferences.knownVolumes["U-001"] == nil)
        #expect(preferences.knownVolumes["U-new"] == "New")
    }
}
