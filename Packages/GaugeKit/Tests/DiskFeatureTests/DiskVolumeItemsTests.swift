import Foundation
import GaugeCore
import GaugeUI
import Testing

@testable import DiskFeature

@Suite @MainActor struct DiskVolumeItemsTests {
    @Test func aChosenVolumeHasItsOwnItemPresentWhileMounted() async throws {
        let backup = volume("Backup", kind: .external, total: 100, free: 25, uuid: "U-1")
        let reader = FakeDiskReader(volumes: [
            .success(volumes([startup(), backup], at: 0)), .success(volumes([startup()], at: 31)),
        ])
        let m = try diskMonitor(reader: reader)
        var changes = 0
        m.observeMenuBarItems { changes += 1 }
        m.choices.remember([backup])
        m.choices.setChosen(true, "U-1")
        #expect(changes == 1 && m.model.trackedVolumeIDs == ["U-1"])
        var item = try #require(m.menuBarItems.first { $0.id == "disk.volume.U-1" })
        #expect(String(localized: item.title) == "Backup" && !item.isPresent && item.hasSettingsPage)
        // The user's own name, never looked up in a string catalog.
        #expect(item.title.table == LocalizedStringResource.verbatimTable)
        #expect(item.supportedStyles == MenuBarStyle.allCases && !item.defaultEnabled)
        #expect(item.symbolName == "gauge.disk.volume")

        await m.model.sample()
        #expect(changes == 2)
        item = try #require(m.menuBarItems.first { $0.id == "disk.volume.U-1" })
        #expect(item.isPresent)
        #expect(
            item.reading()
                == MenuBarReading(
                    valueText: Formatters.percent(0.75), fraction: 0.75, history: [0.75], warningValue: 0.75,
                    reservedValueTexts: [Formatters.percent(1)]))

        m.model.invalidateVolumes()
        await m.model.sample()
        #expect(changes == 3)
        item = try #require(m.menuBarItems.first { $0.id == "disk.volume.U-1" })
        #expect(!item.isPresent && String(localized: item.title) == "Backup")
    }

    /// Each volume has an alert of its own. Ejected, it keeps its item, so its module keeps
    /// looking for it, but has no value.
    @Test func aVolumeHasItsOwnAlert() async throws {
        let backup = volume("Backup", kind: .external, total: 100, free: 5, uuid: "U-1")
        let m = try diskMonitor(
            reader: FakeDiskReader(volumes: [
                .success(volumes([startup(), backup], at: 0)), .success(volumes([startup()], at: 31)),
            ]))
        let (defaults, name) = try testDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let settings = SettingsStore(defaults: defaults)
        m.choices.remember([backup])
        m.choices.setChosen(true, "U-1")
        settings.setAlertEnabled(true, itemID: "disk.volume.U-1")
        await m.model.sample()
        #expect(m.alertItems(in: settings).map(\.id) == ["disk.volume.U-1"])
        #expect(m.alertItems(in: settings).first?.reading().warningValue == 0.95)
        m.model.invalidateVolumes()
        await m.model.sample()
        #expect(m.alertItems(in: settings).map(\.id) == ["disk.volume.U-1"])
        #expect(m.alertItems(in: settings).first?.reading().warningValue == nil)
        m.choices.setChosen(false, "U-1")
        #expect(m.alertItems(in: settings).isEmpty)
    }

    @Test func unchosenVolumesHaveNoItem() throws {
        let m = try diskMonitor(reader: FakeDiskReader())
        m.choices.remember([volume("Backup", uuid: "U-1")])
        #expect(!m.menuBarItems.contains { $0.id.hasPrefix("disk.volume.") })
    }

    @Test func volumeItemsShareTheDiskDropdownButHaveNoOptions() throws {
        let m = try diskMonitor(reader: FakeDiskReader())
        #expect(m.settingsView(for: "disk.volume.U-1") == nil)
        #expect(m.settingsSections(for: "disk") != nil && m.settingsSections(for: "disk.volume.U-1") == nil)
    }
}
