import Foundation
import Testing

@testable import SystemKit

struct PeakLimiterTests {
    private let delay = PeakLimiter.lookahead
    private let ceiling = PeakLimiter.ceiling

    /// Runs one channel through `limiter`.
    private func run(_ input: [Float], through limiter: PeakLimiter) -> [Float] {
        input.map { sample in
            var frame = sample
            limiter.process(&frame, channels: 1)
            return frame
        }
    }

    private func mono(rate: Double = 48000) -> PeakLimiter {
        PeakLimiter(maximumChannels: 1, sampleRate: rate)
    }

    private func sine(_ frequency: Double, level: Float, frames: Int, rate: Double = 48000) -> [Float] {
        (0..<frames).map { level * Float(sin(2 * .pi * frequency * Double($0) / rate)) }
    }

    /// How many frames after a 12 dB peak the gain is back to 1.
    private func recoveryFrames(rate: Double) -> Int? {
        var input = [Float](repeating: 0.1, count: Int(rate))
        input[0] = ceiling * 4
        let output = run(input, through: mono(rate: rate)).dropFirst(delay + 1)
        return output.firstIndex(of: 0.1).map { $0 - delay }
    }

    @Test func audioUnderTheCeilingComesOutBitForBitLate() {
        let input = sine(997, level: ceiling, frames: 5000) + [ceiling, -ceiling, .leastNonzeroMagnitude, 0]
        let output = run(input + [Float](repeating: 0, count: delay), through: mono())
        #expect(output.prefix(delay).allSatisfy { $0 == 0 })
        #expect(output.dropFirst(delay).map(\.bitPattern) == input.map(\.bitPattern))
    }

    @Test func silenceStaysSilent() {
        #expect(run([Float](repeating: 0, count: 2000), through: mono()).allSatisfy { $0 == 0 })
    }

    @Test func aLonePeakComesOutAtTheCeilingAndLeavesTheRestAlone() {
        var input = sine(440, level: 0.2, frames: 48000)
        input[6000] = -3
        let output = run(input, through: mono())
        #expect(output.allSatisfy { abs($0) <= ceiling })
        #expect(abs(output[6000 + delay] + ceiling) < 0.0001)
        // Nothing changes until the look-ahead reaches the peak, and all of it is undone after.
        #expect(Array(output[delay..<6000]) == Array(input[0..<(6000 - delay)]))
        #expect(Array(output[30000...]) == Array(input[(30000 - delay)..<(48000 - delay)]))
    }

    @Test func aSustainedBoostHoldsTheGainStill() {
        // A bass note: a gain that rose between its peaks would bend the wave.
        let input = sine(41.2, level: 3.2, frames: 48000)
        let output = run(input, through: mono())
        #expect(output.allSatisfy { abs($0) <= ceiling })
        let gains = (24000..<48000).compactMap { index -> Float? in
            let sample = input[index - delay]
            return abs(sample) > 0.5 ? output[index] / sample : nil
        }
        let lowest = gains.min() ?? 0
        let highest = gains.max() ?? 1
        #expect(abs(lowest - ceiling / 3.2) < 0.001)
        #expect(highest / lowest < 1.001)
    }

    @Test func closePeaksOfAnyHeightAllStayUnderTheCeiling() {
        var random = SplitMix(state: 7)
        var input = sine(300, level: 0.5, frames: 60000)
        var index = 0
        while index < input.count {
            input[index] = Float(random.next() % 1600) / 100 * (random.next() % 2 == 0 ? 1 : -1)
            index += 1 + Int(random.next() % UInt64(delay * 2))
        }
        let output = run(input, through: mono())
        #expect(output.allSatisfy { abs($0) <= ceiling })
        #expect(output.contains { abs($0) > 0.9 })
    }

    @Test func theGainMovesWithoutSteps() {
        var input = [Float](repeating: 0.2, count: 40000)
        input[5000] = ceiling * 4
        let output = run(input, through: mono())
        let gains = output.enumerated().dropFirst(delay).filter { $0.offset != 5000 + delay }.map { $0.element / 0.2 }
        // Spread over the look-ahead, a 12 dB fall changes by 1/64 of its size a frame at most.
        #expect(zip(gains, gains.dropFirst()).allSatisfy { abs($1 - $0) <= 0.75 / 64 + 0.0001 })
        #expect(abs((gains.min() ?? 0) - 0.25) < 0.0001)
    }

