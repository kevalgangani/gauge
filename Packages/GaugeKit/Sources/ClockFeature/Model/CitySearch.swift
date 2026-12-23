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
}

/// Finds cities by their name, their country or their time zone's name, offline.
///
/// Building it reads every zone's names, so it is made once with ``load(locale:now:)``; a search
/// then only compares.
struct CitySearch: Sendable {
    /// Shown in place of results, under the search field.
    static let noResultText = LocalizedStringResource(
        "No city found. Try the country or a time zone name.", bundle: .clockFeature)

    /// How well a city matches, best first.
    private enum Rank: Int, Comparable {
        case shortName, city, country, cityStart, countryStart, cityWord, zoneName

        static func < (lhs: Rank, rhs: Rank) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    private static let limit = 50
    private static let zoneTabPath = "/usr/share/zoneinfo/zone.tab"

    private let directory: CityDirectory

    init(locale: Locale, zoneTab: String?, now: Date) {
        directory = CityDirectory(locale: locale, zoneTab: zoneTab, now: now)
    }

    /// The search over this Mac's zones, built away from the main thread.
    static func load(locale: Locale, now: Date) async -> CitySearch {
        await Task.detached(priority: .userInitiated) {
            CitySearch(locale: locale, zoneTab: try? String(contentsOfFile: zoneTabPath, encoding: .utf8), now: now)
        }.value
    }

    /// The cities matching `query`, best first; `added` are the zones already in the list.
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
        for country in directory.countries {
            guard
                let rank = Self.rank(
                    of: country.names, for: query, exact: .country, start: .countryStart, word: .countryStart)
            else { continue }
            for city in country.cities { add(city, rank) }
        }
        for city in zoneMatches(query) { add(city, .zoneName) }
        let added = Set(added)
        return found.sorted { ($0.value.rank, $0.value.order) < ($1.value.rank, $1.value.order) }
            .prefix(Self.limit)
            .map { index, _ in result(directory.cities[index], added: added) }
    }

    /// One city for each time whose zone is called `query`, the one macOS maps the name to first.
    private func zoneMatches(_ query: String) -> [Int] {
        let preferred = Set(directory.abbreviations.values)
        let matches = directory.cities.indices.filter { index in
            let city = directory.cities[index]
            return city.shortNames.contains(query)
                || city.zoneNames.contains { $0.text.hasPrefix(query) || $0.hasLaterWord(startingWith: query) }
        }
        var seen: Set<[Int]> = []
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
            id: city.zone.identifier, name: city.name, country: city.country, zoneName: city.zoneName,
            timeZone: city.zone, isAdded: added.contains(city.zone.identifier))
    }
}
