import AppKit
import Observation

/// Where the edge is that opens the history, and when it can.
struct EdgeRule {
    /// How high the lowest row of a screen is. macOS tells the pointer there as 0, as 1 or as something between.
    private static let row: CGFloat = 1
    /// What is left out at each end of a screen. A hot corner can lock the Mac there.
    private static let corner: CGFloat = 20
    /// The part of the screen's width, at each side, that isn't the Dock's when nothing says what stands in it.
    private static let besideDock: CGFloat = 0.1

    /// The screen of which `point` is in the lowest row. Where another one lies right below, the pointer goes on.
    static func screen(withLowestRowAt point: CGPoint, in screens: [EdgeDesktop.Screen]) -> EdgeDesktop.Screen? {
        screens.first { screen in
            let edge = screen.frame.minY
            return isInLowestRow(point, of: screen.frame)
                && !screens.contains {
                    $0.frame.minY < edge && $0.frame.maxY >= edge - row && spans($0.frame, point.x)
                }
        }
    }

    /// Whether `point` is in the lowest row of `screen`, outside its corners and `dock`.
    static func isAtEdge(_ point: CGPoint, screen: CGRect, dock: CGRect?) -> Bool {
        guard isInLowestRow(point, of: screen), spans(screen.insetBy(dx: corner, dy: 0), point.x) else { return false }
        return dock.map { !spans($0, point.x) } ?? true
    }

    /// Whether the history can open at the edge. A hidden Dock at the bottom comes out there, so both would.
    static func isPossible(dockAutohides: Bool, dockIsAtBottom: Bool) -> Bool { !(dockAutohides && dockIsAtBottom) }

    /// What is taken for the Dock's area; nil on a screen without a Dock at the bottom. `tiles` is what stands in it.
    ///
    /// macOS tells how high the Dock is, by what it leaves of the screen, but not how wide. It is in the middle.
    static func dockArea(
        on screen: EdgeDesktop.Screen, tiles: @autoclosure () -> DockTiles? = nil
    ) -> CGRect? {
        let (frame, height) = (screen.frame, screen.visible.minY - screen.frame.minY)
        guard height > 0 else { return nil }
        let width = min(tiles()?.width(height: height) ?? frame.width * (1 - 2 * besideDock), frame.width)
        return CGRect(x: frame.midX - width / 2, y: frame.minY, width: width, height: height)
    }

    private static func isInLowestRow(_ point: CGPoint, of screen: CGRect) -> Bool {
        // The height first: it says no to nearly every movement.
        point.y <= screen.minY + row && point.y >= screen.minY && spans(screen, point.x)
    }

    private static func spans(_ area: CGRect, _ column: CGFloat) -> Bool {
        column >= area.minX && column < area.maxX
    }
}

/// Opens the history when the pointer rests at the bottom edge of a screen. It never closes it.
///
/// The pointer is watched only while the tool and the setting are on and the Dock leaves the edge free. Only a pointer
/// at the edge starts a wait, and there is one at a time.
@MainActor
@Observable
final class EdgeWatcher {
    /// How long the pointer has to rest.
    private static let restTime: TimeInterval = 0.3
    /// How far along the edge it may go meanwhile, as no hand is quite still. Farther, it is on its way elsewhere.
    private static let trembling: CGFloat = 10

    /// Whether the Dock leaves the edge free. Known also while the setting is off.
    private(set) var isPossible: Bool

    @ObservationIgnored private let settings: ClipboardSettings
    @ObservationIgnored private let desktop: EdgeDesktop
    /// Whether the history is open. What it reads tells of changes.
    @ObservationIgnored private let isOpen: () -> Bool
    @ObservationIgnored private let open: () -> Void

    /// As they were when last told of; asking for them at each movement would cost more.
    @ObservationIgnored private var screens: [EdgeDesktop.Screen] = []
    /// The screen with the pointer in its lowest row, and the Dock's area as it was when the pointer came there; nil
    /// while it is elsewhere.
    @ObservationIgnored private var lowestRow: (screen: EdgeDesktop.Screen, dock: CGRect?)?
    @ObservationIgnored private var stopWatching: (() -> Void)?
    /// Hears that the Mac sleeps or is locked, while the pointer is watched.
    @ObservationIgnored private var away: AwayObserver?
    /// Hears of the Dock and of the screens, from the first ``apply()`` on.
    @ObservationIgnored private var observers: [AnyObject] = []
    /// Where the pointer came to rest at the edge, and when.
    @ObservationIgnored private var rest: (x: CGFloat, since: TimeInterval)?
    /// Waits while the pointer rests; nil while it doesn't.
    @ObservationIgnored private(set) var waiting: Task<Void, Never>?
    /// Whether the history was open since the pointer came to the edge. Then it has to leave first.
    @ObservationIgnored private var hasToLeave = false

