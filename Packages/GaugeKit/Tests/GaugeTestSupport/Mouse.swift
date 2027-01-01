import AppKit
import SwiftUI

/// Moves the mouse in a window that is on no screen, without touching the real pointer.
@MainActor
public enum Mouse {
    /// A window with `view` at its top, as wide as a dropdown, that takes clicks and keys.
    public static func window(for view: some View) -> NSWindow {
        let window = ActiveApp.Window(
            contentRect: CGRect(x: 0, y: 0, width: 320, height: 800), styleMask: [.titled], backing: .buffered,
            defer: false)
        window.isReleasedWhenClosed = false
        let host = NSHostingView(
            rootView: VStack(spacing: 0) {
                view
                Spacer(minLength: 0)
            })
        // Else SwiftUI works out how small and how large the window may get, which takes a third of the time.
        host.sizingOptions = []
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        return window
    }

    private static func event(_ type: NSEvent.EventType, _ point: CGPoint, in window: NSWindow) -> NSEvent? {
        NSEvent.mouseEvent(
            with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
    }

    /// Presses at `start`, moves to `end` in steps and lets go.
    ///
    /// A control takes the moves out of the app's queue in a loop of its own, while SwiftUI is sent them
    /// one by one. So they are queued first, and whatever is still there afterwards is sent.
    ///
    /// `onMove` is called after each move that went through the window, to look at the view meanwhile. A
    /// control with a loop of its own takes them all at once, and nothing is called.
    public static func drag(
        from start: CGPoint, to end: CGPoint, in window: NSWindow, onMove: @escaping @MainActor () -> Void = {}
    ) async throws {
        dragAtOnce(from: start, to: end, in: window, onMove: onMove)
        try await Task.sleep(for: .milliseconds(100))
    }

    /// The same as by a slow hand: `onMove` runs after each move, with its number from 1, and what the views do in the
    /// meantime is done. For views of SwiftUI only.
    public static func dragSlowly(
        from start: CGPoint, to end: CGPoint, in window: NSWindow, onMove: @escaping @MainActor (Int) async -> Void
    ) async {
        let steps = 12
        if let pressed = event(.leftMouseDown, start, in: window) { window.sendEvent(pressed) }
        for step in 1...steps {
            let share = CGFloat(step) / CGFloat(steps)
            let point = CGPoint(x: start.x + (end.x - start.x) * share, y: start.y + (end.y - start.y) * share)
            if let moved = event(.leftMouseDragged, point, in: window) { window.sendEvent(moved) }
            await onMove(step)
        }
        if let released = event(.leftMouseUp, end, in: window) { window.sendEvent(released) }
    }

    /// The same without waiting afterwards. What was dragged has done what it does when this returns, and
    /// what SwiftUI draws anew because of it comes later.
    public static func dragAtOnce(
        from start: CGPoint, to end: CGPoint, in window: NSWindow, onMove: @escaping @MainActor () -> Void = {}
    ) {
        let steps = 12
        for step in 1...steps {
            let share = CGFloat(step) / CGFloat(steps)
            let point = CGPoint(x: start.x + (end.x - start.x) * share, y: start.y + (end.y - start.y) * share)
            if let moved = event(.leftMouseDragged, point, in: window) { NSApp.postEvent(moved, atStart: false) }
        }
        // A hand rests before it lets go. macOS 27.0 hands a move on with the next event only, and now and then
        // not with the release: a drag that ends with its last move can end one move too early.
        if let rested = event(.leftMouseDragged, end, in: window) { NSApp.postEvent(rested, atStart: false) }
        if let released = event(.leftMouseUp, end, in: window) { NSApp.postEvent(released, atStart: false) }
        var moves = 0
        inOwnRunLoop {
            if let pressed = event(.leftMouseDown, start, in: window) { window.sendEvent(pressed) }
            let rest: NSEvent.EventTypeMask = [.leftMouseDragged, .leftMouseUp]
            while let next = NSApp.nextEvent(matching: rest, until: nil, inMode: .eventTracking, dequeue: true) {
                window.sendEvent(next)
                guard next.type == .leftMouseDragged else { continue }
                moves += 1
                if moves <= steps { onMove() }
            }
        }
    }
}
