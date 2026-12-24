import Foundation
import Testing

@testable import SoundFeature

/// How a made-up device does what it is told.
enum HandDevice: CaseIterable {
    case exact, tenSteps, sixteenSteps, twentySteps, oneLate, threeLate, tenLate, fading, never, forgetful, lazy
    case limited, floored

    /// The size of its steps.
    var step: Double? { [.tenSteps: 0.1, .sixteenSteps: 0.0625, .twentySteps: 0.05][self] }
    /// How many more it has to be told before it does one.
    var delay: Int? { [.oneLate: 1, .threeLate: 3, .tenLate: 10][self] }
}

/// A volume that answers in the way of its ``HandDevice``.
@MainActor
private final class Device {
    let kind: HandDevice
    private(set) var volume: Double
    /// What it was told and hasn't done yet.
    private var waiting: [Double] = []
    private var count = 0

    init(_ kind: HandDevice, at volume: Double) {
        (self.kind, self.volume) = (kind, volume)
    }

    /// It does `count` of what is on its way.
    func work(off count: Int) {
        for _ in 0..<count {
            guard let next = waiting.first else { return }
            // One that fades goes there little by little.
            volume = kind == .fading ? volume + min(max(next - volume, -0.04), 0.04) : next
            if volume == next { waiting.removeFirst() }
        }
    }

    /// Somebody else turns it.
    func turn(to volume: Double) {
        waiting = []
        self.volume = volume
    }

    func tell(_ value: Double) {
        count += 1
        if let step = kind.step {
            volume = (value / step).rounded() * step
        } else if let delay = kind.delay {
            waiting.append(value)
            if waiting.count > delay { work(off: 1) }
        } else {
            tellAnother(value)
        }
    }

    private func tellAnother(_ value: Double) {
        switch kind {
        case .fading: waiting = [value]
        // It misses two of three.
        case .forgetful: if count.isMultiple(of: 3) { volume = value }
        // It does the last of five only.
        case .lazy: if count.isMultiple(of: 5) { volume = value }
        case .limited: volume = min(value, 0.6)
        case .floored: volume = max(value, 0.2)
        case .never: break
        default: volume = value
        }
    }
}

/// The same numbers at each run.
private struct Dice: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var mixed = state
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
        return mixed ^ (mixed >> 31)
    }
}

/// Pins ``SliderHand`` by itself, without anything drawn: on random ways with rests between, and at moments
/// that no view gets to in a test.
@Suite(.serialized) @MainActor struct SliderHandTests {
    /// One random way over `device`: up and down, with rests, and with somebody else who turns it too.
    /// Returns what went too far.
    private func problems(on kind: HandDevice, seed: Int, passing: (Double) -> Void) -> [String] {
        var dice = Dice(state: UInt64(seed))
        let device = Device(kind, at: Double.random(in: 0...1, using: &dice))
        let hand = SliderHand()
        let level = SoundLevel(id: { "one" }, volume: { device.volume }, set: { device.tell($0) })
        var (last, problems, isTurned) = (device.volume, [String](), false)
        for index in 0..<30 {
            let step: Double = [0.005, 0.03, 0.05, 0.1].randomElement(using: &dice) ?? 0
            let isUp = Bool.random(using: &dice)
            let pause: Double = [0.01, 0.01, 0.01, 0.3, 1.15, 5, 20].randomElement(using: &dice) ?? 0
            passing(pause)
            // Some of what is on its way comes meanwhile, and after long all of it.
            device.work(off: pause > SliderHand.patience ? 1_000 : max(Int.random(in: -4...2, using: &dice), 0))
            // A thousandth is the same. After somebody else's turn, so is as little as a device may round.
            var tolerance = 0.001
            if Int.random(in: 0..<20, using: &dice) == 0 {
                device.turn(to: Double.random(in: 0...1, using: &dice))
                (last, tolerance, isTurned) = (device.volume, SliderHand.rounding, true)
            }
            // The slider hears of some changes at once, and of others with the next step.
            if Bool.random(using: &dice) { hand.notice(level) }
            let before = device.volume
            let asked = hand.move(level, by: isUp ? step : -step, upTo: 1) ?? 0
            // One that doesn't go lower is louder than it was asked to be. The hand goes on from there.
            if kind == .floored { last = max(last, before) }
            let isTooFar = asked > last + (isUp ? step : 0) + tolerance
            let exact = min(max(before + (isUp ? step : -step), 0), 1)
            if isTooFar || (kind == .exact && !isTurned && abs(asked - exact) > 0.0001) {
                problems.append("seed \(seed), step \(index): \(last), \(before) to \(asked)")
            }
            last = asked
        }
        return problems
    }

    /// A move down never asks for more than the last one did, and a move up for one step more at most, unless
    /// somebody else turned it: however late the device is, and however long the hand rests. A device that
    /// does all at once is moved by just that step.
    @Test(arguments: HandDevice.allCases) func noStepAsksForMoreThanItsOwnWay(kind: HandDevice) {
        var time = 0.0
        let real = SliderHand.clock
        SliderHand.clock = { time }
        defer { SliderHand.clock = real }
        // Twenty times as many pass too.
        let found = (0..<1_000).flatMap { problems(on: kind, seed: $0) { time += $0 } }
        #expect(found.isEmpty, "\(found.count): \(found.prefix(5))")
    }

