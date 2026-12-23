import Foundation
import Testing

@testable import SoundFeature

struct VolumeKeyTests {
    /// Presses one after another, each let go before the next; returns the steps the volume
    /// takes, 1 up or -1 down.
    private func steps(_ presses: [(at: TimeInterval, isUp: Bool)], gate: inout VolumeKeyGate) -> [Int] {
        presses.compactMap { press in
            defer { gate.released() }
            return gate.accepts(raising: press.isUp, at: press.at) ? (press.isUp ? 1 : -1) : nil
        }
    }

    private func steps(_ presses: [(at: TimeInterval, isUp: Bool)]) -> [Int] {
        var gate = VolumeKeyGate()
        return steps(presses, gate: &gate)
    }

    /// `count` presses the same way, `gap` apart.
    private func turn(_ count: Int, up isUp: Bool, gap: TimeInterval, from start: TimeInterval = 10) -> [(
        at: TimeInterval, isUp: Bool
    )] {
        (0..<count).map { (start + Double($0) * gap, isUp) }
    }

    @Test func keyEventsAreRead() throws {
        // Volume Down is key 1; a press has state 0xA, a release 0xB.
        let press = try #require(VolumeKey(data: 0x0001_0A00))
        #expect(!press.isUp && press.isDown)
        let release = try #require(VolumeKey(data: 0x0000_0B00))
        #expect(release.isUp && !release.isDown)
        // Mute (7) and Play (16) aren't volume steps.
        #expect(VolumeKey(data: 0x0007_0A00) == nil)
        #expect(VolumeKey(data: 0x0010_0A00) == nil)
    }

    @Test(arguments: [0.004, 0.012, 0.02, 0.025])
    func aFastWheelKeepsToThePace(gap: TimeInterval) {
        let turned = 1.0
        let taken = steps(turn(Int(turned / gap), up: true, gap: gap)).count
        let most = Int(turned / VolumeKeyGate.pace)
        // One more for the first press, and one that may come early.
        #expect(taken <= most + 2)
        #expect(taken >= most - 1)
    }

    @Test func aWheelAnyoneTurnsSlowerIsFollowedNotchByNotch() {
        #expect(steps(turn(24, up: false, gap: 0.035)).count == 24)
        // Uneven notches that keep the pace on average count too.
        let uneven = turn(10, up: true, gap: 0.07) + turn(10, up: true, gap: 0.07, from: 10.012)
        #expect(steps(uneven.sorted { $0.at < $1.at }).count == 20)
    }

    @Test func strayPressesTheWrongWayNeverShow() {
        var presses = turn(20, up: true, gap: 0.05)
        // Right after a notch, in between two, and several apart.
        presses += [(10.103, false), (10.325, false), (10.71, false)]
        let taken = steps(presses.sorted { $0.at < $1.at })
        #expect(taken.allSatisfy { $0 == 1 })
        #expect(taken.count == 20)
    }

    @Test func aWheelTurnedBackLosesOneStepAtMost() {
        let taken = steps(turn(5, up: true, gap: 0.05) + turn(5, up: false, gap: 0.05, from: 10.25))
        #expect(taken == [1, 1, 1, 1, 1, -1, -1, -1, -1])
    }

    @Test func aPersonsPressesAllCount() {
        // Tapping one key as fast as people can, then the other key.
        let taps = turn(12, up: true, gap: 0.17) + turn(3, up: false, gap: 0.17, from: 10 + 12 * 0.17)
        #expect(steps(taps).count == 15)
        #expect(steps([(1, true), (1.2, false), (1.4, true), (1.6, false)]) == [1, -1, 1, -1])
    }

    @Test(arguments: [0.016, 0.03, 0.083])
    func holdingAKeyCountsEveryRepeat(interval: TimeInterval) {
        var gate = VolumeKeyGate()
        var counted = gate.accepts(raising: true, at: 5) ? 1 : 0
        for index in 0..<40 where gate.accepts(raising: true, at: 5.225 + Double(index) * interval) { counted += 1 }
        #expect(counted == 41)
        // The other key straight after is meant.
        gate.released()
        let after = 5.225 + 40 * interval
        let isMeant = gate.accepts(raising: false, at: after)
        #expect(isMeant)
    }

    @Test func holdingTheOtherKeyRightAfterATapWorks() {
        var gate = VolumeKeyGate()
        var counted = [gate.accepts(raising: true, at: 1)]
        gate.released()
        // Down goes down at 1.1 and stays there, so macOS repeats it.
        for time in [1.1, 1.325, 1.355] { counted.append(gate.accepts(raising: false, at: time)) }
        #expect(counted == [true, false, true, true])
    }
}
