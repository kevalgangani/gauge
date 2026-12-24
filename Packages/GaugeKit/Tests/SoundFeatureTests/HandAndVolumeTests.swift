import AppKit
import CoreAudio
import GaugeTestSupport
import GaugeUI
import SwiftUI
import Testing

@testable import SoundFeature

enum HandGesture: CaseIterable {
    case wheel, wheelUpAndDown, swipe, longSwipe, swipeUpAndDown, voiceOver
    /// A long swipe that holds still halfway, longer than ``SliderHand/rest``. Something else changes then.
    case downRestDown, downRestUp, upRestUp, upRestDown

    /// The points of its moves before and after the rest; nil for a gesture without one.
    var pointsAroundARest: (before: Int32, after: Int32)? {
        switch self {
        case .downRestDown: (-6, -1)
        case .downRestUp: (-6, 1)
        case .upRestUp: (6, 1)
        case .upRestDown: (6, -1)
        default: nil
        }
    }

    /// Where the volume is before.
    var level: Float { (pointsAroundARest?.before ?? 1) < 0 ? 0.8 : 0.3 }
}

enum HandMeddling: CaseIterable {
    case nothing, turnedDown, turnedUp, otherOutput, otherOutputNotReportedYet
    /// Another one that has the level the hand began at.
    case otherOutputAsLoud
}

struct HandTrial: CustomTestStringConvertible, Sendable {
    let gesture: HandGesture
    let meddling: HandMeddling
    var testDescription: String { "\(gesture), \(meddling)" }
}

/// Where the hand has been, on the output in use.
@MainActor
private final class Hand {
    let sound: SampleSound
    private var low = 0.0
    /// Where it is now, and where it began.
    private var place = 0.0
    let began: Float
    private var output: AudioObjectID = 0
    private var lastAsked = 0.0
    private var seen: Int
    private(set) var problems: [String] = []
    /// What ``SliderHand`` takes for the time.
    private(set) var time = 1_000.0

    init(_ sound: SampleSound) {
        self.sound = sound
        seen = sound.hardware.commands.count
        began = sound.hardware.volumes[sound.hardware.defaultID ?? 0] ?? 0
        start()
    }

    /// Nothing moves for a while. What a device ignored so far may be forgotten.
    func rested() {
        sound.hardware.repeatAll()
        time += SliderHand.rest + 0.15
    }

    /// It goes on from the level the output in use has now.
    func start() {
        output = sound.hardware.defaultID ?? 0
        place = Double(sound.hardware.volumes[output] ?? 0)
        (low, lastAsked) = (place, place)
    }

    /// It moved by `way` of the slider, and the slider said what it wants of which output.
    func moved(by way: Double, step: String) {
        place = min(max(place + way, 0), 1)
        low = min(low, place)
        for command in sound.hardware.commands[seen...] {
            let (volume, before) = (Double(command.volume), Double(command.before))
            if command.id != output { problems.append("\(step): told output \(command.id)") }
            let isTooLow = volume < low - 0.004 && min(lastAsked, before) - volume > abs(way) + 0.004
            lastAsked = volume
            if volume > place + 0.004 || isTooLow {
                problems.append("\(step): \(before) to \(volume), the hand was at \(place), and never below \(low)")
            }
        }
        seen = sound.hardware.commands.count
        sound.hardware.repeatOne()
    }

    /// What the first press on a slider's track asks for is what the hand points at.
    func pressed() {
        if let last = sound.hardware.commands.last {
            place = Double(last.volume)
            (low, lastAsked) = (place, place)
        }
        seen = sound.hardware.commands.count
    }
}

extension WheelTests {
    /// A volume never moves further than the hand does.
    ///
    /// Pinned for every way to move one, over devices that answer at once, late, coarsely, twice or never, and with
    /// something else changing halfway: the level, or the output itself. No level a slider asks for is louder
    /// than where the hand is now, counted from where it began or from that change. None is quieter than it
    /// ever was either, or it is no more than the hand's step below what was asked or answered last: a slow
    /// device that fell short on the way up ends lower.
    /// Another output is only moved from its own level.
    @Suite(.serialized, .survivesRunLoopStops) @MainActor struct HandAndVolumeTests {
        nonisolated static let trials = HandGesture.allCases.flatMap { gesture in
            HandMeddling.allCases.map { HandTrial(gesture: gesture, meddling: $0) }
        }

        nonisolated static let answers: [FakeSoundHardware.Answer] = [
            .atOnce, .late(1), .late(3), .late(8), .late(40), .coarsely(0.1), .coarsely(0.0625), .twice(2), .never,
        ]

        private func meddle(_ meddling: HandMeddling, with sound: SampleSound, _ hand: Hand) {
            switch meddling {
            case .nothing: return
            case .turnedDown:
                sound.hardware.settle()
                sound.hardware.volumes[3] = 0.05
                sound.hardware.report()
            case .turnedUp:
                sound.hardware.settle()
                sound.hardware.volumes[3] = 0.9
                sound.hardware.report()
            case .otherOutput:
                sound.hardware.defaultID = 1
                sound.hardware.report()
            case .otherOutputNotReportedYet: sound.hardware.defaultID = 1
            case .otherOutputAsLoud:
                sound.hardware.volumes[1] = hand.began
                sound.hardware.defaultID = 1
                sound.hardware.report()
            }
            hand.start()
        }

