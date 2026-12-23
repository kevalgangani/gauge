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
    private var subscription: SamplerSubscription?

    /// One per item ever watched: turning an alert off and on again doesn't bring the next one
    /// forward.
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
        clock: @escaping @MainActor () -> AlertTime = { .now }
    ) {
        self.controller = controller
        self.notifier = notifier
        self.clock = clock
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
        for id in watched.subtracting(seen) { countdowns[id]?.reset() }
        watched = seen
    }

    /// Takes `item`'s reading and sends its alert if that is due. `skipsReading` leaves out the
    /// first reading after a gap.
    private func look(at item: MenuBarItem, of feature: any Feature, now: AlertTime, skipsReading: Bool) {
        guard let rule = item.warningRule else { return }
        var countdown = countdowns[item.id] ?? AlertCountdown()
        defer { countdowns[item.id] = countdown }
        let limit = controller.settings.warningThreshold(itemID: item.warningSettingsID, rule: rule)
        let reading = item.reading()
        guard !skipsReading, let isPast = controller.warnings.record(reading, of: item, limit: limit) else {
            countdown.interrupt()
            return
        }
        // Within the margin the time runs on, but the alert waits for a value that is past the
        // limit itself, or it would say "CPU at 88%. Above your 90% limit".
        guard countdown.update(isPast: isPast, limit: limit, at: now),
            rule.isTriggered(value: reading.warningValue, threshold: limit, enabled: true)
        else { return }
        countdown.sent(at: now)
        post(
            AlertNotification(
                item: item, featureID: feature.featureID, reading: reading, rule: rule, limit: limit))
    }

    /// Shows `alert`; if macOS doesn't take it, it doesn't count as sent.
    private func post(_ alert: AlertNotification) {
        lastPost = Task { [notifier, weak self] in
            if await !notifier.post(alert) { self?.countdowns[alert.target.itemID]?.sendFailed() }
        }
    }
}
