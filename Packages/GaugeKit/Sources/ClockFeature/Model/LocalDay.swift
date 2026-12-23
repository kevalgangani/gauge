import Foundation

/// What the top of the dropdown says about now, in the user's calendar and language.
struct LocalDay {
    /// A piece of the time: the digits, or "AM" and "PM", which are drawn smaller.
    struct TimePart: Equatable {
        let text: String
        let isPeriod: Bool
    }

    let date: Date
    let calendar: Calendar
    let locale: Locale

    private var format: Date.FormatStyle {
        Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
    }

    var weekday: String { date.formatted(format.weekday(.wide)) }

    var fullDate: String { date.formatted(format.day().month(.wide).year()) }

    /// The week of the year, as the user's calendar counts it.
    private var weekNumber: Int { calendar.component(.weekOfYear, from: date) }

    var week: String { String(localized: "Week \(weekNumber)", bundle: .module, locale: locale) }

    /// "December 23, week 52".
    var dateAndWeek: String {
        let day = date.formatted(format.day().month(.wide))
        return String(localized: "\(day), week \(weekNumber)", bundle: .module, locale: locale)
    }

    var dayShare: Double { ClockDaylight.dayShare(at: date, calendar: calendar) }

    var passed: String {
        // Rounded down, so 100% is never shown before midnight.
        let percent = ((dayShare * 100).rounded(.down) / 100).formatted(.percent.locale(locale))
        return String(localized: "\(percent) of the day passed", bundle: .module, locale: locale)
    }

    /// The time on the user's 12 or 24-hour clock.
    var time: String { date.formatted(format.hour().minute()) }

    /// The time without "AM" or "PM", to fit inside the ring.
    var shortTime: String {
        date.formatted(format.hour(.defaultDigits(amPM: .omitted)).minute())
    }

    /// ``time`` in the locale's order, with "AM" or "PM" apart.
    var timeParts: [TimePart] {
        let attributed = date.formatted(format.hour().minute().attributed)
        var parts: [TimePart] = []
        for run in attributed.runs {
            let isPeriod = run.dateField == .amPM
            let text = String(attributed[run.range].characters)
            if let last = parts.last, last.isPeriod == isPeriod {
                parts[parts.count - 1] = TimePart(text: last.text + text, isPeriod: isPeriod)
            } else {
                parts.append(TimePart(text: text, isPeriod: isPeriod))
            }
        }
        return parts.map { TimePart(text: $0.text.trimmingCharacters(in: .whitespaces), isPeriod: $0.isPeriod) }
    }
}
