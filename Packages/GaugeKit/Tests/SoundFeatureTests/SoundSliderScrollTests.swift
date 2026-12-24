import AppKit
import GaugeUI
import Observation
import SwiftUI
import Testing

@testable import SoundFeature

extension WheelTests {
    /// Pins that scrolling over a slider moves it in the dropdown, and never in a picture of the
    /// dropdown: scrolling a page of Settings would then change the Mac's volume.
    @Suite(.serialized) @MainActor struct SoundSliderScrollTests {
        @Test func scrollingMovesTheSliderButNotOneInAPicture() throws {
            #expect(try volume(afterScrollingOver: { $0 }) > 0.5)
            #expect(try volume(afterScrollingOver: { $0.asPicture() }) == 0.5)
        }

        private func volume(afterScrollingOver wrapped: (SliderHost) -> some View) throws -> Double {
            let model = Volume()
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 200, height: 60), styleMask: [.titled], backing: .buffered,
                defer: false)
            window.isReleasedWhenClosed = false
            defer { window.close() }
            let host = NSHostingView(rootView: wrapped(SliderHost(model: model)))
            window.contentView = host
            host.layoutSubtreeIfNeeded()
            // The pointer comes to rest over it.
            let entered = try #require(
                NSEvent.enterExitEvent(
                    with: .mouseEntered, location: .zero, modifierFlags: [], timestamp: 0,
                    windowNumber: window.windowNumber,
                    context: nil, eventNumber: 0, trackingNumber: 0, userData: nil))
            for tracker in trackers(in: host) { tracker.mouseEntered(with: entered) }
            let wheel = CGEvent(
                scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: 1, wheel2: 0, wheel3: 0)
            NSApplication.shared.sendEvent(try #require(wheel.flatMap(NSEvent.init(cgEvent:))))
            for tracker in trackers(in: host) { tracker.mouseExited(with: entered) }
            return model.value
        }

        private func trackers(in view: NSView) -> [HoverTracker.TrackingView] {
            view.subviews.flatMap { ($0 as? HoverTracker.TrackingView).map { [$0] } ?? trackers(in: $0) }
        }
    }
}

@MainActor @Observable
private final class Volume {
    var value = 0.5
}

private struct SliderHost: View {
    @Bindable var model: Volume

    var body: some View {
        SoundSlider(level: SoundLevel($model.value), label: Text(verbatim: "Volume"), spokenValue: "")
            .frame(width: 180)
    }
}
