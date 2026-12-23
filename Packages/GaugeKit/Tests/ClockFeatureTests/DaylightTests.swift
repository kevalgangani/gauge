import Foundation
import Testing

@testable import ClockFeature

@Suite struct DaylightTests {
    private static let cupertino = "America/Los_Angeles"

    private func calendar(_ zone: String = cupertino) throws -> Calendar {
        ClockFixtures.calendar(try ClockFixtures.zone(zone))
    }

    private func noon(_ month: Int, _ day: Int, in zone: String = cupertino) throws -> Date {
        try ClockFixtures.date(2027, month, day, 12, in: try ClockFixtures.zone(zone))
    }

    /// Day runs from 7 in the morning to 7 in the evening, by the city's own clock.
    @Test(arguments: [(0, false), (6, false), (7, true), (12, true), (18, true), (19, false), (23, false)])
    func dayIsSevenToSeven(hour: Int, isDay: Bool) throws {
        let zone = try ClockFixtures.zone("Asia/Kolkata")
        let date = try ClockFixtures.date(2026, 12, 23, hour, hour == 6 || hour == 18 ? 59 : 0, in: zone)
        #expect(ClockDaylight.isDay(date, in: zone) == isDay)
    }

    /// The clocks of Los Angeles go forward on 14 March 2027 and back on 7 November.
    @Test(arguments: [(3, 13, 24.0), (3, 14, 23.0), (11, 7, 25.0)])
    func theShareOfTheDayCountsItsRealHours(month: Int, day: Int, hours: Double) throws {
        let calendar = try calendar()
        let date = try noon(month, day)
        let passed = date.timeIntervalSince(calendar.startOfDay(for: date))
        #expect(ClockDaylight.dayShare(at: date, calendar: calendar) == passed / (hours * 3600))
    }

    private func segments(_ city: String, month: Int = 12, day: Int = 23) throws -> [String] {
        let date = try ClockFixtures.date(2026, month, day, 9, 41, in: try ClockFixtures.zone(Self.cupertino))
        return try describe(ClockDaylight.segments(of: ClockFixtures.zone(city), on: date, calendar: calendar()))
    }

    /// Each segment as "day" or "night" and the local hours it covers on a 24-hour day.
    private func describe(_ segments: [DaySegment], hours: Double = 24) -> [String] {
        segments.map { "\($0.isDay ? "day" : "night") \($0.start * hours)-\($0.end * hours)" }
    }

    @Test func aCitysDayIsLaidOnTheLocalDay() throws {
        #expect(try segments(Self.cupertino) == ["night 0.0-7.0", "day 7.0-19.0", "night 19.0-24.0"])
        #expect(try segments("America/New_York") == ["night 0.0-4.0", "day 4.0-16.0", "night 16.0-24.0"])
        #expect(try segments("Asia/Tokyo") == ["day 0.0-2.0", "night 2.0-14.0", "day 14.0-24.0"])
        #expect(try segments("Asia/Kolkata") == ["day 0.0-5.5", "night 5.5-17.5", "day 17.5-24.0"])
    }

    @Test func aClockChangeHereShortensTheAxis() throws {
        let date = try noon(3, 14)
        let segments = try ClockDaylight.segments(of: ClockFixtures.zone("GMT"), on: date, calendar: calendar())
        // London's 19:00 is noon here after the change, 11 hours in; its next 7:00 is midnight.
        #expect(describe(segments, hours: 23) == ["day 0.0-11.0", "night 11.0-23.0"])
    }

    @Test func aClockChangeThereMovesTheCitysDay() throws {
        // Europe's clocks go forward on 28 March 2027, at 18:00 the day before in Los Angeles.
        let london = try ClockFixtures.zone("Europe/London")
        let date = try noon(3, 27)
        let segments = try ClockDaylight.segments(of: london, on: date, calendar: calendar())
        #expect(describe(segments) == ["day 0.0-12.0", "night 12.0-23.0", "day 23.0-24.0"])
    }
}
