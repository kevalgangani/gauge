import AppKit
import GaugeTestSupport
import GaugeUI
import SwiftUI
import Testing

@testable import SoundFeature

/// What happens to an app under a drag of its slider.
enum RowFate: CaseIterable {
    case quits, isHidden, isPinned
}

extension WheelTests {
    /// Pins whose a swipe is, with the events a real trackpad sends: the fingers touch it, move and leave,
    /// and the momentum rolls on. And what a slider does when its app goes away under a drag.
    @Suite(.showsNothing, .serialized, .survivesRunLoopStops) @MainActor struct SwipeTests {
        private static let music = "com.apple.Music"
        private let sound = SampleSound()

        private var volume: Double { Double(sound.hardware.volumes[3] ?? -1) }

        private func isNear(_ value: Double, _ expected: Double) -> Bool { abs(value - expected) < 0.002 }

        /// 20 points are a tenth of the way. The momentum isn't the hand's.
        @Test func aSwipeMovesTheSliderAndItsMomentumNothing() throws {
            let pointer = SliderPointer(sound.dropdown)
            try pointer.enter("Output volume")
            try pointer.swipe([4, 4, 4, 4, 4], momentum: [30, 20, 10])
            #expect(isNear(volume, 0.55), "\(volume)")
        }

        /// What the slider takes of a swipe, with momentum and without, and that the page gets what follows.
        @Test(arguments: [[], [30, 20]] as [[Int32]])
        func aSwipeIsTheSlidersFromItsFirstMoveToItsEnd(momentum: [Int32]) throws {
            let scrolls = SliderScrolls()
            let target = SliderScrolls.Target()
            scrolls.pointerEntered(target, in: nil)
            func isTaken(_ wheel: CGEvent) throws -> Bool {
                scrolls.takes(SliderScrolls.Scroll(try #require(NSEvent(cgEvent: wheel))))
            }
            // The touch scrolls nothing, so it doesn't matter who hears it.
            let swipe = try SliderPointer.swipe([4, 4], momentum: momentum).dropFirst()
            #expect(try swipe.map(isTaken).allSatisfy { $0 })
            #expect(try !isTaken(SliderPointer.wheel(5)))
            #expect(try !isTaken(SliderPointer.wheel(1, unit: .line)))
        }

        /// The page scrolls, and the pointer moves on meanwhile. The scroll ends where it is then, whether or
        /// not it still moves anything there. A slider that came under it waits.
        @Test(arguments: [.changed, .ended] as [CGScrollPhase]) func aScrollOfThePageEndsWhereItsLastEventIs(
            last: CGScrollPhase
        ) throws {
            let (scrolls, target) = (SliderScrolls(), SliderScrolls.Target())
            func isTaken(_ distance: Int32, _ phase: CGScrollPhase, x: Double) throws -> Bool {
                let wheel = try SliderPointer.wheel(distance, phase: phase)
                wheel.location = CGPoint(x: x, y: 100)
                return scrolls.takes(SliderScrolls.Scroll(try #require(NSEvent(cgEvent: wheel))))
            }
            #expect(try !isTaken(5, .began, x: 100))
            #expect(try !isTaken(0, last, x: 200))
            scrolls.pointerEntered(target, in: nil)
            #expect(try !isTaken(5, .began, x: 200))
            #expect(try !isTaken(0, .ended, x: 200))
            // Moved on purpose. Fingers that are only laid down and lifted again scroll nothing.
            #expect(try !isTaken(0, .mayBegin, x: 240))
            #expect(try !isTaken(0, .cancelled, x: 240))
            #expect(try isTaken(5, .began, x: 240))
        }

        /// Each begins with a touch, which isn't a scroll of the page.
        @Test func aSecondSwipeWorksWithoutMovingThePointer() throws {
            let pointer = SliderPointer(sound.dropdown)
            try pointer.enter("Output volume")
            try pointer.swipe([4, 4, 4, 4, 4])
            try pointer.swipe([-4, -4, -4, -4, -4], momentum: [-10])
            try pointer.swipe([4, 4, 4, 4, 4])
            #expect(isNear(volume, 0.55), "\(volume)")
        }

        /// The fingers left, and the pointer too. A mouse that turns smoothly now is for the page.
        @Test(arguments: [[], [10, 5]] as [[Int32]]) func anEndedSwipeLetsGoOfTheSlider(momentum: [Int32]) throws {
            let pointer = SliderPointer(sound.dropdown)
            try pointer.enter("Output volume")
            try pointer.swipe([4, 4, 4, 4, 4], momentum: momentum)
            try pointer.leave("Output volume")
            try pointer.turnSmoothly([10, 10, 10])
            try pointer.notch()
            #expect(isNear(volume, 0.55), "\(volume)")
        }

        @Test func aMouseThatTurnsSmoothlyMovesOnlyTheSliderItIsOn() throws {
            let pointer = SliderPointer(sound.dropdown)
            try pointer.turnSmoothly([10, 10])
            #expect(isNear(volume, 0.45))
            try pointer.enter("Output volume")
            try pointer.turnSmoothly([10, 10], after: 1)
            #expect(isNear(volume, 0.55), "\(volume)")
            try pointer.leave("Output volume")
            try pointer.turnSmoothly([10, 10])
            #expect(isNear(volume, 0.55))
        }

        // MARK: An app that goes away under a drag

        @Test(arguments: RowFate.allCases) func aDragEndsWithItsRow(fate: RowFate) async throws {
            let others = ["com.apple.Safari", "com.apple.podcasts"]
            let before = others.map { sound.setting($0) }
            try await ActiveApp.pretending {
                let pointer = SliderPointer(sound.dropdown)
                ActiveApp.show(pointer.window)
                let frame = pointer.window.convertFromScreen(try pointer.slider("Music volume").frame)
                let start = CGPoint(x: frame.minX + frame.width * 0.2, y: frame.midY)
                var (moves, atItsEnd) = (0, 0.0)
                Mouse.dragAtOnce(from: start, to: CGPoint(x: start.x + 60, y: start.y), in: pointer.window) {
                    moves += 1
                    guard moves == 5 else { return }
                    switch fate {
                    case .quits:
                        sound.apps.running.removeAll { $0.identity.id == Self.music }
                        sound.monitor.appAudio.refresh()
                    case .isHidden: sound.monitor.appAudio.hide(app: Self.music)
                    case .isPinned: sound.monitor.appAudio.togglePin(app: Self.music)
                    }
                    atItsEnd = sound.setting(Self.music).volume
                }
                let now = sound.setting(Self.music).volume
                #expect(atItsEnd > 0.35)
                // Pinned, it is the same app: the drag may go on or end, and no further than the hand went,
                // which is 60 points on a track of at least 84 for 200%.
                #expect(fate == .isPinned ? now <= 0.4 + 60 / 84 * 2 : now == atItsEnd, "\(atItsEnd) \(now)")
            }
            #expect(others.map { sound.setting($0) } == before)
        }
    }
}
