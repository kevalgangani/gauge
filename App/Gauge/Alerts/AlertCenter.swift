import Foundation
import GaugeCore
import GaugeUI

/// Sends a notification when an item whose "Notify Me" is on stays past its limit
/// (``AlertCountdown``).
///
/// It looks once per sampler tick, after the modules sampled, so there is nothing to look at while
/// monitoring is paused or a module is off. Whether a value is past the limit is the menu bar's
/// own decision (`StatusBarController.warnings`).
@MainActor
final class AlertCenter {
    private let controller: StatusBarController
    private let notifier: any AlertNotifying
    private let clock: @MainActor () -> AlertTime
    private let date: @MainActor () -> Date
    private var subscription: SamplerSubscription?

    /// One per item ever watched: turning an alert off and on again doesn't bring the next one
    /// forward. What the next launch must know of them is kept in the settings.
    private var countdowns: [String: AlertCountdown] = [:]
    /// The items looked at on the last tick.
    private var watched: Set<String> = []
    private var lastTick: AlertTime?
    /// Whether monitoring was paused since the last tick.
    private var didResume = false
    /// The last alert handed to the notifier, for tests to wait for.
    private(set) var lastPost: Task<Void, Never>?

    init(
        controller: StatusBarController, notifier: any AlertNotifying,
        clock: @escaping @MainActor () -> AlertTime = { .now }, date: @escaping @MainActor () -> Date = { .now }
    ) {
        self.controller = controller
        self.notifier = notifier
        self.clock = clock
        self.date = date
        controller.onResume = { [weak self] in self?.didResume = true }
    }

    /// Looks at the items after every tick of `sampler`, and calls `onOpen` when the user clicks
    /// an alert. It asks for no permission.
    func start(sampler: Sampler, onOpen: @escaping @MainActor (AlertTarget) -> Void) {
        subscription = sampler.subscribe(phase: .afterSample) { [weak self] in self?.tick() }
        notifier.onOpen = onOpen
        notifier.start()
    }

    /// Stops looking.
    func stop() {
        subscription?.cancel()
        subscription = nil
    }

    /// Looks at every item with an alert, of the modules that run.
    func tick() {
        let now = clock()
        // A rate read right after sleep or a pause may be averaged over it.
        let hadGap = didResume || lastTick.map(now.sleptSince) == true
        lastTick = now
        didResume = false
        var seen: Set<String> = []
        for feature in controller.runningFeaturesWithAlerts {
            for item in feature.alertItems(in: controller.settings) {
                seen.insert(item.id)
                look(at: item, of: feature, now: now, skipsReading: hadGap || !watched.contains(item.id))
            }
        }
        for id in watched.subtracting(seen) { change(id, at: now) { $0.reset() } }
        watched = seen
    }

    /// Takes `item`'s reading and sends its alert if that is due. `skipsReading` leaves out the
    /// first reading after a gap.
    private func look(at item: MenuBarItem, of feature: any Feature, now: AlertTime, skipsReading: Bool) {
        guard let rule = item.warningRule else { return }
        let limit = controller.settings.warningThreshold(itemID: item.warningSettingsID, rule: rule)
        let reading = item.reading()
        guard !skipsReading, let isPast = controller.warnings.record(reading, of: item, limit: limit) else {
            return change(item.id, at: now) { $0.interrupt() }
        }
        // Within the margin the time runs on, but the alert waits for a value that is past the
        // limit itself, or it would say "CPU at 88%. Above your 90% limit".
        let isDue = change(item.id, at: now) { $0.update(isPast: isPast, limit: limit, at: now) }
        guard isDue, rule.isTriggered(value: reading.warningValue, threshold: limit, enabled: true) else { return }
        change(item.id, at: now) { $0.sent(at: now) }
        post(
            AlertNotification(
                item: item, featureID: feature.featureID, reading: reading, rule: rule, limit: limit))
    }

    /// Shows `alert`; if macOS doesn't take it, it doesn't count as sent.
    private func post(_ alert: AlertNotification) {
        lastPost = Task { [notifier, weak self] in
            guard await !notifier.post(alert), let self else { return }
            change(alert.target.itemID, at: clock()) { $0.sendFailed() }
        }
    }

    /// Changes the countdown of the item `id`, taken up from the last launch if it is new, and
    /// saves what the next launch must know when that changed.
    private func change<Result>(
        _ id: String, at now: AlertTime, _ body: (inout AlertCountdown) -> Result
    ) -> Result {
        let date = date()
        var countdown =
            countdowns[id]
            ?? controller.settings.alertRecord(itemID: id).map {
                AlertCountdown(restoring: $0, at: now, date: date)
            } ?? AlertCountdown()
        let record = countdown.record(at: now, date: date)
        let result = body(&countdown)
        countdowns[id] = countdown
        let changed = countdown.record(at: now, date: date)
        if changed != record { controller.settings.setAlertRecord(changed, itemID: id) }
        return result
    }
}
