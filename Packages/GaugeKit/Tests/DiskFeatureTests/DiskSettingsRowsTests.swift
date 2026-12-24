import AppKit
import GaugeTestSupport
import GaugeUI
import SwiftUI
import Testing

@testable import DiskFeature

/// Pins what Disk adds to its Settings page, and where.
@Suite(.serialized, .survivesRunLoopStops) @MainActor struct DiskSettingsRowsTests {
    private func form(_ rows: AnyView?) -> HostedView {
        HostedView(Form { rows }.formStyle(.grouped).frame(height: 300), width: 600)
    }

    private func texts(_ view: HostedView) async throws -> [String] {
        try await view.elements().flatMap { [$0.label, $0.text] }
    }

    /// The titles of the segments of the control in `view`, in order.
    private func segments(in view: HostedView) async throws -> [String] {
        try await view.elements().filter { $0.role == NSAccessibility.Role.radioButton.rawValue }.map(\.label)
    }

    private func choose(_ title: String, in view: HostedView, until tookEffect: () -> Bool) async throws {
        let found = try await view.elements()
        let segment = try #require(
            found.first { $0.role == NSAccessibility.Role.radioButton.rawValue && $0.label == title },
            "\(found.map(\.spoken))")
        inOwnRunLoop({ segment.press() }, until: tookEffect)
    }

    /// Everything is sorted into the tabs, so nothing shows twice and there is no Options tab.
    @Test func nothingIsLeftInTheOldPlaces() {
        let fixture = DiskFixture()
        let monitor = fixture.monitor
        #expect(monitor.settingsView == nil)
        for item in monitor.menuBarItems {
            #expect(monitor.settingsView(for: item.id) == nil)
            #expect(monitor.settingsSections(for: item.id) == nil)
        }
        for tab in SettingsTab.allCases {
            #expect(monitor.settingsSections(in: tab) == nil)
        }
        for id in ["disk.activity", "disk.activityDots", "disk.volume.U-BACKUP"] {
            #expect(monitor.settingsRows(in: .itemOptions(itemID: id)) == nil)
        }
    }

    @Test func disksShowUsedOrFreeSpace() async throws {
        let fixture = DiskFixture()
        let rows = form(fixture.monitor.settingsRows(in: .itemOptions(itemID: "disk")))
        #expect(try await texts(rows).contains("Disks show"))
        let defaults = fixture.store.defaults
        #expect(try await segments(in: rows) == ["Used", "Free Space"])
        try await choose("Free Space", in: rows) {
            defaults.string(forKey: "disk.menuBarValue") != nil
        }
        #expect(defaults.string(forKey: "disk.menuBarValue") == "free")
        try await choose("Used", in: rows) {
            defaults.string(forKey: "disk.menuBarValue") == "used"
        }
        #expect(defaults.string(forKey: "disk.menuBarValue") == "used")
    }

    @Test func purgeableSpaceCountsAsFreeUnlessTurnedOff() async throws {
        let fixture = DiskFixture()
        let rows = form(fixture.monitor.settingsRows(in: .itemOptions(itemID: "disk")))
        #expect(try await texts(rows).contains("Count purgeable space as free"))
        let toggle = try #require(
            try await rows.elements().first { $0.role == NSAccessibility.Role.checkBox.rawValue })
        toggle.press()
        #expect(fixture.store.defaults.object(forKey: "disk.countsPurgeableAsFree") as? Bool == false)
        #expect(!fixture.monitor.model.countsPurgeableAsFree)
    }

    /// The disks offered under Add Item are known once the page is open, running or not.
    @Test func thePageReadsTheVolumeList() async throws {
        let fixture = DiskFixture()
        #expect(!fixture.monitor.menuBarItems.contains { $0.id == "disk.volume.U-BACKUP" })
        let rows = form(fixture.monitor.settingsRows(in: .itemOptions(itemID: "disk")))
        _ = try await rows.elements(until: { _ in fixture.monitor.choices.name("U-BACKUP") != nil })
        #expect(fixture.monitor.menuBarItems.contains { $0.id == "disk.volume.U-BACKUP" })
    }

    @Test func activityIsTotalOrPerDisk() async throws {
        let fixture = DiskFixture()
        let rows = form(fixture.monitor.settingsRows(in: .dropdownContents))
        #expect(try await texts(rows).contains("Activity"))
        let defaults = fixture.store.defaults
        #expect(try await segments(in: rows) == ["Total", "Per Disk"])
        try await choose("Per Disk", in: rows) {
            defaults.string(forKey: "disk.activityMode") != nil
        }
        #expect(defaults.string(forKey: "disk.activityMode") == "perDisk")
        try await choose("Total", in: rows) {
            defaults.string(forKey: "disk.activityMode") == "total"
        }
        #expect(defaults.string(forKey: "disk.activityMode") == "total")
    }

    /// They hold for every disk, so a volume in the menu bar offers them too; one that isn't would
    /// get a group of its own in Settings.
    @Test func aVolumeInTheMenuBarOffersTheSameOptions() async throws {
        let fixture = DiskFixture()
        await fixture.read()
        let itemID = "disk.volume.U-BACKUP"
        #expect(fixture.monitor.settingsRows(in: .itemOptions(itemID: itemID)) == nil)
        fixture.settings.setEnabled(true, itemID: itemID)
        let rows = form(fixture.monitor.settingsRows(in: .itemOptions(itemID: itemID)))
        let shown = try await texts(rows)
        #expect(shown.contains("Disks show") && shown.contains("Count purgeable space as free"))
        #expect(fixture.monitor.settingsRows(in: .itemOptions(itemID: "disk.activity")) == nil)
    }
}
