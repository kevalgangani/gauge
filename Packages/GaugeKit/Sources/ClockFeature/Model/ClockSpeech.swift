import Foundation

/// What VoiceOver reads of the drawn parts of the dropdown.
enum ClockSpeech {
    /// "Wednesday, December 23, today".
    static func day(_ day: MonthDay, calendar: Calendar, locale: Locale) -> String {
        let format = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
        let date = day.date.formatted(format.weekday(.wide).day().month(.wide))
        guard day.isToday else { return date }
        return String(localized: "\(date), today", bundle: .module, locale: locale)
    }

    /// "Tokyo, 2:41 AM, 17 hours ahead, tomorrow, night".
    ///
    /// - Parameter difference: How far the city is from here, then its day when that differs.
    static func city(name: String, time: String, difference: [String?], isDay: Bool, locale: Locale) -> String {
        let light =
            isDay
            ? String(localized: "day", bundle: .module, locale: locale)
            : String(localized: "night", bundle: .module, locale: locale)
        // Joined by the catalog's text, so each language chooses its own separator.
        let start = String(localized: "\(name), \(time)", bundle: .module, locale: locale)
        return (difference + [light]).compactMap(\.self).reduce(start) { said, fact in
            String(localized: "\(said), \(fact)", bundle: .module, locale: locale)
        }
    }
}
