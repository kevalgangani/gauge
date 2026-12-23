import Foundation

/// One world clock of the dropdown, for either way of listing them.
struct ClockRow: Identifiable, Equatable, Sendable {
    let id: String
    /// The city.
    let name: String
    /// How far the city is from the local time, and its day when that differs.
    let detail: String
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
        var local = preferences.calendar(from: place.calendar)
        local.timeZone = place.timeZone
        return ClockCity.known(preferences.cities, locale: place.locale).map { city in
            var there = local
            there.timeZone = city.timeZone
            let parts = there.dateComponents([.hour, .minute], from: date)
            let time = WorldClock.timeText(date, timeZone: city.timeZone, calendar: local, locale: place.locale)
            let isDay = ClockDaylight.isDay(date, in: city.timeZone)
            let dayWord = WorldClock.dayText(
                of: city.timeZone, from: place.timeZone, at: date, locale: place.locale)
            return ClockRow(
                id: ClockMonitor.cityItemID(city), name: city.name,
                detail: WorldClock.offsetAndDayText(
                    of: city.timeZone, from: place.timeZone, at: date, locale: place.locale),
                time: time, hour: parts.hour ?? 0, minute: parts.minute ?? 0, isDay: isDay,
                segments: ClockDaylight.segments(of: city.timeZone, on: date, calendar: local),
                spoken: ClockSpeech.city(
                    name: city.name, time: time, dayWord: dayWord, isDay: isDay, locale: place.locale))
        }
    }
}
