import Foundation
import GaugeCore
import Observation
import SystemKit

/// Whether the Mac is being kept awake, for how much longer, and when that ends.
///
/// While on it holds one request to macOS, and wakes up when the shown minutes change, when
/// the battery or power source changes and when the Mac wakes. While off it holds and
/// watches nothing. The calls to macOS are short and run on the main actor, so the shown state
/// and the request can't disagree.
@MainActor
@Observable
final class KeepAwakeModel {
    /// The time chosen, while on; `nil` while off.
    private(set) var duration: KeepAwakeDuration?
    /// The time left in whole minutes, rounded up; `nil` while off or on until turned off.
    private(set) var timeLeft: Duration?
    /// The time left as the ring shows it: ``timeLeft``, but to the second in the last minute
    /// while the dropdown is open.
    private(set) var ringTimeLeft: Duration?
    /// The wall-clock time it ends; `nil` while off or on until turned off.
    private(set) var endDate: Date?
    /// Why it's off when the user wanted it on.
    private(set) var notice: KeepAwakeNotice?
    /// Whether the Mac has a battery, and so a lid to close and a limit to stop at.
    private(set) var hasBattery: Bool

    /// Whether a dropdown shows the ring.
    @ObservationIgnored var isShown = false {
        didSet { if isShown != oldValue { update() } }
    }

    /// Whether the Mac is being kept awake.
    var isOn: Bool { duration != nil }

    @ObservationIgnored private let preferences: KeepAwakePreferences
    /// The battery limit last seen, to tell which option changed.
    @ObservationIgnored private var batteryLimit: KeepAwakeBatteryLimit
    @ObservationIgnored private let sleep: any SleepPreventing
    @ObservationIgnored private let power: any KeepAwakePower
    @ObservationIgnored private let clock: any KeepAwakeClock
    @ObservationIgnored private let logger = Log.logger(category: "keepAwake")

    /// Whether the module runs: it has an item that shows when the Mac is kept awake.
    @ObservationIgnored private var isStarted = false
    /// The request held while on, and what it keeps awake.
    @ObservationIgnored private var held: (kind: PowerAssertionKind, prevention: any SleepPrevention)?
    /// When the time runs out; `nil` for until turned off.
    @ObservationIgnored private var end: ContinuousClock.Instant?
    /// The next change of the shown minutes, or the end.
    @ObservationIgnored private var nextUpdate: (any KeepAwakeTask)?
    /// The power source and waking, watched while on.
    @ObservationIgnored private var observations: [any KeepAwakeTask] = []

    init(
        preferences: KeepAwakePreferences, sleep: any SleepPreventing, power: any KeepAwakePower,
        clock: any KeepAwakeClock
    ) {
        self.preferences = preferences
        self.sleep = sleep
        self.power = power
        self.clock = clock
        hasBattery = power.battery() != nil
        batteryLimit = preferences.batteryLimit
        preferences.onChange = { [weak self] in self?.optionsChanged() }
    }

    // MARK: - Module

    /// Allows turning on: an item now shows it.
    func start() {
        isStarted = true
        refreshHasBattery()
    }

    /// Turns off and stays off: nothing shows it any more.
    func stop() {
        isStarted = false
        turnOff()
    }

    /// Reads again whether there is a battery: macOS may find it only some time after startup.
    func refreshHasBattery() {
        let found = power.battery() != nil
        if found != hasBattery { hasBattery = found }
    }

    // MARK: - On and off

    /// Keeps the Mac awake for `duration` from now, whether it's off or on for another time.
    /// Does nothing while the module isn't running.
    func turnOn(_ duration: KeepAwakeDuration) {
        guard isStarted else { return }
        if let percent = percentAtLimit() {
            finish(notice: .batteryTooLow(percent: percent))
            return
        }
        guard hold() else { return }
        self.duration = duration
        end = duration.length.map { clock.now + $0 }
        notice = nil
        if observations.isEmpty { observe() }
        update()
    }

    /// Lets the Mac sleep again.
    func turnOff() {
        finish(notice: nil)
    }

