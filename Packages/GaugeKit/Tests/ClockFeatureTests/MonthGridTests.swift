import Foundation
import Testing

@testable import ClockFeature

@Suite struct MonthGridTests {
    private func grid(
        _ year: Int, _ month: Int, firstWeekday: Int = 1, zone identifier: String = "America/Los_Angeles"
    ) throws -> (days: [MonthDay], calendar: Calendar) {
        let zone = try ClockFixtures.zone(identifier)
        let calendar = ClockFixtures.calendar(zone, firstWeekday: firstWeekday)
        let days = MonthGrid.days(
            of: try ClockFixtures.date(year, month, 15, in: zone),
            today: try ClockFixtures.date(2026, 12, 23, 9, 41, in: zone), calendar: calendar)
        return (days, calendar)
    }

    private func dayNumbers(_ days: [MonthDay], _ calendar: Calendar) -> [Int] {
        days.map { calendar.component(.day, from: $0.date) }
    }

    @Test func decemberFromSundayRunsFromNovember29ToJanuary2() throws {
        let (days, calendar) = try grid(2026, 12)
        let numbers = dayNumbers(days, calendar)
        #expect(days.count == 35)
        #expect(numbers.first == 29)
        #expect(numbers.last == 2)
        #expect(days.filter(\.isInMonth).count == 31)
        #expect(days.prefix(2).allSatisfy { !$0.isInMonth })
        #expect(days.suffix(2).allSatisfy { !$0.isInMonth })
    }

    @Test func decemberFromMondayStartsOnNovember30() throws {
        let (days, calendar) = try grid(2026, 12, firstWeekday: 2)
        #expect(days.count == 35)
        #expect(dayNumbers(days, calendar).first == 30)
        #expect(dayNumbers(days, calendar).last == 3)
    }

    @Test func onlyTodayIsMarked() throws {
        let (days, calendar) = try grid(2026, 12)
        let today = days.filter(\.isToday)
        #expect(today.count == 1)
        #expect(dayNumbers(today, calendar) == [23])
        #expect(try grid(2027, 3).days.allSatisfy { !$0.isToday })
    }

    @Test func aMonthOfExactlyFourWeeksHasNoSpareRow() throws {
        #expect(try grid(2026, 2).days.count == 28)
    }

    @Test func aMonthNeedingSixWeeksHasThem() throws {
        #expect(try grid(2026, 8).days.count == 42)
    }

    /// Havana's clocks go forward at midnight, so one March day has no 00:00.
    @Test func daysStayInOrderWhenMidnightIsSkipped() throws {
        let (days, calendar) = try grid(2026, 3, zone: "America/Havana")
        #expect(dayNumbers(days.filter(\.isInMonth), calendar) == Array(1...31))
        #expect(Set(days.map(\.id)).count == days.count)
    }

    @Test func weekdaySymbolsStartWithTheFirstWeekday() throws {
        let zone = try ClockFixtures.zone("GMT")
        #expect(
            MonthGrid.weekdaySymbols(calendar: ClockFixtures.calendar(zone)) == ["S", "M", "T", "W", "T", "F", "S"])
        #expect(
            MonthGrid.weekdaySymbols(calendar: ClockFixtures.calendar(zone, firstWeekday: 2))
                == ["M", "T", "W", "T", "F", "S", "S"])
    }
}
