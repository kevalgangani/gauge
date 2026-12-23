import Foundation
import GaugeCore
import GaugeUI
import Testing

@testable import Gauge

/// An `AlertCenter` watching a ``LevelFeature`` whose alert is on, with a clock moved by hand.
/// Nothing is in the menu bar and the red warning is off, as an alert needs neither.
///
/// Suites sharing a defaults suite name must be serialized; it is cleared before and after.
@MainActor
final class AlertHarness {
    let settings: SettingsStore
    let clock = FakeAlertClock()
    let notifier = FakeAlertNotifier()
    let feature = LevelFeature(value: 0.95)
    let controller: StatusBarController
    private(set) var center: AlertCenter
    private let defaults: UserDefaults
    private let suiteName: String

    init(suiteName: String) {
        self.suiteName = suiteName
        defaults = UserDefaults(suiteName: suiteName) ?? .standard
        defaults.removePersistentDomain(forName: suiteName)
        settings = SettingsStore(defaults: defaults)
        settings.setEnabled(false, itemID: LevelFeature.itemID)
        settings.setWarningEnabled(false, itemID: LevelFeature.itemID)
        settings.setAlertEnabled(true, itemID: LevelFeature.itemID)
        controller = StatusBarController(
            features: [feature], settings: settings, sampler: Sampler(interval: .seconds(60)),
            activator: CombinedQuietActivator())
        center = AlertCenter(
            controller: controller, notifier: notifier, clock: { [clock] in clock.now },
            date: { [clock] in clock.date })
        controller.reload()
        // The first reading of an item is left out.
        center.tick()
    }

    isolated deinit {
        controller.sampler.stop()
        defaults.removePersistentDomain(forName: suiteName)
    }

    /// Quits Gauge and opens it again: nothing but the settings is left of the alerts.
    func relaunch() {
        center = AlertCenter(
            controller: controller, notifier: notifier, clock: { [clock] in clock.now },
            date: { [clock] in clock.date })
        center.tick()
    }

    /// Ticks every 2 seconds for `seconds`, with `value` as the reading if given.
    func run(_ seconds: Int, at value: Double? = nil) async {
        if let value { feature.level.value = value }
        for _ in 0..<(seconds / 2) {
            clock.wait(.seconds(2))
            center.tick()
            await center.lastPost?.value
        }
    }

    /// Runs until the first alert was sent.
    func sendFirst() async {
        await run(32, at: 0.95)
        #expect(notifier.shown.count == 1)
    }
}

/// Waits up to two seconds, letting the run loop turn, for `condition` to hold.
@MainActor
func settles(_ condition: () -> Bool) async -> Bool {
    let deadline = ContinuousClock.now + .seconds(2)
    while !condition() {
        guard ContinuousClock.now < deadline else { return false }
        try? await Task.sleep(for: .milliseconds(20))
    }
    return true
}
