import CoreGraphics

/// What ``WindowCloser`` needs from macOS and from apps. ``RealWindowDesk`` is the real one;
/// tests use a fake.
@MainActor
protocol ClosingDesk {
    /// Ends the fullscreen state of a window and returns once it has, or can't.
    func leaveFullscreen(_ window: CGWindowID, of process: pid_t) async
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

    /// Called with the entries that are on their way out, then either that they may have gone, or
    /// that they are staying.
    var onBegin: (([EntryID]) -> Void)?
    var onGone: (() -> Void)?
    var onStay: (([EntryID]) -> Void)?

    private let desk: any ClosingDesk

    init(desk: any ClosingDesk) {
        self.desk = desk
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
            if window.isFullscreen { await desk.leaveFullscreen(window.id, of: window.process) }
            let before = desk.surfaces(of: window.process)
            guard await desk.pressClose(window.id, of: window.process) else {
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

    /// Quits the app of `entry`, whose entries are `all`. Beeps for Finder, which macOS would only
    /// start again, and for Gauge.
    @discardableResult
    func quit(_ entry: SwitcherEntry, all: [EntryID]) -> Task<Void, Never>? {
        let app = entry.app
        guard app.pid != OwnWindows.pid, app.bundleID != RunningApp.finderID else {
            desk.beep()
            return nil
        }
        let before = desk.surfaces(of: app.pid)
        guard desk.quit(app.pid) else {
            desk.beep()
            return nil
        }
        onBegin?(all)
        return Task {
            let hasGone = await wait(Self.forApp, for: app.pid, besides: before) { !desk.isRunning(app.pid) }
            if hasGone { onGone?() } else { onStay?(all) }
        }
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
            if looksWithDialog.values.contains(where: { $0 >= patience.looksForDialog }) { return false }
            do { try await desk.pause(Self.look) } catch { return false }
        }
        return hasGone()
    }
}
