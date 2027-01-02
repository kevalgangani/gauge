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
    /// Where the pointer is, which the wheel's events say too.
    private var place = CGPoint(x: 100, y: 100)
    private var now = ProcessInfo.processInfo.systemUptime

    init(_ view: some View) {
        window = Mouse.window(for: view)
    }

    isolated deinit { window.close() }

    private func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }

    private func views() throws -> [NSView] {
        let content = try #require(window.contentView)
        content.layoutSubtreeIfNeeded()
        return all(content)
    }

    /// The slider called `label`, as VoiceOver has it; nil while there is none.
    func found(_ label: String) -> AccessibilityElement? {
        window.contentView.flatMap { content in
            AccessibilityElement(of: content).all.first {
                $0.role == NSAccessibility.Role.slider.rawValue && $0.label.hasPrefix(label)
            }
        }
    }

    /// The same where there has to be one.
    func slider(_ label: String) throws -> AccessibilityElement { try #require(found(label), "\(label)") }

    /// Where the knob is.
    func knob(_ label: String) throws -> Double { try #require(Double(try slider(label).text)) }

    /// Whether the knob gets to `value`, once SwiftUI has drawn it anew. It is asked for at each look, as the last move
    /// of a drag can come late.
    func knob(_ label: String, comesTo value: @autoclosure @MainActor () -> Double) async -> Bool {
        await waitUntil { self.found(label).flatMap { Double($0.text) }.map { abs($0 - value()) < 0.002 } ?? false }
    }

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
        try send(Self.wheel(isUp ? 1 : -1, unit: .line))
    }

    /// Two fingers on a trackpad: they move by `points` one after the other, up being positive, and
    /// `momentum` rolls on after that. `onEach` is called before each of the points with its place in the
    /// row.
    func swipe(
        _ points: [Int32], momentum: [Int32] = [], after pause: Double = 0.1, onEach: (Int) -> Void = { _ in }
    ) throws {
        now += pause
        for (index, wheel) in try Self.swipe(points, momentum: momentum).enumerated() {
            // The first is the touch.
            if points.indices.contains(index - 1) { onEach(index - 1) }
            now += 0.01
            try send(wheel)
        }
    }

    /// A mouse that turns smoothly: exact distances, and no word about where it begins and ends.
    func turnSmoothly(_ points: [Int32], after pause: Double = 0.1) throws {
        now += pause
        for distance in points {
            now += 0.01
            try send(Self.wheel(distance))
        }
    }

    private func send(_ wheel: CGEvent) throws {
        wheel.timestamp = CGEventTimestamp(now * 1_000_000_000)
        wheel.location = place
        NSApplication.shared.sendEvent(try #require(NSEvent(cgEvent: wheel)))
    }

    /// The events of a swipe as macOS reports them: the fingers touch, move and leave, then the momentum.
    static func swipe(_ points: [Int32], momentum: [Int32] = []) throws -> [CGEvent] {
        let moves = try points.enumerated().map { try wheel($1, phase: $0 == 0 ? .began : .changed) }
        let rolls = try momentum.enumerated().map { try wheel($1, momentum: $0 == 0 ? .begin : .continuous) }
        let end = rolls.isEmpty ? [] : [try wheel(0, momentum: .end)]
        return [try wheel(0, phase: .mayBegin)] + moves + [try wheel(0, phase: .ended)] + rolls + end
    }

    static func wheel(
        _ distance: Int32, unit: CGScrollEventUnit = .pixel, phase: CGScrollPhase? = nil,
        momentum: CGMomentumScrollPhase? = nil
    ) throws -> CGEvent {
        let wheel = try #require(
            CGEvent(
                scrollWheelEvent2Source: nil, units: unit, wheelCount: 1, wheel1: distance, wheel2: 0, wheel3: 0))
        if let phase { wheel.setIntegerValueField(.scrollWheelEventScrollPhase, value: Int64(phase.rawValue)) }
        if let momentum { wheel.setIntegerValueField(.scrollWheelEventMomentumPhase, value: Int64(momentum.rawValue)) }
        return wheel
    }

    /// Gives the slider the keyboard, as Tab does with Keyboard Navigation on. The window has to be on
    /// screen, invisible: SwiftUI has a place for the keyboard only then.
    func focus(_ label: String) async throws {
        ActiveApp.show(window)
        var stop: NSView?
        _ = await waitUntil {
            stop = (self.found(label)?.frame).flatMap { frame in
                (try? self.views())?.first { view in
                    guard "\(type(of: view))".contains("KeyViewProxy") else { return false }
                    let area = self.window.convertToScreen(view.convert(view.bounds, to: nil))
                    return area.width > 60 && abs(area.midX - frame.midX) < 8 && abs(area.midY - frame.midY) < 8
                }
            }
            return stop != nil
        }
        let place: NSView = try #require(stop, "\(label)")
        window.makeFirstResponder(place)
        // SwiftUI moves its own focus there in the next update.
        #expect(await waitUntil { self.found(label)?.isFocused == true })
    }

    /// Presses an arrow key at once, before anything is drawn anew.
    func arrow(isRight: Bool) throws {
        let characters = isRight ? "\u{F703}" : "\u{F702}"
        let event = NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: now, windowNumber: window.windowNumber,
            context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false,
            keyCode: isRight ? 124 : 123)
        window.sendEvent(try #require(event))
    }
}
