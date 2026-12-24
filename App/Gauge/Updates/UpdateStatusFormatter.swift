import Foundation

/// Builds the line under the state of updates, for example "Last checked today at 09:12".
enum UpdateStatusFormatter {
    /// When updates were last checked for, at `date` (nil for never), with "today" and "yesterday"
    /// measured from `now` in `calendar`.
    ///
    /// `DateFormatter`'s relative formatting always measures from the real current day, so
    /// the day is worked out here against the injected `now`.
    static func lastChecked(_ date: Date?, now: Date, calendar: Calendar, locale: Locale) -> String {
        guard let date else { return String(localized: "Never checked for updates") }
        var timeStyle = Date.FormatStyle.dateTime.hour().minute()
        timeStyle.calendar = calendar
        timeStyle.locale = locale
        timeStyle.timeZone = calendar.timeZone
        let time = date.formatted(timeStyle)
        if calendar.isDate(date, inSameDayAs: now) {
            return String(localized: "Last checked today at \(time)")
        }
        if let dayBefore = calendar.date(byAdding: .day, value: -1, to: now),
            calendar.isDate(date, inSameDayAs: dayBefore)
        {
            return String(localized: "Last checked yesterday at \(time)")
        }
        var style = Date.FormatStyle(date: .abbreviated, time: .shortened)
        style.calendar = calendar
        style.locale = locale
        style.timeZone = calendar.timeZone
        // Languages join a date and a time in their own ways, which the system knows.
        return String(localized: "Last checked \(date.formatted(style))")
    }
}
