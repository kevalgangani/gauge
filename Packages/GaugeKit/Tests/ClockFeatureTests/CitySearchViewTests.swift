import AppKit
import Foundation
import GaugeTestSupport
import SwiftUI
import Testing

@testable import ClockFeature

/// The search popover, read, pressed and typed into.
@Suite(.serialized, .survivesRunLoopStops) @MainActor struct CitySearchViewTests {
    private static let search = CitySearch(
        locale: Locale(identifier: "en_US"),
        zoneTab: try? String(contentsOfFile: "/usr/share/zoneinfo/zone.tab", encoding: .utf8),
        now: Date(timeIntervalSince1970: 1_798_000_000))

    private func labels(_ view: HostedView) async throws -> [String] {
        try await view.elements().map(\.spoken)
    }

    private func popover(
        _ finder: CityFinder, _ harness: ClockHarness, announce: @escaping @MainActor (String) -> Void = { _ in },
        pick: @escaping (String) -> Void = { _ in }
    ) -> HostedView {
        var view = CitySearchView(
            finder: finder, model: harness.monitor.model, place: harness.monitor.place, pick: pick, close: {})
        view.announce = announce
        return HostedView(view, width: 390)
    }

    @Test func aResultSaysItsCityCountryZoneAndTime() async throws {
        let harness = try ClockHarness()
        defer { harness.store.cleanUp() }
        let finder = CityFinder()
        finder.search = Self.search
        finder.query = "united states"
        finder.added = ["America/Chicago"]
        var picked: [String] = []
        let view = popover(finder, harness, pick: { picked.append($0) })
        let elements = try await view.elements()
        let said = elements.map(\.spoken).joined(separator: "|")
        for part in ["New York", "United States", "Eastern Time", "Honolulu", "Added", "More cities"] {
            #expect(said.contains(part), "\(part): \(said)")
        }
        let denver = try #require(elements.first { $0.isButton && $0.spoken.contains("Denver") })
        denver.press()
        #expect(picked == ["America/Denver"])
        #expect(try #require(elements.first { $0.isButton && $0.spoken.contains("Chicago") }).isEnabled == false)
    }

    /// "Chatham Time" and "New Zealand Time" only repeat what the line says already.
    @Test func aZonesNameIsLeftOutWhereItRepeatsThePlace() async throws {
        let harness = try ClockHarness()
        defer { harness.store.cleanUp() }
        let finder = CityFinder()
        finder.search = Self.search
        finder.query = "new z"
        let said = try await labels(popover(finder, harness)).joined(separator: "|")
        #expect(said.contains("New Zealand"), "\(said)")
        #expect(!said.contains("New Zealand Time"), "\(said)")
        #expect(!said.contains("Chatham Time"), "\(said)")
    }

    /// A long zone name is cut off in its line, so the whole line is the pointer's help tag. VoiceOver
    /// has the whole line in the result's name already, and mustn't read it again as the help.
    @Test func aResultsLineIsReadOnce() async throws {
        let harness = try ClockHarness()
        defer { harness.store.cleanUp() }
        let finder = CityFinder()
        finder.search = Self.search
        finder.query = "honolulu"
        let row = try #require(
            try await popover(finder, harness).elements().first { $0.isButton && $0.spoken.contains("Honolulu") })
        #expect(row.spoken.contains("United States, Hawaii-Aleutian Standard Time"), "\(row.spoken)")
        #expect(row.help.isEmpty, "\(row.help)")
    }

    @Test func aSpinnerStandsWhereNothingIsReadYet() async throws {
        let harness = try ClockHarness()
        defer { harness.store.cleanUp() }
        let finder = CityFinder()
        #expect(finder.isStillLoading)
        let loading = try await labels(popover(finder, harness))
        #expect(loading.contains { $0.hasPrefix("Loading") }, "\(loading)")
        finder.search = Self.search
        #expect(!finder.isStillLoading)
        let read = try await labels(popover(finder, harness))
        #expect(!read.contains { $0.hasPrefix("Loading") }, "\(read)")
    }

    private func field(in view: HostedView) async throws -> (NSSearchField, any NSSearchFieldDelegate) {
        _ = try await view.elements()
        func find(in view: NSView) -> NSSearchField? {
            view as? NSSearchField ?? view.subviews.lazy.compactMap(find).first
        }
        let field = try #require(view.window.contentView.flatMap(find))
        return (field, try #require(field.delegate as? any NSSearchFieldDelegate))
    }

    private func type(_ command: Selector, in view: HostedView) async throws {
        let (field, delegate) = try await field(in: view)
        #expect(delegate.control?(field, textView: NSTextView(), doCommandBy: command) == true)
    }

    @Test func returnPicksTheChosenResult() async throws {
        let harness = try ClockHarness()
        defer { harness.store.cleanUp() }
        let finder = CityFinder()
        finder.search = Self.search
        finder.query = "new z"
        var picked: [String] = []
        let view = popover(finder, harness, pick: { picked.append($0) })
        try await type(#selector(NSResponder.moveDown(_:)), in: view)
        try await type(#selector(NSResponder.insertNewline(_:)), in: view)
        #expect(picked == ["Pacific/Chatham"])
    }

    /// The focus stays in the field, so VoiceOver has to be told.
    @Test func whatTheArrowsChooseIsAnnounced() async throws {
        let harness = try ClockHarness()
        defer { harness.store.cleanUp() }
        let finder = CityFinder()
        finder.search = Self.search
        finder.query = "new z"
        var said: [String] = []
        let view = popover(finder, harness, announce: { said.append($0) })
        try await type(#selector(NSResponder.moveDown(_:)), in: view)
        // At the end of the list nothing changes, so nothing is said.
        try await type(#selector(NSResponder.moveDown(_:)), in: view)
        #expect(said == ["Chatham Islands, New Zealand"])
        said = []
        finder.query = "San Francisco"
        _ = try await view.elements()
        #expect(said == ["No city found. Try the country or a time zone name."])
    }

    @Test func anEmptySearchSaysWhatToTry() async throws {
        let harness = try ClockHarness()
        defer { harness.store.cleanUp() }
        let finder = CityFinder()
        finder.search = Self.search
        finder.query = "San Francisco"
        let said = try await labels(popover(finder, harness))
        #expect(said.contains("No city found. Try the country or a time zone name."), "\(said)")
    }
}
