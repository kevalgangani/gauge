import Foundation
import GaugeCore
import GaugeUI
import Testing

@testable import DiskFeature

@Suite @MainActor struct DiskVolumeItemsTests {
    private let backup = volume("Backup", kind: .external, total: 100, free: 25, uuid: "U-1")

    private func monitor(
        _ lists: [[Volume]], _ test: String = #function
    ) throws -> (DiskMonitor, SettingsStore) {
        let (defaults, _) = try testDefaults(test)
        let settings = SettingsStore(defaults: defaults)
        let reader = FakeDiskReader(volumes: lists.enumerated().map { .success(volumes($1, at: $0 * 31)) })
        let monitor = DiskMonitor(
            reader: reader, volumeActions: FakeVolumeActions(), notificationCenter: NotificationCenter(),
            settings: settings, preferences: DiskPreferences(defaults: defaults))
        return (monitor, settings)
    }

    /// Every known volume is an item, off until it is added, saved as it always was.
    @Test func everyKnownVolumeIsAnItemThatIsOffByDefault() async throws {
        let (m, settings) = try monitor([[startup(), backup], [startup()]])
        var changes = 0
        m.observeMenuBarItems { changes += 1 }
        await m.model.refreshVolumeList()
        #expect(changes == 1)
        var item = try #require(m.menuBarItems.first { $0.id == "disk.volume.U-1" })
        #expect(String(localized: item.title) == "Backup" && item.isPresent && item.hasSettingsPage)
        // The user's own name, never looked up in a string catalog.
        #expect(item.title.table == LocalizedStringResource.verbatimTable)
        #expect(item.supportedStyles == MenuBarStyle.standard && !item.defaultEnabled)
        #expect(item.symbolName == "gauge.disk.volume")
        #expect(m.model.trackedVolumeIDs.isEmpty)

        settings.setEnabled(true, itemID: "disk.volume.U-1")
        #expect(settings.isEnabled(itemID: "disk.volume.U-1", default: false))
        m.model.invalidateVolumes()
        await m.sample()
        #expect(changes == 2)
        item = try #require(m.menuBarItems.first { $0.id == "disk.volume.U-1" })
        #expect(!item.isPresent && String(localized: item.title) == "Backup")
    }

    /// The app adds an item by saving it, without a word to the feature: the next tick reads it.
    @Test func anItemAddedInSettingsIsReadFromTheNextTick() async throws {
        let (m, settings) = try monitor([[startup(), backup], [startup(), backup]])
        await m.model.refreshVolumeList()
        settings.setEnabled(true, itemID: "disk.volume.U-1")
        await m.sample()
        #expect(m.model.trackedVolumeIDs == ["U-1"])
        let item = try #require(m.menuBarItems.first { $0.id == "disk.volume.U-1" })
        #expect(
            item.reading()
                == MenuBarReading(
                    valueText: Formatters.percent(0.75), fraction: 0.75, history: [0.75], warningValue: 0.75,
                    reservedValueTexts: [Formatters.percent(1)]))
    }

    /// Only a disk that is shown has a limit to set, so Alerts lists no row for the others.
    @Test func onlyAShownVolumeHasAnAlert() async throws {
        let full = volume("Backup", kind: .external, total: 100, free: 5, uuid: "U-1")
        let (m, settings) = try monitor([[startup(), full], [startup()]])
        await m.model.refreshVolumeList()
        settings.setAlertEnabled(true, itemID: "disk.volume.U-1")
        var item = try #require(m.menuBarItems.first { $0.id == "disk.volume.U-1" })
        #expect(item.warningRule == nil && !item.isWatched)
        #expect(m.alertItems(in: settings).isEmpty)

        settings.setEnabled(true, itemID: "disk.volume.U-1")
        item = try #require(m.menuBarItems.first { $0.id == "disk.volume.U-1" })
        #expect(item.warningRule == DiskMonitor.usedWarningRule && item.isWatched)
        #expect(m.alertItems(in: settings).map(\.id) == ["disk.volume.U-1"])
        m.model.trackedVolumeIDs = ["U-1"]
        #expect(m.alertItems(in: settings).first?.reading().warningValue == 0.95)
        // Ejected, it keeps its alert, without a value.
        m.model.invalidateVolumes()
        await m.sample()
        #expect(m.alertItems(in: settings).map(\.id) == ["disk.volume.U-1"])
        #expect(m.alertItems(in: settings).first?.reading().warningValue == nil)
    }

    @Test func aCombinedReadingWatchesItsVolume() async throws {
        let (m, settings) = try monitor([[startup(), backup]])
        await m.model.refreshVolumeList()
        settings.isCombinedEnabled = true
        settings.combinedEntries = [CombinedEntry(templateID: "disk.volume.U-1", style: .value)]
        #expect(m.choices.watchedIDs == ["U-1"])
    }
}
