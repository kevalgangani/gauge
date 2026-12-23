import AppKit
import GaugeCore

/// A timer set on a ``ClockScheduling``.
@MainActor
protocol ClockTimer {
    /// Stops it. Does nothing once it has fired.
    func cancel()
}

/// The wall clock the ticker reads and sets its timers on.
@MainActor
protocol ClockScheduling {
    var now: Date { get }
    /// Runs `action` at `date`, or up to `tolerance` seconds later so macOS can fire it along
    /// with other timers.
    func schedule(at date: Date, tolerance: TimeInterval, _ action: @escaping @MainActor () -> Void) -> any ClockTimer
}

/// ``ClockScheduling`` on the system's clock.
struct SystemClockScheduler: ClockScheduling {
    private struct Scheduled: ClockTimer {
        let timer: Timer
        func cancel() { timer.invalidate() }
    }

    var now: Date { Date() }

    func schedule(at date: Date, tolerance: TimeInterval, _ action: @escaping @MainActor () -> Void) -> any ClockTimer {
        let timer = Timer(fire: date, interval: 0, repeats: false) { _ in
            MainActor.assumeIsolated { action() }
        }
        timer.tolerance = tolerance
        // The common modes keep the time moving while a menu is open.
        RunLoop.main.add(timer, forMode: .common)
        return Scheduled(timer: timer)
    }
}

/// Tells the clock when the time it shows changes: on each minute, or each second while seconds
/// show. There is only ever one timer, set for the next of those.
///
/// A timer doesn't follow the clock being set and doesn't run during sleep, so it also ticks
/// after waking and after a change of clock or time zone.
@MainActor
final class ClockTicker {
    /// Late enough to share a wake-up with other timers, too little to see the minute lag.
    private static let minuteTolerance: TimeInterval = 0.5
    private static let secondTolerance: TimeInterval = 0.05

    /// Whether to tick every second.
    var showsSeconds = false {
        didSet {
            guard showsSeconds != oldValue, onTick != nil else { return }
            tick(at: clock.now)
        }
    }

    private let clock: any ClockScheduling
    private let notificationCenter: NotificationCenter
    private let workspaceCenter: NotificationCenter
    private var onTick: (@MainActor (Date) -> Void)?
    private var timer: (any ClockTimer)?
    private var observations: [NotificationObservation] = []

    init(
        clock: any ClockScheduling = SystemClockScheduler(), notificationCenter: NotificationCenter = .default,
        workspaceCenter: NotificationCenter = NSWorkspace.shared.notificationCenter
    ) {
        self.clock = clock
        self.notificationCenter = notificationCenter
        self.workspaceCenter = workspaceCenter
    }

    /// The first whole minute, or second, after `date`.
    static func nextFire(after date: Date, showsSeconds: Bool) -> Date {
        let step: TimeInterval = showsSeconds ? 1 : 60
        let steps = (date.timeIntervalSinceReferenceDate / step).rounded(.down) + 1
        return Date(timeIntervalSinceReferenceDate: steps * step)
    }

    /// The time on the clock it ticks by.
    var now: Date { clock.now }

    /// Calls `onTick` now and at every change from then on, until ``stop()``.
    func start(_ onTick: @escaping @MainActor (Date) -> Void) {
        stop()
        self.onTick = onTick
        let sources: [(Notification.Name, NotificationCenter)] = [
            (NSWorkspace.didWakeNotification, workspaceCenter),
            (.NSSystemClockDidChange, notificationCenter),
            (.NSSystemTimeZoneDidChange, notificationCenter),
        ]
        observations = sources.map { name, center in
            NotificationObservation(name, center: center) { [weak self] in
                guard let self else { return }
                tick(at: clock.now)
            }
        }
        tick(at: clock.now)
    }

    /// Stops ticking and listening.
    func stop() {
        timer?.cancel()
        timer = nil
        for observation in observations { observation.cancel() }
        observations = []
        onTick = nil
    }

    private func tick(at date: Date) {
        timer?.cancel()
        let due = Self.nextFire(after: date, showsSeconds: showsSeconds)
        let tolerance = showsSeconds ? Self.secondTolerance : Self.minuteTolerance
        timer = clock.schedule(at: due, tolerance: tolerance) { [weak self] in
            self?.fire(due: due)
        }
        onTick?(date)
    }

    private func fire(due: Date) {
        let now = clock.now
        // A timer can fire a moment before the wall clock reaches its time, which would show
        // the old minute and set a second timer for the same one.
        let isJustShort = due > now && due.timeIntervalSince(now) < 1
        tick(at: isJustShort ? due : now)
    }
}
