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
        #expect(KeepAwakeRing.parts(test.model) == [RingPart(fraction: 1, color: KeepAwakeRing.color)])
        test.clock.advance(by: .minutes(18))
        #expect(KeepAwakeRing.parts(test.model) == [RingPart(fraction: 0.7, color: KeepAwakeRing.color)])
        test.model.turnOn(.untilTurnedOff)
        #expect(KeepAwakeRing.parts(test.model) == [RingPart(fraction: 1, color: KeepAwakeRing.color)])
        test.model.turnOff()
        #expect(KeepAwakeRing.parts(test.model).isEmpty)
    }

    @Test func theRingSaysTheTimeLeftOrWhetherItIsOn() throws {
        let test = try Harness()
        #expect(KeepAwakeRing.value(test.model) == "Off")
        test.model.turnOn(.oneHour)
        #expect(KeepAwakeRing.value(test.model) == "1:00")
        test.clock.advance(by: .minutes(18))
        #expect(KeepAwakeRing.value(test.model) == "42 min")
        test.model.turnOn(.untilTurnedOff)
        #expect(KeepAwakeRing.value(test.model) == "On")
    }

    @Test func voiceOverHearsTheTimeLeftInWords() throws {
        let test = try Harness()
        #expect(KeepAwakeRing.spokenValue(test.model) == "Off")
        test.model.turnOn(.twoHours)
        test.clock.advance(by: .minutes(55))
        #expect(KeepAwakeRing.spokenValue(test.model) == "1 hour, 5 minutes left")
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

    /// The share of a 30-minute ring that `seconds` are.
    private func share(_ seconds: Double) -> [RingPart] {
        [RingPart(fraction: seconds / 1800, color: KeepAwakeRing.color)]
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
