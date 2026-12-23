import AppKit
import GaugeCore

/// Something running until it is cancelled: work due later, or an observation.
@MainActor
protocol KeepAwakeTask {
    /// Stops it. Does nothing the second time.
    func cancel()
}

extension NotificationObservation: KeepAwakeTask {}

/// The time Keep Awake counts in.
///
/// It is the time since the Mac started, asleep or not, so neither setting the clock nor changing
/// the time zone moves the end, and a time that runs out during sleep is over on waking.
@MainActor
protocol KeepAwakeClock: AnyObject {
    /// The current time.
    var now: ContinuousClock.Instant { get }
    /// The wall clock, to say when something ends.
    var date: Date { get }
    /// Runs `action` at `instant`, or once the Mac wakes if it was asleep then.
    func schedule(at instant: ContinuousClock.Instant, _ action: @escaping @MainActor () -> Void) -> any KeepAwakeTask
    /// Calls `action` each time the Mac wakes from sleep.
    func onWake(_ action: @escaping @MainActor () -> Void) -> any KeepAwakeTask
}

/// ``KeepAwakeClock`` on the system's continuous clock.
@MainActor
final class SystemKeepAwakeClock: KeepAwakeClock {
    private struct Sleeper: KeepAwakeTask {
        let task: Task<Void, Never>
        func cancel() { task.cancel() }
    }

    var now: ContinuousClock.Instant { ContinuousClock.now }

    var date: Date { Date() }

    func schedule(at instant: ContinuousClock.Instant, _ action: @escaping @MainActor () -> Void) -> any KeepAwakeTask {
        Sleeper(
            task: Task { @MainActor in
                try? await Task.sleep(until: instant, clock: .continuous)
                guard !Task.isCancelled else { return }
                action()
            })
    }

    func onWake(_ action: @escaping @MainActor () -> Void) -> any KeepAwakeTask {
        NotificationObservation(
            NSWorkspace.didWakeNotification, center: NSWorkspace.shared.notificationCenter, action: action)
    }
}
