import CoreGraphics
import Testing

@testable import SwitcherFeature

/// A desktop whose clock only runs while something waits for it, and that notes what is done.
@MainActor
final class FakeWindowDesk: ActivationDesk, ClosingDesk, SpaceDesk {
    var now = ContinuousClock.now
    let start: ContinuousClock.Instant
    var done: [String] = []
    /// What happens on its own, by the time since the start.
    var events: [(after: Duration, happens: (FakeWindowDesk) -> Void)] = []

    var frontProcess: pid_t? = 1
    /// The app that macOS names as the one in front when a helper of it is.
    var namedInstead: [pid_t: pid_t] = [:]
    var focused: [pid_t: CGWindowID] = [:]
    var hidden: Set<pid_t> = []
    var lastClick: ContinuousClock.Instant
    var lastKey: ContinuousClock.Instant
    /// Whether the private way to focus one window exists, and whether it has an effect.
    var canFocus = true
    var focusWorks = true
    var open: Set<CGWindowID> = [10, 11]
    var running: Set<pid_t> = [1, 2]
    var surfaces: Set<CGWindowID> = [10, 11]
    var closeWorks = true
    /// How long an app takes to say whether a window has left fullscreen, and whether it has.
    var answerTime: Duration = .zero
    var leavesFullscreen = true
    var places: [CGWindowID: SpacePlace] = [:]

    init() {
        start = now
        lastClick = now - .seconds(60)
        lastKey = now - .seconds(60)
    }

    func pause(_ duration: Duration) async throws {
        try Task.checkCancellation()
        advance(by: duration)
        await Task.yield()
        try Task.checkCancellation()
    }

    func happen(after time: Duration, _ event: @escaping (FakeWindowDesk) -> Void) { events.append((time, event)) }

    private func advance(by duration: Duration) {
        now += duration
        let due = events.filter { start + $0.after <= now }
        events.removeAll { start + $0.after <= now }
        for event in due { event.happens(self) }
    }

    var sinceLastClick: Duration { now - lastClick }
    var sinceLastKey: Duration { now - lastKey }
    func focusedWindow(of process: pid_t) async -> CGWindowID? { focused[process] }
    func isHidden(_ app: pid_t) -> Bool { hidden.contains(app) }
    func unhide(_ app: pid_t) {
        done.append("unhide")
        events.append((now - start + .milliseconds(50), { $0.hidden.remove(app) }))
    }
    func restore(_ window: CGWindowID, of process: pid_t) async { done.append("restore") }
    func focus(_ window: CGWindowID, of process: pid_t) -> Bool {
        guard canFocus else { return false }
        done.append("focus \(window)")
        if focusWorks {
            frontProcess = namedInstead[process] ?? process
            focused[process] = window
        }
        return true
    }
    func focusByAsking(_ window: CGWindowID, of process: pid_t) async {
        done.append("ask \(window)")
        frontProcess = process
        focused[process] = window
    }
    func reopen(_ app: RunningApp) { done.append("reopen \(app.pid)") }
    func focusOwn(_ window: CGWindowID) { done.append("own \(window)") }

    func leaveFullscreen(_ window: CGWindowID, of process: pid_t) async { done.append("leave fullscreen") }
    func hasLeftFullscreen(_ window: CGWindowID, of process: pid_t) async -> Bool {
        advance(by: answerTime)
        return leavesFullscreen
    }
    func pressClose(_ window: CGWindowID, of process: pid_t) async -> Bool {
        done.append("close \(window)")
        return closeWorks
    }
    func quit(_ app: pid_t) -> Bool {
        done.append("quit \(app)")
        return true
    }
    func isOpen(_ window: CGWindowID) -> Bool { open.contains(window) }
    func isRunning(_ app: pid_t) -> Bool { running.contains(app) }
    func surfaces(of process: pid_t) -> Set<CGWindowID> { surfaces }
    func beep() { done.append("beep") }

    func place(of window: CGWindowID) -> SpacePlace { places[window] ?? .showing }
    func pressShortcut(_ direction: SpaceDirection, toReach window: CGWindowID) -> Bool { false }
    func waitForSpaceChange(until deadline: ContinuousClock.Instant) async -> Bool {
        advance(by: .milliseconds(700))
        await Task.yield()
        return true
    }
}

@MainActor
struct WindowActivatorTests {
    private let desk = FakeWindowDesk()
    private let traveller: SpaceTraveller
    private let activator: WindowActivator

    init() {
        traveller = SpaceTraveller(desk: desk)
        activator = WindowActivator(desk: desk, traveller: traveller) { [desk] in desk.now }
    }

    private func entry(
        _ id: CGWindowID, of pid: pid_t = 2, bundleID: String? = "app", process: pid_t? = nil,
        change: (inout ListedWindow) -> Void = { _ in }
    ) -> SwitcherEntry {
        let app = RunningApp(pid: pid, bundleID: bundleID, name: "App", isHidden: desk.hidden.contains(pid))
        var window = ListedWindow(id: id, app: app, process: process ?? pid, title: "Window")
        change(&window)
        return SwitcherEntry(window: window)
    }

