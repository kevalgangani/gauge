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
@Suite @MainActor struct ClockSettingsViewTests {
    private static let search = CitySearch(
        locale: Locale(identifier: "en_US"),
        zoneTab: try? String(contentsOfFile: "/usr/share/zoneinfo/zone.tab", encoding: .utf8),
        now: Date(timeIntervalSince1970: 1_798_000_000))

    private func labels(_ view: HostedView) async throws -> [String] {
        try await view.elements().map(\.spoken)
    }

    private func options(_ harness: ClockHarness, load: CityLoad? = nil) -> HostedView {
        let view = ClockWorldClocksSettings(
            model: harness.monitor.model, preferences: harness.preferences, place: harness.monitor.place,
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
        for name in ["Day Ring", "Day and Night", "Clock Faces"] {
            let choice = try #require(try await view.elements().first { $0.label == name }, "\(name)")
            choice.press()
        }
        #expect(harness.preferences.overviewStyle == .ring)
        #expect(harness.preferences.cityStyle == .faces)
    }

    @Test func eachCityShowsItsDifferenceAndTime() async throws {
        let harness = try ClockHarness(cities: ["America/New_York", "Asia/Tokyo"])
        defer { harness.store.cleanUp() }
        let said = try await labels(options(harness)).joined(separator: "|")
        #expect(said.contains("New York"), "\(said)")
        #expect(said.contains("Tokyo"), "\(said)")
        #expect(said.contains(" hr"), "\(said)")
        #expect(said.contains("Add City"), "\(said)")
    }

    @Test func aCityIsRemovedAndMovedFromItsRow() async throws {
        let harness = try ClockHarness(cities: ["Asia/Calcutta", "Moon/Base", "Asia/Tokyo"])
        defer { harness.store.cleanUp() }
        let view = options(harness)
        let tokyo = try #require(try await view.elements().first { $0.label == "Tokyo" && !$0.actionNames.isEmpty })
        tokyo.perform("Move Up")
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

    private func popover(_ finder: CityFinder, _ harness: ClockHarness, pick: @escaping (String) -> Void = { _ in })
        -> HostedView
    {
        HostedView(
            CitySearchView(
                finder: finder, model: harness.monitor.model, place: harness.monitor.place, pick: pick, close: {}),
            width: 390)
    }

    @Test func aResultSaysItsCityCountryZoneAndTime() async throws {
        let harness = try ClockHarness()
        defer { harness.store.cleanUp() }
        let finder = CityFinder()
        finder.search = Self.search
        finder.query = "united states"
        finder.added = ["America/Chicago"]
        var picked: [String] = []
        let view = popover(finder, harness) { picked.append($0) }
        let elements = try await view.elements()
        let said = elements.map(\.spoken).joined(separator: "|")
        for part in ["New York", "United States", "Eastern Time", "Honolulu", "Added", "More cities"] {
            #expect(said.contains(part), "\(part): \(said)")
        }
        try #require(elements.first { $0.isButton && $0.spoken.contains("Denver") }).press()
        #expect(picked == ["America/Denver"])
        #expect(try #require(elements.first { $0.isButton && $0.spoken.contains("Chicago") }).isEnabled == false)
    }

    /// "Chatham Time" and "New Zealand Time" only repeat what the line says already.
    @Test func aZonesNameIsLeftOutWhereItRepeatsThePlace() async throws {
        let harness = try ClockHarness()
        defer { harness.store.cleanUp() }
        let finder = CityFinder()
        finder.search = Self.search
        finder.query = "new z"
        let said = try await labels(popover(finder, harness)).joined(separator: "|")
        #expect(said.contains("New Zealand"), "\(said)")
        #expect(!said.contains("New Zealand Time"), "\(said)")
        #expect(!said.contains("Chatham Time"), "\(said)")
    }

    @Test func anEmptySearchSaysWhatToTry() async throws {
        let harness = try ClockHarness()
        defer { harness.store.cleanUp() }
        let finder = CityFinder()
        finder.search = Self.search
        finder.query = "San Francisco"
        let said = try await labels(popover(finder, harness))
        #expect(said.contains("No city found. Try the country or a time zone name."), "\(said)")
    }
}