    /// Told to go to 90% and then to 20%, a device does neither, and later it is at 60%. For a while that can
    /// be it, on its way. After long it is somebody else, and the hand goes on from there.
    @Test(arguments: [(pause: 5.0, expected: 0.25), (pause: 11.0, expected: 0.65)])
    func whatWasIgnoredLongAgoNoLongerCounts(pause: Double, expected: Double) {
        var (time, volume, told) = (0.0, 0.3, 0.0)
        let real = SliderHand.clock
        SliderHand.clock = { time }
        defer { SliderHand.clock = real }
        let level = SoundLevel(id: { "one" }, volume: { volume }, set: { told = $0 })
        let hand = SliderHand()
        for way in [0.6, -0.7] { hand.move(level, by: way, upTo: 1) }
        time += pause
        volume = 0.6
        hand.move(level, by: 0.05, upTo: 1)
        #expect(abs(told - expected) < 0.0001, "\(told)")
    }

    /// The slider of an app holds on to 100% a little before it. After a rest that is where the hand is.
    @Test(arguments: [true, false]) func afterARestAStepCountsFromTheMark(isNoticed: Bool) {
        var (time, volume) = (0.0, 0.9)
        let real = SliderHand.clock
        SliderHand.clock = { time }
        defer { SliderHand.clock = real }
        let level = SoundLevel(id: { "music" }, volume: { volume }, set: { volume = $0 })
        let hand = SliderHand()
        hand.move(level, by: 0.07, upTo: 2)
        #expect(volume == 1)
        if isNoticed { hand.notice(level) }
        time += SliderHand.rest + 0.1
        hand.move(level, by: 0.1, upTo: 2)
        #expect(abs(volume - 1.1) < 0.0001, "\(volume)")
    }

    // MARK: The first moment of a drag

    /// Before macOS 26 a slider says that a drag begins, and only later where. Another output can be in use
    /// by then.
    @Test func aDragIsOverWhenTheDeviceChangedBeforeItsFirstPosition() {
        var (id, told) = ("headphones", [Double]())
        let level = SoundLevel(id: { id }, volume: { 0.3 }, set: { told.append($0) })
        let hand = SliderHand()
        hand.beginDrag(level)
        id = "speakers"
        #expect(hand.dragged(level, to: 0.8, upTo: 1) == nil)
        #expect(hand.dragged(level, to: 0.9, upTo: 1) == nil)
        #expect(told.isEmpty, "\(told)")
    }

    /// The volume keys turned it up between the two. The device then ignores the drag.
    @Test func aDragReadsTheDeviceAgainAtItsFirstPosition() {
        var (real, read, told) = (0.3, 0.3, [Double]())
        let level = SoundLevel(
            id: { "headphones" }, volume: { read }, refresh: { read = real }, set: { told.append($0) })
        let hand = SliderHand()
        hand.beginDrag(level)
        real = 0.9
        _ = hand.dragged(level, to: 0.35, upTo: 1)
        _ = hand.dragged(level, to: 0.36, upTo: 1)
        #expect(told.count == 2 && (told.last ?? 1) < 0.361, "\(told)")
    }

    /// Turned down, and before it answers the headphones connect again, at the volume they come with. The
    /// hand begins anew there.
    @Test func aVolumeThatWasMissingBeginsAnew() {
        var (volume, told) = (0.8 as Double?, [Double]())
        let level = SoundLevel(id: { "headphones" }, volume: { volume }, set: { told.append($0) })
        let hand = SliderHand()
        for _ in 0..<5 { hand.move(level, by: -0.1, upTo: 1) }
        volume = nil
        hand.notice(level)
        volume = 0.8
        hand.move(level, by: -0.05, upTo: 1)
        #expect(abs((told.last ?? 0) - 0.75) < 0.0001, "\(told)")
    }

    /// The device can't say its volume for a moment, as while it connects again. That isn't 0.
    @Test func aVolumeThatIsMissingEndsADrag() {
        var (volume, told) = (0.8 as Double?, [Double]())
        let level = SoundLevel(id: { "headphones" }, volume: { volume }, set: { told.append($0) })
        let hand = SliderHand()
        hand.beginDrag(level)
        _ = hand.dragged(level, to: 0.8, upTo: 1)
        told = []
        volume = nil
        #expect(hand.dragged(level, to: 0.79, upTo: 1) == nil)
        volume = 0.8
        #expect(hand.dragged(level, to: 0.7, upTo: 1) == nil)
        #expect(hand.move(level, by: 0, upTo: 1) != nil)
        volume = nil
        #expect(hand.move(level, by: 0.05, upTo: 1) == nil)
        #expect(!told.contains { $0 < 0.8 }, "\(told)")
    }
}
