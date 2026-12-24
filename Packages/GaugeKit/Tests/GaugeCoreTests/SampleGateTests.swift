import Testing

@testable import GaugeCore

/// Pins that samples run one at a time, and that ones asked for meanwhile run once after.
struct SampleGateTests {
    @Test func aSecondSampleWaitsAndRunsOnceAfterTheFirst() {
        var gate = SampleGate()
        let steps = [gate.enter(), gate.enter(), gate.enter(), gate.leave(), gate.leave(), gate.enter()]
        // Asked for twice meanwhile: one more run, then the gate opens.
        #expect(steps == [true, false, false, true, false, true])
    }

    /// Dropping one changes nothing about whose turn it is.
    @Test func aDroppedSampleStillHasToLeave() {
        var gate = SampleGate()
        var steps = [gate.enter()]
        let drops = gate.drops
        gate.drop()
        #expect(gate.drops != drops)
        steps += [gate.enter(), gate.leave(), gate.leave(), gate.enter()]
        #expect(steps == [true, false, true, false, true])
    }

    @Test func aLoneSampleOpensTheGate() {
        var gate = SampleGate()
        let steps = [gate.enter(), gate.leave(), gate.enter()]
        #expect(steps == [true, false, true])
    }
}
