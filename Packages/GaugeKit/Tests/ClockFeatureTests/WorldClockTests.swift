import Foundation
import Testing

@testable import ClockFeature

@Suite struct WorldClockTests {
    private let english = Locale(identifier: "en_US")

    private func offset(_ city: String, from local: String = "America/Los_Angeles", at date: Date? = nil) throws
        -> String
    {
        let localZone = try ClockFixtures.zone(local)
        let now = try date ?? ClockFixtures.date(2026, 12, 23, 9, 41, in: localZone)
        return WorldClock.offsetAndDayText(
            of: try ClockFixtures.zone(city), from: localZone, at: now, locale: english)
    }

    @Test(arguments: [
        ("America/New_York", "+3 hr"), ("Europe/London", "+8 hr"), ("Asia/Tokyo", "+17 hr, tomorrow"),
        ("Asia/Kolkata", "+13:30 hr"), ("Pacific/Honolulu", "-2 hr"), ("America/Tijuana", "Same time"),
    ])
    func offsetsFromCupertino(city: String, text: String) throws {
        #expect(try offset(city) == text)
    }

    @Test func aCityBehindCanStillBeYesterday() throws {
        let tokyo = try ClockFixtures.zone("Asia/Tokyo")
        let early = try ClockFixtures.date(2026, 12, 24, 2, 41, in: tokyo)
        #expect(try offset("America/Los_Angeles", from: "Asia/Tokyo", at: early) == "-17 hr, yesterday")
        #expect(try offset("Asia/Kolkata", from: "Asia/Tokyo", at: early) == "-3:30 hr, yesterday")
    }

    /// Where the clocks skip midnight, as in Cairo on 30 April 2027, the day still counts.
    @Test func aDayWithoutAMidnightIsStillCounted() throws {
        let date = try ClockFixtures.date(2027, 5, 1, 2, 0, in: try ClockFixtures.zone("Africa/Cairo"))
        #expect(try offset("Africa/Cairo", at: date) == "+10 hr, tomorrow")
    }

    @Test func lessThanAnHourIsWrittenAsHoursToo() throws {
        #expect(try offset("Australia/Darwin", from: "Asia/Tokyo") == "+0:30 hr")
    }

    @Test func theFarSidesOfTheDateLineCanBeTwoDaysApart() throws {
        let date = try ClockFixtures.date(2026, 12, 23, 10, 30, in: try ClockFixtures.zone("GMT"))
        #expect(try offset("Pacific/Kiritimati", from: "Pacific/Pago_Pago", at: date) == "+25 hr, in 2 days")
        #expect(try offset("Pacific/Pago_Pago", from: "Pacific/Kiritimati", at: date) == "-25 hr, 2 days ago")
    }

    /// The United States moves its clocks some weeks before the United Kingdom does.
    @Test func theOffsetFollowsDaylightSavingAtThatMoment() throws {
        let date = try ClockFixtures.date(2027, 3, 20, 9, 0, in: try ClockFixtures.zone("America/Los_Angeles"))
        #expect(try offset("Europe/London", at: date) == "+7 hr")
    }

    @Test func theOffsetAloneLeavesTheDayOut() throws {
        let zone = try ClockFixtures.zone("America/Los_Angeles")
        let text = WorldClock.offsetText(
            of: try ClockFixtures.zone("Asia/Tokyo"), from: zone,
            at: try ClockFixtures.date(2026, 12, 23, 9, 41, in: zone), locale: english)
        #expect(text == "+17 hr")
    }

    private func time(
        _ format: ClockFormat = .time, seconds: Bool = false, locale: String = "en_US", zone: String
    ) throws -> String {
        let cupertino = try ClockFixtures.zone("America/Los_Angeles")
        let date = try ClockFixtures.date(2026, 12, 23, 9, 41, 7, in: cupertino)
        let text = WorldClock.timeText(
            date, format: format, showsSeconds: seconds, timeZone: try ClockFixtures.zone(zone),
            calendar: ClockFixtures.calendar(cupertino), locale: Locale(identifier: locale))
        // macOS puts a narrow no-break space before AM and PM.
        return text.replacingOccurrences(of: "\u{202F}", with: " ")
    }

    @Test func theTimeFollowsTheLocalesClock() throws {
        #expect(try time(zone: "America/Los_Angeles") == "9:41 AM")
        #expect(try time(zone: "America/New_York") == "12:41 PM")
        #expect(try time(locale: "en_GB", zone: "America/Los_Angeles") == "09:41")
        #expect(try time(seconds: true, locale: "de_DE", zone: "America/Los_Angeles") == "09:41:07")
    }

    @Test func theLongerFormatsPutTheDayFirst() throws {
        #expect(try time(.dayAndTime, zone: "America/Los_Angeles") == "Wed 9:41 AM")
        #expect(try time(.dateAndTime, locale: "en_GB", zone: "America/Los_Angeles") == "Wed 23 Dec 09:41")
        #expect(try time(.dateAndTime, zone: "Asia/Tokyo") == "Thu, Dec 24 2:41 AM")
    }

    @Test func citiesAreNamedAfterTheirTimeZone() throws {
        let cities = ClockCity.known(["America/New_York", "Asia/Kolkata", "GMT"], locale: english)
        #expect(cities.map(\.name) == ["New York", "Kolkata", "GMT"])
    }

    @Test func anUnknownOrRepeatedTimeZoneIsSkipped() {
        let cities = ClockCity.known(
            ["Asia/Tokyo", "Mars/Olympus_Mons", "Asia/Tokyo", "Europe/London"], locale: english)
        #expect(cities.map(\.id) == ["Asia/Tokyo", "Europe/London"])
    }
}
