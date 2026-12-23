import Foundation
import Testing

@testable import ClockFeature

/// Searches the cities and time zones of this Mac's macOS.
@Suite(.serialized) struct CitySearchTests {
    private static let zoneTab = try? String(contentsOfFile: "/usr/share/zoneinfo/zone.tab", encoding: .utf8)
    private static let english = make(Locale(identifier: "en_US"), zoneTab: zoneTab)

    private static func make(_ locale: Locale, zoneTab: String?) -> CitySearch {
        CitySearch(locale: locale, zoneTab: zoneTab, now: Date(timeIntervalSince1970: 1_798_000_000))
    }

    private func names(_ query: String, in search: CitySearch = english) -> [String] {
        search.results(for: query).map(\.name)
    }

    @Test(arguments: [
        ("auckland", "Auckland"), ("AUCK", "Auckland"), ("sao paulo", "São Paulo"), ("são", "São Paulo"),
        ("angel", "Los Angeles"), ("ho chi", "Ho Chi Minh City"), ("st johns", "St. John’s"), ("kolk", "Kolkata"),
    ])
    func aCityIsFoundByTheStartOfAnyWordWithoutItsAccents(query: String, city: String) {
        #expect(names(query).first == city, "\(names(query))")
    }

    @Test func theMiddleOfAWordFindsNothing() {
        #expect(names("uckland").isEmpty)
        #expect(names("  ").isEmpty)
        #expect(names("Mumbai").isEmpty)
    }

    @Test func aResultNamesItsCountryAndZone() throws {
        let auckland = try #require(Self.english.results(for: "auckland").first)
        #expect(auckland.id == "Pacific/Auckland")
        #expect(auckland.country == "New Zealand")
        #expect(auckland.zoneName == "New Zealand Time")
        #expect(auckland.timeZone.identifier == "Pacific/Auckland")
        #expect(!auckland.isAdded)
    }

    /// One city for each different time, not 29 zones. Adak's summer time is its own.
    @Test func aCountryListsOneCityForEachOfItsTimes() {
        let expected = [
            "New York", "Chicago", "Denver", "Phoenix", "Los Angeles", "Anchorage", "Adak", "Honolulu",
        ]
        #expect(Array(names("united states").prefix(8)) == expected)
        #expect(names("new z") == ["Auckland", "Chatham Islands"])
        #expect(names("zeal") == ["Auckland", "Chatham Islands"])
    }

    @Test(arguments: [
        ("India", "Kolkata"), ("Australia", "Sydney"), ("Russia", "Moscow"),
        ("Brazil", "São Paulo"), ("China", "Shanghai"),
    ])
    func aCountrysMainCityComesFirst(country: String, city: String) {
        #expect(names(country).first == city, "\(names(country))")
    }

    @Test(arguments: [
        ("PST", "Los Angeles"), ("EST", "New York"), ("IST", "Kolkata"), ("GMT", "GMT"),
        ("pacific time", "Los Angeles"), ("eastern standard", "New York"), ("japan standard", "Tokyo"),
    ])
    func aZoneIsFoundByItsNameOrShortName(query: String, city: String) {
        #expect(names(query).first == city, "\(names(query))")
    }

    /// "Pacific Time" is one time, so one city, not every zone that keeps it.
    @Test func aZoneNameListsOneCityForEachTime() {
        #expect(names("pacific time") == ["Los Angeles"])
    }

    @Test func namesFollowTheUsersLanguageAndEnglishStillFinds() {
        let german = Self.make(Locale(identifier: "de_DE"), zoneTab: Self.zoneTab)
        #expect(names("Neuseeland", in: german) == ["Auckland", "Chatham"])
        #expect(names("new zealand", in: german) == ["Auckland", "Chatham"])
        #expect(german.results(for: "Neuseeland").first?.country == "Neuseeland")
        #expect(german.results(for: "Indien").first?.id == "Asia/Kolkata")
        #expect(names("Vienna", in: german).first == "Wien")
    }

    @Test func aCityAlreadyListedIsMarked() {
        let results = Self.english.results(for: "new z", added: ["Pacific/Auckland"])
        #expect(results.map(\.isAdded) == [true, false])
    }

    @Test func withoutTheCountryListCitiesAndZonesAreStillFound() {
        let search = Self.make(Locale(identifier: "en_US"), zoneTab: nil)
        #expect(names("auckland", in: search) == ["Auckland"])
        #expect(names("PST", in: search).first == "Los Angeles")
        #expect(names("new zealand", in: search).first == "Auckland")
        #expect(search.results(for: "auckland").first?.country == nil)
    }

    @Test func anEmptyResultSaysWhatToTry() {
        #expect(String(localized: CitySearch.noResultText) == "No city found. Try the country or a time zone name.")
    }

    @Test func itLoadsOffTheMainThread() async {
        let search = await CitySearch.load(locale: Locale(identifier: "en_US"), now: Date())
        #expect(names("new z", in: search) == ["Auckland", "Chatham Islands"])
    }
}
