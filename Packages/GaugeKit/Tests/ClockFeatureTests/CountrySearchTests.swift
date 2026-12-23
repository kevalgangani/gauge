import Foundation
import Testing

@testable import ClockFeature

/// What a country's name lists: a city for each of its times, then every other zone.
@Suite struct CountrySearchTests {
    private static let english = CitySearch(
        locale: Locale(identifier: "en_US"), zoneTab: ZoneTabFixture.tab,
        now: Date(timeIntervalSince1970: 1_798_000_000),
        offsets: { ZoneTabFixture.offsets[$0.identifier] ?? [0, 0] })

    struct Country: Sendable, CustomTestStringConvertible {
        let name: String
        /// Those with a main city of their own, east to west, then the others.
        let cities: [String]

        var testDescription: String { name }
    }

    private static let countries: [Country] = [
        Country(name: "New Zealand", cities: ["Pacific/Auckland", "Pacific/Chatham"]),
        Country(
            name: "United States",
            cities: [
                "America/New_York", "America/Chicago", "America/Denver", "America/Phoenix",
                "America/Los_Angeles", "America/Anchorage", "Pacific/Honolulu", "America/Adak",
            ]),
        Country(
            name: "Canada",
            cities: [
                "America/St_Johns", "America/Halifax", "America/Toronto", "America/Regina", "America/Vancouver",
                "America/Blanc-Sablon", "America/Atikokan", "America/Winnipeg", "America/Edmonton", "America/Creston",
            ]),
        Country(
            name: "Mexico",
            cities: [
                "America/Mexico_City", "America/Mazatlan", "America/Cancun", "America/Matamoros",
                "America/Ciudad_Juarez", "America/Tijuana",
            ]),
        Country(
            name: "Brazil",
            cities: [
                "America/Sao_Paulo", "America/Noronha", "America/Campo_Grande",
                "America/Eirunepe",
            ]),
        Country(
            name: "Australia",
            cities: [
                "Australia/Sydney", "Australia/Brisbane", "Australia/Perth", "Australia/Lord_Howe",
                "Australia/Broken_Hill", "Australia/Darwin", "Australia/Eucla",
            ]),
        Country(
            name: "Russia",
            cities: [
                "Europe/Moscow", "Asia/Kamchatka", "Asia/Magadan", "Asia/Vladivostok", "Asia/Chita",
                "Asia/Irkutsk", "Asia/Novosibirsk", "Asia/Omsk", "Asia/Yekaterinburg", "Europe/Astrakhan",
                "Europe/Kaliningrad",
            ]),
        Country(name: "Indonesia", cities: ["Asia/Jakarta", "Asia/Jayapura", "Asia/Makassar"]),
        Country(name: "Spain", cities: ["Europe/Madrid", "Atlantic/Canary"]),
    ]

    private static func zones(of code: String) -> [String] {
        ZoneTabFixture.tab.split(separator: "\n").map { $0.split(separator: "\t").map(String.init) }
            .filter { $0.first == code }.map { $0[2] }
    }

    @Test(arguments: countries)
    func aCountryListsItsMainCitiesFirstThenEastToWest(country: Country) {
        let results = Self.english.results(for: country.name)
        #expect(results.filter { !$0.isMore }.map(\.id) == country.cities)
    }

    @Test(arguments: [("United States", "US"), ("Russia", "RU"), ("Canada", "CA"), ("Spain", "ES")])
    func everyOtherZoneOfTheCountryFollowsByName(name: String, code: String) {
        let results = Self.english.results(for: name)
        let more = results.drop(while: { !$0.isMore })
        #expect(more.allSatisfy { $0.isMore }, "the others come last")
        #expect(Set(results.map(\.id)) == Set(Self.zones(of: code)))
        #expect(results.count == Self.zones(of: code).count, "none twice")
        #expect(more.map(\.name) == more.map(\.name).sorted { $0.localizedStandardCompare($1) == .orderedAscending })
    }

    /// Found by its own name, a smaller city is a result like any other.
    @Test func aCityFoundByNameIsNotUnderMoreCities() {
        let results = Self.english.results(for: "detroit")
        #expect(results.map { $0.isMore } == [false])
    }

    /// "b" finds Brazil, and Belém by its own name too.
    @Test func aCountrysCityFoundByNameIsListedOnce() {
        let results = Self.english.results(for: "b")
        #expect(results.map(\.id).count == Set(results.map(\.id)).count)
        #expect(results.filter { $0.id == "America/Belem" }.map { $0.isMore } == [false])
    }

    /// No country of macOS needs this yet: of two zones covering "most areas", neither first in
    /// the country nor meant by a short name, the first stands for both.
    @Test func ofTwoZonesCoveringMostAreasTheFirstStandsForTheirTime() {
        let lines = [
            "CA\t-\tAfrica/Abidjan\tfirst", "CA\t-\tAfrica/Accra\tplain", "CA\t-\tAfrica/Bamako\tone (most areas)",
            "CA\t-\tAfrica/Banjul\ttwo (most areas)",
            "CA\t-\tAfrica/Conakry\tmost of the west",
        ]
        let search = CitySearch(
            locale: Locale(identifier: "en_US"), zoneTab: lines.joined(separator: "\n"), now: Date(),
            offsets: { zone in
                let hours = ["Africa/Abidjan": 1, "Africa/Conakry": -1][zone.identifier] ?? 0
                return [hours * 3600, hours * 3600]
            })
        let results = search.results(for: "Canada")
        #expect(results.filter { !$0.isMore }.map(\.id) == ["Africa/Bamako", "Africa/Conakry", "Africa/Abidjan"])
    }

    @Test func aListCutShortOffersNoMoreCities() {
        let tab = try? String(contentsOfFile: "/usr/share/zoneinfo/zone.tab", encoding: .utf8)
        let search = CitySearch(locale: Locale(identifier: "en_US"), zoneTab: tab, now: Date())
        let results = search.results(for: "a")
        #expect(results.count == 50)
        #expect(!results.contains { $0.isMore })
    }

    @Test func theOthersAreHeaded() {
        #expect(String(localized: CitySearch.moreCitiesTitle) == "More cities")
    }
}
