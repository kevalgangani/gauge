import CoreGraphics

/// What ``WindowActivator`` needs from macOS and from apps. ``RealWindowDesk`` is the real one;
/// tests use a fake.
@MainActor
protocol ActivationDesk {
    /// The process that is active now.
    var frontProcess: pid_t? { get }
    /// The time since the user last pressed a mouse button, or since the last key press.
    var sinceLastClick: Duration { get }
    var sinceLastKey: Duration { get }
    /// The window that has focus in `process`; nil when it doesn't say.
    func focusedWindow(of process: pid_t) async -> CGWindowID?
    func isHidden(_ app: pid_t) -> Bool
    func unhide(_ app: pid_t)
    /// Takes a window out of the Dock.
    func restore(_ window: CGWindowID, of process: pid_t) async
    /// Puts just `window` in front with focus, at once and without waiting for the app. False when
    /// macOS doesn't offer that.
    func focus(_ window: CGWindowID, of process: pid_t) -> Bool
    /// Does the same by asking the app, which sends it no event. Without the private calls, the
    /// app's other windows come along.
    func focusByAsking(_ window: CGWindowID, of process: pid_t) async
    /// Opens the running app again, as a click on its Dock icon does.
    func reopen(_ app: RunningApp)
    /// Puts one of Gauge's own windows in front with focus, out of the Dock if it is there.
    func focusOwn(_ window: CGWindowID)
    func pause(_ duration: Duration) async throws
}

/// Brings the chosen window forward: only that one, with focus, wherever it is.
///
/// An app may put another of its windows on top as it becomes active. So the result is looked
/// at a few times, and put right for as long as the user hasn't gone elsewhere.
@MainActor
final class WindowActivator {
    /// The waits between looks: the first when an app has normally answered, the last a second
    /// after the choice, when even a slow one has finished becoming active.
    static let looks: [Duration] = [.milliseconds(100), .milliseconds(150), .milliseconds(250), .milliseconds(500)]
    /// How long to wait for a hidden app to show itself, and how often to look. It normally takes
    /// a few hundredths of a second; one that hangs shouldn't hold the switch up for ever.
    static let unhiding: Duration = .seconds(1)
    static let unhidingLook: Duration = .milliseconds(20)

    private let desk: any ActivationDesk
    private let traveller: SpaceTraveller
    private let clock: () -> ContinuousClock.Instant
    /// The switch under way.
    private(set) var task: Task<Void, Never>?

    init(
        desk: any ActivationDesk, traveller: SpaceTraveller,
        clock: @escaping () -> ContinuousClock.Instant = { .now }
    ) {
        self.desk = desk
        self.traveller = traveller
        self.clock = clock
    }

    /// Ends the switch under way: nothing more is brought forward for it.
    func cancel() {
        task?.cancel()
        task = nil
        traveller.cancel()
    }

    /// Brings what `entry` stands for forward, in place of any switch under way. `focused` is the
    /// window that has focus now.
    func bringForward(_ entry: SwitcherEntry, focused: CGWindowID?) {
        cancel()
        guard let window = entry.window else { return desk.reopen(entry.app) }
        let isOwn = window.process == OwnWindows.pid
        if window.id == focused, window.isInView, Self.isOf(desk.frontProcess, window) { return }
        guard !isOwn, window.isMinimized || desk.isHidden(window.app.pid) else { return go(to: window) }
        task = Task {
            // Replaced before it began?
            if !Task.isCancelled { await prepare(window) }
            if !Task.isCancelled { go(to: window) }
        }
    }

    /// Shows a hidden app and takes the window out of the Dock, neither of which makes it active.
    private func prepare(_ window: ListedWindow) async {
        let app = window.app.pid
        if desk.isHidden(app) {
            desk.unhide(app)
            // Made active before it has shown itself, it would bring every window along.
            let limit = clock() + Self.unhiding
            while desk.isHidden(app), clock() < limit {
                do { try await desk.pause(Self.unhidingLook) } catch { return }
            }
        }
        if window.isMinimized, !Task.isCancelled { await desk.restore(window.id, of: window.process) }
    }

    private func go(to window: ListedWindow) {
        guard window.isElsewhere, !window.isMinimized else { return focus(window) }
        let chosen = clock()
        var isArrival = false
        traveller.go(to: window.id) { [weak self] in
            guard let self else { return }
            // On the way Gauge presses keys itself, so only a click tells that the user has
            // gone elsewhere since.
            if isArrival, desk.sinceLastClick < clock() - chosen { return }
            isArrival = true
            focus(window)
        }
    }

    private func focus(_ window: ListedWindow) {
        guard window.process != OwnWindows.pid else { return desk.focusOwn(window.id) }
        // Under Wine an app has no bundle identifier. What it makes of an event it didn't expect
        // isn't known, so it gets none.
        let takesEvents = window.app.bundleID != nil
        let earlier = desk.frontProcess
        let start = clock()
        let isDone = takesEvents && desk.focus(window.id, of: window.process)
        task?.cancel()
        task = Task {
            if !isDone { await desk.focusByAsking(window.id, of: window.process) }
            await follow(window, from: earlier, since: start, canFocus: isDone)
        }
    }

    /// Looks a few times whether `window` has focus, and gives it again if not.
    private func follow(
        _ window: ListedWindow, from earlier: pid_t?, since start: ContinuousClock.Instant, canFocus: Bool
    ) async {
        var hasArrived = false
        var hasFailed = false
        for wait in Self.looks {
            do { try await desk.pause(wait) } catch { return }
            guard isStillWanted(window, from: earlier, since: start) else { return }
            let focused = await desk.focusedWindow(of: window.process)
            guard !Task.isCancelled, isStillWanted(window, from: earlier, since: start) else { return }
            let isActive = Self.isOf(desk.frontProcess, window)
            if isActive, focused == window.id { hasArrived = true }
            // One that says nothing is taken at the window server's word.
            if isActive, focused == window.id || focused == nil { continue }
            // Had it no effect at all the first time, the other way may.
            if canFocus, hasArrived || !hasFailed, desk.focus(window.id, of: window.process) {
                hasFailed = !hasArrived
            } else {
                await desk.focusByAsking(window.id, of: window.process)
            }
        }
    }

    /// Whether the user has done nothing since, and no third app has come forward.
    private func isStillWanted(
        _ window: ListedWindow, from earlier: pid_t?, since start: ContinuousClock.Instant
    ) -> Bool {
        let elapsed = clock() - start
        guard desk.sinceLastClick >= elapsed, desk.sinceLastKey >= elapsed else { return false }
        guard let front = desk.frontProcess else { return true }
        return Self.isOf(front, window) || front == earlier
    }

    /// Whether `process` is the one `window` is of. When that is a helper, macOS may name the app it
    /// works for instead.
    private static func isOf(_ process: pid_t?, _ window: ListedWindow) -> Bool {
        process == window.process || process == window.app.pid
    }
}
