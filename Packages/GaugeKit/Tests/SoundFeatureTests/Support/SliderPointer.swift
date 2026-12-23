import AppKit
import GaugeTestSupport
import GaugeUI
import SwiftUI
import Testing

/// The pointer, the scroll wheel and the arrow keys on the sliders of a view, in a window nobody sees.
///
/// The events carry their own time and place, so a test doesn't depend on how busy the Mac is or on
/// where its real pointer is.
@MainActor
final class SliderPointer {
    let window: NSWindow
    /// How many scrolls no slider took, so the page has them.
    private(set) var passedOn = 0
    private var listener: Any?
    /// Where the pointer is, which the wheel's events say too.
    private var place = CGPoint(x: 100, y: 100)
    private var now = ProcessInfo.processInfo.systemUptime

    init(_ view: some View) {
        window = Mouse.window(for: ZStack {})
        // AppKit asks the newest listener first, and the older ones only if that one passes the event on.
        // So this one is there before the view's.
        listener = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            MainActor.assumeIsolated { self?.passedOn += 1 }
            return event
        }
        window.contentView = Mouse.window(for: view).contentView
        window.contentView?.layoutSubtreeIfNeeded()
    }

    isolated deinit {
        listener.map(NSEvent.removeMonitor)
        window.close()
    }

    private func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }

    private func views() throws -> [NSView] {
        let content = try #require(window.contentView)
        content.layoutSubtreeIfNeeded()
        return all(content)
    }

    /// The slider called `label`, as VoiceOver has it.
    func slider(_ label: String) throws -> AccessibilityElement {
        let root = AccessibilityElement(of: try #require(window.contentView))
        return try #require(
            root.all.first { $0.role == NSAccessibility.Role.slider.rawValue && $0.label.hasPrefix(label) }, "\(label)")
    }

    /// Where the knob is.
    func knob(_ label: String) throws -> Double { try #require(Double(try slider(label).text)) }

    private func tracker(of label: String) throws -> HoverTracker.TrackingView {
        let frame = try slider(label).frame
        let trackers = try views().compactMap { $0 as? HoverTracker.TrackingView }
        return try #require(
            trackers.first { tracker in
                let area = window.convertToScreen(tracker.convert(tracker.bounds, to: nil))
                return area.width > 60 && abs(area.midX - frame.midX) < 8 && abs(area.midY - frame.midY) < 8
            }, "\(label)")
    }

    private func crossing(_ type: NSEvent.EventType) throws -> NSEvent {
        try #require(
            NSEvent.enterExitEvent(
                with: type, location: .zero, modifierFlags: [], timestamp: now, windowNumber: window.windowNumber,
                context: nil, eventNumber: 0, trackingNumber: 0, userData: nil))
    }

    /// The pointer moves onto the slider; or the slider comes under it, when the page scrolls.
    func enter(_ label: String, byScrolling: Bool = false) throws {
        try tracker(of: label).mouseEntered(with: crossing(.mouseEntered))
        if !byScrolling { place.x += 50 }
    }

    /// The pointer moves a little, on the same slider.
    func move() { place.x += 10 }

    func leave(_ label: String) throws { try tracker(of: label).mouseExited(with: crossing(.mouseExited)) }

    /// One step of a mouse wheel, `pause` seconds after the last event.
    func notch(up isUp: Bool = true, after pause: Double = 0.1) throws {
        now += pause
        let wheel = try #require(
            CGEvent(
                scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: isUp ? 1 : -1, wheel2: 0, wheel3: 0))
        try send(wheel)
    }

    /// Two fingers on a trackpad: `points` one after the other, up being positive.
    func swipe(_ points: [Int32], after pause: Double = 0.1) throws {
        now += pause
        for (index, distance) in points.enumerated() {
            now += 0.01
            let wheel = try #require(
                CGEvent(
                    scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: distance, wheel2: 0, wheel3: 0))
            let phase: CGScrollPhase = index == 0 ? .began : index == points.count - 1 ? .ended : .changed
            wheel.setIntegerValueField(.scrollWheelEventScrollPhase, value: Int64(phase.rawValue))
            try send(wheel)
        }
    }

    private func send(_ wheel: CGEvent) throws {
        wheel.timestamp = CGEventTimestamp(now * 1_000_000_000)
        wheel.location = place
        NSApplication.shared.sendEvent(try #require(NSEvent(cgEvent: wheel)))
    }

    /// Gives the slider the keyboard, as Tab does with Keyboard Navigation on.
    func focus(_ label: String) async throws {
        let frame = try slider(label).frame
        let stop = try views().first { view in
            guard "\(type(of: view))".contains("KeyViewProxy") else { return false }
            let area = window.convertToScreen(view.convert(view.bounds, to: nil))
            return area.width > 60 && abs(area.midX - frame.midX) < 8 && abs(area.midY - frame.midY) < 8
        }
        window.makeFirstResponder(try #require(stop, "\(label)"))
        // SwiftUI moves its own focus there in the next update.
        try await Task.sleep(for: .milliseconds(150))
    }

    func pressRight() async throws { try await ActiveApp.press("\u{F703}", code: 124, in: window) }
}
