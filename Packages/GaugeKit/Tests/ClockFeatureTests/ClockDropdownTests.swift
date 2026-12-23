import Foundation
import GaugeCore
import GaugeTestSupport
import GaugeUI
import Testing

@testable import ClockFeature

/// macOS puts a narrow no-break space before "AM" and "PM".
private func plain(_ text: String) -> String { text.replacingOccurrences(of: "\u{202F}", with: " ") }

@Suite @MainActor struct ClockDropdownTests {
    private let english = Locale(identifier: "en_US")

    @Test func theSectionsAreInTheBoardsOrder() {
        #expect(ClockDropdown.sections.map(\.id) == ["overview", "calendar", "worldClocks", "apps"])
        #expect(ClockDropdown.present(hasCities: true) == ["overview", "calendar", "worldClocks"])
        #expect(ClockDropdown.present(hasCities: false) == ["overview", "calendar"])
    }

    /// A new user has no cities, so there is nothing to open Clock's block for.
    @Test func inCombinedAnOpenBlockHasTheWorldClocks() async throws {
        #expect(try ClockHarness(cities: []).monitor.combinedDetail == nil)
        #expect(try ClockHarness(cities: ["Nowhere/Atlantis"]).monitor.combinedDetail == nil)
        let detail = try #require(try ClockHarness(cities: ["Asia/Tokyo"]).monitor.combinedDetail)
        let spoken = try await HostedView(detail).elements().map(\.spoken)
        #expect(spoken.count == 2 && spoken[0] == "World clocks" && spoken[1].hasPrefix("Tokyo"))
    }

    @Test func theLooksDefaultAreSavedAndSurviveAnUnknownValue() {
        let store = TestDefaults()
        defer { store.cleanUp() }
        let preferences = ClockPreferences(defaults: store.defaults)
        #expect(preferences.overviewStyle == .face && preferences.cityStyle == .bars)
        preferences.overviewStyle = .ring
        preferences.cityStyle = .faces
        #expect(store.defaults.string(forKey: "clock.overviewStyle") == "ring")
        #expect(store.defaults.string(forKey: "clock.cityStyle") == "faces")
        let reloaded = ClockPreferences(defaults: store.defaults)
        #expect(reloaded.overviewStyle == .ring && reloaded.cityStyle == .faces)
        store.defaults.set("sundial", forKey: "clock.overviewStyle")
        store.defaults.set("list", forKey: "clock.cityStyle")
        let unknown = ClockPreferences(defaults: store.defaults)
        #expect(unknown.overviewStyle == .face && unknown.cityStyle == .bars)
    }

    @Test func allFourLooksDrawAndDiffer() throws {
        let harness = try ClockHarness(cities: ["Asia/Tokyo"])
        defer { harness.store.cleanUp() }
        var pictures: Set<Data> = []
        for overview in ClockOverviewStyle.allCases {
            for cities in ClockCityStyle.allCases {
                harness.preferences.overviewStyle = overview
                harness.preferences.cityStyle = cities
                let image = try #require(
                    ViewRenderer.image(of: harness.monitor.detailView, width: 320, height: 640, isDark: false))
                pictures.insert(try #require(image.representation(using: .png, properties: [:])))
            }
        }
        #expect(pictures.count == 4)
    }

    private func today() throws -> LocalDay {
        let zone = try ClockFixtures.zone("America/Los_Angeles")
        return LocalDay(
            date: try ClockFixtures.date(2026, 12, 23, 9, 41, 24, in: zone),
            calendar: ClockFixtures.calendar(zone), locale: english)
    }

    @Test func todayIsDescribed() throws {
        let day = try today()
        #expect(day.weekday == "Wednesday")
        #expect(day.dateAndWeek == "December 23, week 52")
        #expect(day.fullDate == "December 23, 2026")
        #expect(day.week == "Week 52")
        #expect(day.passed == "40% of the day passed")
        #expect(plain(day.time) == "9:41 AM")
        #expect(day.shortTime == "9:41")
        #expect(day.timeParts.map { plain($0.text) } == ["9:41", "AM"])
        #expect(day.timeParts.map(\.isPeriod) == [false, true])
    }

    @Test func aDayIsSpokenWithItsDateAndWhetherItIsToday() throws {
        let zone = try ClockFixtures.zone("America/Los_Angeles")
        let date = try ClockFixtures.date(2026, 12, 23, in: zone)
        let calendar = ClockFixtures.calendar(zone)
        let day = MonthDay(date: date, isInMonth: true, isToday: true)
        #expect(ClockSpeech.day(day, calendar: calendar, locale: english) == "Wednesday, December 23, today")
        let other = MonthDay(date: date, isInMonth: true, isToday: false)
        #expect(ClockSpeech.day(other, calendar: calendar, locale: english) == "Wednesday, December 23")
    }

    @Test func aCityIsSpokenWithItsDayAndNight() throws {
        let harness = try ClockHarness(cities: ["Asia/Tokyo", "America/New_York"])
        defer { harness.store.cleanUp() }
        #expect(
            harness.rows.map { plain($0.spoken) } == [
                "Tokyo, 2:41 AM, 17 hours ahead, tomorrow, night", "New York, 12:41 PM, 3 hours ahead, day",
            ])
    }

    /// Japanese, Chinese and Korean format a day as "23日" or "23일", too wide for its cell.
    @Test(arguments: ["en_US", "ja_JP", "zh_CN", "ko_KR"])
    func aDayCellShowsTheBareNumber(locale: String) throws {
        let zone = try ClockFixtures.zone("GMT")
        let date = try ClockFixtures.date(2026, 12, 23, in: zone)
        let number = MonthGrid.dayNumber(
            date, calendar: ClockFixtures.calendar(zone), locale: Locale(identifier: locale))
        #expect(number == "23")
    }
}
