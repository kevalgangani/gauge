import Foundation
import GaugeTestSupport
import SwiftUI
import Testing

@testable import ClockFeature

/// Pins the calendar: its buttons, its height and when it is built again.
@Suite(.survivesRunLoopStops) @MainActor struct ClockCalendarViewTests {
    private let english = Locale(identifier: "en_US")

    private func height(_ view: some View) throws -> Int {
        try #require(ViewRenderer.image(of: view.frame(width: 292), width: 292, isDark: false)).pixelsHigh
    }

    private func calendarTile(_ model: ClockModel, _ calendar: Calendar) -> ClockCalendarTile {
        ClockCalendarTile(model: model, calendar: calendar, locale: english, today: calendar.startOfDay(for: model.now))
    }

    private func model(_ year: Int, _ month: Int, _ day: Int) throws -> ClockModel {
        let now = try ClockFixtures.date(year, month, day, 12, in: ClockFixtures.zone("GMT"))
        return ClockModel { now }
    }

    @Test func theArrowsStepThroughTheMonthsAndTodayReturns() async throws {
        let calendar = ClockFixtures.calendar(try ClockFixtures.zone("GMT"))
        let model = try model(2026, 12, 23)
        let view = HostedView(calendarTile(model, calendar), width: 292)
        func month() async throws -> String {
            try await view.elements().first { $0.role == "AXHeading" }?.label ?? ""
        }
        func press(_ label: String) async throws -> String {
            let before = try await month()
            let button = try await view.elements().first { $0.role == "AXButton" && $0.label == label }
            try #require(button, "\(label)").press()
            // Each press leads to another month.
            _ = try await view.elements { $0.contains { $0.role == "AXHeading" && $0.label != before } }
            return try await month()
        }
        #expect(try await press("Next month") == "January 2027")
        #expect(try await press("Previous month") == "December 2026")
        #expect(try await press("Previous month") == "November 2026")
        #expect(try await press("Today") == "December 2026")
    }

    /// February 2026 takes four weeks, December five, August six.
    @Test func theCalendarIsAsTallForEveryMonth() throws {
        let calendar = ClockFixtures.calendar(try ClockFixtures.zone("GMT"))
        let heights = try [2, 12, 8].map { month in
            try height(calendarTile(model(2026, month, 10), calendar))
        }
        #expect(Set(heights).count == 1, "\(heights)")
    }

    /// A Chinese month's title is long.
    @Test func aLongMonthTitleStaysOnOneLine() throws {
        var chinese = Calendar(identifier: .chinese)
        chinese.timeZone = try ClockFixtures.zone("GMT")
        let gregorian = ClockFixtures.calendar(try ClockFixtures.zone("GMT"))
        let model = try model(2026, 12, 23)
        let long: Int = try height(calendarTile(model, chinese))
        let short: Int = try height(calendarTile(model, gregorian))
        #expect(long == short)
    }

    /// So a tick redraws it only when the day turns.
    @Test func theDropdownGivesTheCalendarTheDayAlone() throws {
        let harness = try ClockHarness()
        defer { harness.store.cleanUp() }
        let monitor = harness.monitor
        let dropdown = ClockDetailView(
            model: monitor.model, preferences: harness.preferences, place: monitor.place,
            customization: try #require(monitor.dropdownCustomization))
        let zone = monitor.place.timeZone
        func tile(_ day: Int, _ hour: Int, _ minute: Int) throws -> ClockCalendarTile {
            monitor.model.tickedAt = try ClockFixtures.date(2026, 12, day, hour, minute, in: zone)
            return dropdown.calendarTile
        }
        let before = try tile(23, 9, 41)
        #expect(try before == tile(23, 9, 42))
        #expect(try before != tile(24, 0, 0))
    }
}
