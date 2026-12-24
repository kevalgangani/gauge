import Foundation

/// The month the calendar shows: today's, until another is stepped to.
struct MonthNavigation: Equatable, Sendable {
    /// The first day of the stepped-to month; `nil` follows today.
    private var browsed: Date?

    /// Whether the month shown is today's, also when it was stepped to before it was.
    func isCurrent(today: Date, calendar: Calendar) -> Bool {
        calendar.isDate(month(today: today), equalTo: today, toGranularity: .month)
    }

    /// A day of the month to show.
    func month(today: Date) -> Date { browsed ?? today }

    /// The month and year, such as "December 2026".
    func title(today: Date, calendar: Calendar, locale: Locale) -> String {
        month(today: today).formatted(
            Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone).month(.wide).year())
    }

    /// Moves `months` ahead, or back when negative.
    mutating func step(by months: Int, today: Date, calendar: Calendar) {
        // From the first of the month, so no shorter month is skipped.
        guard let first = calendar.dateInterval(of: .month, for: month(today: today))?.start,
            let target = calendar.date(byAdding: .month, value: months, to: first)
        else { return }
        browsed = calendar.isDate(target, equalTo: today, toGranularity: .month) ? nil : target
    }

    /// Returns to today's month.
    mutating func showToday() {
        browsed = nil
    }
}
