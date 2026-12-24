import Foundation

/// A stretch of the local day during which it is day, or night, in a city.
struct DaySegment: Equatable, Sendable {
    let isDay: Bool
    /// Where it starts and ends, as shares of the local day.
    let start: Double
    let end: Double
}

/// Day and night by a city's clock. There is no location to take a sunrise from, so day runs
/// from 7 to 19 o'clock.
enum ClockDaylight {
    private static let dayHours = 7..<19
    /// Every zone's offset is a whole number of these, so day and night change on one.
    private static let step: TimeInterval = 15 * 60

    static func isDay(_ date: Date, in zone: TimeZone) -> Bool { isDay(date, by: calendar(of: zone)) }

    private static func isDay(_ date: Date, by calendar: Calendar) -> Bool {
        dayHours.contains(calendar.component(.hour, from: date))
    }

    private static func calendar(of zone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar
    }

    /// The share of `date`'s day that has passed, on a day of 23, 24 or 25 hours.
    static func dayShare(at date: Date, calendar: Calendar) -> Double {
        guard let day = calendar.dateInterval(of: .day, for: date), day.duration > 0 else { return 0 }
        return date.timeIntervalSince(day.start) / day.duration
    }

    /// Day and night in `zone` over `date`'s local day, midnight to midnight.
    static func segments(of zone: TimeZone, on date: Date, calendar: Calendar) -> [DaySegment] {
        guard let day = calendar.dateInterval(of: .day, for: date) else { return [] }
        let count = Int((day.duration / step).rounded())
        guard count > 0 else { return [] }
        // Making one takes longer than asking it, and it is asked 96 times.
        let cityCalendar = Self.calendar(of: zone)
        var segments: [DaySegment] = []
        for index in 0..<count {
            let isDay = isDay(day.start + Double(index) * step, by: cityCalendar)
            let start = Double(index) / Double(count)
            let end = Double(index + 1) / Double(count)
            if let last = segments.last, last.isDay == isDay {
                segments[segments.count - 1] = DaySegment(isDay: isDay, start: last.start, end: end)
            } else {
                segments.append(DaySegment(isDay: isDay, start: start, end: end))
            }
        }
        return segments
    }
}
