import AppKit
import Foundation
import GaugeTestSupport
import Testing

@testable import ClockFeature

/// What the search popover keeps: the query, the results and the one the arrow keys stand on.
@Suite @MainActor struct CityFinderTests {
    private static let search = CitySearch(
        locale: Locale(identifier: "en_US"),
        zoneTab: try? String(contentsOfFile: "/usr/share/zoneinfo/zone.tab", encoding: .utf8),
        now: Date(timeIntervalSince1970: 1_798_000_000))

    private func finder(_ query: String, added: [String] = []) -> CityFinder {
        let finder = CityFinder()
        finder.search = Self.search
        finder.added = added
        finder.query = query
        return finder
    }

    private func preferences(_ cities: [String]) -> (ClockPreferences, TestDefaults) {
        let store = TestDefaults()
        let preferences = ClockPreferences(defaults: store.defaults)
        preferences.cities = cities
        return (preferences, store)
    }

    @Test func aPickReplacesTheCityInItsPlace() {
        let (preferences, store) = preferences(["Asia/Tokyo", "Europe/London", "Asia/Kolkata"])
        defer { store.cleanUp() }
        let finder = CityFinder()
        finder.open(.replacing("Europe/London"), added: preferences.cities)
        #expect(finder.added == preferences.cities)
        finder.pick("Pacific/Auckland", into: preferences)
        #expect(preferences.cities == ["Asia/Tokyo", "Pacific/Auckland", "Asia/Kolkata"])
        #expect(finder.target == nil)
    }

    @Test func aPickForAddCityGoesToTheEnd() {
        let (preferences, store) = preferences(["Asia/Tokyo"])
        defer { store.cleanUp() }
        let finder = CityFinder()
        finder.query = "old"
        finder.open(.end, added: preferences.cities)
        #expect(finder.query.isEmpty)
        finder.pick("Pacific/Auckland", into: preferences)
        #expect(preferences.cities == ["Asia/Tokyo", "Pacific/Auckland"])
        finder.pick("Europe/London", into: preferences)
        #expect(preferences.cities.count == 2, "closed, so it goes nowhere")
    }

    /// A list scrolled by the arrow keys runs under a resting pointer.
    @Test func onlyAMovingPointerChooses() throws {
        let finder = finder("new z")
        let chatham = try #require(finder.results.last)
        finder.hover(chatham, at: CGPoint(x: 10, y: 10))
        finder.hover(chatham, at: CGPoint(x: 10, y: 10))
        #expect(finder.selected?.id == "Pacific/Auckland")
        finder.hover(chatham, at: CGPoint(x: 10, y: 11))
        #expect(finder.selected?.id == chatham.id)
        #expect(finder.keyboardMoves == 0, "the pointer scrolls nothing")
        finder.move(by: -1)
        #expect(finder.keyboardMoves == 1)
    }

    @Test func theFirstResultIsChosenAndTheArrowKeysStayInTheList() {
        let finder = finder("new z")
        #expect(finder.selected?.id == "Pacific/Auckland")
        finder.move(by: 1)
        #expect(finder.selected?.id == "Pacific/Chatham")
        finder.move(by: 1)
        #expect(finder.selected?.id == "Pacific/Chatham")
        finder.move(by: -1)
        finder.move(by: -1)
        #expect(finder.selected?.id == "Pacific/Auckland")
    }

    @Test func aCityAlreadyListedIsPassedOver() {
        let finder = finder("new z", added: ["Pacific/Auckland"])
        #expect(finder.results.count == 2)
        #expect(finder.selected?.id == "Pacific/Chatham")
        finder.move(by: -1)
        #expect(finder.selected?.id == "Pacific/Chatham")
    }

    @Test func typingChoosesTheFirstResultAgain() {
        let finder = finder("new z")
        finder.move(by: 1)
        finder.query = "new ze"
        #expect(finder.selected?.id == "Pacific/Auckland")
    }

    /// Before the zones' names are read, an empty result may only be early.
    @Test func nothingFoundIsSaidOnceEverythingIsRead() {
        let finder = finder("qqqq")
        #expect(finder.saysNothingFound)
        finder.search = CitySearch(
            locale: Locale(identifier: "en_US"), zoneTab: nil, now: Date(), includesZoneNames: false)
        #expect(!finder.saysNothingFound)
        finder.search = Self.search
        finder.query = " "
        #expect(!finder.saysNothingFound)
        finder.search = nil
        finder.query = "qqqq"
        #expect(!finder.saysNothingFound)
    }

    @Test(arguments: [
        (#selector(NSResponder.moveDown(_:)), "down"), (#selector(NSResponder.moveUp(_:)), "up"),
        (#selector(NSResponder.insertNewline(_:)), "return"), (#selector(NSResponder.cancelOperation(_:)), "escape"),
    ])
    func theSearchFieldPassesOnTheKeysOfTheList(command: Selector, expected: String) {
        var heard: [String] = []
        let field = CitySearchField(
            text: .constant(""), move: { heard.append($0 > 0 ? "down" : "up") }, submit: { heard.append("return") },
            cancel: { heard.append("escape") })
        let coordinator = field.makeCoordinator()
        #expect(coordinator.control(NSSearchField(), textView: NSTextView(), doCommandBy: command) == true)
        #expect(heard == [expected])
    }

    @Test func otherKeysStayTheFields() {
        let field = CitySearchField(text: .constant(""), move: { _ in }, submit: {}, cancel: {})
        let handled = field.makeCoordinator().control(
            NSSearchField(), textView: NSTextView(), doCommandBy: #selector(NSResponder.deleteBackward(_:)))
        #expect(!handled)
    }
}
