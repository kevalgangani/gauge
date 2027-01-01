import AppKit
import Testing

/// Clicks that a test only says have happened.
@MainActor
enum HandledClick {
    /// Makes `type` the event being handled, as when macOS sends a click to the app.
    static func handle(_ type: NSEvent.EventType, flags: NSEvent.ModifierFlags = []) throws {
        let event = try #require(
            NSEvent.mouseEvent(
                with: type, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
                eventNumber: 0, clickCount: 1, pressure: 0))
        NSApp.postEvent(event, atStart: true)
        _ = NSApp.nextEvent(matching: .any, until: .now + 1, inMode: .default, dequeue: true)
        #expect(NSApp.currentEvent?.type == type)
    }
}
