import AppKit

/// Hears that nobody is at this Space any more: the user went to another one, or the Mac sleeps, is locked or shows
/// another user.
@MainActor
final class AwayObserver {
    /// What tells that each of these is over. Of another Space nothing does.
    private static let ends = [
        NSWorkspace.willSleepNotification: NSWorkspace.didWakeNotification,
        NSWorkspace.screensDidSleepNotification: NSWorkspace.screensDidWakeNotification,
        NSWorkspace.sessionDidResignActiveNotification: NSWorkspace.sessionDidBecomeActiveNotification,
        PanelDesktop.locked: PanelDesktop.unlocked,
    ]

    private let centers: [NotificationCenter]
    private let action: () -> Void
    /// What has to be told of before the user is back. The Mac wakes while it is still locked.
    private var awaited: Set<Notification.Name> = []

    /// Whether the Mac sleeps, is locked or shows another user.
    var isAway: Bool { !awaited.isEmpty }

    /// Runs `action` each time the user leaves. `workspace` tells of Spaces, sleep and users, `locks` of the lock.
    init(workspace: NotificationCenter, locks: NotificationCenter, action: @escaping () -> Void) {
        centers = [workspace, locks]
        self.action = action
        add(#selector(left), for: NSWorkspace.activeSpaceDidChangeNotification, to: workspace)
        for (start, end) in Self.ends {
            let center = start == PanelDesktop.locked ? locks : workspace
            add(#selector(left), for: start, to: center)
            add(#selector(cameBack), for: end, to: center)
        }
    }

    func stop() { for center in centers { center.removeObserver(self) } }

    private func add(_ selector: Selector, for name: Notification.Name, to center: NotificationCenter) {
        if let center = center as? DistributedNotificationCenter {
            // Otherwise macOS may keep it until Gauge is the active app, which it isn't then.
            center.addObserver(
                self, selector: selector, name: name, object: nil, suspensionBehavior: .deliverImmediately)
        } else {
            center.addObserver(self, selector: selector, name: name, object: nil)
        }
    }

    @objc private func left(_ notification: Notification) {
        if let end = Self.ends[notification.name] { awaited.insert(end) }
        action()
    }

    @objc private func cameBack(_ notification: Notification) {
        awaited.remove(notification.name)
        // Whoever unlocked it is here, should another one not have been told.
        if notification.name == PanelDesktop.unlocked { awaited = [] }
    }
}
