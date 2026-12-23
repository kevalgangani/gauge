import SystemKit
import Testing

@testable import BatteryFeature

@Suite struct EnergyCalculatorTests {
    private func power(
        from earlier: [ProcessEnergy], to later: [ProcessEnergy], seconds: Double = 2
    ) -> [ProcessSample<Double>] {
        processPower(from: earlier, to: later, elapsed: .seconds(seconds))
    }

    @Test func isTheEnergyUsedOverTheTimePassed() {
        let samples = power(
            from: [energy(1, joules: 100), energy(2, joules: 7)],
            to: [
                energy(1, joules: 110), energy(2, joules: 7.5),
            ])
        #expect(
            samples == [
                ProcessSample(pid: 1, name: "p1", value: 5), ProcessSample(pid: 2, name: "p2", value: 0.25),
            ])
    }

    /// Its counter holds what it used since it started, an hour ago for all this reading knows.
    @Test func aNewProcessIsNotListedYet() {
        #expect(power(from: [], to: [energy(1, joules: 500)]).isEmpty)
        #expect(power(from: [energy(2, joules: 1)], to: [energy(1, joules: 500)]).isEmpty)
    }

    @Test func aProcessThatExitedIsGone() {
        #expect(power(from: [energy(1, joules: 500)], to: []).isEmpty)
    }

    /// The new process given the pid has its own counter, higher or lower than the old one's.
    @Test(arguments: [1.0, 500, 9_000]) func aReusedPidIsANewProcess(joules: Double) {
        let samples = power(
            from: [energy(1, startedAt: 10, joules: 500)], to: [energy(1, startedAt: 20, joules: joules)])
        #expect(samples.isEmpty)
    }

    /// Unsigned, the difference would be enormous.
    @Test func aCounterThatWentBackIsSkipped() {
        #expect(power(from: [energy(1, joules: 500)], to: [energy(1, joules: 499)]).isEmpty)
    }

    @Test func aProcessThatUsedNothingIsLeftOut() {
        #expect(power(from: [energy(1, joules: 500)], to: [energy(1, joules: 500)]).isEmpty)
    }

    @Test(arguments: [0.0, -1]) func noTimePassedGivesNothing(seconds: Double) {
        #expect(power(from: [energy(1, joules: 1)], to: [energy(1, joules: 2)], seconds: seconds).isEmpty)
    }

    @Test func aPidListedTwiceDoesNotCrash() {
        let twice = [energy(1, joules: 1), energy(1, joules: 1)]
        #expect(power(from: twice, to: [energy(1, joules: 3)]).map(\.value) == [1])
    }
}