    @Test func aQuietPassageGetsItsFullBoostBackWithinHalfASecond() throws {
        let frames = try #require(recoveryFrames(rate: 48000))
        // The gain is held first, so the climb isn't heard as the loud sound ends.
        #expect(frames > 48000 / 40)
        #expect(frames < 48000 / 2)
    }

    @Test func theRecoveryTakesAsLongAtAnySampleRate() throws {
        let reference = try Double(#require(recoveryFrames(rate: 48000))) / 48000
        for rate in [16000, 44100, 96000, 192_000] {
            let time = try Double(#require(recoveryFrames(rate: Double(rate)))) / Double(rate)
            #expect(abs(time - reference) < 0.02)
        }
    }

    @Test func aNewSampleRateKeepsTheAudioOnItsWay() {
        let limiter = mono(rate: 44100)
        _ = run([0.1, 0.2, 0.3], through: limiter)
        limiter.setSampleRate(96000)
        let output = run([Float](repeating: 0, count: delay), through: limiter)
        #expect(Array(output.suffix(3)) == [0.1, 0.2, 0.3])
    }

    @Test(arguments: [0, -1, .nan, .infinity, 1, 1e300]) func anOddSampleRateStillLimits(rate: Double) {
        let output = run([0.5, 3, -3, 0.5] + [Float](repeating: 0, count: 400), through: mono(rate: rate))
        #expect(output.allSatisfy { abs($0) <= ceiling })
        #expect(output.contains { abs($0) > 0.9 })
    }

    @Test func resetForgetsTheAudioAndTheGain() {
        let limiter = mono()
        _ = run([Float](repeating: 3, count: 300), through: limiter)
        limiter.reset()
        let output = run([Float](repeating: 0.4, count: delay + 10), through: limiter)
        #expect(output.prefix(delay).allSatisfy { $0 == 0 })
        #expect(output.suffix(10).allSatisfy { $0 == 0.4 })
    }

    @Test func aSampleThatIsNotANumberBecomesSilence() {
        var input = [Float](repeating: 0.5, count: 600)
        input[100] = .nan
        input[200] = .infinity
        input[300] = -.infinity
        let output = run(input, through: mono()).dropFirst(delay)
        for (index, sample) in output.enumerated() {
            #expect(sample == ([100, 200, 300].contains(index) ? 0 : 0.5))
        }
    }

    @Test func aGlitchIsCutOffAndDoesNotMuteTheAppForLong() {
        var input = [Float](repeating: 0.5, count: 96000)
        input[100] = .greatestFiniteMagnitude
        let output = run(input, through: mono())
        #expect(output.allSatisfy { abs($0) <= ceiling })
        #expect(output.suffix(24000).allSatisfy { $0 == 0.5 })
    }

    @Test func aPeakTurnsEveryChannelDownAlike() {
        let limiter = PeakLimiter(maximumChannels: 3, sampleRate: 48000)
        for index in 0..<4000 {
            var frame: [Float] = [index == 1000 ? 3 : 0.4, -0.2, 0.1]
            limiter.process(&frame, channels: 3)
            guard index >= delay, index != 1000 + delay else { continue }
            #expect(abs(frame[0] + 2 * frame[1]) < 0.000001)
            #expect(abs(frame[0] - 4 * frame[2]) < 0.000001)
        }
    }

    @Test func channelsPastTheMaximumAreSilentAndDoNotTurnTheOthersDown() {
        let limiter = PeakLimiter(maximumChannels: 2, sampleRate: 48000)
        var frame: [Float] = []
        for _ in 0...delay {
            frame = [0.3, -0.3, 5, 0.7]
            limiter.process(&frame, channels: 4)
        }
        #expect(frame == [0.3, -0.3, 0, 0])
    }

    @Test func aChannelThatComesBackDoesNotPlayWhatItHeldBefore() {
        let limiter = PeakLimiter(maximumChannels: 2, sampleRate: 48000)
        var frame: [Float] = [0, 0]
        for channels in [2, 1, 2] {
            for _ in 0..<(delay / 2) {
                frame = channels == 2 ? [0.3, 0.6] : [0.3, 9]
                limiter.process(&frame, channels: channels)
                #expect(frame[1] == (channels == 2 ? 0 : 9))
            }
        }
        limiter.process(&frame, channels: 0)
        #expect(frame.count == 2)
    }
}

/// The SplitMix64 generator (Steele, Lea and Flood, 2014), so the random peaks are the same in
/// every run.
private struct SplitMix: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var mixed = state
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
        return mixed ^ (mixed >> 31)
    }
}