    init(
        settings: ClipboardSettings, desktop: EdgeDesktop, isOpen: @escaping () -> Bool, open: @escaping () -> Void
    ) {
        (self.settings, self.desktop, self.isOpen, self.open) = (settings, desktop, isOpen, open)
        isPossible = Self.isPossible(desktop.dock())
    }

    /// Watches the pointer, or no longer, to match the settings, the Dock and the screens.
    func apply() {
        if observers.isEmpty { follow() }
        let isPossible = Self.isPossible(desktop.dock())
        if isPossible != self.isPossible { self.isPossible = isPossible }
        guard settings.isEnabled, settings.opensAtEdge, isPossible else { return stop() }
        screens = desktop.screens()
        guard stopWatching == nil else { return }
        stopWatching = desktop.watchMoves { [weak self] in self?.moved() }
        away = AwayObserver(
            workspace: desktop.workspace, locks: desktop.locks, isLocked: desktop.isLocked
        ) { [weak self] in self?.endRest() }
    }

    private static func isPossible(_ dock: EdgeDesktop.Dock) -> Bool {
        EdgeRule.isPossible(dockAutohides: dock.autohides, dockIsAtBottom: dock.isAtBottom)
    }

    private func stop() {
        stopWatching?()
        stopWatching = nil
        away?.stop()
        (away, lowestRow) = (nil, nil)
        hasToLeave = false
        endRest()
    }

    // MARK: The pointer

    /// Whether `pointer` is where it opens the history. What stands in the Dock is read only when the pointer comes to
    /// the lowest row.
    private func isAtEdge(_ pointer: CGPoint) -> Bool {
        guard let screen = EdgeRule.screen(withLowestRowAt: pointer, in: screens) else {
            lowestRow = nil
            return false
        }
        if lowestRow?.screen != screen {
            lowestRow = (screen, EdgeRule.dockArea(on: screen, tiles: desktop.dockTiles()))
        }
        return EdgeRule.isAtEdge(pointer, screen: screen.frame, dock: lowestRow?.dock)
    }

    /// Runs for each movement of the mouse, so it ends as soon as it can.
    private func moved() {
        let pointer = desktop.pointer()
        guard isAtEdge(pointer) else {
            hasToLeave = false
            return endRest()
        }
        if away?.isAway == true { away?.look() }
        guard !hasToLeave, away?.isAway != true else { return }
        guard !desktop.isButtonHeld() else { return endRest() }
        if let rest, abs(pointer.x - rest.x) <= Self.trembling { return }
        rest = (pointer.x, desktop.uptime())
        if waiting == nil { wait() }
    }

    /// Waits until the pointer rested long enough. When it moves on along the edge, the same wait goes on for longer.
    private func wait() {
        waiting = Task { [weak self, sleep = desktop.sleep] in
            while !Task.isCancelled, let left = self?.timeLeft {
                guard left > 0 else { return self?.rested() ?? () }
                await sleep(.seconds(left))
            }
        }
    }

    /// Seconds until the pointer has rested long enough; nil when it doesn't rest.
    private var timeLeft: TimeInterval? { rest.map { $0.since + Self.restTime - desktop.uptime() } }

    private func endRest() {
        waiting?.cancel()
        (waiting, rest) = (nil, nil)
    }

    private func rested() {
        guard let rest else { return }
        endRest()
        // In case nothing told of a change of the Dock.
        apply()
        lowestRow = nil
        let pointer = desktop.pointer()
        // A click or a drag meanwhile wasn't told of. It was for something else there.
        guard stopWatching != nil, isAtEdge(pointer), abs(pointer.x - rest.x) <= Self.trembling,
            desktop.sinceButton() > desktop.uptime() - rest.since
        else { return }
        hasToLeave = true
        if !isOpen() { open() }
    }

    // MARK: Changes

    private func follow() {
        observers = [
            desktop.watchDock { [weak self] in self?.apply() },
            desktop.center.addObserver(
                forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: nil
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.apply() }
            },
        ]
        followSetting()
        followHistory()
    }

    private func followSetting() {
        withObservationTracking {
            _ = settings.opensAtEdge
        } onChange: { [weak self] in
            // It has its new value only after this.
            Task { @MainActor in
                self?.followSetting()
                self?.apply()
            }
        }
    }

    /// The shortcut can open and close the history while the pointer lies at the edge.
    private func followHistory() {
        withObservationTracking {
            _ = isOpen()
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.followHistory()
                self?.historyChanged()
            }
        }
    }

    private func historyChanged() {
        guard stopWatching != nil else { return }
        hasToLeave = isAtEdge(desktop.pointer())
        endRest()
    }
}
