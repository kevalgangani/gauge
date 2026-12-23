import AppKit
import ColorSync
import CoreGraphics

/// The Mac's own Spaces: read from the window server, moved with the user's shortcuts.
struct DesktopSpaces: SpaceDesk {
    /// macOS's numbers for "Move left a space" and "Move right a space", as listed under
    /// `AppleSymbolicHotKeys` in its `com.apple.symbolichotkeys` settings. Unchanged, they read
    /// back as Control with key 123 (left arrow) and key 124 (right arrow).
    private static let moveLeft: Int32 = 79
    private static let moveRight: Int32 = 81

    var now: ContinuousClock.Instant { .now }

    func place(of window: CGWindowID) -> SpacePlace {
        guard let spaces = WindowServer.spaces(of: window), let topology = Self.topology() else { return .unknown }
        return topology.place(of: spaces)
    }

    func pressShortcut(_ direction: SpaceDirection, toReach window: CGWindowID) -> Bool {
        let hotKey = direction == .left ? Self.moveLeft : Self.moveRight
        guard WindowServer.isSymbolicHotKeyEnabled(hotKey) == true,
            let shortcut = WindowServer.symbolicHotKey(hotKey),
            let spaces = WindowServer.spaces(of: window), let topology = Self.topology(),
            topology.shortcutsReach(spaces, pointerDisplay: Self.pointerDisplay())
        else { return false }
        return Self.press(key: shortcut.keyCode, flags: CGEventFlags(rawValue: UInt64(shortcut.modifiers)))
    }

    func waitForSpaceChange(until deadline: ContinuousClock.Instant) async -> Bool {
        let (answers, answer) = AsyncStream.makeStream(of: Bool.self)
        let center = NSWorkspace.shared.notificationCenter
        let observer = center.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: nil
        ) { _ in answer.yield(true) }
        let timer = Task {
            try await Task.sleep(until: deadline, clock: .continuous)
            answer.yield(false)
        }
        defer {
            center.removeObserver(observer)
            timer.cancel()
        }
        // Cancelling the task ends the stream without an answer.
        for await changed in answers { return changed }
        return false
    }

    private static func topology() -> SpaceTopology? {
        SpaceTopology(managedDisplaySpaces: WindowServer.managedDisplaySpaces())
    }

    /// The window server's name for the display the pointer is on: its UUID.
    private static func pointerDisplay() -> String? {
        guard let point = CGEvent(source: nil)?.location else { return nil }
        var display: CGDirectDisplayID = 0
        var count: UInt32 = 0
        guard CGGetDisplaysWithPoint(point, 1, &display, &count) == .success, count > 0,
            let uuid = CGDisplayCreateUUIDFromDisplayID(display)?.takeRetainedValue()
        else { return nil }
        return CFUUIDCreateString(nil, uuid) as String?
    }

    /// Presses and releases a key where a keyboard's own events come in, which is where macOS
    /// looks for its shortcuts. The modifiers are only those of the shortcut: a source with a
    /// state of its own leaves out any the user still holds from choosing the window.
    private static func press(key: CGKeyCode, flags: CGEventFlags) -> Bool {
        let source = CGEventSource(stateID: .privateState)
        let events = [true, false].compactMap { isDown in
            CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: isDown)
        }
        guard events.count == 2 else { return false }
        for event in events {
            event.flags = flags
            event.post(tap: .cghidEventTap)
        }
        return true
    }
}
