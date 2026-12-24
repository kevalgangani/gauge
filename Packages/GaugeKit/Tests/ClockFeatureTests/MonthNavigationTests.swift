import Foundation
import Testing

@testable import ClockFeature

@Suite struct MonthNavigationTests {
    private let english = Locale(identifier: "en_US")

    private func calendar() throws -> Calendar {
        ClockFixtures.calendar(try ClockFixtures.zone("America/Los_Angeles"))
    }

    private func date(_ year: Int, _ month: Int, _ day: Int) throws -> Date {
        try ClockFixtures.date(year, month, day, 9, 41, in: try ClockFixtures.zone("America/Los_Angeles"))
    }

    private func title(_ navigation: MonthNavigation, today: Date) throws -> String {
        navigation.title(today: today, calendar: try calendar(), locale: english)
    }

    @Test func itShowsTodaysMonthUntilAsked() throws {
        let navigation = MonthNavigation()
        #expect(navigation.isCurrent(today: try date(2026, 12, 23), calendar: try calendar()))
        #expect(try title(navigation, today: try date(2026, 12, 23)) == "December 2026")
        // Left alone past midnight, it follows today into the next month.
        #expect(try title(navigation, today: try date(2027, 1, 1)) == "January 2027")
    }

    @Test func nextAndPreviousStepOverTheYearsEnd() throws {
        var navigation = MonthNavigation()
        let today = try date(2026, 12, 23)
        navigation.step(by: 1, today: today, calendar: try calendar())
        #expect(try title(navigation, today: today) == "January 2027")
        #expect(!navigation.isCurrent(today: today, calendar: try calendar()))
        navigation.step(by: -1, today: today, calendar: try calendar())
        #expect(navigation.isCurrent(today: today, calendar: try calendar()))
        navigation.step(by: -12, today: today, calendar: try calendar())
        #expect(try title(navigation, today: today) == "December 2025")
    }

    /// From the 31st, a shorter month is not skipped.
    @Test func steppingFromTheEndOfAMonthSkipsNone() throws {
        var navigation = MonthNavigation()
        let today = try date(2027, 1, 31)
        navigation.step(by: 1, today: today, calendar: try calendar())
        #expect(try title(navigation, today: today) == "February 2027")
    }

    @Test func aBrowsedMonthStaysWhenTheDayChanges() throws {
        var navigation = MonthNavigation()
        navigation.step(by: 2, today: try date(2026, 12, 31), calendar: try calendar())
        #expect(try title(navigation, today: try date(2027, 1, 1)) == "February 2027")
    }

    @Test func todayReturnsToTheCurrentMonth() throws {
        var navigation = MonthNavigation()
        let today = try date(2026, 12, 23)
        navigation.step(by: 5, today: today, calendar: try calendar())
        navigation.showToday()
        #expect(navigation.isCurrent(today: today, calendar: try calendar()))
        #expect(try title(navigation, today: today) == "December 2026")
    }

    /// Browsing to next month, then the month turning, leaves the calendar on today's.
    @Test func aMonthThatHasBecomeTodaysIsCurrent() throws {
        let zone = try ClockFixtures.zone("GMT")
        let calendar = ClockFixtures.calendar(zone)
        var navigation = MonthNavigation()
        navigation.step(by: 1, today: try ClockFixtures.date(2026, 12, 31, in: zone), calendar: calendar)
        let next = try ClockFixtures.date(2027, 1, 1, in: zone)
        #expect(navigation.isCurrent(today: next, calendar: calendar))
    }
}
