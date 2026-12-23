import Foundation

/// One world clock of the dropdown, for either way of listing them.
struct ClockRow: Identifiable, Equatable, Sendable {
    let id: String
    /// The city.
    let name: String
    /// How far the city is from the local time, and its day when that differs.
    let detail: String
    /// The difference alone, and "Tomorrow" or "Yesterday" for a line of its own.
    let offset: String
    let dayLine: String?
    let time: String
    /// The city's time, for its clock face.
    let hour: Int
    let minute: Int
    /// Whether it is day in the city now.
    let isDay: Bool
    /// Day and night in the city over the local day.
    let segments: [DaySegment]
    /// What VoiceOver reads of the city.
    let spoken: String

    /// Each chosen city as it reads at `date`.
    @MainActor static func rows(at date: Date, preferences: ClockPreferences, place: ClockPlace) -> [ClockRow] {
        let local = preferences.calendar(in: place)
        return ClockCity.known(preferences.cities, locale: place.locale).map { city in
            var there = local
            there.timeZone = city.timeZone
            let parts = there.dateComponents([.hour, .minute], from: date)
            let time = WorldClock.timeText(date, timeZone: city.timeZone, calendar: local, locale: place.locale)
            let isDay = ClockDaylight.isDay(date, in: city.timeZone)
            let dayWord = WorldClock.dayText(
                of: city.timeZone, from: place.timeZone, at: date, locale: place.locale)
            let zones = (there: city.timeZone, here: place.timeZone)
            return ClockRow(
                id: ClockMonitor.cityItemID(key: preferences.itemKey(of: city.id)), name: city.name,
                detail: WorldClock.offsetAndDayText(
                    of: city.timeZone, from: place.timeZone, at: date, locale: place.locale),
                offset: WorldClock.offsetText(of: zones.there, from: zones.here, at: date, locale: place.locale),
                dayLine: dayWord.map { $0.prefix(1).uppercased(with: place.locale) + $0.dropFirst() },
                time: time, hour: parts.hour ?? 0, minute: parts.minute ?? 0, isDay: isDay,
                segments: ClockDaylight.segments(of: city.timeZone, on: date, calendar: local),
                spoken: ClockSpeech.city(
                    name: city.name, time: time,
                    difference: [
                        WorldClock.spokenOffset(of: zones.there, from: zones.here, at: date, locale: place.locale),
                        dayWord,
                    ],
                    isDay: isDay, locale: place.locale))
        }
    }
}
