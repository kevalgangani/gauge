import CoreGraphics

/// What ``WindowCloser`` needs from macOS and from apps. ``RealWindowDesk`` is the real one;
/// tests use a fake.
@MainActor
protocol ClosingDesk {
    /// Ends the fullscreen state of a window, which takes a moment longer than this.
    func leaveFullscreen(_ window: CGWindowID, of process: pid_t) async
    /// Whether a window isn't fullscreen any more and can be closed.
    func hasLeftFullscreen(_ window: CGWindowID, of process: pid_t) async -> Bool
    /// Presses a window's close button. False when it has none that works.
    func pressClose(_ window: CGWindowID, of process: pid_t) async -> Bool
    /// Asks an app to quit. False when it can't be asked.
    func quit(_ app: pid_t) -> Bool
    /// Whether a window is still open.
    func isOpen(_ window: CGWindowID) -> Bool
    func isRunning(_ app: pid_t) -> Bool
    /// What an app has on screen that is large enough to be a dialog.
    func surfaces(of process: pid_t) -> Set<CGWindowID>
    func pause(_ duration: Duration) async throws
    func beep()
}

/// Closes windows and quits apps from the switcher, and finds out whether they go.
@MainActor
final class WindowCloser {
    /// How often to look whether it has gone, which is quick enough to seem immediate.
    static let look: Duration = .milliseconds(100)

    /// How long to wait before taking something to be staying.
    struct Patience {
        /// The looks until then.
        let looks: Int
        /// For how many looks a new dialog has to be there. One that only passes, like the last
        /// words of an app that is quitting, doesn't keep it.
        let looksForDialog: Int
    }
    /// A window closes at once or asks something. Two seconds leave room for a slow app.
    static let forWindow = Patience(looks: 20, looksForDialog: 3)
    /// Quitting can take several seconds, while documents are saved.
    static let forApp = Patience(looks: 120, looksForDialog: 10)
    /// How long a window may take to leave fullscreen. The slide takes most of a second. By the
    /// clock and not by looks, since an app that hangs takes a second or two for each.
    static let leavingFullscreen: Duration = .seconds(3)

    /// Called with the entries that are on their way out, then either that they may have gone, or
    /// that they are staying.
    var onBegin: (([EntryID]) -> Void)?
    var onGone: (() -> Void)?
    var onStay: (([EntryID]) -> Void)?

    private let desk: any ClosingDesk
    private let clock: () -> ContinuousClock.Instant
    /// The apps that were asked to quit and have neither gone nor turned out to be staying.
    private var quitting: Set<pid_t> = []
    /// The dialogs that kept something from going, by process. Asked again, an app has no new one to
    /// show for it.
    private var dialogs: [pid_t: Set<CGWindowID>] = [:]

    init(desk: any ClosingDesk, clock: @escaping () -> ContinuousClock.Instant = { .now }) {
        self.desk = desk
        self.clock = clock
    }

    /// Closes the window of `entry`. Beeps when it has none, or one that can't be closed.
    @discardableResult
    func close(_ entry: SwitcherEntry) -> Task<Void, Never>? {
        guard let window = entry.window else {
            desk.beep()
            return nil
        }
        onBegin?([entry.id])
        return Task {
            // Its close button doesn't work before.
            let isReady = window.isFullscreen ? await leaveFullscreen(window) : true
            let before = surfacesWithoutDialogs(of: window.process)
            guard isReady, await desk.pressClose(window.id, of: window.process) else {
                desk.beep()
                onStay?([entry.id])
                return
            }
            let hasGone = await wait(Self.forWindow, for: window.process, besides: before) {
                !desk.isOpen(window.id)
            }
            if hasGone { onGone?() } else { onStay?([entry.id]) }
        }
    }

    private func leaveFullscreen(_ window: ListedWindow) async -> Bool {
        let limit = clock() + Self.leavingFullscreen
        await desk.leaveFullscreen(window.id, of: window.process)
        while clock() < limit {
            do { try await desk.pause(Self.look) } catch { return false }
            if await desk.hasLeftFullscreen(window.id, of: window.process) { return true }
        }
        return false
    }

    /// Quits the app of `entry`, whose entries are `all`. Beeps for Finder, which macOS would only
    /// start again, and for Gauge. Does nothing while the app is quitting already.
    @discardableResult
    func quit(_ entry: SwitcherEntry, all: [EntryID]) -> Task<Void, Never>? {
        let app = entry.app
        guard app.pid != OwnWindows.pid, app.bundleID != RunningApp.finderID else {
            desk.beep()
            return nil
        }
        guard !quitting.contains(app.pid) else { return nil }
        let before = surfacesWithoutDialogs(of: app.pid)
        guard desk.quit(app.pid) else {
            desk.beep()
            return nil
        }
        quitting.insert(app.pid)
        onBegin?(all)
        return Task {
            let hasGone = await wait(Self.forApp, for: app.pid, besides: before) { !desk.isRunning(app.pid) }
            quitting.remove(app.pid)
            if hasGone { onGone?() } else { onStay?(all) }
        }
    }

    /// What `process` has on screen, but for the dialogs that it already kept something back with.
    private func surfacesWithoutDialogs(of process: pid_t) -> Set<CGWindowID> {
        let surfaces = desk.surfaces(of: process)
        let known = dialogs.removeValue(forKey: process)?.intersection(surfaces) ?? []
        if !known.isEmpty { dialogs[process] = known }
        return surfaces.subtracting(known)
    }

    /// Waits until `hasGone`. False when a dialog that wasn't there `before` stays, as one asking
    /// to save does, or when it takes too long.
    private func wait(
        _ patience: Patience, for process: pid_t, besides before: Set<CGWindowID>, hasGone: () -> Bool
    ) async -> Bool {
        var looksWithDialog: [CGWindowID: Int] = [:]
        for _ in 0..<patience.looks {
            if hasGone() { return true }
            let new = desk.surfaces(of: process).subtracting(before)
            looksWithDialog = new.reduce(into: [:]) { $0[$1] = (looksWithDialog[$1] ?? 0) + 1 }
            let lasting = looksWithDialog.filter { $0.value >= patience.looksForDialog }.keys
            if !lasting.isEmpty {
                dialogs[process, default: []].formUnion(lasting)
                return false
            }
            do { try await desk.pause(Self.look) } catch { return false }
        }
        return hasGone()
    }
}
