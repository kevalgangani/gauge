import AppKit
import Testing

@testable import GaugeTestSupport
@testable import SwitcherFeature

/// Pins how the switcher closes Gauge's own windows: AppKit animates both, in a loop of its own that
/// must not run inside the switcher's task.
@Suite(.showsNothing, .serialized) @MainActor struct OwnWindowClosingTests {
    private let desk = RealWindowDesk { _ in nil }

    @Test func aWindowIsClosedOutsideOfTheTask() async throws {
        let window = RecordingWindow.shown()
        defer { window.close() }
        #expect(await desk.pressClose(window.number, of: OwnWindows.pid))
        #expect(await waitUntil { window.calls == ["close"] })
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
            #expect(await waitUntil { window.calls == ["fullscreen"] })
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
    /// How deep the main run loop is while a test's own code runs.
    private let loops = MainLoopKeeper.innerLoops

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
        // In a loop that another test runs to press something, the task is that test's.
        guard MainLoopKeeper.innerLoops == loops else { return }
        if withUnsafeCurrentTask(body: { $0 != nil }) { wasInATask = true }
    }
}
