import AppKit
import GaugeTestSupport
import GaugeUI
import SwiftUI
import Testing

@testable import SoundFeature

extension WheelTests {
    /// Pins that a volume moves only by the step somebody makes, from where it is at that moment. A jump
    /// could hurt somebody's ears: the volume keys, another app or another output change it any time.
    @Suite(.serialized, .survivesRunLoopStops) @MainActor struct SoundVolumeJumpTests {
        private let sound = SampleSound()

        private var volume: Float { sound.hardware.volumes[3] ?? -1 }

        /// The system changes something outside Gauge.
        private func system(_ change: (FakeSoundHardware) -> Void) {
            change(sound.hardware)
            sound.hardware.report()
        }

        private func isNear(_ value: some BinaryFloatingPoint, _ expected: Double) -> Bool {
            abs(Double(value) - expected) < 0.002
        }

        // MARK: The wheel

        @Test func everyNotchGoesOnFromTheLast() throws {
            let pointer = SliderPointer(sound.dropdown)
            try pointer.enter("Output volume")
            for expected in [0.5, 0.55, 0.6, 0.65] {
                try pointer.notch()
                #expect(isNear(volume, expected), "\(volume)")
            }
            try pointer.notch(up: false)
            #expect(isNear(volume, 0.6))
        }

        /// The pointer rests on the slider while the volume keys turn the Mac down.
        @Test func aNotchStartsFromWhatTheSystemSetMeanwhile() throws {
            system { $0.volumes[3] = 0.8 }
            let pointer = SliderPointer(sound.dropdown)
            try pointer.enter("Output volume")
            system { $0.volumes[3] = 0.1 }
            try pointer.notch()
            #expect(isNear(volume, 0.15), "\(volume)")
        }

        @Test func aNotchMovesTheOutputThatIsInUseNow() throws {
            system { $0.volumes = [3: 0.8, 1: 0.2, 5: 0.5] }
            let pointer = SliderPointer(sound.dropdown)
            try pointer.enter("Output volume")
            try pointer.notch()
            system { $0.defaultID = 1 }
            try pointer.notch()
            #expect(isNear(sound.hardware.volumes[1] ?? -1, 0.25))
            #expect(isNear(sound.hardware.volumes[3] ?? -1, 0.85))
        }

        @Test func theMicrophoneAndTheAppsGoOnFromWhereTheyAreToo() throws {
            let pointer = SliderPointer(sound.dropdown)
            try pointer.enter("Input level")
            system { $0.inputVolumes[10] = 0.2 }
            try pointer.notch()
            #expect(isNear(sound.hardware.inputVolumes[10] ?? -1, 0.25))
            try pointer.leave("Input level")

            try pointer.enter("Music volume")
            sound.monitor.appAudio.setVolume(0.1, app: "com.apple.Music")
            try pointer.notch(after: 1)
            #expect(isNear(sound.setting("com.apple.Music").volume, 0.2))
        }

        /// The slider holds on to 100%, but not for good.
        @Test func aSlowSwipeGetsPastOneHundredPercent() throws {
            sound.monitor.appAudio.setVolume(0.98, app: "com.apple.Music")
            let pointer = SliderPointer(sound.dropdown)
            try pointer.enter("Music volume")
            try pointer.swipe(Array(repeating: 1, count: 14))
            let volume = sound.setting("com.apple.Music").volume
            #expect(volume > 1.05 && volume < 1.2, "\(volume)")
        }

        @Test func oneNotchIsOneChange() throws {
            let pointer = SliderPointer(sound.dropdown)
            try pointer.enter("Input level")
            let before = sound.hardware.inputWrites
            try pointer.notch()
            #expect(sound.hardware.inputWrites == before + 1)
        }

        // MARK: A scroll that isn't for the slider

        /// The list scrolls under the pointer until a slider is there. Turning on, it must scroll on.
        @Test(arguments: [0.1, 5]) func aScrollThatBeganElsewhereTurnsNothingUp(pause: Double) throws {
            let pointer = SliderPointer(sound.dropdown)
            try pointer.notch(up: false)
            try pointer.enter("Music volume", byScrolling: true)
            for _ in 0..<3 { try pointer.notch(after: pause) }
            #expect(sound.setting("com.apple.Music").volume == 0.35)
            try pointer.swipe([4, 4, 4], after: pause)
            #expect(sound.setting("com.apple.Music").volume == 0.35)
        }

