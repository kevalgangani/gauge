import Testing

@testable import BatteryFeature

@Suite struct RecentAverageTests {
    private let start = ContinuousClock.now

    @Test func noReadingHasNoAverage() {
        #expect(RecentAverage(window: .seconds(5)).value == nil)
    }

    @Test func readingsCountForLessThanTheWindow() {
        var average = RecentAverage(window: .seconds(5))
        average.add(10, at: start)
        #expect(average.value == 10)
        average.add(20, at: start + .seconds(4))
        #expect(average.value == 15)
        average.add(40, at: start + .seconds(5))
        #expect(average.value == 30)
    }

    @Test func aReadingAfterAPauseStandsAlone() {
        var average = RecentAverage(window: .seconds(5))
        average.add(60, at: start)
        average.add(9, at: start + .seconds(600))
        #expect(average.value == 9)
    }

    @Test func aMissingReadingForgetsTheOthers() {
        var average = RecentAverage(window: .seconds(5))
        average.add(10, at: start)
        average.add(nil, at: start + .seconds(1))
        #expect(average.value == nil)
        average.add(20, at: start + .seconds(2))
        #expect(average.value == 20)
    }
}
