import AppKit

/// Lets a test click and type in a window while another app is in front, as it always is when tests
/// run: SwiftUI takes the first click in an app that isn't active as one that only activates it.
@MainActor
public enum ActiveApp {
    /// A window that says it has the keyboard. AppKit also asks from other threads.
    public final class Window: NSWindow {
        nonisolated override public var isKeyWindow: Bool { true }
        nonisolated override public var canBecomeKey: Bool { true }
    }

    /// Runs `body` while the app says it is the active one.
    public static func pretending<Result>(_ body: () async throws -> Result) async rethrows -> Result {
        let isActive = #selector(getter: NSApplication.isActive)
        guard let method = class_getInstanceMethod(NSApplication.self, isActive) else { return try await body() }
        let yes: @convention(block) (NSApplication) -> Bool = { _ in true }
        let real = method_setImplementation(method, imp_implementationWithBlock(yes))
        defer { method_setImplementation(method, real) }
        return try await body()
    }

    /// Puts `window` on screen, invisible, ready for clicks: the first one only makes it the front one.
    public static func bringToFront(_ window: NSWindow) async throws {
        window.alphaValue = 0
        window.orderFrontRegardless()
        try await Task.sleep(for: .milliseconds(300))
        try await click(CGPoint(x: 2, y: 2), in: window)
    }

    /// Clicks at `point` in `window`.
    public static func click(_ point: CGPoint, in window: NSWindow) async throws {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = NSEvent.mouseEvent(
                with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
            if let event { window.sendEvent(event) }
            try await Task.sleep(for: .milliseconds(50))
        }
        try await Task.sleep(for: .milliseconds(200))
    }

    /// Presses a key in `window`: its characters and its key code.
    public static func press(_ characters: String, code: UInt16, in window: NSWindow) async throws {
        let event = NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, characters: characters,
            charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)
        if let event { window.sendEvent(event) }
        try await Task.sleep(for: .milliseconds(150))
    }
}
