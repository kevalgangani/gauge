import AppKit
import Testing
import os

@testable import SwitcherFeature

/// The roster of real apps and windows, which is only read.
@MainActor
struct WindowRosterTests {
    /// The wait for a window, which ends when the test says so.
    @MainActor
    private final class Limit {
        var end: CheckedContinuation<Void, any Error>?
        func wait() async throws {
            // One that was over before it began isn't the one to end.
            try Task.checkCancellation()
            try await withCheckedThrowingContinuation { end = $0 }
        }
    }

    private func window(_ id: CGWindowID, of pid: pid_t, process: pid_t? = nil) -> ListedWindow {
        ListedWindow(
            id: id, app: RunningApp(pid: pid, bundleID: "app", name: "App"), process: process ?? pid, title: "")
    }

    @Test func aChosenWindowHasFocusUntilItsAppSaysOtherwise() async {
        let limit = Limit()
        let roster = WindowRoster(history: FocusHistory { _ in try await limit.wait() })
        // A made-up app: the Mac's real one can change while the test waits.
        roster.frontProcess = { 90_000 }
        let front = (roster.frontApp, roster.focusedWindow)
        #expect(front == (90_000, nil) && !roster.isFocusExpected)
        roster.chose(window(20, of: 90_002, process: 90_003))
        #expect(roster.isFocusExpected && roster.focusedWindow == 20 && roster.frontApp == 90_002)
        // Straight on to the next one.
        roster.chose(window(10, of: 90_001))
        #expect(roster.isFocusExpected && roster.focusedWindow == 10 && roster.frontApp == 90_001)
        // Its app has said so: from now on that is what counts.
        roster.history.focusMoved(to: 10)
        #expect(!roster.isFocusExpected && roster.frontApp == front.0 && roster.focusedWindow == front.1)
        // It never does.
        roster.chose(window(20, of: 90_002))
        limit.end = nil
        while limit.end == nil { await Task.yield() }
        limit.end?.resume()
        while roster.isFocusExpected { await Task.yield() }
        #expect(roster.frontApp == front.0)
    }

    // MARK: - With the real windows

    private func window(_ style: NSWindow.StyleMask = [.titled, .closable]) -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 200, height: 100), styleMask: style, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        return window
    }

    @Test func aWindowThatWasNeverShownIsNoWindow() {
        let window = window()
        #expect(window.windowNumber <= 0)
        #expect(OwnWindows.id(of: window) == nil)
        #expect(OwnWindows.report(on: [window]) == nil)
        #expect(!OwnWindows.isListed(self.window([.borderless])))
    }

    @Test func startingAndStoppingLeavesNothingBehind() {
        let roster = WindowRoster()
        roster.stop()
        #expect(roster.watchers.isEmpty && roster.history.order == UseOrder())
    }

    /// Prints what would be listed on this Mac: `GAUGE_PRINT_WINDOWS=1 swift test --filter printsTheList`.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["GAUGE_PRINT_WINDOWS"] != nil))
    func printsTheList() async throws {
        let roster = WindowRoster()
        roster.start()
        defer { roster.stop() }
        try await Task.sleep(for: .seconds(1.5))
        let clock = ContinuousClock()
        var survey = WindowSurvey()
        for _ in 0..<3 { print("Surveyed in", clock.measure { survey = roster.survey() }) }
        var list = SwitcherList(entries: [], startsWithFront: false)
        let builder = ListBuilder(
            survey: survey, options: ListOptions(windowlessApps: .all), order: roster.history.order,
            frontApp: roster.frontApp, focused: roster.focusedWindow, panelDisplay: nil)
        print("Listed in", clock.measure { list = builder.list(for: .apps) }, "of", survey.surfaces.count, "surfaces")
        print("Silent apps:", survey.reports.filter { !$0.value.hasAnswered }.keys)
        for entry in list.entries {
            let window = entry.window
            let state = [
                (window?.isMinimized, "minimized"), (window?.isFullscreen, "fullscreen"),
                (window?.isElsewhere, "elsewhere"), (entry.app.isHidden, "hidden"), (entry.hasNoWindow, "no window"),
            ]
            .filter { $0.0 == true }.map(\.1).joined(separator: ", ")
            var picture: CGImage?
            if let window { picture = await PictureTaker().picture(of: window.id, longestSide: 640).image }
            let size = picture.map { "\($0.width) x \($0.height)" } ?? "no picture"
            print(entry.number, entry.app.name, "|", entry.title, "|", window?.frame ?? .zero, "|", size, "|", state)
        }
    }

    // MARK: - Where apps are

    @Test func aPlaceThatDoesNotAnswerHoldsNobodyUp() async {
        let release = DispatchSemaphore(value: 0)
        let asked = OSAllocatedUnfairLock(initialState: [String]())
        let places = BundlePlaces { url in
            asked.withLock { $0.append(url.path + (Thread.isMainThread ? " on main" : "")) }
            if url.path == "/Volumes/Gone/A.app" { release.wait() }
            return url.path.replacing("/Link/", with: "/Real/")
        }
        var changes = 0
        places.onChange = { changes += 1 }
        let (gone, linked) = (URL(filePath: "/Volumes/Gone/A.app"), URL(filePath: "/Link/B.app"))
        #expect(places.path(of: gone) == "/Volumes/Gone/A.app" && places.path(of: linked) == "/Link/B.app")
        while changes == 0 { await Task.yield() }
        #expect(places.path(of: linked) == "/Real/B.app" && places.path(of: gone) == "/Volumes/Gone/A.app")
        #expect(asked.withLock { $0.sorted() } == ["/Link/B.app", "/Volumes/Gone/A.app"])
        release.signal()
    }
}
