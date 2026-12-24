import Foundation
import Testing
import os

@testable import ClockFeature

/// What the review of the city search found.
@Suite struct CitySearchReviewTests {
    private static let tab = try? String(contentsOfFile: "/usr/share/zoneinfo/zone.tab", encoding: .utf8)
    private static let now = Date(timeIntervalSince1970: 1_798_000_000)
    private static let english = make("en_US")

    private static func make(_ locale: String, zoneTab: String? = tab) -> CitySearch {
        CitySearch(locale: Locale(identifier: locale), zoneTab: zoneTab, now: now)
    }

    private func ids(_ query: String, in search: CitySearch = english) -> [String] {
        search.results(for: query).map(\.id)
    }

    /// macOS writes "GMT+04:00" where it has no name for a zone; that is no name to find it by.
    @Test func gmtListsOnlyWhatIsCalledGMT() {
        // Some places keep GMT in winter: macOS 27.3 calls Troll Station's time so, 27.0 London's too.
        let found = ids("GMT")
        #expect(found.first == "GMT" && found.contains("Antarctica/Troll"), "\(found)")
        #expect(found.allSatisfy { TimeZone(identifier: $0)?.secondsFromGMT(for: Self.now) == 0 }, "\(found)")
        #expect(ids("gmt+04").isEmpty)
    }

    @Test(arguments: ["UTC", "utc", "coordinated", "universal time"])
    func utcFindsTheGMTEntry(query: String) {
        #expect(ids(query).first == "GMT", "\(ids(query))")
    }

    @Test(arguments: [
        ("hi_IN", "न्यूजीलैंड", "Pacific/Auckland"), ("hi_IN", "न्यूज़ीलैंड", "Pacific/Auckland"),
        ("ar_AE", "الامارات", "Asia/Dubai"), ("ar_AE", "الإمارات", "Asia/Dubai"),
    ])
    func marksThatPeopleLeaveOutAreNotNeeded(locale: String, query: String, zone: String) {
        #expect(ids(query, in: Self.make(locale)).first == zone, "\(ids(query, in: Self.make(locale)))")
    }

    @Test(arguments: [
        ("ivoire", "Africa/Abidjan"), ("d'ivoire", "Africa/Abidjan"), ("trinidad and", "America/Port_of_Spain"),
        ("trinidad &", "America/Port_of_Spain"), ("bosnia and", "Europe/Sarajevo"), ("paris france", "Europe/Paris"),
        ("auckland new zealand", "Pacific/Auckland"), ("tokyo japan standard", "Asia/Tokyo"),
    ])
    func wordsAreFoundWhereverTheyStand(query: String, zone: String) {
        #expect(ids(query).first == zone, "\(ids(query))")
    }

    @Test(arguments: ["paris japan", "new zealand zzz"])
    func everyWordHasToMatch(query: String) {
        #expect(ids(query).isEmpty, "\(ids(query))")
    }

    @Test(arguments: [("kolkata", "Asia/Calcutta"), ("kolkata", "Asia/Kolkata"), ("GMT", "Etc/UTC")])
    func aSavedOldNameCountsAsTheSameCity(query: String, saved: String) {
        #expect(Self.english.results(for: query, added: [saved]).first?.isAdded == true)
    }

    /// A list of zones that macOS doesn't know must not leave the search empty.
    @Test func aZoneListWithoutKnownZonesIsNotUsed() {
        let search = Self.make("en_US", zoneTab: "XX\t-\tNowhere/City\tnone")
        #expect(ids("auckland", in: search) == ["Pacific/Auckland"])
        #expect(search.results(for: "auckland").first?.country == nil)
    }

    @Test func anUnknownZoneInTheListIsLeftOut() {
        let search = Self.make("en_US", zoneTab: "NZ\t-\tNowhere/City\tnone\nNZ\t-\tPacific/Auckland\tmost")
        #expect(ids("new zealand", in: search) == ["Pacific/Auckland"])
        #expect(ids("nowhere", in: search).isEmpty)
    }

    /// The page that asked has gone, or a second one replaced it. The reading is held at its
    /// first zone until it is cancelled, so how busy the Mac is doesn't matter.
    @Test func cancellingStopsTheReadingOfZoneNames() async {
        let read = OSAllocatedUnfairLock(initialState: 0)
        let (ended, end) = AsyncStream<Void>.makeStream()
        let consumer = Task {
            let steps = CitySearch.load(
                locale: Locale(identifier: "en_US"), now: Self.now,
                readingZone: {
                    read.withLock { $0 += 1 }
                    // Gives up in the end, so a broken cancel fails the test and doesn't hang it.
                    let deadline = Date(timeIntervalSinceNow: 30)
                    while !Task.isCancelled, Date() < deadline { Thread.sleep(forTimeInterval: 0.001) }
                },
                ended: { end.finish() })
            for await _ in steps {}
        }
        while read.withLock({ $0 }) == 0 { await Task.yield() }
        consumer.cancel()
        for await _ in ended {}
        #expect(read.withLock { $0 } == 1)
    }
}
