import AppKit

/// Lets a test click and type in a window while another app is in front, as it always is when tests
/// run: SwiftUI takes the first click in an app that isn't active as one that only activates it.
@MainActor
public enum ActiveApp {
    /// A window that says it has the keyboard.
    public final class Window: NSWindow {
        override public var isKeyWindow: Bool { true }
        override public var canBecomeKey: Bool { true }

        /// With a title, macOS would bring it onto a screen when it is shown.
        override public func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    }

    /// How many tests pretend at the moment, and the real answer to put back after the last one.
    private static var pretenders = 0
    private static var real: IMP?

    /// Runs `body` while the app says it is the active one. Suites run at the same time, so it goes on
    /// saying so until the last of them is done.
    public static func pretending<Result>(_ body: () async throws -> Result) async rethrows -> Result {
        let isActive = #selector(getter: NSApplication.isActive)
        guard let method = class_getInstanceMethod(NSApplication.self, isActive) else { return try await body() }
        if pretenders == 0 {
            let yes: @convention(block) (NSApplication) -> Bool = { _ in true }
            real = method_setImplementation(method, imp_implementationWithBlock(yes))
        }
        pretenders += 1
        defer {
            pretenders -= 1
            if pretenders == 0, let real { method_setImplementation(method, real) }
        }
        return try await body()
    }

    /// Puts `window` on screen, invisible. Clicks, drags and keys reach SwiftUI only in such a window.
    public static func show(_ window: NSWindow) {
        window.alphaValue = 0
        window.orderFrontRegardless()
    }

    /// Puts `window` on screen, invisible, ready for clicks: the first one only makes it the front one.
    public static func bringToFront(_ window: NSWindow) async throws {
        show(window)
        try await Task.sleep(for: .milliseconds(300))
        try await click(CGPoint(x: 2, y: 2), in: window)
    }

    /// The click of ``bringToFront(_:)`` once more, without waiting. Right before a drag, so that nothing can
    /// come between: a drag in a window that lost its place only brings it back, and is lost itself.
    public static func keepInFront(_ window: NSWindow) {
        clickAtOnce(CGPoint(x: 2, y: 2), in: window)
    }

    private static func send(_ type: NSEvent.EventType, at point: CGPoint, to window: NSWindow) {
        let event = NSEvent.mouseEvent(
            with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
        if let event { window.sendEvent(event) }
    }

    /// Clicks at `point` in `window`, and waits for what comes of it.
    ///
    /// Nothing runs between the press and the release. Suites run at the same time, and while the button is down in one
    /// window, SwiftUI passes over a press in another: the drag or click of another test would be lost.
    public static func click(_ point: CGPoint, in window: NSWindow) async throws {
        clickAtOnce(point, in: window)
        try await Task.sleep(for: .milliseconds(300))
    }

    /// Clicks at `point` in `window`, which ``show(_:)`` put on screen, without any waiting: a button has
    /// done what it does when this returns. What SwiftUI draws anew because of it comes later.
    public static func clickAtOnce(_ point: CGPoint, in window: NSWindow) {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] { send(type, at: point, to: window) }
    }

    /// Clicks at `point` until `tookEffect`, five times at most. When the window of another suite came to
    /// the front meanwhile, a click only brings this one back.
    public static func click(_ point: CGPoint, in window: NSWindow, until tookEffect: () -> Bool) async throws {
        for _ in 0..<5 where !tookEffect() { try await click(point, in: window) }
    }

    /// Presses a key in `window`: its characters and its key code.
    public static func press(_ characters: String, code: UInt16, in window: NSWindow) async throws {
        pressAtOnce(characters, code: code, in: window)
        try await Task.sleep(for: .milliseconds(150))
    }

    /// Presses a key without any waiting; see ``clickAtOnce(_:in:)``.
    public static func pressAtOnce(_ characters: String, code: UInt16, in window: NSWindow) {
        let event = NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, characters: characters,
            charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)
        if let event { window.sendEvent(event) }
    }
}
