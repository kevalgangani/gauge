import AppKit
import Testing

@testable import SwitcherFeature

/// Pins how the switcher closes Gauge's own windows: AppKit animates both, in a loop of its own that
/// must not run inside the switcher's task.
@Suite(.serialized) @MainActor struct OwnWindowClosingTests {
    private let desk = RealWindowDesk { _ in nil }

    @Test func aWindowIsClosedOutsideOfTheTask() async throws {
        let window = RecordingWindow.shown()
        defer { window.close() }
        #expect(await desk.pressClose(window.number, of: OwnWindows.pid))
        #expect(await window.settles { $0 == ["close"] })
        #expect(!window.wasInATask)
    }

    /// It would go into fullscreen otherwise.
    @Test(arguments: [false, true])
    func onlyAFullscreenWindowLeavesIt(isFullscreen: Bool) async throws {
        let window = RecordingWindow.shown()
        defer { window.close() }
        window.isFullscreen = isFullscreen
        await desk.leaveFullscreen(window.number, of: OwnWindows.pid)
        if isFullscreen {
            #expect(await window.settles { $0 == ["fullscreen"] })
        } else {
            try await Task.sleep(for: .milliseconds(200))
            #expect(window.calls.isEmpty)
        }
        #expect(!window.wasInATask)
    }
}

/// Notes what it is asked instead of doing it.
@MainActor
private final class RecordingWindow: NSWindow {
    private(set) var calls: [String] = []
    private(set) var wasInATask = false
    var isFullscreen = false

    var number: CGWindowID { CGWindowID(windowNumber) }

    static func shown() -> RecordingWindow {
        let window = RecordingWindow(
            contentRect: NSRect(x: 0, y: 0, width: 200, height: 100), styleMask: [.titled, .closable],
            backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.alphaValue = 0
        window.orderFrontRegardless()
        return window
    }

    override var styleMask: NSWindow.StyleMask {
        get { isFullscreen ? super.styleMask.union(.fullScreen) : super.styleMask }
        set { super.styleMask = newValue }
    }

    override func performClose(_ sender: Any?) { note("close") }
    override func toggleFullScreen(_ sender: Any?) { note("fullscreen") }

    private func note(_ call: String) {
        calls.append(call)
        if withUnsafeCurrentTask(body: { $0 != nil }) { wasInATask = true }
    }

    func settles(_ condition: ([String]) -> Bool) async -> Bool {
        for _ in 0..<100 {
            if condition(calls) { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return condition(calls)
    }
}
