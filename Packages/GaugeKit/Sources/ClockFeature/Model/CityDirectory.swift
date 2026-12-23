import Foundation

/// The cities macOS knows: one for each time zone, by country, with the names they are found by.
/// All of it comes from the system; Gauge adds no city of its own.
struct CityDirectory: Sendable {
    struct City: Sendable {
        let zone: TimeZone
        let name: String
        let country: String?
        let zoneName: String
        /// The city in the user's language and in English.
        let names: [SearchableName]
        /// The zone's long names, such as "Pacific Standard Time".
        let zoneNames: [SearchableName]
        /// The zone's short names, folded, such as "pst".
        let shortNames: Set<String>
        /// Cities with the same one keep the same time all year.
        let offsets: [Int]
    }

    struct Country: Sendable {
        let names: [SearchableName]
        /// One city for each of the country's times, the main city first.
        let cities: [Int]
    }

    /// A line of `zone.tab`.
    private struct Line {
        let country: String
        let zone: String
        let comment: String
    }

    private(set) var cities: [City] = []
    private(set) var countries: [Country] = []
    /// The cities of the short names macOS maps to one zone, such as "IST" to Kolkata.
    private(set) var abbreviations: [String: Int] = [:]

    /// The zone list `zone.tab`, which macOS carries; without it cities have no countries.
    init(locale: Locale, zoneTab: String?, now: Date) {
        let listed = Self.zones(inTab: zoneTab)
        let codes = Dictionary(listed.map { ($0.zone, $0.country) }) { first, _ in first }
        // The zone list has today's names, such as Kolkata where Foundation's has Calcutta.
        let identifiers = listed.isEmpty ? TimeZone.knownTimeZoneIdentifiers : listed.map(\.zone) + ["GMT"]
        let english = Locale(identifier: "en_US")
        let dates = Self.solstices(of: now)
        cities = identifiers.compactMap { identifier in
            guard let zone = TimeZone(identifier: identifier) else { return nil }
            return Self.city(zone, code: codes[identifier], locales: [locale, english], dates: dates)
        }
        let index = Dictionary(cities.enumerated().map { ($1.zone.identifier, $0) }) { first, _ in first }
        for (short, identifier) in TimeZone.abbreviationDictionary {
            abbreviations[SearchableName.folded(short)] = index[identifier]
        }
        countries = Self.countries(listed, index: index, cities: cities, locales: [locale, english])
    }

    private static func city(_ zone: TimeZone, code: String?, locales: [Locale], dates: [Date]) -> City {
        let longStyles: [NSTimeZone.NameStyle] = [.generic, .standard, .daylightSaving]
        let shortStyles: [NSTimeZone.NameStyle] = [.shortGeneric, .shortStandard, .shortDaylightSaving]
        let names = locales.map { ClockCity.name(of: zone, identifier: zone.identifier, locale: $0) }
        let long = locales.flatMap { locale in longStyles.compactMap { zone.localizedName(for: $0, locale: locale) } }
        let short = locales.flatMap { locale in shortStyles.compactMap { zone.localizedName(for: $0, locale: locale) } }
        return City(
            zone: zone, name: names.first ?? zone.identifier,
            country: code.flatMap { locales.first?.localizedString(forRegionCode: $0) },
            zoneName: zone.localizedName(for: .generic, locale: locales.first) ?? zone.identifier,
            names: names.map(SearchableName.init), zoneNames: long.map(SearchableName.init),
            shortNames: Set(short.map(SearchableName.folded)), offsets: dates.map { zone.secondsFromGMT(for: $0) })
    }

    /// The zones of `zone.tab`: a country code, coordinates, the zone and a comment on each line.
    private static func zones(inTab tab: String?) -> [Line] {
        (tab ?? "").split(whereSeparator: \.isNewline).compactMap { line in
            let fields = line.split(separator: "\t").map(String.init)
            guard !line.hasPrefix("#"), fields.count >= 3 else { return nil }
            return Line(country: fields[0], zone: fields[2], comment: fields.count > 3 ? fields[3] : "")
        }
    }

    private static func countries(
        _ listed: [Line], index: [String: Int], cities: [City], locales: [Locale]
    ) -> [Country] {
        let abbreviated = Set(TimeZone.abbreviationDictionary.values)
        return Dictionary(grouping: listed, by: \.country).sorted { $0.key < $1.key }.map { code, zones in
            let names = locales.compactMap { $0.localizedString(forRegionCode: code) }
            // The system names the time of a country's main zone after the country; failing
            // that, the zone list says which one covers most areas.
            let main =
                zones.first { zone in
                    let generic = TimeZone(identifier: zone.zone)?.localizedName(for: .generic, locale: locales.last)
                    return names.last.map { generic == "\($0) Time" } ?? false
                }
                ?? zones.first { $0.comment.contains("most areas") }
                ?? zones.first { abbreviated.contains($0.zone) }
                ?? zones.first
            let ordered = (main.map { [$0] } ?? []) + zones
            var seen: Set<[Int]> = []
            let distinct = ordered.compactMap { index[$0.zone] }.filter { seen.insert(cities[$0].offsets).inserted }
            return Country(names: names.map(SearchableName.init), cities: distinct)
        }
    }

    /// A day in January and one in July of `date`'s year, to tell apart zones that differ in
    /// only one half of it.
    private static func solstices(of date: Date) -> [Date] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let year = calendar.component(.year, from: date)
        return [1, 7].compactMap { calendar.date(from: DateComponents(year: year, month: $0, day: 15)) }
    }
}
