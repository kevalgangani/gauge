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

    /// Opens the pop-up button called `name` and picks `title` from its menu, which is there for
    /// a moment. Returns every title the menu offered.
    private func choose(
        _ title: String, from name: String, in view: HostedView, until tookEffect: () -> Bool
    ) async throws -> [String] {
        _ = try await view.elements()
        let button = try #require(AccessibilityElement(of: view.window).first(.popUpButton, label: name))
        let offered = OfferedTitles()
        let observer = NotificationCenter.default.addObserver(
            forName: NSMenu.didBeginTrackingNotification, object: nil, queue: nil
        ) { note in
            nonisolated(unsafe) let note = note
            MainActor.assumeIsolated { Self.pick(title, in: note.object as? NSMenu, offered: offered) }
        }
        defer { NotificationCenter.default.removeObserver(observer) }
        button.press(until: tookEffect)
        return offered.titles
    }

    @MainActor private final class OfferedTitles {
        var titles: [String] = []
    }

    /// A menu that has just begun tracking takes a choice only once it is up.
    private static func pick(_ title: String, in menu: NSMenu?, offered: OfferedTitles) {
        guard let found = menu else { return }
        nonisolated(unsafe) let menu = found
        let timer = Timer(timeInterval: 0.1, repeats: false) { _ in
            MainActor.assumeIsolated {
                offered.titles = menu.items.map(\.title)
                menu.cancelTrackingWithoutAnimation()
                let index = menu.indexOfItem(withTitle: title)
                if index >= 0 { menu.performActionForItem(at: index) }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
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
        let offered = try await choose("Free Space", from: "Disks show", in: rows) {
            defaults.string(forKey: "disk.menuBarValue") != nil
        }
        #expect(offered == ["Used", "Free Space"])
        #expect(defaults.string(forKey: "disk.menuBarValue") == "free")
        _ = try await choose("Used", from: "Disks show", in: rows) {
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
        let offered = try await choose("Per Disk", from: "Activity", in: rows) {
            defaults.string(forKey: "disk.activityMode") != nil
        }
        #expect(offered == ["Total", "Per Disk"])
        #expect(defaults.string(forKey: "disk.activityMode") == "perDisk")
        _ = try await choose("Total", from: "Activity", in: rows) {
            defaults.string(forKey: "disk.activityMode") == "total"
        }
        #expect(defaults.string(forKey: "disk.activityMode") == "total")
    }
}