    /// Turns it off, or on until turned off, for the shortcut.
    func toggle() {
        update()
        if isOn { turnOff() } else { turnOn(.untilTurnedOff) }
    }

    /// The dropdown closed: what it said was read.
    func clearNotice() {
        if notice != nil { notice = nil }
    }

    // MARK: - While on

    /// Ends it when its time ran out or the battery reached the limit; otherwise updates the
    /// time left and waits for it to change.
    private func update() {
        guard isOn else { return }
        if let end, clock.now >= end {
            finish(notice: nil)
        } else if let percent = percentAtLimit() {
            finish(notice: .stoppedForBattery(percent: percent))
        } else {
            updateTimeLeft()
        }
    }

    private func updateTimeLeft() {
        nextUpdate?.cancel()
        nextUpdate = nil
        guard let end else {
            timeLeft = nil
            ringTimeLeft = nil
            endDate = nil
            return
        }
        let remaining = end - clock.now
        // Read again each time: the wall clock may have been set. The two clocks aren't read at one
        // moment, so their sum can be a hair before the minute that it ends on.
        let endTime = clock.date.timeIntervalSinceReferenceDate + remaining / .seconds(1)
        endDate = Date(timeIntervalSinceReferenceDate: endTime.rounded())
        let minutes = Self.minutes(roundingUp: remaining)
        let left = Duration.seconds(minutes * 60)
        if left != timeLeft { timeLeft = left }
        // The ring moves once a second only where someone can see it move.
        let countsSeconds = isShown && minutes == 1
        let step: Int64 = countsSeconds ? 1 : 60
        let steps = countsSeconds ? Self.seconds(roundingUp: remaining) : minutes
        let shown = Duration.seconds(steps * step)
        if shown != ringTimeLeft { ringTimeLeft = shown }
        nextUpdate = clock.schedule(at: end - .seconds((steps - 1) * step)) { [weak self] in self?.update() }
    }

    /// `duration` in whole minutes, a started minute counting as one.
    static func minutes(roundingUp duration: Duration) -> Int64 {
        (seconds(roundingUp: duration) + 59) / 60
    }

    /// `duration` in whole seconds, a started second counting as one.
    private static func seconds(roundingUp duration: Duration) -> Int64 {
        let (seconds, attoseconds) = duration.components
        return seconds + (attoseconds > 0 ? 1 : 0)
    }

    private func observe() {
        observations = [
            power.onChange { [weak self] in self?.update() },
            clock.onWake { [weak self] in self?.update() },
        ]
    }

    private func optionsChanged() {
        let isNewLimit = batteryLimit != preferences.batteryLimit
        batteryLimit = preferences.batteryLimit
        guard isOn else {
            // The notice may be about the limit just changed.
            if isNewLimit { clearNotice() }
            return
        }
        update()
        // Still on, so what is kept awake may have to change.
        if isOn { _ = hold() }
    }

    /// The battery's charge when it is in use and down to the limit.
    private func percentAtLimit() -> Int? {
        guard let battery = power.battery(), preferences.batteryLimit.isReached(by: battery) else { return nil }
        return battery.percent
    }

    /// Holds the one request the options ask for, giving up a different one first so there are
    /// never two. Turns off and returns `false` when macOS refuses.
    private func hold() -> Bool {
        let kind: PowerAssertionKind = preferences.keepsDisplayOn ? .display : .system
        guard held?.kind != kind else { return true }
        release()
        do {
            held = (kind, try sleep.prevent(kind))
            return true
        } catch {
            logger.error("Couldn't keep the Mac awake: \(String(describing: error), privacy: .public)")
            finish(notice: .refused)
            return false
        }
    }

    private func release() {
        held?.prevention.release()
        held = nil
    }

    private func finish(notice: KeepAwakeNotice?) {
        release()
        nextUpdate?.cancel()
        nextUpdate = nil
        for observation in observations { observation.cancel() }
        observations = []
        end = nil
        duration = nil
        timeLeft = nil
        ringTimeLeft = nil
        endDate = nil
        self.notice = notice
    }
}
