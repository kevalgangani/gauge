import AppKit
import GaugeCore
import GaugeTestSupport
import GaugeUI
import SwiftUI
import Testing

@testable import SoundFeature

/// Everything of the Mac the dropdown can change.
private struct SoundState: Equatable {
    let output: UInt32?
    let input: UInt32?
    let volumes: [UInt32: Float]
    let mutes: [UInt32: Bool]
    let levels: [UInt32: Float]
    let inputMutes: [UInt32: Bool]
    let apps: [AppAudioModel.App]

    @MainActor init(_ sound: SampleSound) {
        output = sound.hardware.defaultID
        input = sound.hardware.defaultInputID
        volumes = sound.hardware.volumes
        mutes = sound.hardware.mutes
        levels = sound.hardware.inputVolumes
        inputMutes = sound.hardware.inputMutes
        apps = sound.monitor.appAudio.apps
    }
}

/// What is tried on the dropdown.
enum PictureAttempt: CaseIterable {
    case scrolling, dragging, clicking, keys
}

extension WheelTests {
    /// Settings shows the dropdown as a picture beside its options. Nothing done to that picture may
    /// change a volume, a device or a mute; the same done to the dropdown itself does.
    @Suite(.showsNothing, .serialized, .survivesRunLoopStops) @MainActor struct SoundPictureTests {
        /// Where the dropdown is tried: every row of it, from top to bottom.
        private static let heights = Array(stride(from: 790.0, to: 40, by: -24))

        /// Does `attempt` everywhere on the dropdown, drawn as a picture or not, and says whether
        /// anything changed.
        private func changes(_ attempt: PictureAttempt, isPicture: Bool) async throws -> Bool {
            let sound = SampleSound()
            let before = SoundState(sound)
            try await ActiveApp.pretending {
                let content = sound.dropdown.environment(
                    \.disclosureSelection, DisclosureSelection(openID: SoundAppRow.rowID("com.apple.Music")))
                let window = Mouse.window(for: Group { if isPicture { content.asPicture() } else { content } })
                defer { window.close() }
                let host = try #require(window.contentView)
                ActiveApp.show(window)
                let isUnchanged = { SoundState(sound) == before }
                switch attempt {
                case .scrolling: try scroll(over: host)
                case .dragging:
                    for y in Self.heights where isUnchanged() {
                        Mouse.dragAtOnce(from: CGPoint(x: 200, y: y), to: CGPoint(x: 240, y: y), in: window)
                    }
                case .clicking:
                    for y in Self.heights where isUnchanged() {
                        ActiveApp.clickAtOnce(CGPoint(x: 60, y: y), in: window)
                    }
                case .keys: try await pressKeys(in: window, while: isUnchanged)
                }
                // What anything of it set off is there once SwiftUI has nothing more to draw.
                host.layoutSubtreeIfNeeded()
                try await Task.sleep(for: .milliseconds(100))
            }
            return SoundState(sound) != before
        }

        @Test(arguments: PictureAttempt.allCases) func aPictureOfTheDropdownChangesNothing(_ attempt: PictureAttempt)
            async throws
        {
            #expect(try await !changes(attempt, isPicture: true))
        }

        /// Without this the test above could be true of anything.
        @Test(arguments: PictureAttempt.allCases) func theDropdownItselfDoes(_ attempt: PictureAttempt) async throws {
            #expect(try await changes(attempt, isPicture: false))
        }

        /// Tells everything that follows the pointer that it is there, and turns the wheel. Each time the
        /// pointer was moved and the wheel had rested, as when somebody means that one.
        private func scroll(over host: NSView) throws {
            let window = try #require(host.window)
            let entered = try #require(
                NSEvent.enterExitEvent(
                    with: .mouseEntered, location: .zero, modifierFlags: [], timestamp: 0,
                    windowNumber: window.windowNumber, context: nil, eventNumber: 0, trackingNumber: 0, userData: nil))
            for (index, tracker) in trackers(in: host).enumerated() {
                // As AppKit does, only those that asked for it.
                tracker.updateTrackingAreas()
                guard !tracker.trackingAreas.isEmpty else { continue }
                tracker.mouseEntered(with: entered)
                let wheel = try #require(
                    CGEvent(
                        scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: 1, wheel2: 0, wheel3: 0))
                wheel.location = CGPoint(x: 100 + index * 20, y: 100)
                wheel.timestamp = CGEventTimestamp(
                    (ProcessInfo.processInfo.systemUptime + Double(index)) * 1_000_000_000)
                NSApplication.shared.sendEvent(try #require(NSEvent(cgEvent: wheel)))
                tracker.mouseExited(with: entered)
            }
        }

        private func trackers(in view: NSView) -> [HoverTracker.TrackingView] {
            view.subviews.flatMap { ($0 as? HoverTracker.TrackingView).map { [$0] } ?? trackers(in: $0) }
        }

        /// Puts the keyboard on everything that can have it, and presses the arrow keys and the space bar.
        ///
        /// Tab stops at most of it only with Keyboard Navigation on in System Settings, so the views that
        /// SwiftUI has for the keyboard get it directly. In a picture there are none.
        private func pressKeys(in window: NSWindow, while isUnchanged: () -> Bool) async throws {
            func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }
            let host = try #require(window.contentView)
            let stops = all(host).filter { "\(type(of: $0))".contains("KeyViewProxy") }
            for stop in stops where isUnchanged() {
                window.makeFirstResponder(stop)
                // SwiftUI moves its own focus there in the next update. Not everything says that it has it.
                _ = await waitUntil(timeout: .milliseconds(200)) {
                    AccessibilityElement(of: host).all.contains(where: \.isFocused)
                }
                ActiveApp.pressAtOnce("\u{F703}", code: 124, in: window)
                ActiveApp.pressAtOnce(" ", code: 49, in: window)
            }
            for _ in 0..<4 {
                try await ActiveApp.press("\t", code: 48, in: window)
                ActiveApp.pressAtOnce("\u{F703}", code: 124, in: window)
                ActiveApp.pressAtOnce(" ", code: 49, in: window)
            }
        }
    }
}
