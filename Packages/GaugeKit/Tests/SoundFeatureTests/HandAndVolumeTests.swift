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
    @Suite(.showsNothing, .serialized, .survivesRunLoopStops) @MainActor struct HandAndVolumeTests {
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

        /// Drags the output's knob by 60 points in twelve moves, and returns what was asked for: the press asks
        /// for the first. `onMove` is
        /// called after each move with its number.
        private func drag(
            _ sound: SampleSound, isUp: Bool, onMove: @escaping @MainActor (Int) -> Void
        ) async throws -> [Float] {
            try await ActiveApp.pretending {
                let pointer = SliderPointer(sound.dropdown)
                ActiveApp.show(pointer.window)
                let frame = pointer.window.convertFromScreen(try pointer.slider("Output volume").frame)
                let start = CGPoint(x: frame.minX + frame.width * (isUp ? 0.3 : 0.7), y: frame.midY)
                var moves = 0
                let end = CGPoint(x: start.x + (isUp ? 60 : -60), y: start.y)
                ActiveApp.keepInFront(pointer.window)
                Mouse.dragAtOnce(from: start, to: end, in: pointer.window) {
                    moves += 1
                    onMove(moves)
                }
                #expect(moves == 12)
                // Where the hand rests, a device that hasn't answered yet may be asked for the same again.
                return sound.hardware.commands.map(\.volume).reduce(into: []) { asked, volume in
                    if asked.last != volume { asked.append(volume) }
                }
            }
        }

        /// The volume is where the knob is held. Each move of the pointer is as long as the others, so each
        /// step of the volume is too, whatever the device says, and also when the drag rests halfway or
        /// somebody else turns the volume. On another output the drag is over. Each takes a window, so
        /// `SliderHandTests` has the other kinds of devices.
        @Test(
            arguments: [nil] + HandMeddling.allCases,
            [.atOnce, .late(3), .twice(2)] as [FakeSoundHardware.Answer])
        func aDragIsWhereThePointerIs(meddling: HandMeddling?, answer: FakeSoundHardware.Answer) async throws {
            for isUp in meddling == nil ? [true, false] : [answer == .atOnce] {
                let real = SliderHand.clock
                defer { SliderHand.clock = real }
                var sound = sample(answer, level: isUp ? 0.3 : 0.7)
                var asked: [Float] = []
                // On a slow Mac with macOS 27.0 a slider once took the press and none of the moves, 1 time in 42.
                // The volume stays where it was pressed then, so nobody is hurt, but there is nothing to see here.
                for _ in 0..<3 where asked.count < 2 {
                    sound = sample(answer, level: isUp ? 0.3 : 0.7)
                    let (hand, current) = (Hand(sound), sound)
                    SliderHand.clock = { hand.time }
                    asked = try await drag(current, isUp: isUp) { move in
                        if move == 6 { hand.rested() }
                        if move == 6, let meddling { meddle(meddling, with: current, hand) }
                        current.hardware.repeatOne()
                    }
                }
                let isOver = [.otherOutput, .otherOutputNotReportedYet, .otherOutputAsLoud].contains(meddling)
                // Nothing is asked for after the output changes. What was moved just before may not be either:
                // macOS 27.0 hands a move on only with the next one, and a slow Mac several moves later.
                #expect(isOver ? (2...7).contains(asked.count) : asked.count == 13, "\(asked)")
                let steps = zip(asked, asked.dropFirst()).map { $1 - $0 }
                let step: Float = isUp ? 0.0265 : -0.0265
                #expect(steps.allSatisfy { abs($0 - step) < 0.002 }, "\(steps)")
                #expect(sound.hardware.commands.allSatisfy { $0.id == 3 })
            }
        }
    }
}
