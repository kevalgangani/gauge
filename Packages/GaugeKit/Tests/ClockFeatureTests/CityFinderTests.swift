import AppKit
import Foundation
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
