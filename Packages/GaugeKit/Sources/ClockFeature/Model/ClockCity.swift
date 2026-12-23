import Foundation

/// A city with a world clock: a time zone and the name it is listed under.
struct ClockCity: Identifiable, Equatable, Sendable {
    /// The time zone's identifier, such as "Asia/Tokyo", which is what is saved.
    let id: String
    /// The city in `locale`'s language, such as "Tokyo".
    let name: String
    let timeZone: TimeZone

    /// The cities of the saved `identifiers`, in order, leaving out repeats and identifiers this
    /// macOS doesn't know.
    static func known(_ identifiers: [String], locale: Locale) -> [ClockCity] {
        var seen: Set<String> = []
        return identifiers.compactMap { identifier in
            guard seen.insert(identifier).inserted, let zone = TimeZone(identifier: identifier) else { return nil }
            return ClockCity(
                id: identifier, name: name(of: zone, identifier: identifier, locale: locale), timeZone: zone)
        }
    }

    /// What tells zones apart: macOS's short id, the same for a zone under an old and a new name,
    /// such as "Asia/Calcutta" and "Asia/Kolkata". An identifier it doesn't know stays as it is.
    static func zoneKey(_ identifier: String) -> String {
        guard let zone = TimeZone(identifier: identifier) else { return identifier }
        let style = Date.VerbatimFormatStyle(
            format: "\(timeZone: .identifier(.short))", locale: Locale(identifier: "en_US_POSIX"), timeZone: zone,
            calendar: Calendar(identifier: .gregorian))
        let key = Date(timeIntervalSinceReferenceDate: 0).formatted(style)
        // macOS reads "UTC" as GMT, but keeps "Etc/UTC" apart.
        if key == "utc" { return "gmt" }
        return key == "unk" ? identifier : key
    }

    /// The city of `zone` in `locale`'s language, as macOS names it.
    static func name(of zone: TimeZone, identifier: String, locale: Locale) -> String {
        // A zone without an area, such as GMT, is no city: macOS would call it "Unknown Location".
        guard identifier.contains("/") else { return identifier }
        let style = Date.FormatStyle(locale: locale, timeZone: zone).timeZone(.exemplarLocation)
        return Date(timeIntervalSinceReferenceDate: 0).formatted(style)
    }
}