        private func sample(_ answer: FakeSoundHardware.Answer, level: Float = 0.3) -> SampleSound {
            // Only the section the slider is in: laying out all of them took most of the time.
            SampleSound(saved: [
                "dropdown.sound.sections": ["outputs", "mixer", "input", "apps"],
                "dropdown.sound.hidden": ["mixer", "input", "apps"],
            ]) { hardware, _ in
                hardware.volumes = [3: level, 1: 0.25, 5: 0.5]
                hardware.answers = [3: answer, 1: answer, 5: answer]
            }
        }

        private func check(_ hand: Hand, _ sound: SampleSound) {
            sound.hardware.settle()
            #expect(hand.problems.isEmpty, "\(hand.problems.prefix(3))")
            #expect(!sound.hardware.commands.isEmpty)
            #expect(sound.hardware.volumes[5] == 0.5)
        }

        @Test(arguments: trials, answers) func aVolumeNeverMovesFurtherThanTheHand(
            trial: HandTrial, answer: FakeSoundHardware.Answer
        ) async throws {
            let sound = sample(answer, level: trial.gesture.level)
            let hand = Hand(sound)
            let real = SliderHand.clock
            SliderHand.clock = { hand.time }
            defer { SliderHand.clock = real }
            let pointer = SliderPointer(sound.dropdown)
            let halfway = { self.meddle(trial.meddling, with: sound, hand) }
            switch trial.gesture {
            case .wheel: try turn([true, true, true, true, true, true, true, true], pointer, hand, halfway)
            case .wheelUpAndDown: try turn([true, true, false, true, true, false, true, true], pointer, hand, halfway)
            case .swipe: try swipe(Array(repeating: 1, count: 30), pointer, hand, halfway)
            case .longSwipe: try swipe(Array(repeating: 6, count: 20), pointer, hand, halfway)
            case .swipeUpAndDown:
                let (up, down) = (Array(repeating: Int32(6), count: 10), Array(repeating: Int32(-6), count: 10))
                try swipe(up + down + up.prefix(6), pointer, hand, halfway)
            case .downRestDown, .downRestUp, .upRestUp, .upRestDown:
                try swipeWithRest(trial.gesture, pointer, hand, halfway)
            case .voiceOver:
                for step in 0..<6 {
                    if step == 3 { halfway() }
                    try pointer.slider("Output volume").increment()
                    hand.moved(by: 0.05, step: "VoiceOver \(step)")
                }
            }
            check(hand, sound)
        }

        private func turn(
            _ notches: [Bool], _ pointer: SliderPointer, _ hand: Hand, _ halfway: () -> Void
        ) throws {
            try pointer.enter("Output volume")
            for (index, isUp) in notches.enumerated() {
                if index == notches.count / 2 { halfway() }
                try pointer.notch(up: isUp)
                hand.moved(by: isUp ? 0.05 : -0.05, step: "notch \(index)")
            }
        }

        /// The fingers go half of the way, hold still, and go on slowly and then faster.
        private func swipeWithRest(
            _ gesture: HandGesture, _ pointer: SliderPointer, _ hand: Hand, _ halfway: () -> Void
        ) throws {
            let (points, others) = try #require(gesture.pointsAroundARest)
            let way = Array(repeating: points, count: 14)
            let rest = Array(repeating: others, count: 6) + Array(repeating: others * 6, count: way.count - 6)
            try swipe(way + rest, pointer, hand) {
                hand.rested()
                halfway()
            }
        }

        private func swipe(
            _ points: [Int32], _ pointer: SliderPointer, _ hand: Hand, _ halfway: () -> Void
        ) throws {
            try pointer.enter("Output volume")
            try pointer.swipe(points) { index in
                if index > 0 { hand.moved(by: Double(points[index - 1]) / 200, step: "swipe \(index - 1)") }
                if index == points.count / 2 { halfway() }
            }
            hand.moved(by: Double(points.last ?? 0) / 200, step: "end of the swipe")
        }

        @Test(arguments: HandMeddling.allCases, [.atOnce, .late(3), .coarsely(0.0625)] as [FakeSoundHardware.Answer])
        func aKeyNeverMovesItFurtherEither(
            meddling: HandMeddling, answer: FakeSoundHardware.Answer
        ) async throws {
            try await ActiveApp.pretending {
                for isRight in [true, false] {
                    let sound = sample(answer, level: 0.5)
                    let pointer = SliderPointer(sound.dropdown)
                    try await pointer.focus("Output volume")
                    let hand = Hand(sound)
                    for step in 0..<4 {
                        // In the same moment: nothing is drawn between the change and the key.
                        if step == 2 { meddle(meddling, with: sound, hand) }
                        try pointer.arrow(isRight: isRight)
                        hand.moved(by: isRight ? 0.1 : -0.1, step: "right \(isRight), key \(step)")
                    }
                    check(hand, sound)
                }
            }
        }