        /// Moved onto a slider while the wheel still turns; then used on purpose.
        @Test func theSliderAnswersOnceThePointerCameAndTheWheelRested() throws {
            let pointer = SliderPointer(sound.dropdown)
            try pointer.notch(up: false)
            try pointer.enter("Music volume")
            try pointer.notch()
            #expect(sound.setting("com.apple.Music").volume == 0.35)
            pointer.move()
            try pointer.notch(after: 1)
            #expect(isNear(sound.setting("com.apple.Music").volume, 0.45))
        }

        /// From one slider to the next while the wheel turns: the second one waits as well.
        @Test func theNextSliderWaitsForTheWheelToRest() throws {
            let pointer = SliderPointer(sound.dropdown)
            for (first, second, id) in [
                ("Music", "Safari", "com.apple.Safari"), ("Safari", "Music", "com.apple.Music"),
            ] {
                pointer.move()
                try pointer.enter("\(first) volume")
                try pointer.notch(after: 1)
                try pointer.leave("\(first) volume")
                try pointer.enter("\(second) volume")
                let before = sound.setting(id).volume
                try pointer.notch()
                #expect(sound.setting(id).volume == before)
                pointer.move()
                try pointer.notch(after: 1)
                #expect(isNear(sound.setting(id).volume, before + 0.1))
                try pointer.leave("\(second) volume")
            }
        }

