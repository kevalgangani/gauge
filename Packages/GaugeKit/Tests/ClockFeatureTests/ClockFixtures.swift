import Foundation
import Testing

/// Fixed times, zones and calendars, so no test depends on when or where it runs.
enum ClockFixtures {
    static func zone(_ identifier: String) throws -> TimeZone {
        try #require(TimeZone(identifier: identifier))
    }

    /// A Gregorian calendar in `zone` whose weeks start on `firstWeekday` (1 is Sunday).
    static func calendar(_ zone: TimeZone, firstWeekday: Int = 1) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_US")
        calendar.timeZone = zone
        calendar.firstWeekday = firstWeekday
        return calendar
    }

    static func date(
        _ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0, _ second: Int = 0,
        in zone: TimeZone
    ) throws -> Date {
        let components = DateComponents(
            year: year, month: month, day: day, hour: hour, minute: minute, second: second)
        return try #require(calendar(zone).date(from: components))
    }
}
