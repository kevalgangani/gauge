import Foundation

/// One day in the month calendar.
struct MonthDay: Identifiable, Equatable, Sendable {
    let date: Date
    /// Whether it belongs to the month shown, not to the weeks' ends on either side.
    let isInMonth: Bool
    let isToday: Bool

    var id: Date { date }
}

/// The days of a month calendar, in whole weeks. The calendar passed in decides the time zone and
/// the day weeks start on.
enum MonthGrid {
    private static let week = 7

    /// The weeks that hold `month`, first day to last, with `today` marked.
    static func days(of month: Date, today: Date, calendar: Calendar) -> [MonthDay] {
        guard let interval = calendar.dateInterval(of: .month, for: month),
            let length = calendar.range(of: .day, in: .month, for: month)?.count
        else { return [] }
        let first = interval.start
        let leading = (calendar.component(.weekday, from: first) - calendar.firstWeekday + week) % week
        let count = (leading + length + week - 1) / week * week
        return (0..<count).compactMap { index in
            calendar.date(byAdding: .day, value: index - leading, to: first).map { date in
                MonthDay(
                    date: date, isInMonth: calendar.isDate(date, equalTo: first, toGranularity: .month),
                    isToday: calendar.isDate(date, inSameDayAs: today))
            }
        }
    }

    /// The day of the month as a bare number in `locale`'s digits. A day format would add "日"
    /// or "일", too wide for the cell.
    static func dayNumber(_ date: Date, calendar: Calendar, locale: Locale) -> String {
        calendar.component(.day, from: date).formatted(.number.locale(locale))
    }

    /// The column titles, "S", "M"…, starting with the calendar's first weekday.
    static func weekdaySymbols(calendar: Calendar) -> [String] {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let start = (calendar.firstWeekday - 1) % max(symbols.count, 1)
        return Array(symbols[start...] + symbols[..<start])
    }
}