        private func scroll() throws -> SliderScrolls.Scroll {
            let wheel = CGEvent(
                scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: 1, wheel2: 0, wheel3: 0)
            return SliderScrolls.Scroll(try #require(wheel.flatMap(NSEvent.init(cgEvent:))))
        }

        /// As the microphone's level is during Mic Mute. The page then scrolls on.
        @Test func aDisabledSliderPassesTheWheelOn() throws {
            let target = SliderScrolls.Target()
            var moves = 0
            target.move = { _ in moves += 1 }
            for isEnabled in [true, false] {
                let scrolls = SliderScrolls()
                target.isEnabled = isEnabled
                scrolls.pointerEntered(target, in: nil)
                #expect(try scrolls.takes(scroll()) == isEnabled)
            }
            #expect(moves == 1)
        }

        @Test func duringMicMuteTheLevelIsDisabled() async throws {
            sound.monitor.toggleMicMute()
            let pointer = SliderPointer(sound.dropdown)
            #expect(try !pointer.slider("Input level").isEnabled)
            try pointer.enter("Input level")
            try pointer.notch()
            sound.monitor.toggleMicMute()
            // That notch was the page's, so the scroll stays with the page now that the slider is enabled.
            await waitUntil { (try? pointer.slider("Input level").isEnabled) == true }
            try await Task.sleep(for: .milliseconds(50))
            try pointer.notch()
            #expect(sound.hardware.inputVolumes[10] == 0.7)
            pointer.move()
            try pointer.notch(after: 1)
            #expect(isNear(sound.hardware.inputVolumes[10] ?? -1, 0.75))
        }

        /// A dropdown that closes under the pointer doesn't always hear that it left. Scrolling a page of
        /// Settings is nothing to its sliders then.
        @Test func aScrollInAnotherWindowIsNotForTheSlider() throws {
            let (dropdown, settings) = (NSWindow(), NSWindow())
            for window in [dropdown, settings] { window.isReleasedWhenClosed = false }
            let target = SliderScrolls.Target()
            for (window, isTaken) in [(settings, false), (dropdown, true)] {
                let scrolls = SliderScrolls()
                scrolls.pointerEntered(target, in: dropdown)
                var scroll = try scroll()
                scroll.windowNumber = window.windowNumber
                #expect(scrolls.takes(scroll) == isTaken)
            }
        }

        // MARK: A drag

        /// The driver rounds to a tenth. The knob stays under the pointer until it is let go.
        @Test func duringADragTheKnobFollowsThePointer() async throws {
            let device = RoundingDevice()
            try await ActiveApp.pretending {
                let pointer = SliderPointer(RoundingHost(device: device).padding(20))
                try await ActiveApp.bringToFront(pointer.window)
                let frame = pointer.window.convertFromScreen(try pointer.slider("Volume").frame)
                var knobs: [Double] = []
                try await Mouse.drag(
                    from: CGPoint(x: frame.midX, y: frame.midY), to: CGPoint(x: frame.midX + 26, y: frame.midY),
                    in: pointer.window
                ) {
                    if let knob = try? pointer.knob("Volume") { knobs.append(knob) }
                }
                #expect(knobs.isEmpty || Set(knobs.map { Int($0 * 100) }).count > 4, "\(knobs)")
                #expect(isNear(try pointer.knob("Volume"), device.volume))
            }
        }

        /// Near 100% the knob says what is heard, and the slider isn't orange yet.
        @Test func nearOneHundredPercentTheKnobHoldsToo() async throws {
            sound.monitor.appAudio.setVolume(0.9, app: "com.apple.Music")
            try await ActiveApp.pretending {
                let pointer = SliderPointer(sound.dropdown)
                try await ActiveApp.bringToFront(pointer.window)
                let frame = pointer.window.convertFromScreen(try pointer.slider("Music volume").frame)
                let start = CGPoint(x: frame.minX + frame.width * 0.455, y: frame.midY)
                var pairs: [(knob: Double, volume: Double)] = []
                try await Mouse.drag(from: start, to: CGPoint(x: start.x + 14, y: start.y), in: pointer.window) {
                    guard let knob = try? pointer.knob("Music volume") else { return }
                    pairs.append((knob, sound.setting("com.apple.Music").volume))
                }
                #expect(pairs.allSatisfy { isNear($0.knob, $0.volume) }, "\(pairs)")
                #expect(pairs.isEmpty || pairs.contains { $0.volume == 1 })
            }
        }

        // MARK: Keys

        @Test func aKeyStartsFromWhatTheSystemSetMeanwhile() async throws {
            try await ActiveApp.pretending {
                let pointer = SliderPointer(sound.dropdown)
                try await ActiveApp.bringToFront(pointer.window)
                try await pointer.focus("Output volume")
                try await pointer.pressRight()
                let first = volume
                #expect(first > 0.45 && first <= 0.56)
                // The knob follows the system again, though a key has no end as a drag has.
                system { $0.volumes[3] = 0.1 }
                try await Task.sleep(for: .milliseconds(100))
                #expect(isNear(try pointer.knob("Output volume"), 0.1))
                try await pointer.pressRight()
                #expect(isNear(volume, 0.1 + Double(first - 0.45)), "\(volume)")
            }
        }

        // MARK: Closed and opened again

        @Test func openedAgainTheKnobIsWhereTheVolumeIs() async throws {
            try await ActiveApp.pretending {
                let shown = Shown()
                let pointer = SliderPointer(ShownHost(shown: shown, dropdown: AnyView(sound.dropdown)))
                try await ActiveApp.bringToFront(pointer.window)
                try pointer.enter("Output volume")
                try pointer.notch()
                #expect(isNear(volume, 0.5))
                try await pointer.focus("Output volume")
                try await pointer.pressRight()
                #expect(isNear(volume, 0.6), "\(volume)")
                shown.isShown = false
                try await Task.sleep(for: .milliseconds(100))
                system { $0.volumes[3] = 0.2 }
                shown.isShown = true
                try await Task.sleep(for: .milliseconds(100))
                #expect(isNear(try pointer.knob("Output volume"), 0.2))
                try pointer.enter("Output volume")
                try pointer.notch(after: 1)
                #expect(isNear(volume, 0.25), "\(volume)")
            }
        }
    }
}

@MainActor @Observable
private final class Shown {
    var isShown = true
}

private struct ShownHost: View {
    let shown: Shown
    let dropdown: AnyView

    var body: some View { if shown.isShown { dropdown } }
}

@MainActor @Observable
private final class RoundingDevice {
    var volume = 0.5 { didSet { if volume != oldValue { volume = (volume * 10).rounded() / 10 } } }
}

private struct RoundingHost: View {
    @Bindable var device: RoundingDevice

    var body: some View {
        SoundSlider(level: SoundLevel($device.volume), label: Text(verbatim: "Volume"), spokenValue: "").frame(
            width: 180)
    }
}