        /// The device answers at last, and somebody turns it back to where the hand began. That is no device
        /// that hasn't answered yet.
        @Test func aVolumeThatComesBackIsNotOneThatNeverMoved() async throws {
            let sound = sample(.late(8))
            let pointer = SliderPointer(sound.dropdown)
            try pointer.enter("Output volume")
            try pointer.swipe([10, 10, 10])
            for level: Float in [0.45, 0.3] {
                sound.hardware.settle()
                sound.hardware.volumes[3] = level
                sound.hardware.report()
                #expect(await pointer.knob("Output volume", comesTo: Double(level)))
            }
            try pointer.notch(after: 1)
            #expect(abs((sound.hardware.commands.last?.volume ?? 0) - 0.35) < 0.004)
        }

        /// What a device ignored must not come all at once when it listens again.
        @Test func afterARestTheHandBeginsAnew() throws {
            var time = 1_000.0
            let real = SliderHand.clock
            SliderHand.clock = { time }
            defer { SliderHand.clock = real }
            let sound = sample(.never)
            let pointer = SliderPointer(sound.dropdown)
            try pointer.enter("Output volume")
            try pointer.swipe([10, 10, 10, 10])
            #expect(abs((sound.hardware.commands.last?.volume ?? 0) - 0.5) < 0.004)
            time += SliderHand.rest + 0.1
            try pointer.notch(after: 1)
            #expect(abs((sound.hardware.commands.last?.volume ?? 0) - 0.35) < 0.004)
        }

        /// Dragged down or up, held still, and moved on by one point: to where the pointer is, not to one
        /// point from the volume that the device still reads.
        @Test(arguments: [true, false], [.atOnce, .late(3), .twice(2), .never] as [FakeSoundHardware.Answer])
        func aDragThatRestsGoesOnFromThePointer(isUp: Bool, answer: FakeSoundHardware.Answer) async throws {
            let sound = sample(answer, level: isUp ? 0.2 : 0.8)
            let hand = Hand(sound)
            let real = SliderHand.clock
            SliderHand.clock = { hand.time }
            defer { SliderHand.clock = real }
            try await ActiveApp.pretending {
                let pointer = SliderPointer(sound.dropdown)
                ActiveApp.show(pointer.window)
                let frame = pointer.window.convertFromScreen(try pointer.slider("Output volume").frame)
                let start = CGPoint(x: frame.minX + frame.width * (isUp ? 0.25 : 0.75), y: frame.midY)
                let end = CGPoint(x: start.x + (isUp ? 60 : -60), y: start.y)
                var (moves, atRest) = (0, 0.0)
                Mouse.dragAtOnce(from: start, to: end, in: pointer.window) {
                    moves += 1
                    if moves == 1 {
                        hand.pressed()
                    } else {
                        // The track is a little shorter than the frame.
                        hand.moved(by: isUp ? 5 / (frame.width - 24) : -5 / frame.width, step: "move \(moves)")
                    }
                    guard moves == 6 else { return }
                    atRest = Double(sound.hardware.commands.last?.volume ?? 0)
                    hand.rested()
                }
                let last = Double(sound.hardware.commands.last?.volume ?? 0)
                #expect(isUp ? last < atRest + 0.5 : last < atRest, "\(atRest) \(last)")
            }
            check(hand, sound)
        }

        /// A drag takes a window and time, so it has fewer kinds of devices.
        @Test(
            arguments: HandMeddling.allCases,
            [.atOnce, .late(3), .coarsely(0.1), .twice(2)] as [FakeSoundHardware.Answer])
        func aDragNeverMovesItFurtherEither(meddling: HandMeddling, answer: FakeSoundHardware.Answer) async throws {
            let sound = sample(answer)
            let hand = Hand(sound)
            let pointer = SliderPointer(sound.dropdown)
            try await ActiveApp.pretending {
                ActiveApp.show(pointer.window)
                let frame = pointer.window.convertFromScreen(try pointer.slider("Output volume").frame)
                let start = CGPoint(x: frame.minX + frame.width * 0.32, y: frame.midY)
                var (moves, commands) = (0, 0)
                Mouse.dragAtOnce(from: start, to: CGPoint(x: start.x + 60, y: start.y), in: pointer.window) {
                    moves += 1
                    // Five points at a time, on a track a little shorter than the frame.
                    if moves == 1 {
                        hand.pressed()
                    } else {
                        hand.moved(by: 5 / (frame.width - 24), step: "move \(moves)")
                    }
                    if moves == 6 { meddle(meddling, with: sound, hand) }
                    if moves == 6 { commands = sound.hardware.commands.count }
                }
                // On another output the drag is over, not only slower.
                let isOver = [.otherOutput, .otherOutputNotReportedYet, .otherOutputAsLoud].contains(meddling)
                #expect((sound.hardware.commands.count == commands) == isOver)
            }
            check(hand, sound)
        }
    }
}
