import Foundation
import GaugeTestSupport
import Testing

@testable import ClockFeature

@Suite @MainActor struct ClockPreferencesTests {
    private func withDefaults(_ body: (UserDefaults) throws -> Void) rethrows {
        let store = TestDefaults()
        defer { store.cleanUp() }
        try body(store.defaults)
    }

    @Test func defaultsUntilSet() {
        withDefaults { defaults in
            let preferences = ClockPreferences(defaults: defaults)
            #expect(preferences.cities.isEmpty)
            #expect(preferences.format == .time)
            #expect(!preferences.showsSeconds)
            #expect(preferences.firstWeekday == 0)
        }
    }

    @Test func choicesAreSavedUnderTheirKeys() {
        withDefaults { defaults in
            let preferences = ClockPreferences(defaults: defaults)
            var changes = 0
            preferences.onChange = { changes += 1 }
            preferences.cities = ["Asia/Tokyo"]
            preferences.format = .dateAndTime
            preferences.showsSeconds = true
            preferences.firstWeekday = 2
            #expect(changes == 4)
            #expect(defaults.stringArray(forKey: "clock.cities") == ["Asia/Tokyo"])
            #expect(defaults.string(forKey: "clock.format") == "dateAndTime")
            #expect(defaults.bool(forKey: "clock.showsSeconds"))
            #expect(defaults.integer(forKey: "clock.firstWeekday") == 2)

            let reread = ClockPreferences(defaults: defaults)
            #expect(reread.cities == ["Asia/Tokyo"])
            #expect(reread.format == .dateAndTime)
            #expect(reread.showsSeconds)
            #expect(reread.firstWeekday == 2)
        }
    }

    @Test func oddValuesReadAsTheDefaults() {
        withDefaults { defaults in
            defaults.set("Asia/Tokyo", forKey: "clock.cities")
            defaults.set("sundial", forKey: "clock.format")
            defaults.set(9, forKey: "clock.firstWeekday")
            let preferences = ClockPreferences(defaults: defaults)
            #expect(preferences.cities.isEmpty)
            #expect(preferences.format == .time)
            #expect(preferences.firstWeekday == 0)
        }
    }

    @Test func anUnknownTimeZoneStaysSaved() {
        withDefaults { defaults in
            defaults.set(["Mars/Olympus_Mons", "Asia/Tokyo"], forKey: "clock.cities")
            let preferences = ClockPreferences(defaults: defaults)
            preferences.cities.append("Europe/London")
            #expect(
                defaults.stringArray(forKey: "clock.cities") == ["Mars/Olympus_Mons", "Asia/Tokyo", "Europe/London"])
        }
    }

    @Test func theFirstWeekdayIsTheSystemsUntilChosen() throws {
        try withDefaults { defaults in
            let system = ClockFixtures.calendar(try ClockFixtures.zone("GMT"), firstWeekday: 2)
            let preferences = ClockPreferences(defaults: defaults)
            let place = ClockPlace(timeZone: system.timeZone, calendar: system)
            #expect(preferences.calendar(in: place).firstWeekday == 2)
            preferences.firstWeekday = 7
            #expect(preferences.calendar(in: place).firstWeekday == 7)
        }
    }
}