    private func bring(_ entry: SwitcherEntry, focused: CGWindowID? = nil) async -> [String] {
        activator.bringForward(entry, focused: focused)
        while let task = activator.task {
            await task.value
            if task == activator.task { break }
        }
        return desk.done
    }

    @Test func aWindowComesForwardAtOnce() async {
        activator.bringForward(entry(20), focused: 10)
        #expect(desk.done == ["focus 20"])
        await activator.task?.value
        #expect(desk.done == ["focus 20"])
    }

    @Test func theWindowInFrontStaysAsItIs() async {
        desk.frontProcess = 2
        #expect(await bring(entry(20), focused: 20).isEmpty)
        #expect(await bring(entry(20) { $0.isMinimized = true }, focused: 20) == ["restore", "focus 20"])
    }

    @Test func aMinimisedWindowLeavesTheDockFirst() async {
        #expect(await bring(entry(20) { $0.isMinimized = true }) == ["restore", "focus 20"])
    }

    @Test func aHiddenAppShowsItselfFirst() async {
        desk.hidden = [2]
        #expect(await bring(entry(20)) == ["unhide", "focus 20"])
        #expect(desk.hidden.isEmpty)
    }

    @Test func anAppWithoutAWindowIsOpenedAgain() async {
        let app = RunningApp(pid: 1, bundleID: "a", name: "A", isHidden: false)
        #expect(await bring(SwitcherEntry(app: app, hasNoWindow: true)) == ["reopen 1"])
    }

    @Test func gaugesOwnWindowNeedsNoOtherApp() async {
        #expect(await bring(entry(20, of: OwnWindows.pid)) == ["own 20"])
    }

    @Test func aHelpersWindowIsFocusedInTheHelper() async {
        #expect(await bring(entry(20, of: 2, process: 3)) == ["focus 20"])
        #expect(desk.frontProcess == 3)
    }

    /// The helper is active, but macOS names the app it works for.
    @Test func aHelpersWindowMayBeInFrontUnderItsAppsName() async {
        desk.namedInstead = [3: 2]
        desk.happen(after: .milliseconds(300)) { $0.focused[3] = 21 }
        #expect(await bring(entry(20, of: 2, process: 3)) == ["focus 20", "focus 20"])
        #expect(desk.frontProcess == 2 && desk.focused[3] == 20)
        desk.done = []
        #expect(await bring(entry(20, of: 2, process: 3), focused: 20).isEmpty)
    }

    @Test func aWineAppGetsNoEvent() async {
        #expect(await bring(entry(20, bundleID: nil)) == ["ask 20"])
    }

    @Test func withoutThePrivateCallsPublicOnesDo() async {
        desk.canFocus = false
        #expect(await bring(entry(20)) == ["ask 20"])
    }

    @Test func whenItHasNoEffectTheOtherWayIsTried() async {
        desk.focusWorks = false
        #expect(await bring(entry(20)) == ["focus 20", "focus 20", "ask 20"])
    }

    @Test func theChosenWindowWinsOverAnotherOfItsApp() async {
        desk.events = [(.milliseconds(300), { $0.focused[2] = 21 })]
        #expect(await bring(entry(20)) == ["focus 20", "focus 20"])
        #expect(desk.focused[2] == 20)
    }

    @Test func whatTheUserDoesNextIsNotUndone() async {
        desk.happen(after: .milliseconds(120)) {
            $0.focused[2] = 21
            $0.lastClick = $0.now
        }
        #expect(await bring(entry(20)) == ["focus 20"])
        desk.done = []
        desk.events = [(desk.now - desk.start + .milliseconds(120), { $0.frontProcess = 7 })]
        #expect(await bring(entry(20)) == ["focus 20"])
    }

    @Test func aNewChoiceReplacesTheOneUnderWay() async {
        desk.hidden = [2]
        activator.bringForward(entry(20), focused: nil)
        #expect(await bring(entry(30, of: 3)) == ["focus 30"])
        for _ in 0..<50 { await Task.yield() }
        #expect(desk.done == ["focus 30"])
    }

    @Test func aWindowOnAnotherSpaceIsBroughtForwardAgainOnArrival() async {
        desk.places[20] = .away(1)
        desk.events = [(.milliseconds(600), { $0.places[20] = .showing })]
        activator.bringForward(entry(20) { $0.isElsewhere = true }, focused: nil)
        await traveller.trip?.value
        #expect(desk.done.filter { $0 == "focus 20" }.count >= 2)
    }

    @Test func notOnceTheUserHasClickedElsewhere() async {
        desk.places[20] = .away(1)
        desk.happen(after: .milliseconds(600)) {
            $0.places[20] = .showing
            $0.lastClick = $0.now - .milliseconds(1)
            $0.done.append("click")
        }
        activator.bringForward(entry(20) { $0.isElsewhere = true }, focused: nil)
        await traveller.trip?.value
        #expect(desk.done.last == "click")
    }
}
