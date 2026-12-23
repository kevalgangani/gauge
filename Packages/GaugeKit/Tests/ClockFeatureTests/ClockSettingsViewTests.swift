import AppKit
import Foundation
import GaugeCore
import GaugeTestSupport
import GaugeUI
import SwiftUI
import Testing
import os

@testable import ClockFeature

/// Clock's groups and rows on its Settings page, read and pressed as VoiceOver does.
@Suite(.serialized, .survivesRunLoopStops) @MainActor struct ClockSettingsViewTests {
    private func labels(_ view: HostedView) async throws -> [String] {
        try await view.elements().map(\.spoken)
    }

    private func options(_ harness: ClockHarness, finder: CityFinder = CityFinder(), load: CityLoad? = nil)
        -> HostedView
    {
        let view = ClockWorldClocksSettings(
            finder: finder, model: harness.monitor.model, preferences: harness.preferences,
            place: harness.monitor.place,
            load: load ?? { _, _ in AsyncStream { $0.finish() } })
        return HostedView(Form { view }.formStyle(.grouped), width: 600)
    }

    @Test func theAppPlacesEachOptionWhereItBelongs() throws {
        let harness = try ClockHarness(cities: ["Asia/Tokyo"])
        defer { harness.store.cleanUp() }
        let monitor = harness.monitor
        #expect(monitor.settingsRows(in: .itemOptions(itemID: "clock")) != nil)
        #expect(monitor.settingsRows(in: .itemOptions(itemID: "clock.city.Asia/Tokyo")) == nil)
        #expect(monitor.settingsRows(in: .dropdownContents) == nil)
        #expect(monitor.settingsSections(in: .dropdown) != nil)
        #expect(monitor.settingsSections(in: .options) != nil)
        // Or the rows would show twice.
        #expect(monitor.settingsView == nil)
    }

    @Test func theWorldClocksSectionLinksToTheOptionsTab() throws {
        let section = try #require(ClockDropdown.sections.first { $0.id == "worldClocks" })
        let note = AttributedString(localized: try #require(section.note))
        #expect(String(note.characters) == "Choose cities and time zones in Options.")
        #expect(note.runs.compactMap(\.link).compactMap(SettingsTab.init(link:)) == [.options])
    }

    @Test func thePicturesChooseTheTwoLooks() async throws {
        let harness = try ClockHarness()
        defer { harness.store.cleanUp() }
        let view = HostedView(
            Form { ClockStyleSettings(preferences: harness.preferences, place: harness.monitor.place) }
                .formStyle(.grouped), width: 520)
        func choose(_ name: String) async throws {
            let choice = try #require(try await view.elements().first { $0.label == name }, "\(name)")
            choice.press()
        }
        try await choose("Day Ring")
        #expect(harness.preferences.overviewStyle == .ring)
        try await choose("Clock Faces")
        #expect(harness.preferences.cityStyle == .faces)
        try await choose("Day and Night")
        #expect(harness.preferences.cityStyle == .bars)
    }

    /// Tokyo is 17 hours ahead of Los Angeles, where 9:41 is 2:41 the next morning.
    @Test func eachCityShowsItsDifferenceAndTime() async throws {
        let harness = try ClockHarness(cities: ["Asia/Tokyo"])
        defer { harness.store.cleanUp() }
        let said = try await labels(options(harness)).joined(separator: "|")
        #expect(said.contains("Tokyo"), "\(said)")
        #expect(said.contains("+17 hr"), "\(said)")
        #expect(said.contains("2:41"), "\(said)")
        #expect(said.contains("Add City"), "\(said)")
    }

    @Test func theCitysButtonAndAddCityOpenTheSearch() async throws {
        let harness = try ClockHarness(cities: ["Asia/Tokyo"])
        defer { harness.store.cleanUp() }
        let finder = CityFinder()
        let view = options(harness, finder: finder)
        for (label, target) in [("Tokyo", CityTarget.replacing("Asia/Tokyo")), ("Add City", .end)] {
            let button = try #require(
                try await view.elements().first { $0.isButton && $0.spoken.contains(label) }, "\(label)")
            button.press()
            #expect(finder.target == target)
            #expect(finder.added == ["Asia/Tokyo"])
            inOwnRunLoop { finder.close() }
        }
    }

