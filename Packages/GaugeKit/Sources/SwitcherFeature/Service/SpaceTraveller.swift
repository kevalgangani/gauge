import CoreGraphics
import GaugeCore

/// Which way a Space is.
enum SpaceDirection: Sendable, Equatable {
    case left, right
}

/// What ``SpaceTraveller`` needs from the desktop. ``DesktopSpaces`` is the real one; tests use
/// a fake with its own clock.
@MainActor
protocol SpaceDesk {
    var now: ContinuousClock.Instant { get }
    /// Where `window` is now.
    func place(of window: CGWindowID) -> SpacePlace
    /// Presses the user's shortcut to move one Space over, to get nearer to `window`. False when
    /// that can't work: the shortcut is off, or would move another display.
    func pressShortcut(_ direction: SpaceDirection, toReach window: CGWindowID) -> Bool
    /// Returns true as soon as another Space shows, or false at `deadline` or when the task is
    /// cancelled.
    func waitForSpaceChange(until deadline: ContinuousClock.Instant) async -> Bool
}

/// Takes the user to a window on a Space that isn't showing.
///
/// 1. Bring the window forward. With the setting "When switching to an application, switch to a
///    Space with open windows for the application", on by default, macOS usually goes there.
/// 2. If no Space change follows, press the user's own shortcut to move one Space over, wait for
///    the change it makes, look where the window is now, and press again while each press gets
///    nearer. The first one that doesn't ends the trip, so there are never more presses than
///    Spaces in between.
/// 3. Once there, bring the window forward again, because macOS may have focused another window
///    as the Space appeared.
///
/// macOS's notification of a Space change drives each step, and time running out is the backup.
@MainActor
final class SpaceTraveller {
    /// How long to wait for a Space change that may not come. The slide to another Space takes
    /// well under a second, and macOS may announce the change only when it is over. Pressing during
    /// a slide that macOS began by itself would overshoot, so this errs on the long side.
    static let patience: Duration = .seconds(1)

    /// The farthest to go by shortcut: from the first to the last of the 16 Spaces a Mac can have
    /// (Mac User Guide, "Work in multiple spaces"). Fullscreen apps can make the row longer.
    static let farthest = 15

    private static let logger = Log.logger(category: "switcher")

    private let desk: any SpaceDesk
    /// The trip under way or the last one, for tests to wait for.
    private(set) var trip: Task<Void, Never>?

    init(desk: any SpaceDesk) {
        self.desk = desk
    }

    /// Goes to the Space of `window` in place of any trip under way. `bringForward` is called at
    /// once and again on arrival.
    func go(to window: CGWindowID, bringForward: @escaping @MainActor () -> Void) {
        cancel()
        let start = desk.place(of: window)
        bringForward()
        guard case .away = start else { return }
        trip = Task {
            let end = await travel(to: window, from: start)
            guard !Task.isCancelled else { return }
            if end == .showing {
                bringForward()
            } else {
                Self.logger.notice("Didn't reach the window's Space: \(String(describing: end), privacy: .public)")
            }
        }
    }

    /// Ends the trip under way: nothing more is pressed or brought forward for it.
    func cancel() {
        trip?.cancel()
        trip = nil
    }

    /// Travels until the window's Space shows or there is no way on; returns where it is then.
    private func travel(to window: CGWindowID, from start: SpacePlace) async -> SpacePlace {
        var place = await change(of: window, from: start)
        if case .away(let steps) = place, abs(steps) > Self.farthest { return place }
        while case .away(let steps) = place, !Task.isCancelled {
            guard desk.pressShortcut(steps > 0 ? .right : .left, toReach: window) else { return place }
            let next = await change(of: window, from: place)
            if case .away(let left) = next, abs(left) >= abs(steps) { return next }
            place = next
        }
        return place
    }

    /// Waits until `window` is somewhere else than `place`, for as long as ``patience``; returns
    /// where it is then. A change on another display alone isn't one, so the wait goes on.
    private func change(of window: CGWindowID, from place: SpacePlace) async -> SpacePlace {
        let deadline = desk.now + Self.patience
        while await desk.waitForSpaceChange(until: deadline) {
            let next = desk.place(of: window)
            if next != place { return next }
        }
        // Looked at once more in case the notification never came.
        return desk.place(of: window)
    }
}
