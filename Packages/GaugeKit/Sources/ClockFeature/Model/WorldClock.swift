import Foundation

/// The texts of a clock: the time in a zone, and how far that zone is from the local one.
/// Everything it depends on is passed in.
enum WorldClock {
    /// The time at `date` in `timeZone`, on a 12 or 24-hour clock as `locale` has it, with the
    /// weekday or date first when `format` asks for them.
    static func timeText(
        _ date: Date, format: ClockFormat = .time, showsSeconds: Bool = false, timeZone: TimeZone,
        calendar: Calendar, locale: Locale
    ) -> String {
        let base = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: timeZone)
        let clock = base.hour().minute()
        let time = date.formatted(showsSeconds ? clock.second() : clock)
        // Formatted apart, because macOS joins a date and a time with "at".
        switch format {
        case .time: return time
        case .dayAndTime: return "\(date.formatted(base.weekday())) \(time)"
        case .dateAndTime: return "\(date.formatted(base.weekday().day().month())) \(time)"
        }
    }

    /// How far `zone` is ahead of or behind `local` at `date`, such as "+3 hr" or "-3 hr 30 min".
    static func offsetText(of zone: TimeZone, from local: TimeZone, at date: Date, locale: Locale) -> String {
        let minutes = (zone.secondsFromGMT(for: date) - local.secondsFromGMT(for: date)) / 60
        let sign = minutes < 0 ? "-" : "+"
        let (hours, rest) = abs(minutes).quotientAndRemainder(dividingBy: 60)
        if rest == 0 {
            return String(localized: "\(sign)\(hours) hr", bundle: .module, locale: locale)
        }
        if hours == 0 {
            return String(localized: "\(sign)\(rest) min", bundle: .module, locale: locale)
        }
        return String(localized: "\(sign)\(hours) hr \(rest) min", bundle: .module, locale: locale)
    }

    /// ``offsetText(of:from:at:locale:)``, followed by the day in `zone` when it isn't the local
    /// one: "+17 hr, tomorrow".
    static func offsetAndDayText(of zone: TimeZone, from local: TimeZone, at date: Date, locale: Locale) -> String {
        let offset = offsetText(of: zone, from: local, at: date, locale: locale)
        guard let day = dayText(of: zone, from: local, at: date, locale: locale) else { return offset }
        return String(localized: "\(offset), \(day)", bundle: .module, locale: locale)
    }

    /// "tomorrow" or "yesterday" in `zone` as seen from `local`; `nil` on the same day.
    static func dayText(of zone: TimeZone, from local: TimeZone, at date: Date, locale: Locale) -> String? {
        switch daysAhead(of: zone, from: local, at: date) {
        case 0: nil
        case 1: String(localized: "tomorrow", bundle: .module, locale: locale)
        case -1: String(localized: "yesterday", bundle: .module, locale: locale)
        // Only between zones more than a day apart, at the two ends of the date line.
        case 2...: String(localized: "in 2 days", bundle: .module, locale: locale)
        default: String(localized: "2 days ago", bundle: .module, locale: locale)
        }
    }

    /// How many calendar days the date in `zone` is after the date in `local`.
    private static func daysAhead(of zone: TimeZone, from local: TimeZone, at date: Date) -> Int {
        var calendar = Calendar(identifier: .gregorian)
        func components(in timeZone: TimeZone) -> DateComponents {
            calendar.timeZone = timeZone
            return calendar.dateComponents([.year, .month, .day], from: date)
        }
        let here = components(in: local)
        let there = components(in: zone)
        // Both dates are counted in GMT, which has every midnight, so only the calendar dates
        // differ.
        calendar.timeZone = .gmt
        return calendar.dateComponents([.day], from: here, to: there).day ?? 0
    }
}
