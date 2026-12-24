import Foundation

/// The cities macOS knows: one for each time zone, by country, with the names they are found by.
/// All of it comes from the system; Gauge adds no city of its own.
struct CityDirectory: Sendable {
    /// A zone's offsets from GMT in January and in July.
    typealias Offsets = @Sendable (TimeZone) -> [Int]

    struct City: Sendable {
        let zone: TimeZone
        let name: String
        let country: String?
        /// The city in the user's language and in English.
        let names: [SearchableName]
        /// Its country, in the same languages.
        let countryNames: [SearchableName]
        /// Cities with the same ones keep the same time all year.
        let offsets: [Int]
        /// The zone's long names, such as "Pacific Standard Time"; see ``addZoneNames()``.
        var zoneNames: [SearchableName] = []
        /// The zone's short names, folded, such as "pst".
        var shortNames: Set<String> = []

        /// Whether each of `words` starts a word of the city, its country or its zone's name,
        /// and one of them the city's: "paris france".
        func matches(_ words: [String]) -> Bool {
            let all = names + countryNames + zoneNames
            return words.allSatisfy { word in all.contains { $0.hasWord(startingWith: word) } }
                && words.contains { word in names.contains { $0.hasWord(startingWith: word) } }
        }
    }

    struct Country: Sendable {
        let names: [SearchableName]
        /// One city for each of the country's times: the main cities first, each half from east
        /// to west.
        let cities: [Int]
        /// The country's other zones.
        let others: [Int]
    }

    /// A line of `zone.tab`.
    private struct Line {
        let country: String
        let zone: String
        let comment: String
    }

    /// The user's language, then English when that is another one.
    private let locales: [Locale]
    private(set) var cities: [City] = []
    private(set) var countries: [Country] = []
    /// The cities of the short names macOS maps to one zone, such as "IST" to Kolkata.
    private(set) var abbreviations: [String: Int] = [:]
    private(set) var hasZoneNames = false

    /// The zone list `zone.tab`, which macOS carries; without it cities have no countries.
    init(locale: Locale, zoneTab: String?, offsets: Offsets) {
        let english = Locale(identifier: "en_US")
        locales = locale.language.languageCode == english.language.languageCode ? [locale] : [locale, english]
        let listed = Self.zones(inTab: zoneTab).filter { TimeZone(identifier: $0.zone) != nil }
        let codes = Dictionary(listed.map { ($0.zone, $0.country) }) { first, _ in first }
        // The zone list has today's names, such as Kolkata where Foundation's has Calcutta.
        let identifiers = listed.isEmpty ? TimeZone.knownTimeZoneIdentifiers : listed.map(\.zone) + ["GMT"]
        cities = identifiers.compactMap { identifier in
            guard let zone = TimeZone(identifier: identifier) else { return nil }
            let names = locales.map { ClockCity.name(of: zone, identifier: identifier, locale: $0) }
            return City(
                zone: zone, name: names.first ?? identifier,
                country: codes[identifier].flatMap { locale.localizedString(forRegionCode: $0) },
                names: names.map(SearchableName.init),
                countryNames: Self.names(ofCountry: codes[identifier], locales: locales), offsets: offsets(zone))
        }
        let index = Dictionary(cities.enumerated().map { ($1.zone.identifier, $0) }) { first, _ in first }
        // By macOS's own mapping: "UTC" means the GMT entry.
        let keys = Dictionary(cities.enumerated().map { (ClockCity.zoneKey($1.zone.identifier), $0) }) { first, _ in
            first
        }
        for (short, identifier) in TimeZone.abbreviationDictionary {
            abbreviations[SearchableName.folded(short)] = keys[ClockCity.zoneKey(identifier)]
        }
        countries = Self.countries(listed, index: index, cities: cities, locales: locales)
    }

    /// The offsets of this Mac's zones in the year of `date`.
    static func systemOffsets(in date: Date) -> Offsets {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let year = calendar.component(.year, from: date)
        let days = [1, 7].compactMap { calendar.date(from: DateComponents(year: year, month: $0, day: 15)) }
        return { zone in days.map { zone.secondsFromGMT(for: $0) } }
    }

