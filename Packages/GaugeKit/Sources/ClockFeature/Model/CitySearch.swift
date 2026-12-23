import Foundation

/// A city the search found.
struct CitySearchResult: Identifiable, Equatable, Sendable {
    /// The time zone's identifier, which is what is saved.
    let id: String
    let name: String
    /// Unknown without the system's zone list, and for GMT.
    let country: String?
    let zoneName: String
    let timeZone: TimeZone
    /// Already in the list, so it can't be added twice.
    let isAdded: Bool
    /// One of a country's other zones, listed under ``CitySearch/moreCitiesTitle``.
    var isMore = false
}

/// Finds cities by their name, their country or their time zone's name, offline.
///
/// ``load(locale:now:)`` makes it in two steps, as the zones' names take long to read. A search
/// then only compares.
struct CitySearch: Sendable {
    /// Shown in place of results, under the search field.
    static let noResultText = LocalizedStringResource(
        "No city found. Try the country or a time zone name.", bundle: .clockFeature)

    /// How well a city matches, best first.
    private enum Rank: Int, Comparable {
        case shortName, city, country, cityStart, countryStart, cityWord, zoneName, words

        static func < (lhs: Rank, rhs: Rank) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    /// Heads the results that are ``CitySearchResult/isMore``.
    static let moreCitiesTitle = LocalizedStringResource("More cities", bundle: .clockFeature)

    private static let limit = 50
    private static let zoneTabPath = "/usr/share/zoneinfo/zone.tab"

    private var directory: CityDirectory
    private let locale: Locale

    /// Whether zones are found by their names yet. Until then an empty result may only be early.
    var isComplete: Bool { directory.hasZoneNames }

    /// - Parameter offsets: The zones' offsets; this Mac's in `now`'s year unless given.
    init(
        locale: Locale, zoneTab: String?, now: Date, offsets: CityDirectory.Offsets? = nil,
        includesZoneNames: Bool = true
    ) {
        directory = CityDirectory(
            locale: locale, zoneTab: zoneTab, offsets: offsets ?? CityDirectory.systemOffsets(in: now))
        self.locale = locale
        if includesZoneNames { directory.addZoneNames() }
    }

    /// The search over this Mac's zones, built away from the main thread: first with cities and
    /// countries, which is quick, then also with the zones' names. Start it when the city list
    /// comes into view and keep the latest. Cancelling the task that reads the stream, as
    /// SwiftUI's `task` does when the view goes, stops the work.
    ///
    /// - Parameters:
    ///   - readingZone: Called before each zone's names are read; for tests.
    ///   - ended: Called when the work is over, done or cancelled; for tests.
    static func load(
        locale: Locale, now: Date, readingZone: @escaping @Sendable () -> Void = {},
        ended: @escaping @Sendable () -> Void = {}
    ) -> AsyncStream<CitySearch> {
        AsyncStream { steps in
            let reading = Task.detached(priority: .userInitiated) {
                defer { ended() }
                let tab = try? String(contentsOfFile: zoneTabPath, encoding: .utf8)
                var search = CitySearch(locale: locale, zoneTab: tab, now: now, includesZoneNames: false)
                steps.yield(search)
                search.directory.addZoneNames(readingZone: readingZone)
                if search.isComplete { steps.yield(search) }
                steps.finish()
            }
            steps.onTermination = { _ in reading.cancel() }
        }
    }

    /// The cities matching `query`, best first; `added` are the zones already in the list.
    /// A country's other zones follow them all, by name.
    func results(for query: String, added: [String] = []) -> [CitySearchResult] {
        let query = SearchableName.folded(query)
        guard !query.isEmpty else { return [] }
        var found: [Int: (rank: Rank, order: Int)] = [:]
        var order = 0
        func add(_ city: Int, _ rank: Rank) {
            order += 1
            if found[city].map({ rank < $0.rank }) ?? true { found[city] = (rank, order) }
        }
        if let city = directory.abbreviations[query] { add(city, .shortName) }
        for (index, city) in directory.cities.enumerated() {
            if let rank = Self.rank(of: city.names, for: query, exact: .city, start: .cityStart, word: .cityWord) {
                add(index, rank)
            }
        }
        var others: [Int] = []
        var countryTimes: Set<[Int]> = []
        for (country, rank) in countryMatches(query) {
            for city in country.cities {
                add(city, rank)
                countryTimes.insert(directory.cities[city].offsets)
            }
            others += country.others
        }
        for city in zoneMatches(query, without: countryTimes) { add(city, .zoneName) }
        let words = query.split(separator: " ").map(String.init)
        if words.count > 1 {
            for (index, city) in directory.cities.enumerated() where city.matches(words) { add(index, .words) }
        }
        let added = Set(added.map(ClockCity.zoneKey))
        let main = found.sorted { ($0.value.rank, $0.value.order) < ($1.value.rank, $1.value.order) }.map(\.key)
        var results = main.prefix(Self.limit).map { result(directory.cities[$0], added: added) }
        // Under a list cut short they would seem to be all that is left.
        if main.count <= Self.limit {
            results += byName(others.filter { found[$0] == nil }).map {
                var result = result(directory.cities[$0], added: added)
                result.isMore = true
                return result
            }
        }
        return results
    }

    private func countryMatches(_ query: String) -> [(CityDirectory.Country, Rank)] {
        directory.countries.compactMap { country in
            Self.rank(of: country.names, for: query, exact: .country, start: .countryStart, word: .countryStart)
                .map { (country, $0) }
        }
    }

    private func byName(_ cities: [Int]) -> [Int] {
        cities.sorted {
            let other = directory.cities[$1].name
            return directory.cities[$0].name.compare(other, options: [.caseInsensitive, .numeric], locale: locale)
                == .orderedAscending
        }
    }

    /// One city for each time kept by the zones called `query`, those that short names such as
    /// "PST" mean before the rest. Times in `times` are left out: a matching country's cities
    /// stand for them already.
    private func zoneMatches(_ query: String, without times: Set<[Int]>) -> [Int] {
        let preferred = Set(directory.abbreviations.values)
        let matches = directory.cities.indices.filter { index in
            let city = directory.cities[index]
            return city.shortNames.contains(query)
                || city.zoneNames.contains { $0.hasWord(startingWith: query) }
        }
        var seen = times
        return (matches.filter(preferred.contains) + matches.filter { !preferred.contains($0) })
            .filter { seen.insert(directory.cities[$0].offsets).inserted }
    }

    private static func rank(of names: [SearchableName], for query: String, exact: Rank, start: Rank, word: Rank)
        -> Rank?
    {
        if names.contains(where: { $0.text == query }) { return exact }
        if names.contains(where: { $0.text.hasPrefix(query) }) { return start }
        return names.contains { $0.hasLaterWord(startingWith: query) } ? word : nil
    }

    private func result(_ city: CityDirectory.City, added: Set<String>) -> CitySearchResult {
        CitySearchResult(
            id: city.zone.identifier, name: city.name, country: city.country,
            // Read here, so it is there before every zone's names are.
            zoneName: city.zone.localizedName(for: .generic, locale: locale) ?? city.zone.identifier,
            timeZone: city.zone, isAdded: added.contains(ClockCity.zoneKey(city.zone.identifier)))
    }
}
