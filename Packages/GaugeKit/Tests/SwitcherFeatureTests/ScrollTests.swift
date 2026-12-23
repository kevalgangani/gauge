import Testing

@testable import SwitcherFeature

/// Scrolling, by wheel and by trackpad.
struct ScrollTests {
    /// The steps made by trackpad movements of `distances` points, 10 ms apart, starting at `time`.
    private func steps(
        _ distances: [Double], in stepper: inout ScrollStepper, at time: Double = 0, phase: ScrollEvent.Phase = .moved
    ) -> [Int] {
        distances.enumerated().map { place, distance in
            stepper.step(
                for: ScrollEvent(vertical: -distance, phase: phase, time: time + Double(place) * 0.01))
        }
        .filter { $0 != 0 }
    }

    @Test func aNotchIsAnEntryAlongEitherAxis() {
        var stepper = ScrollStepper()
        #expect(stepper.step(for: ScrollEvent(vertical: -1, isContinuous: false)) == 1)
        #expect(stepper.step(for: ScrollEvent(vertical: -40, isContinuous: false)) == 1)
        #expect(stepper.step(for: ScrollEvent(vertical: 3, isContinuous: false)) == -1)
        #expect(stepper.step(for: ScrollEvent(horizontal: -2, isContinuous: false)) == 1)
        #expect(stepper.step(for: ScrollEvent(isContinuous: false)) == 0)
    }

    @Test func oneMovementIsOneEntryHoweverFar() {
        var stepper = ScrollStepper()
        #expect(steps(Array(repeating: 12, count: 60), in: &stepper) == [1])
    }

    @Test func aRestingFingerDoesNothing() {
        var stepper = ScrollStepper()
        #expect(steps([1, 0, 2, -1, 1, 3, -2, 1, 0, 1], in: &stepper).isEmpty)
    }

    @Test func aPauseAReversalAndANewGestureStartAfresh() {
        var stepper = ScrollStepper()
        #expect(steps([10, 10, 10], in: &stepper) == [1])
        #expect(steps([10, 10, 10], in: &stepper, at: 1) == [1])
        #expect(steps([-10, -10, -10, 10, 10], in: &stepper, at: 1.03) == [-1, 1])
        #expect(steps([0], in: &stepper, at: 1.09, phase: .began).isEmpty)
        #expect(steps([10, 10], in: &stepper, at: 1.1) == [1])
    }

    @Test func momentumIsIgnored() {
        var stepper = ScrollStepper()
        #expect(steps([10, 10], in: &stepper) == [1])
        let rolling = (0..<50).map { stepper.step(for: ScrollEvent(vertical: 30, momentum: .moved, time: Double($0))) }
        #expect(rolling.allSatisfy { $0 == 0 })
    }

    @Test func nothingBehindScrollsWhileOpenNorFromTheSameMovementAfterwards() {
        var router = ScrollRouter()
        #expect(!router.isWatching && router.decide(ScrollEvent(vertical: 5, phase: .moved)) == KeyRouter.Decision())
        router.open(session: 4)
        #expect(router.isWatching)
        #expect(router.decide(ScrollEvent(phase: .began)).isWithheld)
        let moved = router.decide(ScrollEvent(vertical: -30, phase: .moved, time: 0.01))
        #expect(moved == KeyRouter.Decision(isWithheld: true, signals: [.scroll(forward: true, session: 4)]))
        router.close()
        #expect(router.isWatching)
        for event in [
            ScrollEvent(vertical: -9, phase: .moved), ScrollEvent(phase: .ended),
            ScrollEvent(vertical: -9, momentum: .began), ScrollEvent(vertical: -9, momentum: .moved),
            ScrollEvent(momentum: .ended),
        ] {
            #expect(router.decide(event) == KeyRouter.Decision(isWithheld: true))
        }
        #expect(!router.isWatching)
    }

    @Test func aNewMovementAfterwardsScrollsAgain() {
        var router = ScrollRouter()
        router.open(session: 1)
        _ = router.decide(ScrollEvent(phase: .began))
        router.close()
        #expect(!router.decide(ScrollEvent(phase: .began)).isWithheld)
        #expect(!router.isWatching)
        router.open(session: 2)
        _ = router.decide(ScrollEvent(vertical: 1, isContinuous: false))
        router.close()
        #expect(!router.isWatching)
    }
}