    /// Reads every zone's names, which takes far longer than the rest together. Stops between
    /// zones when its task is cancelled, leaving ``hasZoneNames`` false.
    mutating func addZoneNames(readingZone: () -> Void = {}) {
        let long: [NSTimeZone.NameStyle] = [.generic, .standard, .daylightSaving]
        let short: [NSTimeZone.NameStyle] = [.shortGeneric, .shortStandard, .shortDaylightSaving]
        for index in cities.indices {
            guard !Task.isCancelled else { return }
            readingZone()
            let zone = cities[index].zone
            // macOS turns UTC into GMT, so UTC's names go to that entry.
            let zones = [zone] + (zone.identifier == "GMT" ? [TimeZone(identifier: "Etc/UTC")].compactMap(\.self) : [])
            cities[index].zoneNames = names(of: zones, long).map(SearchableName.init)
            cities[index].shortNames = Set(names(of: zones, short).map(SearchableName.folded))
        }
        hasZoneNames = true
    }

    /// The names of `zones`, without the offsets macOS writes where it has none, "GMT+04:00".
    private func names(of zones: [TimeZone], _ styles: [NSTimeZone.NameStyle]) -> [String] {
        zones.flatMap { zone in
            locales.flatMap { locale in styles.compactMap { zone.localizedName(for: $0, locale: locale) } }
        }
        .filter { !$0.contains(where: \.isNumber) }
    }

    private static func names(ofCountry code: String?, locales: [Locale]) -> [SearchableName] {
        guard let code else { return [] }
        return locales.compactMap { $0.localizedString(forRegionCode: code) }.map(SearchableName.init)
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
        Dictionary(grouping: listed, by: \.country).sorted { $0.key < $1.key }.map { code, lines in
            let zones = lines.filter { index[$0.zone] != nil }
            let times = Dictionary(grouping: zones) { line in index[line.zone].map { cities[$0].offsets } ?? [] }
            // East to west by the time without summer time, which is the smaller of the two.
            let chosen = times.sorted { eastness($0.key).lexicographicallyPrecedes(eastness($1.key), by: >) }
                .compactMap { time in
                    let zone = mainZone(of: time.value, first: zones.first?.zone)
                    return zone.map { (line: $0, isMain: isMainCity($0, of: time.value, first: zones.first?.zone)) }
                }
            let mains = (chosen.filter(\.isMain) + chosen.filter { !$0.isMain }).compactMap { index[$0.line.zone] }
            let shown = Set(mains)
            return Country(
                names: names(ofCountry: code, locales: locales),
                cities: mains, others: zones.compactMap { index[$0.zone] }.filter { !shown.contains($0) })
        }
    }

    private static func eastness(_ offsets: [Int]) -> [Int] {
        [offsets.min() ?? 0, offsets.max() ?? 0]
    }

    /// Whether a city chosen for `zones` is a main city rather than only the one that is there:
    /// one that a short name means, one covering most of the country, or the country's first when
    /// it stands for more zones than its own.
    private static func isMainCity(_ city: Line, of zones: [Line], first: String?) -> Bool {
        TimeZone.abbreviationDictionary.values.contains(city.zone)
            // not a text: words of the time zone table's comments.
            || ["most areas", "most of"].contains { city.comment.contains($0) }
            || (city.zone == first && zones.count > 1)
    }

    /// The city that stands for a country's zones with one time. macOS names no main city, so:
    /// the country's first zone; else the only one covering "most areas"; else one that a short
    /// name such as "MSK" means; else the first covering most areas; else the first.
    private static func mainZone(of zones: [Line], first: String?) -> Line? {
        let abbreviated = Set(TimeZone.abbreviationDictionary.values)
        // not a text: words of the time zone table's comments.
        let mostAreas = zones.filter { $0.comment.contains("most areas") }
        return zones.first { $0.zone == first }
            ?? (mostAreas.count == 1 ? mostAreas.first : nil)
            ?? zones.first { abbreviated.contains($0.zone) }
            ?? mostAreas.first
            ?? zones.first
    }
}
