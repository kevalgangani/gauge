import AppKit
import GaugeTestSupport
import Testing

@testable import Gauge

/// Pins how long the Settings window waits for a page to find its height, by a clock of the test's own.
@MainActor
@Suite(.showsNothing, .serialized)
struct SettingsWindowWaitTests {
    /// What CPU's page asks for as it comes: macOS makes switches too high at first, and there are up to
    /// 60 ms between these. The window must not take one of the first, and moves once.
    @Test func aPageThatIsStillFindingItsHeightMovesTheWindowOnce() async throws {
        let clock = TestClock()
        let sizer = windowSizer(clock: clock)
        let window = try plainWindow()
        defer { window.close() }
        sizer.follow(window)
        let steps = Steps(of: window)
        for height in [443.5, 459.5, 451.5] {
            sizer.open("cpu", needing: height)
            await clock.advance(by: 0.06)
        }
        #expect(steps.count == 0)
        await clock.advance(by: 0.06)
        #expect(window.contentLayoutRect.height == 452)
        #expect(steps.count == 1)
    }

    /// The window isn't held up for long by one that changes its height all the time.
    @Test func aPageThatFindsNoRestMovesTheWindowAfterHalfASecond() async throws {
        let clock = TestClock()
        let sizer = windowSizer(clock: clock)
        let window = try plainWindow()
        defer { window.close() }
        sizer.follow(window)
        let steps = Steps(of: window)
        for height in 450..<458 {
            sizer.open("cpu", needing: CGFloat(height))
            await clock.advance(by: 0.06)
        }
        #expect(steps.count == 0)
        sizer.open("cpu", needing: 458)
        await clock.advance(by: 0.06)
        #expect(window.contentLayoutRect.height == 458)
        #expect(steps.count == 1)
    }

    /// As when Settings opens on a Dropdown tab: the page is there before the window can be seen.
    @Test(arguments: [true, false])
    func aWindowThatOpensOnSuchAPageMovesOnceToo(isFollowedFirst: Bool) async throws {
        let clock = TestClock()
        let sizer = windowSizer(clock: clock)
        let window = try plainWindow()
        defer { window.close() }
        window.orderOut(nil)
        let steps = Steps(of: window)
        if isFollowedFirst { sizer.follow(window) }
        sizer.open("cpu", needing: 459.5)
        if !isFollowedFirst { sizer.follow(window) }
        window.orderFrontRegardless()
        await clock.advance(by: 0.06)
        #expect(steps.count == 0)
        sizer.open("cpu", needing: 451.5)
        await clock.advance(by: 0.12)
        #expect(window.contentLayoutRect.height == 452)
        #expect(steps.count == 1)
        // The page has its height by now, so opened again the window has it at once.
        window.close()
        #expect(window.contentLayoutRect.height == 400)
        window.orderFrontRegardless()
        #expect(window.contentLayoutRect.height == 452)
    }
}

/// A sizer that isn't held up by what is done with this Mac's mouse meanwhile.
@MainActor
func windowSizer(
    center: NotificationCenter = .default, reducesMotion: Bool = true, restTime: TimeInterval = 0.1,
    clock: TestClock? = nil
) -> SettingsWindowSizer {
    var mac = SettingsWindowSizer.Mac(
        reducesMotion: { reducesMotion }, isMouseDown: { false }, restTime: restTime)
    clock?.set(in: &mac)
    return SettingsWindowSizer(center: center, mac: mac)
}

/// An invisible window with a title bar, 400 points high below it.
@MainActor
func plainWindow<Window: NSWindow>(_ type: Window.Type = NSWindow.self) throws -> Window {
    let screen = try #require(NSScreen.main).visibleFrame
    let window = type.init(
        contentRect: NSRect(x: screen.minX, y: screen.maxY - 440, width: 300, height: 400),
        styleMask: [.titled, .resizable], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.alphaValue = 0
    window.orderFrontRegardless()
    return window
}
