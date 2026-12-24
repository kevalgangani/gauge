import GaugeCore
import Testing

@Suite struct FailureCounterTests {
    private struct Failure: Error {}

    @Test func theLastValueStaysForTwoFailedReads() {
        var counter = FailureCounter()
        #expect(counter.failure(Failure(), hasValue: false) == .unavailable)
        #expect(counter.success() == .ok)
        #expect(counter.failure(Failure(), hasValue: true) == .stale)
        #expect(counter.failure(Failure(), hasValue: true) == .stale)
        #expect(counter.failure(Failure(), hasValue: true) == .unavailable)
        #expect(counter.success() == .ok)
        #expect(counter.failure(Failure(), hasValue: true) == .stale)
    }

    @Test func aPauseStartsTheCountAgain() {
        var counter = FailureCounter(category: "test", subject: "Test")
        for _ in 0..<2 { #expect(counter.failure(Failure(), hasValue: true) == .stale) }
        counter.reset()
        for _ in 0..<2 { #expect(counter.failure(Failure(), hasValue: true) == .stale) }
        #expect(counter.failure(Failure(), hasValue: true) == .unavailable)
    }

    /// A sample that takes a second gives up sooner.
    @Test func theLimitCanBeAnother() {
        var counter = FailureCounter(limit: 2)
        #expect(counter.failure(Failure(), hasValue: true) == .stale)
        #expect(counter.failure(Failure(), hasValue: true) == .unavailable)
    }

    /// An old number must not come back after a dash, whatever happened meanwhile.
    @Test func onlyAGoodReadEndsUnavailable() {
        var counter = FailureCounter()
        for _ in 0..<3 { _ = counter.failure(Failure(), hasValue: true) }
        counter.reset()
        #expect(counter.failure(Failure(), hasValue: true) == .unavailable)
        #expect(counter.success() == .ok)
        #expect(counter.failure(Failure(), hasValue: true) == .stale)
    }
}