    /// The popover only opens on screen, so this hosts the very view the settings put in it.
    @Test func pickingAResultAddsItsCityToTheList() async throws {
        let harness = try ClockHarness(cities: ["Asia/Tokyo"])
        defer { harness.store.cleanUp() }
        let finder = CityFinder()
        finder.search = CitySearch(
            locale: Locale(identifier: "en_US"),
            zoneTab: try? String(contentsOfFile: "/usr/share/zoneinfo/zone.tab", encoding: .utf8),
            now: Date(timeIntervalSince1970: 1_798_000_000))
        finder.open(.end, added: harness.preferences.cities)
        finder.query = "Denver"
        let settings = ClockWorldClocksSettings(
            finder: finder, model: harness.monitor.model, preferences: harness.preferences,
            place: harness.monitor.place, load: { _, _ in AsyncStream { $0.finish() } })
        let view = HostedView(settings.search, width: 390)
        let denver = try #require(
            try await view.elements().first { $0.isButton && $0.spoken.contains("Denver") })
        denver.press()
        #expect(harness.preferences.cities == ["Asia/Tokyo", "America/Denver"])
    }

    @Test func theWeeksPickerSavesTheChosenDay() async throws {
        let harness = try ClockHarness()
        defer { harness.store.cleanUp() }
        let button = try #require(
            try await options(harness).elements().first { $0.role == NSAccessibility.Role.popUpButton.rawValue })
        // Its menu is there only while it is open.
        let observer = NotificationCenter.default.addObserver(
            forName: NSMenu.didBeginTrackingNotification, object: nil, queue: nil
        ) { note in
            nonisolated(unsafe) let note = note
            MainActor.assumeIsolated { Self.pick("Saturday", in: note.object as? NSMenu) }
        }
        defer { NotificationCenter.default.removeObserver(observer) }
        button.press { harness.preferences.firstWeekday == 7 }
        #expect(harness.preferences.firstWeekday == 7)
    }

    @Test func aCityIsRemovedAndMovedFromItsRow() async throws {
        let harness = try ClockHarness(cities: ["Asia/Calcutta", "Moon/Base", "Asia/Tokyo"])
        defer { harness.store.cleanUp() }
        let view = options(harness)
        let tokyo = try #require(try await view.elements().first { $0.label == "Tokyo" && !$0.actionNames.isEmpty })
        inOwnRunLoop { tokyo.perform("Move Up") }
        #expect(harness.preferences.cities == ["Asia/Tokyo", "Moon/Base", "Asia/Calcutta"])
        let remove = try #require(try await view.elements().first { $0.label == "Remove Kolkata" })
        remove.press()
        #expect(harness.preferences.cities == ["Asia/Tokyo", "Moon/Base"])
    }

    @Test func theWeekStartsOnTheMacsDayUntilAnotherIsChosen() throws {
        let harness = try ClockHarness()
        defer { harness.store.cleanUp() }
        let preferences = harness.preferences
        var calendar = Calendar(identifier: .gregorian)
        calendar.firstWeekday = 2
        #expect(preferences.chosenFirstWeekday(in: calendar) == 2)
        preferences.chooseFirstWeekday(7, in: calendar)
        #expect(preferences.firstWeekday == 7)
        #expect(preferences.chosenFirstWeekday(in: calendar) == 7)
        preferences.chooseFirstWeekday(2, in: calendar)
        #expect(preferences.firstWeekday == 0, "the Mac's own day follows the Mac again")
    }

    /// Leaving the page, or opening it again, must not leave a reading behind.
    @Test func theReadingOfCitiesStopsWhenThePageGoes() async throws {
        let harness = try ClockHarness()
        defer { harness.store.cleanUp() }
        let readers = OSAllocatedUnfairLock(initialState: (started: 0, stopped: 0))
        let view = options(harness) { _, _ in
            readers.withLock { $0.started += 1 }
            return AsyncStream { steps in
                steps.onTermination = { _ in readers.withLock { $0.stopped += 1 } }
            }
        }
        _ = try await view.elements()
        #expect(readers.withLock { $0 } == (1, 0))
        view.window.contentView = NSView()
        for _ in 0..<200 where readers.withLock({ $0.stopped }) == 0 {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(readers.withLock { $0 } == (1, 1))
    }

    /// A menu that has just begun tracking takes a choice only once it is up.
    private static func pick(_ title: String, in menu: NSMenu?) {
        guard let found = menu else { return }
        nonisolated(unsafe) let menu = found
        let timer = Timer(timeInterval: 0.1, repeats: false) { _ in
            MainActor.assumeIsolated {
                menu.cancelTrackingWithoutAnimation()
                let index = menu.indexOfItem(withTitle: title)
                if index >= 0 { menu.performActionForItem(at: index) }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
    }
}
