import Foundation
import GaugeUI
import Testing

@testable import KeepAwakeFeature

/// Pins what the dropdown shows: the ring, the line under it and the times to choose from.
@MainActor @Suite struct KeepAwakeDropdownTests {
    @Test func theTimesAreNamedAsChoices() {
        let titles = KeepAwakeDuration.allCases.map { String(localized: KeepAwakeText.title($0)) }
        #expect(titles == ["30 Minutes", "1 Hour", "2 Hours", "5 Hours", "Until I Turn It Off"])
    }

    @Test func theRingIsTheShareOfTheTimeLeft() throws {
        let test = try Harness()
        #expect(KeepAwakeRing.parts(test.model).isEmpty)
        test.model.turnOn(.oneHour)
        #expect(KeepAwakeRing.parts(test.model) == [RingPart(fraction: 1, color: GaugeColor.keepAwake)])
        test.clock.advance(by: .minutes(18))
        #expect(KeepAwakeRing.parts(test.model) == [RingPart(fraction: 0.7, color: GaugeColor.keepAwake)])
        test.model.turnOn(.untilTurnedOff)
        #expect(KeepAwakeRing.parts(test.model) == [RingPart(fraction: 1, color: GaugeColor.keepAwake)])
        test.model.turnOff()
        #expect(KeepAwakeRing.parts(test.model).isEmpty)
    }

    /// The ring's number and unit after `duration` was chosen and `minutes` have passed.
    private func ring(_ duration: KeepAwakeDuration, after minutes: Int) throws -> [String?] {
        let test = try Harness()
        test.model.turnOn(duration)
        test.clock.advance(by: .minutes(minutes))
        let reading = KeepAwakeRing.reading(test.model)
        return [reading.value, reading.unit]
    }

    @Test func underAnHourTheRingShowsMinutes() throws {
        #expect(try ring(.oneHour, after: 18) == ["42", "min"])
        #expect(try ring(.thirtyMinutes, after: 29) == ["1", "min"])
    }

    @Test func onTheFullHourTheRingCountsHours() throws {
        #expect(try ring(.oneHour, after: 0) == ["1", "hour"])
        #expect(try ring(.fiveHours, after: 0) == ["5", "hours"])
    }

    @Test func betweenFullHoursTheRingShowsHoursAndMinutes() throws {
        #expect(try ring(.twoHours, after: 59) == ["1:01", "hours"])
        #expect(try ring(.fiveHours, after: 20) == ["4:40", "hours"])
    }

    @Test func onAndOffHaveNoUnit() throws {
        let test = try Harness()
        #expect(KeepAwakeRing.reading(test.model) == KeepAwakeRing.Reading(value: "Off", unit: nil))
        test.model.turnOn(.untilTurnedOff)
        #expect(KeepAwakeRing.reading(test.model) == KeepAwakeRing.Reading(value: "On", unit: nil))
    }

    /// The ring is called "Time left", so its value doesn't say "left" again.
    @Test func voiceOverHearsTheTimeLeftInWords() throws {
        let test = try Harness()
        #expect(KeepAwakeRing.spokenValue(test.model) == "Off")
        test.model.turnOn(.fiveHours)
        test.clock.advance(by: .minutes(20))
        #expect(KeepAwakeRing.spokenValue(test.model) == "4 hours, 40 minutes")
    }

    @Test func theLineUnderTheRingSaysWhenItEnds() throws {
        let test = try Harness()
        let english = Locale(identifier: "en_US")
        let utc = try #require(TimeZone(identifier: "UTC"))
        let caption = { KeepAwakeRing.caption(test.model, locale: english, timeZone: utc) }
        #expect(caption() == nil)
        // The fake clock starts at 9:23 AM.
        test.model.turnOn(.oneHour)
        #expect(caption() == "Awake until 10:23\u{202F}AM")
        test.clock.advance(by: .minutes(18))
        #expect(caption() == "Awake until 10:23\u{202F}AM")
        test.model.turnOn(.untilTurnedOff)
        #expect(caption() == "Awake until you turn it off")
    }

    /// The two clocks aren't read at one moment, so an hour from 9:23 can come out a hair before 10:23,
    /// which would be shown as 10:22.
    @Test(arguments: [-0.0004, 0, 0.0004]) func theEndIsOnAWholeSecond(offset: TimeInterval) throws {
        let test = try Harness()
        test.clock.dateOffset = offset
        test.model.turnOn(.oneHour)
        #expect(test.model.endDate == Date(timeIntervalSince1970: (10 * 60 + 23) * 60))
    }

    /// The share of a 30-minute ring that `seconds` are.
    private func share(_ seconds: Double) -> [RingPart] {
        [RingPart(fraction: seconds / 1800, color: GaugeColor.keepAwake)]
    }

    @Test func inTheLastMinuteTheRingMovesEachSecondWhileTheDropdownIsOpen() throws {
        let test = try Harness()
        test.model.turnOn(.thirtyMinutes)
        test.monitor.detailDidOpen()
        test.clock.advance(by: .seconds(28 * 60 + 30))
        #expect(KeepAwakeRing.parts(test.model) == share(120))
        let runs = test.clock.runCount
        test.clock.advance(by: .seconds(30 + 20))
        #expect(KeepAwakeRing.parts(test.model) == share(40))
        // One at the minute, then one a second.
        #expect(test.clock.runCount - runs == 21)
        #expect(test.model.timeLeft == .minutes(1))
        test.clock.advance(by: .seconds(40))
        #expect(!test.model.isOn)
        #expect(test.isIdle)
    }

    /// The live preview in Settings is a second view of the dropdown.
    @Test func itCountsSecondsUntilTheLastViewCloses() throws {
        let test = try Harness()
        test.model.turnOn(.thirtyMinutes)
        test.monitor.detailDidOpen()
        test.monitor.detailDidOpen()
        test.clock.advance(by: .seconds(29 * 60))
        test.monitor.detailDidClose()
        test.clock.advance(by: .seconds(10))
        #expect(KeepAwakeRing.parts(test.model) == share(50))
        test.monitor.detailDidClose()
        let runs = test.clock.runCount
        test.clock.advance(by: .seconds(30))
        #expect(test.clock.runCount == runs)
        #expect(KeepAwakeRing.parts(test.model) == share(60))
    }

    @Test func closedItNeverCountsSeconds() throws {
        let test = try Harness()
        test.model.turnOn(.thirtyMinutes)
        test.clock.advance(by: .seconds(29 * 60))
        let runs = test.clock.runCount
        test.clock.advance(by: .seconds(59))
        #expect(test.clock.runCount == runs)
    }
}
