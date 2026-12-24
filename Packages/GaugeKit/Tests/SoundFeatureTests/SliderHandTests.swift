import Foundation
import Testing

@testable import SoundFeature

/// A swipe from 20% to 80%, on a device that says everything once more after `echo` seconds.
struct SwipeUp {
    let echo: Double?
    let seconds: Double
    /// How far it gets at least.
    let least: Double
}

/// Pins ``SliderHand`` by itself, without anything drawn: on random ways with rests between, and at moments
/// that no view gets to in a test.
@Suite(.serialized) @MainActor struct SliderHandTests {
    /// One random way over `device`: up and down, with rests, and with somebody else who turns it too.
    /// Returns what went too far.
    private func problems(on kind: HandDevice, seed: Int) -> [String] {
        var dice = Dice(state: UInt64(seed))
        let device = HandledDevice(kind, at: Double.random(in: 0...1, using: &dice))
        let hand = SliderHand()
        let real = SliderHand.clock
        SliderHand.clock = { device.time }
        defer { SliderHand.clock = real }
        let level = SoundLevel(id: { "one" }, volume: { device.volume }, set: { device.tell($0) })
        var (last, problems, isTurned) = (device.volume, [String](), false)
        // The slider hears of some changes at once, and of others with the next step.
        device.onSay = { if Bool.random(using: &dice) { hand.notice(level) } }
        for index in 0..<30 {
            let step: Double = [0.005, 0.03, 0.05, 0.1].randomElement(using: &dice) ?? 0
            let isUp = Bool.random(using: &dice)
            let pause: Double = [0.01, 0.01, 0.01, 0.3, 1.15, 5, 20].randomElement(using: &dice) ?? 0
            // Some of what is on its way comes meanwhile, and in a long pause all of it.
            let isLong = pause > SliderHand.patience
            device.pass(min(pause, SliderHand.patience) / 2)
            device.work(off: isLong ? 1_000 : max(Int.random(in: -4...2, using: &dice), 0))
            device.pass(pause - min(pause, SliderHand.patience) / 2)
            // A thousandth is the same. After somebody else's turn, so is as little as a device may round.
            var tolerance = 0.001
            if Int.random(in: 0..<20, using: &dice) == 0 {
                // Back to just what it was, with nothing heard between: nobody could tell that.
                hand.notice(level)
                if device.turn(to: Double.random(in: 0...1, using: &dice)) {
                    (last, tolerance, isTurned) = (device.volume, SliderHand.rounding, true)
                }
            }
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
        // Forty times as many pass too.
        let found = (0..<500).flatMap { problems(on: kind, seed: $0) }
        #expect(found.isEmpty, "\(found.count): \(found.prefix(5))")
    }

    /// A plain swipe, where it ends once the device has said all it has to say. Down that is where the hand
    /// went, on every device that gets there at all. Up it may fall short, but it is never louder.
    @Test(arguments: HandDevice.allCases, [(0.02, 0.02), (0.05, 0.05), (0.05, 0.2)])
    func aSwipeEndsNoLouderThanTheHand(kind: HandDevice, pace: (step: Double, pause: Double)) {
        for isUp in [false, true] {
            let device = HandledDevice(kind, at: isUp ? 0.2 : 0.8)
            let real = SliderHand.clock
            SliderHand.clock = { device.time }
            defer { SliderHand.clock = real }
            let hand = SliderHand()
            let level = SoundLevel(id: { "one" }, volume: { device.volume }, set: { device.tell($0) })
            device.onSay = { hand.notice(level) }
            for _ in 0..<Int((0.6 / pace.step).rounded()) {
                device.pass(pace.pause)
                device.work(off: 1)
                hand.move(level, by: isUp ? pace.step : -pace.step, upTo: 1)
            }
            device.work(off: 1_000)
            device.pass(1)
            // The lazy one still has up to four to do, and never does them.
            let most = (isUp ? 0.8 : 0.2) + (kind == .lazy ? 4 * pace.step : SliderHand.rounding)
            #expect(device.volume <= most || kind == .never, "up \(isUp): \(device.volume)")
        }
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

    /// Everyday swipes up, from 20% to 80% in half a second to two: on a device that answers at once, and on
    /// one that says each volume once more after 50 or 100 ms.
    ///
    /// One that is late by more than about 60 ms may fall short on a fast swipe up: what it says then is
    /// further behind than a device rounds, and in doubt the quieter counts. Accepted until somebody has
    /// tried it with real headphones.
    @Test(arguments: [
        SwipeUp(echo: nil, seconds: 0.5, least: 0.799), SwipeUp(echo: nil, seconds: 2, least: 0.799),
        SwipeUp(echo: 0.05, seconds: 0.5, least: 0.65), SwipeUp(echo: 0.05, seconds: 1, least: 0.799),
        SwipeUp(echo: 0.05, seconds: 2, least: 0.799), SwipeUp(echo: 0.1, seconds: 0.5, least: 0.35),
        SwipeUp(echo: 0.1, seconds: 1, least: 0.7), SwipeUp(echo: 0.1, seconds: 2, least: 0.799),
    ])
    func anEverydaySwipeUpGetsThere(swipe: SwipeUp) {
        onDevice(swipe.echo == nil ? .exact : .twice, at: 0.2) { device, _, move in
            device.echo = swipe.echo
            let steps = Int(swipe.seconds * 60)
            for _ in 0..<steps {
                device.pass(1 / 60)
                _ = move(0.6 / Double(steps))
            }
            device.pass(1)
            #expect(device.volume > swipe.least && device.volume < 0.801, "\(device.volume)")
        }
    }

    // MARK: Somebody else

    /// A hand on `device`, whose slider hears of every change, with the device's time.
    private func onDevice(
        _ kind: HandDevice, at volume: Double, _ body: (HandledDevice, SliderHand, _ move: (Double) -> Double?) -> Void
    ) {
        let device = HandledDevice(kind, at: volume)
        let real = SliderHand.clock
        SliderHand.clock = { device.time }
        defer { SliderHand.clock = real }
        let hand = SliderHand()
        let level = SoundLevel(id: { "one" }, volume: { device.volume }, set: { device.tell($0) })
        device.onSay = { hand.notice(level) }
        body(device, hand) { hand.move(level, by: $0, upTo: 1) }
    }

    /// The device did just what it was told, and then a key changes it by a quarter step. The hand goes on
    /// from there, though that is as little as rounding; also when the volume was somewhere else between.
    @Test(arguments: [0.485, 0.515], [[], [0.2], [0.9]]) func aSmallChangeIsAChange(to volume: Double, over: [Double]) {
        onDevice(.exact, at: 0.4) { device, _, move in
            _ = move(0.1)
            for next in over + [volume] {
                device.pass(3)
                _ = device.turn(to: next)
            }
            #expect(abs((move(0.05) ?? 0) - volume - 0.05) < 0.0001)
        }
    }

    /// Turned down in Gauge, and up again with the keys: at once that can be the device saying it once more.
    /// Later it is what somebody wants, though it was that loud before.
    @Test(arguments: [(pause: 0.5, expected: 0.35), (pause: 3, expected: 0.65)])
    func whatWasThereBeforeCanBeWantedAgain(pause: Double, expected: Double) {
        onDevice(.exact, at: 0.8) { device, _, move in
            for _ in 0..<5 { _ = move(-0.1) }
            device.pass(pause)
            _ = device.turn(to: 0.6)
            #expect(abs((move(0.05) ?? 0) - expected) < 0.0001)
        }
    }

    /// Turned up fast on a device that is late: its first answers are quieter than the hand, so the hand waits
    /// there. Once the device is where it was asked to be, the hand is too.
    @Test func aLateDeviceThatGotThereIsWhereTheHandIs() {
        onDevice(.threeLate, at: 0.3) { device, _, move in
            var asked = 0.0
            for _ in 0..<6 { asked = move(0.1) ?? 0 }
            device.work(off: 1_000)
            #expect(abs(device.volume - asked) < 0.0001)
            #expect(abs((move(0.05) ?? 0) - asked - 0.05) < 0.0001)
        }
    }

    /// An app that controls this one asks for 35%, while the device still says 30% and the hand is at 50%.
    @Test func aStepTowardsAVolumeEndsThere() {
        var told: [Double] = []
        let level = SoundLevel(id: { "one" }, volume: { 0.3 }, set: { told.append($0) })
        let hand = SliderHand()
        for _ in 0..<2 { hand.move(level, by: 0.1, upTo: 1) }
        for _ in 0..<3 { hand.step(level, towards: 0.35, upTo: 1) }
        #expect(told.dropFirst(2).map { ($0 * 100).rounded() } == [40, 35, 35], "\(told)")
    }

    // MARK: A drag

    /// The volume is where the knob is held, on every device, whatever that says: each position asks for just
    /// that, 60 times a second. And a notch of the wheel right after goes on from there.
    @Test(arguments: HandDevice.allCases, [0.25, 0.5, 1, 2]) func aDragIsWhereThePointerIs(
        kind: HandDevice, seconds: Double
    ) {
        for (from, to) in [(0.8, 0.2), (0.2, 0.8)] {
            let device = HandledDevice(kind, at: from)
            let real = SliderHand.clock
            SliderHand.clock = { device.time }
            defer { SliderHand.clock = real }
            var (told, others): ([Double], [(Double, Double)]) = ([], [])
            let level = SoundLevel(
                id: { "one" }, volume: { device.volume },
                set: {
                    told.append($0)
                    device.tell($0)
                })
            let hand = SliderHand()
            device.onSay = { hand.notice(level) }
            hand.beginDrag(level)
            for step in 0...Int(seconds * 60) {
                device.pass(1 / 60)
                device.work(off: step % 2)
                // Somebody turns it up in the middle. The knob is still under the pointer.
                if step == 5 { _ = device.turn(to: 0.95) }
                let place = from + (to - from) * Double(step) / (seconds * 60)
                let knob = hand.dragged(level, to: place, upTo: 1)
                if knob != place || told.last != place { others.append((place, told.last ?? -1)) }
            }
            #expect(others.isEmpty, "\(others.prefix(3))")
            hand.endDrag()
            hand.move(level, by: -0.05, upTo: 1)
            #expect((told.last ?? 1) <= to - 0.05 + 0.0001, "\(told.suffix(2))")
        }
    }

    /// Past 100% a slider holds on to that mark, and so does a drag. It is always the pointer that counts.
    @Test func aDragHoldsAtOneHundredPercent() {
        var volume = 0.9
        let level = SoundLevel(id: { "music" }, volume: { volume }, set: { volume = $0 })
        let hand = SliderHand()
        hand.beginDrag(level)
        let knobs = [0.95, 0.97, 0.99, 1.02, 1.05].map { hand.dragged(level, to: $0, upTo: 2) }
        #expect(knobs == [0.95, 1, 1, 1, 1.05] && volume == 1.05)
    }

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

    /// Turned down, and before it answers the volume is missing for a moment. The old, louder one after that
    /// can still be the one from before. Louder than anything the hand asked for or began with, it is another.
    @Test(arguments: [(back: 0.8, expected: 0.25), (back: 0.95, expected: 0.9)])
    func aVolumeThatWasMissingIsNoNewOne(back: Double, expected: Double) {
        var (volume, told) = (0.8 as Double?, [Double]())
        let level = SoundLevel(id: { "headphones" }, volume: { volume }, set: { told.append($0) })
        let hand = SliderHand()
        for _ in 0..<5 { hand.move(level, by: -0.1, upTo: 1) }
        volume = nil
        hand.notice(level)
        volume = back
        hand.move(level, by: -0.05, upTo: 1)
        #expect(abs((told.last ?? 0) - expected) < 0.0001, "\(told)")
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
