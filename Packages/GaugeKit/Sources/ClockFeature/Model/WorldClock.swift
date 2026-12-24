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

    /// How far `zone` is ahead of or behind `local` at `date`, such as "+3 hr" or "-10:30 hr";
    /// "Same time" when it isn't.
    static func offsetText(of zone: TimeZone, from local: TimeZone, at date: Date, locale: Locale) -> String {
        let minutes = minutesAhead(of: zone, from: local, at: date)
        guard minutes != 0 else { return String(localized: "Same time", bundle: .module, locale: locale) }
        let amount = signedHours(minutes, locale: locale)
        return String(localized: "\(amount) hr", bundle: .module, locale: locale)
    }

    /// "+3" for whole hours, else "-10:30", both as `locale` writes them.
    private static func signedHours(_ minutes: Int, locale: Locale) -> String {
        guard !minutes.isMultiple(of: 60) else {
            return (minutes / 60).formatted(.number.sign(strategy: .always()).locale(locale))
        }
        let clock = Duration.seconds(abs(minutes) * 60).formatted(.time(pattern: .hourMinute).locale(locale))
        return (minutes < 0 ? "-" : "+") + clock
    }

    /// The same difference in words, for VoiceOver: "10 hours, 30 minutes behind".
    static func spokenOffset(of zone: TimeZone, from local: TimeZone, at date: Date, locale: Locale) -> String {
        let minutes = minutesAhead(of: zone, from: local, at: date)
        guard minutes != 0 else { return String(localized: "same time", bundle: .module, locale: locale) }
        let length = Duration.seconds(abs(minutes) * 60)
            .formatted(.units(allowed: [.hours, .minutes], width: .wide).locale(locale))
        return minutes < 0
            ? String(localized: "\(length) behind", bundle: .module, locale: locale)
            : String(localized: "\(length) ahead", bundle: .module, locale: locale)
    }

    private static func minutesAhead(of zone: TimeZone, from local: TimeZone, at date: Date) -> Int {
        (zone.secondsFromGMT(for: date) - local.secondsFromGMT(for: date)) / 60
    }

    /// ``offsetText(of:from:at:locale:)``, followed by the day in `zone` when it isn't the local
    /// one: "+17 hr, tomorrow".
    static func offsetAndDayText(of zone: TimeZone, from local: TimeZone, at date: Date, locale: Locale) -> String {
        let offset = offsetText(of: zone, from: local, at: date, locale: locale)
        guard let day = dayText(of: zone, from: local, at: date, locale: locale) else { return offset }
        return String(
            localized: "clock.offsetAndDay", defaultValue: "\(offset), \(day)", bundle: .module, locale: locale)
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
